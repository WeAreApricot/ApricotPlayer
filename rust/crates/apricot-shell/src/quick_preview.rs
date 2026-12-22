//! Isolated audio playback for the file picker and focused media rows.
//! Preview events never enter the application, queue, positions or history.
use crate::{Shell, ShellUi, View};
use apricot_app::Application;
use apricot_core::{MediaItem, MediaSource, TranslationCatalog};
use apricot_media::{
    YoutubeSessionConfig, YoutubeStreamPreference, select_youtube_playback_formats,
};
use apricot_platform::{YoutubeSearchService, YoutubeSearchServiceUpdate};
use apricot_playback::{
    InitialPlaybackState, LibMpvEngine, MpvLaunchOptions, MpvVideoMode, PitchMode, PlaybackCommand,
    PlaybackCommandSender, PlaybackEngine, PlaybackEvent, PlaybackHold, PlaybackRuntime,
    SpeedAudioMode, audio_filter_chain, is_default_rate, mpv_pitch_property,
};
use apricot_spotify::bpm::SpotifyBpmAnalyzer;
use apricot_storage::SettingsDocument;
use std::{
    cell::RefCell,
    path::PathBuf,
    rc::Rc,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, Ordering},
        mpsc,
    },
    time::{Duration, Instant},
};

const SETTLE: Duration = Duration::from_millis(260);
/// How long a ready sample waits for a busy player to fall silent.
const HOLD_TIMEOUT: Duration = Duration::from_secs(5);

/// Keeps the player silent while a preview sounds.
struct Pause {
    command: PlaybackCommandSender,
    hold: PlaybackHold,
}

impl Drop for Pause {
    fn drop(&mut self) {
        self.command.release(&self.hold);
    }
}

struct Pending {
    cancelled: Arc<AtomicBool>,
    result: mpsc::Receiver<bool>,
    hold: PlaybackHold,
}
impl Drop for Pending {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Release);
    }
}

pub struct Preview {
    main: Option<PlaybackCommandSender>,
    options: Option<MpvLaunchOptions>,
    selected: Option<String>,
    pending: Option<Pending>,
    // Serialize the short pause / audio / resume section, even when a
    // cancelled resolver finishes after the next selection has settled.
    output: Arc<Mutex<()>>,
    /// How long a sample plays.
    seconds: f64,
}

impl Preview {
    #[must_use]
    pub fn new(app: &Application, playback: Option<&PlaybackRuntime>) -> Self {
        let options = apricot_platform::mpv_locations().map(|(exe, library)| {
            let mut options = MpvLaunchOptions::new(exe);
            options.library = Some(library);
            options.video_mode = MpvVideoMode::AudioOnly;
            options.initial_playback_state = InitialPlaybackState::Paused;
            options
        });
        let mut preview = Self {
            main: None,
            options,
            selected: None,
            pending: None,
            output: Arc::default(),
            seconds: 15.0,
        };
        preview.follow(app, playback);
        preview
    }

    /// The next sound uses the player's current device and volume and the
    /// default speed and pitch, and holds a player that opened meanwhile.
    pub fn follow(&mut self, app: &Application, playback: Option<&PlaybackRuntime>) {
        self.main = playback.map(PlaybackRuntime::command_sender);
        let seconds = app.settings().quick_preview_seconds.clamp(5, 60);
        self.seconds = f64::from(i32::try_from(seconds).unwrap_or(15));
        let Some(options) = self.options.as_mut() else {
            return;
        };
        let session = app.player_session();
        let device = session
            .audio()
            .map_or(&app.settings().audio_output_device, |a| &a.output_device);
        options.audio_device = (!device.trim().is_empty()).then(|| device.clone());
        options.initial_volume = session.audio().map_or_else(
            || f64::from(u8::try_from(app.settings().default_volume.clamp(0, 100)).unwrap_or(100)),
            |audio| audio.volume.min(100.0),
        );
        set_default_rates(options, app.settings());
    }

    /// The picker only accepts actual media files. A folder, empty selection
    /// or unchecked checkbox cancels the last sound immediately.
    pub fn select_file(&mut self, path: Option<PathBuf>) {
        let path = path.filter(|p| {
            p.extension()
                .and_then(|ext| ext.to_str())
                .is_some_and(|ext| {
                    apricot_platform::MEDIA_EXTENSIONS
                        .iter()
                        .any(|e| ext.eq_ignore_ascii_case(e))
                })
        });
        let id = path.as_ref().map(|p| p.to_string_lossy().into_owned());
        if self.selected != id {
            self.pending = None;
            self.selected = id;
            if let Some(path) = path {
                self.play(crate::local_file_item(&path), false, None, None);
            }
        }
    }

    pub fn changed(&mut self, item: Option<&MediaItem>) -> bool {
        let id = item.map(|i| format!("{:?}:{}", i.source, i.id.0));
        if id == self.selected {
            return false;
        }
        self.selected = id;
        self.pending = None;
        true
    }

    pub fn play(
        &mut self,
        item: MediaItem,
        sample: bool,
        spotify: Option<SpotifyBpmAnalyzer>,
        config: Option<YoutubeSessionConfig>,
    ) {
        let cancelled = Arc::new(AtomicBool::new(false));
        let stop = cancelled.clone();
        let (tx, result) = mpsc::channel();
        let hold = PlaybackHold::default();
        self.pending = Some(Pending {
            cancelled,
            result,
            hold: hold.clone(),
        });
        let main = self.main.clone();
        let options = self.options.clone();
        let sample = sample.then_some(self.seconds);
        let output = self.output.clone();
        std::thread::spawn(move || {
            // Let held arrows pass without launching decoders or web requests.
            std::thread::sleep(SETTLE);
            let result = (|| {
                if stop.load(Ordering::Acquire) {
                    return None;
                }
                let item = resolve(item, config, &stop)?;
                if item
                    .local_path
                    .as_ref()
                    .is_some_and(|p| !std::path::Path::new(p).is_file())
                {
                    return None;
                }
                let options = options?;
                let speed = options.initial_speed;
                let mut engine = LibMpvEngine::load(&options).ok()?;
                if item.source == MediaSource::Spotify {
                    let source = item.url.as_ref()?.as_str();
                    let (start, seconds) =
                        sample_window(&item, item.duration_seconds, sample? * speed);
                    let pcm = spotify?.preview(source, start, seconds, &stop)?;
                    engine.load_preview_audio(pcm).ok()?;
                } else {
                    engine
                        .execute(PlaybackCommand::Load {
                            item: Box::new(item.clone()),
                            start_position_seconds: None,
                        })
                        .ok()?;
                }
                listen(&mut engine, &item, sample, speed, &stop, &hold, || {
                    // The sample is ready: a slow or dead stream never
                    // silences the player.
                    let exclusive = output.lock().ok()?;
                    if stop.load(Ordering::Acquire) {
                        return None;
                    }
                    let pause = main.map(|command| {
                        let asked = command.hold(&hold);
                        let pause = Pause {
                            command,
                            hold: hold.clone(),
                        };
                        // Two sounds never play at once: the player answers
                        // first.
                        let since = Instant::now();
                        while asked && !hold.is_answered() && !stop.load(Ordering::Acquire) {
                            if since.elapsed() > HOLD_TIMEOUT {
                                // Letting go of `pause` lets the player go on.
                                return None;
                            }
                            std::thread::sleep(Duration::from_millis(5));
                        }
                        Some(pause)
                    });
                    let pause = match pause {
                        Some(pause) => Some(pause?),
                        None => None,
                    };
                    if hold.is_lost() {
                        return None;
                    }
                    // The player goes on before the next sample may start.
                    Some((pause, exclusive))
                })
            })();
            let _ = tx.send(result.is_some());
        });
    }

    #[must_use]
    pub fn pending(&self) -> bool {
        self.pending.is_some()
    }

    pub fn failed(&mut self) -> bool {
        let Some(pending) = &self.pending else {
            return false;
        };
        let success = match pending.result.try_recv() {
            Err(mpsc::TryRecvError::Empty) => return false,
            result => result.unwrap_or(false),
        };
        self.pending = None;
        !success
    }

    /// Stops the sound. `true` when it held the player paused, which then
    /// goes on by itself.
    pub fn stop(&mut self) -> bool {
        self.pending
            .take()
            .is_some_and(|pending| pending.hold.is_holding())
    }
}

/// Quick preview of the rows of a separate list, such as the results of
/// universal search. The lists of one visit share it, so it stays on from
/// one list to the next.
#[derive(Clone)]
pub struct ListPreview(Rc<RefCell<ListPreviewState>>);

struct ListPreviewState {
    preview: Preview,
    items: Vec<Option<MediaItem>>,
    on: bool,
    config: YoutubeSessionConfig,
    spotify: Option<Arc<apricot_spotify::SpotifyService>>,
    catalog: TranslationCatalog,
}

impl std::fmt::Debug for ListPreview {
    fn fmt(&self, formatter: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        formatter.write_str("ListPreview")
    }
}

impl ListPreview {
    #[must_use]
    pub fn new(
        app: &Application,
        playback: Option<&PlaybackRuntime>,
        config: YoutubeSessionConfig,
        spotify: Option<Arc<apricot_spotify::SpotifyService>>,
    ) -> Self {
        Self(Rc::new(RefCell::new(ListPreviewState {
            preview: Preview::new(app, playback),
            items: Vec::new(),
            on: false,
            config,
            spotify,
            catalog: apricot_app::embedded_catalog(&app.settings().language),
        })))
    }

    /// The rows the next list shows.
    pub fn set_items(&self, items: &[MediaItem]) {
        self.set_rows(items.iter().cloned().map(Some).collect());
    }

    /// The same for a list with rows that have nothing to play.
    pub fn set_rows(&self, rows: Vec<Option<MediaItem>>) {
        self.0.borrow_mut().items = rows;
    }

    #[must_use]
    pub fn is_on(&self) -> bool {
        self.0.borrow().on
    }

    /// Turns the preview on or off and returns what to announce.
    #[must_use]
    pub fn toggle(&self) -> String {
        let mut state = self.0.borrow_mut();
        state.on = !state.on;
        state.preview.changed(None);
        let key = if state.on {
            "quick_preview_on"
        } else {
            "quick_preview_off"
        };
        state.catalog.text(key).to_owned()
    }

    pub fn follow(&self, app: &Application, playback: Option<&PlaybackRuntime>) {
        self.0.borrow_mut().preview.follow(app, playback);
    }

    /// Plays the row when it is another one, and returns a failure to
    /// announce.
    #[must_use]
    pub fn focus(&self, row: Option<usize>) -> Option<String> {
        let mut state = self.0.borrow_mut();
        if !state.on {
            return None;
        }
        let item = row
            .and_then(|row| state.items.get(row)?.as_ref())
            .filter(|item| item.is_playable())
            .cloned();
        if state.preview.changed(item.as_ref())
            && let Some(item) = item
        {
            let config = item.starts_through_resolver().then(|| state.config.clone());
            let spotify = (item.source == MediaSource::Spotify)
                .then(|| state.spotify.as_ref()?.bpm_analyzer())
                .flatten();
            state.preview.play(item, true, spotify, config);
        }
        state
            .preview
            .failed()
            .then(|| state.catalog.text("quick_preview_failed").to_owned())
    }

    /// The sound ends (the list closed, or the user pressed Play) and the
    /// preview stays on. `true` when it held the player paused.
    pub fn stop(&self) -> bool {
        self.0.borrow_mut().preview.stop()
    }
}

/// A preview sounds as the item will when it is played: with the default
/// speed and pitch, made the way the player makes them.
fn set_default_rates(options: &mut MpvLaunchOptions, settings: &SettingsDocument) {
    let speed = apricot_app::player_start_speed(&settings.player_speed);
    let pitch = apricot_app::player_start_pitch(&settings.player_pitch);
    let speed_mode = SpeedAudioMode::from_setting(&settings.speed_audio_mode);
    let pitch_mode = PitchMode::from_setting(&settings.pitch_mode);
    options.initial_speed = speed;
    options.initial_pitch = mpv_pitch_property(pitch_mode, pitch);
    // At 1.0 there is nothing to stretch.
    let changed = !is_default_rate(speed) || !is_default_rate(pitch);
    options.audio_pitch_correction = !changed || speed_mode.audio_pitch_correction();
    options.initial_audio_filter = changed
        .then(|| audio_filter_chain(speed_mode, None, pitch_mode, pitch))
        .flatten();
}

pub(crate) fn resolve(
    mut item: MediaItem,
    config: Option<YoutubeSessionConfig>,
    stop: &AtomicBool,
) -> Option<MediaItem> {
    if item.source == MediaSource::Spotify
        || !item.starts_through_resolver()
        || item.stream_url.is_some()
    {
        return Some(item);
    }
    let mut service = YoutubeSearchService::default();
    let preference = YoutubeStreamPreference::PreferAudio;
    service
        .start_resolve(
            crate::youtube::media_resolve_backend(&item),
            &crate::youtube::components_directory()?,
            config?,
            1,
            item.url.as_ref()?.to_string(),
            preference,
        )
        .ok()?;
    let deadline = Instant::now() + Duration::from_secs(30);
    while !stop.load(Ordering::Acquire) && Instant::now() < deadline {
        match service.poll().ok()? {
            Some(YoutubeSearchServiceUpdate::Resolved {
                item: resolved,
                formats,
                ..
            }) => {
                let selection = select_youtube_playback_formats(&formats, preference)?;
                let audio = selection
                    .external_audio_index
                    .unwrap_or(selection.primary_index);
                item = *resolved;
                item.stream_url = Some(formats.get(audio)?.url.parse().ok()?);
                return Some(item);
            }
            Some(_) => return None,
            None => std::thread::sleep(Duration::from_millis(30)),
        }
    }
    service.cancel();
    None
}

/// Where a sample of `seconds` starts and how much of it there is: a song of
/// a CUE sheet ends before the next one in the same file starts.
fn sample_window(item: &MediaItem, duration: Option<f64>, seconds: f64) -> (f64, f64) {
    let start = crate::player::segment_time(item, "apricot_segment_start").unwrap_or(0.0);
    let segment_end = crate::player::segment_time(item, "apricot_segment_end");
    let range = segment_end.or(duration).unwrap_or(start) - start - seconds;
    if range.is_finite() && range > 0.0 {
        (start + range * rand::random::<f64>(), seconds)
    } else {
        let left = segment_end.map_or(seconds, |end| (end - start).max(0.0));
        (start, left.min(seconds))
    }
}

/// Polls the silent engine until `ready`. `None` when it fails or takes too
/// long, `Some(false)` when the preview was left.
fn wait_until(
    engine: &mut LibMpvEngine,
    since: Instant,
    stop: &AtomicBool,
    mut ready: impl FnMut(&PlaybackEvent) -> bool,
) -> Option<bool> {
    while !stop.load(Ordering::Acquire) {
        if since.elapsed() > Duration::from_secs(30) {
            return None;
        }
        match engine.poll_event().ok()? {
            Some(PlaybackEvent::Failed(_) | PlaybackEvent::CommandFailed(_)) => return None,
            Some(event) if ready(&event) => return Some(true),
            Some(_) => {}
            None => std::thread::sleep(Duration::from_millis(15)),
        }
    }
    Some(false)
}

/// Plays the loaded item, `sample` seconds of it at `speed`. `silence` runs
/// when it is ready to sound; what it returns lasts until the sound has
/// stopped.
fn listen<Silence>(
    engine: &mut LibMpvEngine,
    item: &MediaItem,
    mut sample: Option<f64>,
    speed: f64,
    stop: &AtomicBool,
    hold: &PlaybackHold,
    silence: impl FnOnce() -> Option<Silence>,
) -> Option<()> {
    let mut duration = item.duration_seconds;
    let loading = Instant::now();
    if !wait_until(engine, loading, stop, |event| {
        if let PlaybackEvent::Position {
            duration: Some(reported),
            ..
        } = event
        {
            duration = Some(*reported);
        }
        *event == PlaybackEvent::Started
    })? {
        return Some(());
    }
    if let Some(length) = sample
        && item.source != MediaSource::Spotify
    {
        let duration = engine.preview_duration().or(duration);
        let (seconds, played) = sample_window(item, duration, length * speed);
        sample = Some(played / speed);
        if seconds > 0.0 {
            engine
                .execute(PlaybackCommand::SeekAbsolute {
                    seconds,
                    exact: true,
                })
                .ok()?;
            // The place may have to load first; the music plays until then.
            if !wait_until(engine, loading, stop, |event| {
                matches!(event, PlaybackEvent::Position { elapsed, .. }
                    if (elapsed - seconds).abs() < 1.0)
            })? {
                return Some(());
            }
        }
    }
    let Some(_silence) = silence() else {
        return Some(());
    };
    let result = sound(engine, sample, stop, hold);
    let _ = engine.execute(PlaybackCommand::SetPaused(true));
    result
}

fn sound(
    engine: &mut LibMpvEngine,
    sample: Option<f64>,
    stop: &AtomicBool,
    hold: &PlaybackHold,
) -> Option<()> {
    engine.execute(PlaybackCommand::SetPaused(false)).ok()?;
    let started = Instant::now();
    while !stop.load(Ordering::Acquire) && !hold.is_lost() {
        if sample.is_some_and(|seconds| started.elapsed().as_secs_f64() >= seconds) {
            break;
        }
        match engine.poll_event().ok()? {
            Some(PlaybackEvent::Ended) => break,
            Some(PlaybackEvent::Failed(_) | PlaybackEvent::CommandFailed(_)) => return None,
            None => std::thread::sleep(Duration::from_millis(15)),
            _ => {}
        }
    }
    Some(())
}

impl Shell {
    pub(crate) fn toggle_quick_preview(&mut self, ui: &mut dyn ShellUi) {
        if self.player.quick_preview.take().is_some() {
            ui.set_status(&self.text("quick_preview_off"), true);
            return;
        }
        self.player.quick_preview = Some((
            self.view,
            Preview::new(&self.application, self.player.playback.as_ref()),
        ));
        ui.set_status(&self.text("quick_preview_on"), true);
        if self.poll_quick_preview(ui) {
            ui.set_background_polling(true);
        }
    }

    pub(crate) fn poll_quick_preview(&mut self, ui: &mut dyn ShellUi) -> bool {
        let Some((view, mut preview)) = self.player.quick_preview.take() else {
            return false;
        };
        if view != self.view {
            return false;
        }
        preview.follow(&self.application, self.player.playback.as_ref());
        // The buttons of the background player are no row.
        let row = view == View::Player || ui.focused_player_control().is_none();
        let item = self
            .active_media_item(ui)
            .filter(|item| row && item.is_playable());
        if preview.changed(item.as_ref())
            && let Some(item) = item
        {
            let config = item
                .starts_through_resolver()
                .then(|| self.youtube_session_config());
            let spotify = (item.source == MediaSource::Spotify)
                .then(|| self.spotify_service_ref()?.bpm_analyzer())
                .flatten();
            preview.play(item, true, spotify, config);
        }
        if preview.failed() {
            ui.set_status(&self.text("quick_preview_failed"), true);
        }
        if view == View::Player && preview.pending.is_none() {
            return false;
        }
        self.player.quick_preview = Some((view, preview));
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A silent recording, enough for mpv to play in real time.
    fn recording(folder: &std::path::Path, name: &str, seconds: u32) -> PathBuf {
        let data = seconds * 8000;
        let mut wav = Vec::from(*b"RIFF");
        wav.extend((data + 36).to_le_bytes());
        wav.extend(b"WAVEfmt ");
        wav.extend(16_u32.to_le_bytes());
        wav.extend([1, 0, 1, 0]);
        wav.extend(8000_u32.to_le_bytes());
        wav.extend(8000_u32.to_le_bytes());
        wav.extend([1, 0, 8, 0]);
        wav.extend(b"data");
        wav.extend(data.to_le_bytes());
        wav.resize(wav.len() + data as usize, 128);
        let path = folder.join(name);
        std::fs::write(&path, wav).expect("recording");
        path
    }

    #[test]
    #[ignore = "requires APRICOT_TEST_MPV"]
    fn real_file_preview_holds_the_music_and_lets_it_go_on() {
        let folder = tempfile::tempdir().expect("folder");
        let mut options = MpvLaunchOptions::new(PathBuf::from(
            std::env::var_os("APRICOT_TEST_MPV").expect("mpv path"),
        ));
        options.audio_driver = Some("null".into());
        let music = crate::local_file_item(&recording(folder.path(), "music.wav", 60));
        let short = recording(folder.path(), "short.wav", 1);
        let runtime = PlaybackRuntime::spawn().expect("runtime");
        let position = runtime.position_reader();
        runtime.start(1, options.clone(), music).expect("start");
        let wait = |what: &str, done: &mut dyn FnMut() -> bool| {
            let deadline = Instant::now() + Duration::from_secs(8);
            while !done() {
                assert!(Instant::now() < deadline, "{what}");
                std::thread::sleep(Duration::from_millis(10));
            }
        };
        wait("music plays", &mut || position.read(1) > Some(0.3));
        // mpv reports its first pause state while it loads.
        while let Ok(Some(_)) = runtime.poll_update() {}
        options.video_mode = MpvVideoMode::AudioOnly;
        options.initial_playback_state = InitialPlaybackState::Paused;
        let mut preview = Preview {
            main: Some(runtime.command_sender()),
            options: Some(options),
            selected: None,
            pending: None,
            output: Arc::default(),
            seconds: 15.0,
        };
        preview.select_file(Some(short));
        let hold = preview.pending.as_ref().expect("pending").hold.clone();
        wait("the music is still", &mut || hold.is_holding());
        std::thread::sleep(Duration::from_millis(200));
        let still = position.read(1).expect("position");
        std::thread::sleep(Duration::from_millis(300));
        assert_eq!(position.read(1), Some(still), "silent during the preview");
        wait("the file plays to its end", &mut || !hold.is_holding());
        assert!(!preview.failed());
        wait("the music goes on", &mut || {
            position.read(1) > Some(still + 0.2)
        });
        assert!(position.read(1) < Some(still + 2.0), "from the same place");
        while let Ok(Some(update)) = runtime.poll_update() {
            assert!(
                matches!(update.event, PlaybackEvent::Position { .. }),
                "nothing to announce: {update:?}"
            );
        }
        // A sample waits for its random place, then plays.
        let long = crate::local_file_item(&recording(folder.path(), "long.wav", 120));
        preview.play(long, true, None, None);
        let hold = preview.pending.as_ref().expect("pending").hold.clone();
        wait("the sample is ready", &mut || hold.is_holding());
        assert!(preview.stop(), "the music was held");
        wait("the sample ends", &mut || !hold.is_holding());
        // It ends by itself after the chosen time.
        preview.seconds = 1.0;
        let long = crate::local_file_item(&folder.path().join("long.wav"));
        preview.play(long, true, None, None);
        let hold = preview.pending.as_ref().expect("pending").hold.clone();
        wait("the short sample is ready", &mut || hold.is_holding());
        let since = Instant::now();
        wait("the short sample ends", &mut || !hold.is_holding());
        assert!((0.8..3.0).contains(&since.elapsed().as_secs_f64()));
        // At double speed the same second takes two of the recording, and a
        // file that plays to its end is over in half the time.
        let settings = SettingsDocument {
            player_speed: "2.0".into(),
            player_pitch: "1.5".into(),
            ..SettingsDocument::default()
        };
        set_default_rates(preview.options.as_mut().expect("options"), &settings);
        preview.select_file(Some(recording(folder.path(), "fast.wav", 4)));
        let hold = preview.pending.as_ref().expect("pending").hold.clone();
        wait("the fast file is ready", &mut || hold.is_holding());
        let since = Instant::now();
        wait("the fast file ends", &mut || !hold.is_holding());
        assert!((1.0..3.2).contains(&since.elapsed().as_secs_f64()));
        assert!(!preview.failed());
        // A dead file never touches the music.
        preview.select_file(Some(folder.path().join("missing.mp3")));
        wait("the failure is told", &mut || preview.failed());
    }

    #[test]
    fn a_preview_uses_the_default_speed_and_pitch() {
        let mut options = MpvLaunchOptions::new("mpv");
        let plain = options.clone();
        let mut settings = SettingsDocument::default();
        set_default_rates(&mut options, &settings);
        assert_eq!(options.initial_audio_filter, None);
        assert_eq!(options.audio_pitch_correction, plain.audio_pitch_correction);
        settings.player_speed = "1.07".into();
        settings.player_pitch = "0.9".into();
        set_default_rates(&mut options, &settings);
        let rates = (options.initial_speed, options.initial_pitch);
        assert_eq!(rates, (1.07, 0.9));
        assert!(options.initial_audio_filter.is_some());
        // Rubberband makes the pitch in its own filter.
        settings.pitch_mode = "Independent pitch - advanced (Rubberband)".into();
        set_default_rates(&mut options, &settings);
        assert!((options.initial_pitch - 1.0).abs() < f64::EPSILON);
        assert!(
            options
                .initial_audio_filter
                .as_ref()
                .is_some_and(|filter| filter.contains("pitch-scale=0.9000"))
        );
    }

    #[test]
    fn a_list_preview_follows_rows_only_while_on() {
        let shell = crate::tests::keyboard::shell();
        let preview = ListPreview::new(
            &shell.application,
            None,
            YoutubeSessionConfig::default(),
            None,
        );
        let gone = crate::local_file_item(std::path::Path::new("C:/apricot-missing/a.mp3"));
        preview.set_items(&[gone]);
        assert_eq!(preview.focus(Some(0)), None);
        assert!(preview.0.borrow().preview.pending.is_none());
        assert_eq!(preview.toggle(), "Quick preview on");
        assert_eq!(preview.focus(Some(0)), None);
        let deadline = Instant::now() + Duration::from_secs(5);
        let failure = loop {
            if let Some(message) = preview.focus(Some(0)) {
                break message;
            }
            assert!(Instant::now() < deadline, "no answer");
            std::thread::sleep(Duration::from_millis(10));
        };
        assert_eq!(failure, "Preview unavailable");
        // The same row does not play again by itself.
        assert_eq!(preview.focus(Some(0)), None);
        assert!(preview.0.borrow().preview.pending.is_none());
        assert_eq!(preview.toggle(), "Quick preview off");
    }

    #[test]
    fn a_sample_starts_anywhere_that_leaves_its_length() {
        let item = crate::local_file_item(std::path::Path::new("a.mp3"));
        for _ in 0..200 {
            let (start, seconds) = sample_window(&item, Some(100.0), 60.0);
            assert!((0.0..=40.0).contains(&start), "{start}");
            assert!((seconds - 60.0).abs() < f64::EPSILON);
        }
        assert_eq!(sample_window(&item, Some(10.0), 15.0), (0.0, 15.0));
        assert_eq!(sample_window(&item, None, 15.0), (0.0, 15.0));
    }

    #[test]
    fn a_sample_of_a_cue_song_ends_with_the_song() {
        let mut item = crate::local_file_item(std::path::Path::new("album.flac"));
        for (key, value) in [
            ("apricot_segment_start", 100.0),
            ("apricot_segment_end", 120.0),
        ] {
            item.metadata.insert(key.into(), value.into());
        }
        // 15 s at 2x are 30 s of the file, but the song has only 20.
        assert_eq!(sample_window(&item, Some(3600.0), 30.0), (100.0, 20.0));
        for _ in 0..200 {
            let (start, seconds) = sample_window(&item, Some(3600.0), 15.0);
            assert!((100.0..=105.0).contains(&start), "{start}");
            assert!((seconds - 15.0).abs() < f64::EPSILON);
        }
    }
}
