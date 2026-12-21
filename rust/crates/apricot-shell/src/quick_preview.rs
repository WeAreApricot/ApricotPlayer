//! Isolated audio playback for the file picker and focused media rows.
//! Preview events never enter the application, queue, positions or history.
use crate::{Shell, ShellUi, View};
use apricot_app::{Application, PlaybackPhase};
use apricot_core::{MediaItem, MediaSource, TranslationCatalog};
use apricot_media::{
    YoutubeSessionConfig, YoutubeStreamPreference, select_youtube_playback_formats,
};
use apricot_platform::{YoutubeSearchService, YoutubeSearchServiceUpdate};
use apricot_playback::{
    InitialPlaybackState, LibMpvEngine, MpvLaunchOptions, MpvVideoMode, PlaybackCommand,
    PlaybackCommandSender, PlaybackEngine, PlaybackEvent, PlaybackRuntime,
};
use apricot_spotify::bpm::SpotifyBpmAnalyzer;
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

const SAMPLE: f64 = 15.0;
const SETTLE: Duration = Duration::from_millis(260);

struct Pause {
    command: PlaybackCommandSender,
    generation: u64,
    held: Arc<AtomicBool>,
}

impl Pause {
    fn hold(
        command: PlaybackCommandSender,
        generation: u64,
        held: Arc<AtomicBool>,
    ) -> Option<Self> {
        // Set first, so the pause is never taken for the user's own.
        held.store(true, Ordering::Release);
        if command
            .execute(generation, PlaybackCommand::SetPaused(true))
            .is_err()
        {
            held.store(false, Ordering::Release);
            return None;
        }
        Some(Self {
            command,
            generation,
            held,
        })
    }
}

impl Drop for Pause {
    fn drop(&mut self) {
        // A replaced/closed player rejects the previous generation.
        let _ = self
            .command
            .execute(self.generation, PlaybackCommand::SetPaused(false));
        self.held.store(false, Ordering::Release);
    }
}

struct Pending {
    cancelled: Arc<AtomicBool>,
    result: mpsc::Receiver<bool>,
}
impl Drop for Pending {
    fn drop(&mut self) {
        self.cancelled.store(true, Ordering::Release);
    }
}

pub struct Preview {
    generation: u64,
    main: Option<PlaybackCommandSender>,
    /// The player was playing at the last look, not paused by the user.
    playing: bool,
    /// A preview holds the player paused and lets it go when it ends.
    held: Arc<AtomicBool>,
    options: Option<MpvLaunchOptions>,
    selected: Option<String>,
    pending: Option<Pending>,
    // Serialize the short pause / audio / resume section, even when a
    // cancelled resolver finishes after the next selection has settled.
    output: Arc<Mutex<()>>,
}

impl Preview {
    #[must_use]
    pub fn new(app: &Application, playback: Option<&PlaybackRuntime>) -> Self {
        let session = app.player_session();
        let main = playback.map(PlaybackRuntime::command_sender);
        let options = apricot_platform::mpv_locations().map(|(exe, library)| {
            let mut options = MpvLaunchOptions::new(exe);
            options.library = Some(library);
            options.video_mode = MpvVideoMode::AudioOnly;
            options.initial_playback_state = InitialPlaybackState::Paused;
            let device = session
                .audio()
                .map_or(&app.settings().audio_output_device, |a| &a.output_device);
            options.audio_device = (!device.trim().is_empty()).then(|| device.clone());
            options.initial_volume = session.audio().map_or_else(
                || {
                    f64::from(
                        u8::try_from(app.settings().default_volume.clamp(0, 100)).unwrap_or(100),
                    )
                },
                |audio| audio.volume.min(100.0),
            );
            options
        });
        Self {
            generation: session.generation(),
            main,
            playing: session.phase() == PlaybackPhase::Playing,
            held: Arc::default(),
            options,
            selected: None,
            pending: None,
            output: Arc::default(),
        }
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
        self.pending = Some(Pending { cancelled, result });
        let generation = self.generation;
        // Music the user paused stays paused after the preview.
        let main = self.main.clone().filter(|_| self.playing);
        let held = self.held.clone();
        let options = self.options.clone();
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
                let mut engine = LibMpvEngine::load(&options?).ok()?;
                if item.source == MediaSource::Spotify {
                    let source = item.url.as_ref()?.as_str();
                    let pcm = spotify?.preview(
                        source,
                        sample_start(&item, item.duration_seconds),
                        &stop,
                    )?;
                    engine.load_preview_audio(pcm).ok()?;
                } else {
                    engine
                        .execute(PlaybackCommand::Load {
                            item: Box::new(item.clone()),
                            start_position_seconds: None,
                        })
                        .ok()?;
                }
                let _exclusive = output.lock().ok()?;
                if stop.load(Ordering::Acquire) {
                    return None;
                }
                let _paused = match main {
                    Some(command) => Some(Pause::hold(command, generation, held)?),
                    None => None,
                };
                let result = listen(&mut engine, &item, sample, &stop);
                let _ = engine.execute(PlaybackCommand::SetPaused(true));
                result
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

    /// Follows the player: another track started, or the user paused it.
    pub fn follow(&mut self, app: &Application, playback: Option<&PlaybackRuntime>) {
        let session = app.player_session();
        if self.generation == session.generation() {
            self.playing =
                session.phase() == PlaybackPhase::Playing || self.held.load(Ordering::Acquire);
            return;
        }
        let selected = self.selected.take();
        let output = self.output.clone();
        *self = Self::new(app, playback);
        self.selected = selected;
        self.output = output;
    }

    /// Stops the sound. `true` when it held the player paused, which then
    /// goes on by itself.
    pub fn stop(&mut self) -> bool {
        let held = self.pending.is_some() && self.held.load(Ordering::Acquire);
        self.pending = None;
        held
    }
}

/// Quick preview of the rows of a separate list, such as the results of
/// universal search. The lists of one visit share it, so it stays on from
/// one list to the next.
#[derive(Clone)]
pub struct ListPreview(Rc<RefCell<ListPreviewState>>);

struct ListPreviewState {
    preview: Preview,
    items: Vec<MediaItem>,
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
        self.0.borrow_mut().items = items.to_vec();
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
            .and_then(|row| state.items.get(row))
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

fn sample_start(item: &MediaItem, duration: Option<f64>) -> f64 {
    let start = crate::player::segment_time(item, "apricot_segment_start").unwrap_or(0.0);
    let end = crate::player::segment_time(item, "apricot_segment_end")
        .or(duration)
        .unwrap_or(start);
    let range = end - start - SAMPLE;
    if range.is_finite() && range > 0.0 {
        start + range * rand::random::<f64>()
    } else {
        start
    }
}

fn listen(
    engine: &mut LibMpvEngine,
    item: &MediaItem,
    sample: bool,
    stop: &AtomicBool,
) -> Option<()> {
    let mut started = None;
    let mut duration = item.duration_seconds;
    let loading = Instant::now();
    while !stop.load(Ordering::Acquire) {
        if let Some(at) = started {
            if sample && Instant::now().duration_since(at) >= Duration::from_secs(15) {
                return Some(());
            }
        } else if loading.elapsed() > Duration::from_secs(30) {
            return None;
        }
        match engine.poll_event().ok()? {
            Some(PlaybackEvent::Position {
                duration: reported, ..
            }) => duration = reported.or(duration),
            Some(PlaybackEvent::Started) if started.is_none() => {
                if sample && item.source != MediaSource::Spotify {
                    let seconds = sample_start(item, engine.preview_duration().or(duration));
                    if seconds > 0.0 {
                        engine
                            .execute(PlaybackCommand::SeekAbsolute {
                                seconds,
                                exact: true,
                            })
                            .ok()?;
                    }
                }
                engine.execute(PlaybackCommand::SetPaused(false)).ok()?;
                started = Some(Instant::now());
            }
            Some(PlaybackEvent::Ended) => return Some(()),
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
        let item = self.active_media_item(ui).filter(MediaItem::is_playable);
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

    #[test]
    fn music_the_user_paused_is_not_started_by_a_preview() {
        let shell = crate::tests::keyboard::shell();
        let mut preview = Preview::new(&shell.application, None);
        // The player is paused by a preview: the next one holds it too.
        preview.held.store(true, Ordering::Release);
        preview.follow(&shell.application, None);
        assert!(preview.playing);
        let (_sender, result) = mpsc::channel();
        preview.pending = Some(Pending {
            cancelled: Arc::default(),
            result,
        });
        assert!(preview.stop(), "the held music goes on by itself");
        // The preview let it go and it is still paused: the user did that.
        preview.held.store(false, Ordering::Release);
        preview.follow(&shell.application, None);
        assert!(!preview.playing);
        assert!(!preview.stop());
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
    fn a_sample_starts_anywhere_that_leaves_fifteen_seconds() {
        let item = crate::local_file_item(std::path::Path::new("a.mp3"));
        for _ in 0..200 {
            let start = sample_start(&item, Some(100.0));
            assert!((0.0..=85.0).contains(&start), "{start}");
        }
        assert!(sample_start(&item, Some(10.0)).abs() < f64::EPSILON);
        assert!(sample_start(&item, None).abs() < f64::EPSILON);
    }
}
