//! Local Spotify playback (`docs/SPOTIFY_PLAN.md` 6, 8): `LibreSpot` decodes and
//! owns the transport through its Connect device (Spirc); PCM goes to
//! Apricot's libmpv through [`apricot_playback::pcm_source`].
//!
//! Stream generations: every seek and every new track opens a new
//! generation. The sink owns its own `PlayerEventChannel` and drains it
//! before each write; `LibreSpot` sends `Seeked` and `Playing` on the player
//! thread before the first packet of the new position, so the first packet
//! written after such an event belongs to the new generation (P0 evidence 8).
//! A replaced generation is never ended by the source: mpv closes it when it
//! loads the next one, so it cannot report a false end of the item.

use std::{
    collections::VecDeque,
    sync::{
        Arc, Condvar, Mutex,
        atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering},
    },
};

use apricot_core::{MediaItem, SpotifyEntityKind, SpotifyRef};
use apricot_playback::pcm_source::{PcmGeneration, PcmSource, PcmSourceEvent, PcmStream};
use librespot_connect::{
    LoadContextOptions, LoadRequest, LoadRequestOptions, Options as ConnectOptions, PlayingTrack,
    Spirc,
};
use librespot_metadata::audio::{AudioItem, UniqueFields};
use librespot_playback::{
    audio_backend::{Sink, SinkResult},
    convert::Converter,
    decoder::AudioPacket,
    mixer::{Mixer, MixerConfig, NoOpVolume, VolumeGetter},
    player::{PlayerEvent, PlayerEventChannel},
};
use librespot_protocol::player::PlayerState;

/// The song the user chose (beta 16): its manual revision and, until it
/// plays, its decoder request. Connect keeps the same record and stops on
/// that song when it cannot load, instead of playing the next row.
#[derive(Default)]
struct ChosenSong {
    chosen: Option<(u64, Option<u64>)>,
}

impl ChosenSong {
    /// `selection` is the revision of the last start that named its song.
    fn observe(&mut self, event: &PlayerEvent, revision: u64, selection: u64) {
        match event {
            // Every decoder request starts with its identity, also one that
            // plays a preloaded song at once; the first of the chosen
            // revision is the chosen song.
            PlayerEvent::PlayRequestIdChanged { play_request_id }
                if revision != 0
                    && selection == revision
                    && self.chosen.is_none_or(|(chosen, _)| chosen != revision) =>
            {
                self.chosen = Some((revision, Some(*play_request_id)));
            }
            PlayerEvent::Playing {
                play_request_id, ..
            } if self.chosen == Some((revision, Some(*play_request_id))) => {
                self.chosen = Some((revision, None));
            }
            _ => {}
        }
    }

    fn is_chosen(&self, revision: u64, request: u64) -> bool {
        self.chosen == Some((revision, Some(request)))
    }
}

/// Distinguishes failure of the active load from a future preload or an old request.
#[derive(Default)]
struct AvailabilityNotices {
    active: Option<(u64, librespot_core::SpotifyUri, u64)>,
}

impl AvailabilityNotices {
    /// Previous that only seeks hands the active request to the new manual
    /// revision (beta 23); its later events are current again.
    fn adopt(&mut self, request: u64, revision: u64) {
        if let Some((active, _, active_revision)) = self.active.as_mut()
            && *active == request
        {
            *active_revision = revision;
        }
    }

    fn current_track_failed(&mut self, event: &PlayerEvent, revision: u64) -> bool {
        match event {
            PlayerEvent::Loading {
                play_request_id,
                track_id,
                ..
            }
            | PlayerEvent::Playing {
                play_request_id,
                track_id,
                ..
            }
            | PlayerEvent::Paused {
                play_request_id,
                track_id,
                ..
            } => {
                if !self
                    .active
                    .as_ref()
                    .is_some_and(|(request, uri, _)| request == play_request_id && uri == track_id)
                {
                    self.active = Some((*play_request_id, track_id.clone(), revision));
                }
            }
            PlayerEvent::Unavailable {
                play_request_id,
                track_id,
            }
            | PlayerEvent::LoadingFailed {
                play_request_id,
                track_id,
            } if self
                .active
                .as_ref()
                .is_some_and(|(request, uri, active_revision)| {
                    request == play_request_id && uri == track_id && *active_revision == revision
                }) =>
            {
                self.active = None;
                return true;
            }
            PlayerEvent::Stopped {
                play_request_id, ..
            } if self
                .active
                .as_ref()
                .is_some_and(|(request, _, _)| request == play_request_id) =>
            {
                self.active = None;
            }
            _ => {}
        }
        false
    }
}

/// 200 ms of s16le stereo 44.1 kHz: the bound between `LibreSpot` and mpv.
const RING_BYTES: usize = 44_100 * 4 / 5;

/// What the UI learns about the track the Connect device plays.
#[derive(Clone, Debug, Default, Eq, PartialEq)]
pub struct SpotifyTrack {
    pub uri: String,
    pub title: String,
    pub artists: String,
    pub artist_uri: String,
    pub album: String,
    pub duration_ms: u32,
}

impl SpotifyTrack {
    pub fn from_audio_item(item: &AudioItem) -> Self {
        let (artists, album) = match &item.unique_fields {
            UniqueFields::Track { artists, album, .. } => (
                artists
                    .iter()
                    .map(|artist| artist.name.clone())
                    .collect::<Vec<_>>()
                    .join(", "),
                album.clone(),
            ),
            UniqueFields::Episode { show_name, .. } => (show_name.clone(), String::new()),
            UniqueFields::Local { artists, album, .. } => (
                artists.clone().unwrap_or_default(),
                album.clone().unwrap_or_default(),
            ),
        };
        Self {
            uri: item.uri.clone(),
            title: item.name.clone(),
            artist_uri: match &item.unique_fields {
                UniqueFields::Track { artists, .. } => artists
                    .first()
                    .map(|artist| artist.id.to_string())
                    .unwrap_or_default(),
                _ => String::new(),
            },
            artists,
            album,
            duration_ms: item.duration_ms,
        }
    }

    /// The Apricot media item for this track (durable link, no stream URL).
    pub fn media_item(&self) -> MediaItem {
        let reference = SpotifyRef::parse(&self.uri);
        let kind = if reference
            .as_ref()
            .is_some_and(|reference| reference.kind == SpotifyEntityKind::Episode)
        {
            "spotify_episode"
        } else {
            "spotify_track"
        };
        let mut metadata = std::collections::BTreeMap::new();
        metadata.insert("kind".to_owned(), serde_json::Value::from(kind));
        metadata.insert("source".to_owned(), serde_json::Value::from("spotify"));
        if self.artist_uri.starts_with("spotify:artist:") {
            metadata.insert(
                "spotify_artist_uri".to_owned(),
                serde_json::Value::from(self.artist_uri.clone()),
            );
        }
        if !self.album.is_empty() {
            metadata.insert(
                "album".to_owned(),
                serde_json::Value::from(self.album.clone()),
            );
        }
        MediaItem {
            id: apricot_core::MediaId(self.uri.clone()),
            source: apricot_core::MediaSource::Spotify,
            kind: apricot_core::MediaKind::Audio,
            title: self.title.clone(),
            url: reference
                .and_then(|reference| reference.to_url())
                .and_then(|url| url::Url::parse(&url).ok()),
            stream_url: None,
            external_audio_url: None,
            local_path: None,
            channel: self.artists.clone(),
            duration_seconds: (self.duration_ms > 0).then(|| f64::from(self.duration_ms) / 1000.0),
            metadata,
        }
    }
}

/// 0 to 100 percent as a Connect volume (0 to 65535).
pub fn volume_from_percent(percent: f64) -> u16 {
    let clamped = percent.clamp(0.0, 100.0);
    #[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
    let volume = (clamped / 100.0 * f64::from(u16::MAX)).round() as u16;
    volume
}

/// A Connect volume as 0 to 100 percent, whole percent.
pub fn percent_from_volume(volume: u16) -> f64 {
    (f64::from(volume) * 100.0 / f64::from(u16::MAX)).round()
}

/// Spotify repeat modes, cycled with R in the player.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RepeatMode {
    Off,
    Context,
    Track,
}

/// Events for the Spotify controller of the UI.
#[derive(Clone, Debug, Eq, PartialEq)]
pub enum PlaybackNotice {
    /// A new track started on this device; `requested` when Apricot asked
    /// for it, otherwise another device (Connect) did.
    Playing {
        track: SpotifyTrack,
        position_ms: u32,
        requested: bool,
        /// The user chose this song (Next, Previous, a queue row, the first
        /// or last song): not the natural end of the song before
        /// (review 5, B6).
        chosen: bool,
    },
    /// The track cannot be played (market, rights); it is skipped by Spotify.
    Unavailable { uri: String },
    /// The confirmed queue, track, shuffle or repeat changed (here or on
    /// another device); an open queue view reloads.
    QueueChanged,
    /// The Connect devices of the account changed; an open device list
    /// reloads.
    DevicesChanged,
    /// Another device (the phone) set the volume of this device, 0 to 65535.
    Volume(u16),
    /// Spotify limits how many new songs the account may start; the chosen
    /// song starts by itself when Spotify allows it. Once until a song plays.
    KeyLimit,
    /// The last song was asked for before the whole list loaded; nothing
    /// was chosen (review 5, B3).
    ListStillLoading,
}

struct Generation {
    capacity: AtomicUsize,
    crossfade: Mutex<Option<apricot_playback::PcmCrossfade>>,
    /// The play request whose PCM the generation carries; a gapless
    /// transition moves it to the next request.
    request_id: AtomicU64,
    /// Bytes pushed so far: the stream position of a gapless boundary.
    written: AtomicU64,
    data: Mutex<(VecDeque<u8>, bool)>,
    cond: Condvar,
    /// The decoder reached the end of the last song: what the ring still
    /// holds is its last sound.
    finished: AtomicBool,
    /// The next song goes on in this stream, over that last sound.
    continues: AtomicBool,
}

/// Bytes of s16le stereo 44.1 kHz per second.
const BYTES_PER_SECOND: u64 = 44_100 * 4;

impl Generation {
    fn new(request_id: u64) -> Arc<Self> {
        Arc::new(Self {
            capacity: AtomicUsize::new(RING_BYTES),
            crossfade: Mutex::new(None),
            request_id: AtomicU64::new(request_id),
            written: AtomicU64::new(0),
            data: Mutex::new((VecDeque::with_capacity(RING_BYTES), false)),
            cond: Condvar::new(),
            finished: AtomicBool::new(false),
            continues: AtomicBool::new(false),
        })
    }

    /// Opens a finished stream again while its last sound still plays.
    fn reopen(&self) -> bool {
        let Ok(mut guard) = self.data.lock() else {
            return false;
        };
        if guard.0.is_empty() || !guard.1 || !self.finished.swap(false, Ordering::SeqCst) {
            return false;
        }
        guard.1 = false;
        self.continues.store(true, Ordering::SeqCst);
        true
    }

    fn is_closed(&self) -> bool {
        self.data.lock().map_or(true, |guard| guard.1)
    }

    /// Blocks while the ring is full: the backpressure towards `LibreSpot`.
    fn push(&self, bytes: &[u8]) -> usize {
        let mut mixed = Vec::new();
        if let Ok(mut fade) = self.crossfade.lock()
            && let Some(mixer) = fade.as_mut()
        {
            mixed = bytes.to_vec();
            mixer.mix(&mut mixed);
            if mixer.finished() {
                *fade = None;
            }
        }
        let mut bytes = if mixed.is_empty() {
            bytes
        } else {
            mixed.as_slice()
        };
        let total = bytes.len();
        while !bytes.is_empty() {
            let Ok(mut guard) = self.data.lock() else {
                return total - bytes.len();
            };
            while guard.0.len() >= self.capacity.load(Ordering::SeqCst) && !guard.1 {
                let Ok(next) = self.cond.wait(guard) else {
                    return total - bytes.len();
                };
                guard = next;
            }
            if guard.1 {
                return total - bytes.len();
            }
            let take = self
                .capacity
                .load(Ordering::SeqCst)
                .saturating_sub(guard.0.len())
                .min(bytes.len());
            guard.0.extend(&bytes[..take]);
            self.written.fetch_add(take as u64, Ordering::SeqCst);
            bytes = &bytes[take..];
            self.cond.notify_all();
        }
        total
    }

    /// Atomically extracts only PCM that mpv has not consumed yet. Taking an
    /// overlap shortens the stream by exactly that many bytes.
    fn take_tail(&self, maximum: usize) -> Vec<u8> {
        let Ok(mut guard) = self.data.lock() else {
            return Vec::new();
        };
        let count = guard.0.len().min(maximum) & !3;
        let start = guard.0.len() - count;
        let tail: Vec<_> = guard.0.drain(start..).collect();
        self.written.fetch_sub(count as u64, Ordering::SeqCst);
        self.cond.notify_all();
        tail
    }

    fn begin_crossfade(&self, tail: &[u8], equal_power: bool) {
        if !tail.is_empty()
            && let Ok(mut fade) = self.crossfade.lock()
        {
            *fade = Some(apricot_playback::PcmCrossfade::new(tail, equal_power));
        }
    }

    fn close(&self) {
        if let Ok(mut guard) = self.data.lock() {
            guard.1 = true;
        }
        self.cond.notify_all();
    }
}

/// One mpv handle on a generation. mpv may open the same generation more
/// than once (probing); closing a handle never ends the generation itself,
/// only the source does that at the real end of playback.
struct Reader {
    generation: Arc<Generation>,
    cancelled: AtomicBool,
}

impl PcmStream for Reader {
    fn read(&self, buffer: &mut [u8]) -> usize {
        let generation = &self.generation;
        let Ok(mut guard) = generation.data.lock() else {
            return 0;
        };
        while guard.0.is_empty() && !guard.1 && !self.cancelled.load(Ordering::SeqCst) {
            let Ok(next) = generation.cond.wait(guard) else {
                return 0;
            };
            guard = next;
        }
        if self.cancelled.load(Ordering::SeqCst) {
            return 0;
        }
        // Whole frames only.
        let take = guard.0.len().min(buffer.len()) & !3;
        for (slot, byte) in buffer.iter_mut().zip(guard.0.drain(..take)) {
            *slot = byte;
        }
        generation.cond.notify_all();
        take
    }

    fn cancel(&self) {
        self.cancelled.store(true, Ordering::SeqCst);
        // Take the lock so a waiting read sees the flag after the wake-up.
        let _guard = self.generation.data.lock();
        self.generation.cond.notify_all();
    }
}

type Notify = Arc<dyn Fn() + Send + Sync>;

/// Item metadata of a song that starts again after its connection was lost:
/// the repeat mode and the songs the user had queued.
const RESUME_REPEAT: &str = "spotify_resume_repeat";
const RESUME_QUEUE: &str = "spotify_resume_queue";

/// What Connect last said about the song that plays. Connect forgets it when
/// the connection ends or another device takes over.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
struct LastPlayed {
    uri: String,
    /// The song belongs to its list, not to the queue or recommendations.
    in_context: bool,
    context_uri: String,
    shuffle: bool,
    repeat: Option<&'static str>,
    queued: Vec<String>,
}

/// The song that Connect loads or plays.
#[derive(Clone, Debug, PartialEq, Eq)]
struct Reached {
    uri: String,
    /// The position of the player belongs to it: it is the started song, or
    /// it already played.
    heard: bool,
}

impl LastPlayed {
    /// `None` for the empty state of a device that plays nothing.
    fn from_state(state: &PlayerState) -> Option<Self> {
        let track = state.track.as_ref()?;
        if track.uri.is_empty() || !(state.is_playing || state.is_paused) {
            return None;
        }
        Some(Self {
            uri: track.uri.clone(),
            in_context: matches!(track.provider.as_str(), "" | "context"),
            context_uri: state.context_uri.clone(),
            shuffle: crate::queue::shuffle(state),
            repeat: match crate::queue::repeat_mode(state) {
                RepeatMode::Off => None,
                RepeatMode::Context => Some("context"),
                RepeatMode::Track => Some("track"),
            },
            queued: crate::queue::queued_uris(state),
        })
    }
}

/// Shared state of the sink, the event listener and the PCM source.
type RequestRevisionLookup = Arc<dyn Fn(u64) -> Option<u64> + Send + Sync>;

pub struct Shared {
    crossfade: Mutex<CrossfadeOptions>,
    next_id: AtomicU64,
    generations: Mutex<Vec<(u64, Arc<Generation>)>>,
    current: Mutex<Option<(u64, Arc<Generation>)>>,
    pending: Mutex<Option<PcmGeneration>>,
    events: Mutex<VecDeque<PcmSourceEvent>>,
    notices: Mutex<VecDeque<(u64, PlaybackNotice)>>,
    manual_revision: AtomicU64,
    /// The manual revision of a start that names its song, or 0. Connect
    /// stops on that song when it cannot load instead of playing the next
    /// row, and the player reports the failure (beta 16).
    selection_revision: AtomicU64,
    request_owner: Mutex<Option<RequestRevisionLookup>>,
    /// The decoder, paused directly when Apricot stops Spotify (beta 18).
    player: Mutex<Option<std::sync::Weak<librespot_playback::player::Player>>>,
    /// Apricot started playback; the next new track is its own start.
    requested: AtomicBool,
    /// The key limit was announced and no song has played since.
    key_limit_announced: AtomicBool,
    /// A song loads (for example waiting for an audio key): no confirmed
    /// Playing or Paused has come since its Loading.
    loading: AtomicBool,
    /// The user chose another song and it has not started yet (review 5, B6).
    chosen_change: AtomicBool,
    track: Mutex<Option<SpotifyTrack>>,
    /// The item Apricot started last, for a seek after its decoder ended.
    item: Mutex<Option<MediaItem>>,
    /// The user paused the last sound of a finished song.
    ending_paused: AtomicBool,
    /// The song that starts now goes on in the current stream.
    continuing: AtomicBool,
    /// The song is loaded in this Connect device. Cleared when the connection
    /// ends, another device takes over or the song could not load.
    held: AtomicBool,
    /// This Connect device is active, so it knows its list also when only a
    /// song could not load.
    active: AtomicBool,
    /// The song that Connect loads or plays; `None` until it does so after
    /// a start.
    reached: Mutex<Option<Reached>>,
    /// The list of the last start, as Connect names it.
    own_context: Mutex<Option<String>>,
    last_played: Mutex<Option<LastPlayed>>,
    session: Mutex<Option<librespot_core::Session>>,
    /// Apricot closed the connection (logout, another account, exit).
    released: AtomicBool,
    bitrate_kbps: u32,
    notify: Notify,
}

#[derive(Clone, Copy, Debug, Default)]
struct CrossfadeOptions {
    bytes: usize,
    manual: bool,
    equal_power: bool,
}

impl Shared {
    fn open_generation(&self, request_id: u64, base_ms: u32, duration_ms: Option<u32>) {
        let id = self.next_id.fetch_add(1, Ordering::SeqCst) + 1;
        log::info!("generation {id} opened at {base_ms} ms for request {request_id}");
        let generation = Generation::new(request_id);
        let options = self
            .crossfade
            .lock()
            .map(|options| *options)
            .unwrap_or_default();
        generation
            .capacity
            .store(options.bytes.max(RING_BYTES), Ordering::SeqCst);
        if options.manual
            && options.bytes > 0
            && base_ms == 0
            && duration_ms.is_some()
            && let Ok(current) = self.current.lock()
            && let Some((_, previous)) = current.as_ref()
            && previous.request_id.load(Ordering::SeqCst) != request_id
        {
            generation.begin_crossfade(&previous.take_tail(options.bytes), options.equal_power);
        }
        if let Ok(mut all) = self.generations.lock() {
            // Keep only the few generations mpv may still open.
            all.retain(|(known, _)| *known + 4 > id);
            all.push((id, generation.clone()));
        }
        if let Ok(mut current) = self.current.lock() {
            *current = Some((id, generation));
        }
        if let Ok(mut pending) = self.pending.lock() {
            *pending = Some(PcmGeneration {
                id,
                base_ms,
                duration_ms,
            });
        }
    }

    /// The session whose loss [`PcmSource::connection_lost`] reports.
    pub fn bind_session(&self, session: librespot_core::Session) {
        if let Ok(mut slot) = self.session.lock() {
            *slot = Some(session);
        }
    }

    /// Apricot itself closes the connection.
    pub fn release(&self) {
        self.released.store(true, Ordering::SeqCst);
    }

    fn remember_state(&self, played: LastPlayed) {
        let reached = self.reached.lock().is_ok_and(|reached| {
            reached
                .as_ref()
                .is_some_and(|reached| reached.uri == played.uri)
        });
        if reached && let Ok(mut own) = self.own_context.lock() {
            own.get_or_insert_with(|| played.context_uri.clone());
        }
        if let Ok(mut last) = self.last_played.lock() {
            *last = Some(played);
        }
    }

    /// Connect no longer has a song or list on this device.
    fn device_ended(&self) {
        self.held.store(false, Ordering::SeqCst);
        self.active.store(false, Ordering::SeqCst);
    }

    /// Ends every generation: the session goes away (exit, account switch).
    /// A `LibreSpot` player thread waiting for ring space returns at once, so
    /// dropping the player cannot wait forever for a reader that is gone.
    pub fn close_all(&self) {
        self.device_ended();
        if let Ok(all) = self.generations.lock() {
            for (_, generation) in all.iter() {
                generation.close();
            }
        }
        if let Ok(current) = self.current.lock()
            && let Some((_, generation)) = current.as_ref()
        {
            generation.close();
        }
    }

    /// Queues a pause on the decoder thread itself, ahead of any packet it
    /// decodes after a release; Connect learns it from the Paused event.
    fn pause_decoder(&self) {
        let player = self
            .player
            .lock()
            .ok()
            .and_then(|player| player.as_ref().and_then(std::sync::Weak::upgrade));
        if let Some(player) = player {
            player.pause();
        }
    }

    /// mpv has stopped consuming this stream. Release a decoder waiting for
    /// ring space before it can handle the next transport command.
    fn close_current(&self) {
        if let Ok(current) = self.current.lock()
            && let Some((_, generation)) = current.as_ref()
        {
            generation.finished.store(false, Ordering::SeqCst);
            generation.continues.store(false, Ordering::SeqCst);
            generation.close();
        }
    }

    /// The stream whose song is decoded to its end, while it is current.
    fn finished_generation(&self) -> Option<Arc<Generation>> {
        let current = self.current.lock().ok()?;
        let (_, generation) = current.as_ref()?;
        generation
            .finished
            .load(Ordering::SeqCst)
            .then(|| generation.clone())
    }

    fn push_event(&self, event: PcmSourceEvent) {
        if let Ok(mut events) = self.events.lock() {
            events.push_back(event);
        }
    }

    fn push_notice(&self, notice: PlaybackNotice) {
        self.push_notice_at(self.manual_revision.load(Ordering::SeqCst), notice);
    }

    fn push_notice_at(&self, revision: u64, notice: PlaybackNotice) {
        if let Ok(mut notices) = self.notices.lock() {
            notices.push_back((revision, notice));
        }
        (self.notify)();
    }

    pub fn bind_player(&self, player: &Arc<librespot_playback::player::Player>) {
        if let Ok(mut slot) = self.player.lock() {
            *slot = Some(Arc::downgrade(player));
        }
        if let Ok(mut owner) = self.request_owner.lock() {
            let player = Arc::downgrade(player);
            *owner = Some(Arc::new(move |id| {
                player
                    .upgrade()
                    .and_then(|player| player.request_revision(id))
            }));
        }
    }

    /// The player confirms that `request` belongs to `revision`.
    fn owns_request(&self, request: u64, revision: u64) -> bool {
        self.request_owner
            .lock()
            .ok()
            .and_then(|owner| owner.clone())
            .is_some_and(|owner| owner(request) == Some(revision))
    }

    fn request_is_current(&self, request: Option<u64>) -> bool {
        let owner = self
            .request_owner
            .lock()
            .ok()
            .and_then(|owner| owner.clone());
        match (owner, request) {
            (Some(owner), Some(id)) => {
                owner(id) == Some(self.manual_revision.load(Ordering::SeqCst))
            }
            _ => true,
        }
    }

    /// Manual navigation invalidates old callbacks, while automatic skips retain
    /// their genuine failure notice even after the following song has started.
    fn manual_navigation(&self) -> u64 {
        self.manual_revision
            .fetch_add(1, Ordering::SeqCst)
            .wrapping_add(1)
    }

    /// Manual navigation that does (`names_song`) or does not start a song
    /// the user chose.
    fn manual_selection(&self, names_song: bool) -> u64 {
        self.chosen_change.store(true, Ordering::SeqCst);
        let revision = self.manual_navigation();
        self.selection_revision
            .store(if names_song { revision } else { 0 }, Ordering::SeqCst);
        revision
    }

    /// The current song cannot load. Connect skipped a song it chose itself,
    /// which the UI announces; it stopped on the song the user chose, which
    /// the player reports as its failure, so nothing else starts.
    fn report_unavailable(&self, revision: u64, uri: String, chosen: bool) {
        if chosen {
            log::info!("the selected track cannot be played");
            self.held.store(false, Ordering::SeqCst);
            self.push_event(PcmSourceEvent::Failed("spotify_unplayable".to_owned()));
            (self.notify)();
        } else {
            self.push_notice_at(revision, PlaybackNotice::Unavailable { uri });
        }
    }

    /// The current song's key or download failed even after a retry: the
    /// player says so, and the song stays playable for another try.
    fn report_interrupted(&self) {
        // Spotify refuses the keys of every song for some accounts; trying
        // again does not help, so the message says so (librespot issue 1649).
        let key = if librespot_core::audio_key::account_keys_refused() {
            "spotify_key_refused"
        } else {
            "spotify_playback_interrupted"
        };
        self.held.store(false, Ordering::SeqCst);
        self.push_event(PcmSourceEvent::Failed(key.to_owned()));
        (self.notify)();
    }

    /// The current song waits for Spotify's audio key limit (beta 22).
    fn report_key_limit(&self, revision: u64) {
        if !self.key_limit_announced.swap(true, Ordering::SeqCst) {
            log::info!("the current track waits for Spotify's audio key limit");
            self.push_notice_at(revision, PlaybackNotice::KeyLimit);
        }
    }

    pub fn take_notice(&self) -> Option<PlaybackNotice> {
        let mut notices = self.notices.lock().ok()?;
        while let Some((revision, notice)) = notices.pop_front() {
            if matches!(
                notice,
                PlaybackNotice::Unavailable { .. }
                    | PlaybackNotice::Playing { .. }
                    | PlaybackNotice::KeyLimit
            ) && revision != self.manual_revision.load(Ordering::SeqCst)
            {
                continue;
            }
            return Some(notice);
        }
        None
    }
}

/// `LibreSpot` sink writing into the current generation.
pub struct BridgeSink {
    shared: Arc<Shared>,
    events: Arc<Mutex<Option<PlayerEventChannel>>>,
    request_id: Option<u64>,
    event_request: Option<u64>,
    logged: bool,
    /// The decoder finished a track; the next one continues gaplessly.
    ended: bool,
    /// Length of the track `LibreSpot` announced last (`TrackChanged` comes
    /// right before its `Playing`), for the generation or boundary it opens.
    duration_ms: Option<u32>,
}

impl BridgeSink {
    /// Opens a generation for every new track and every seek.
    fn fence(&mut self) {
        let Ok(mut guard) = self.events.lock() else {
            return;
        };
        let Some(events) = guard.as_mut() else { return };
        while let Ok(event) = events.try_recv() {
            if let PlayerEvent::PlayRequestIdChanged { play_request_id } = &event {
                self.event_request = Some(*play_request_id);
            }
            if !self
                .shared
                .request_is_current(event.get_play_request_id().or(self.event_request))
            {
                continue;
            }
            match event {
                PlayerEvent::EndOfTrack { .. } => self.ended = true,
                PlayerEvent::TrackChanged { audio_item } => {
                    self.duration_ms = Some(audio_item.duration_ms);
                }
                PlayerEvent::Seeked {
                    play_request_id,
                    position_ms,
                    ..
                } => {
                    self.ended = false;
                    self.request_id = Some(play_request_id);
                    self.shared
                        .open_generation(play_request_id, position_ms, None);
                }
                PlayerEvent::Playing {
                    play_request_id,
                    position_ms,
                    ..
                } if self.request_id != Some(play_request_id)
                    || self.shared.current.lock().is_ok_and(|current| {
                        current
                            .as_ref()
                            .is_some_and(|(_, generation)| generation.is_closed())
                    }) =>
                {
                    self.request_id = Some(play_request_id);
                    let continuing = self
                        .shared
                        .current
                        .lock()
                        .ok()
                        .and_then(|current| current.as_ref().map(|(_, g)| g.clone()))
                        .filter(|generation| {
                            let continues = generation.continues.swap(false, Ordering::SeqCst);
                            (self.ended || continues) && !generation.is_closed()
                        });
                    self.ended = false;
                    if let Some(generation) = continuing {
                        let options = self
                            .shared
                            .crossfade
                            .lock()
                            .map(|options| *options)
                            .unwrap_or_default();
                        if options.bytes > 0 {
                            let tail = generation.take_tail(options.bytes);
                            generation.begin_crossfade(&tail, options.equal_power);
                        }
                        // Gapless: the next track follows in the same stream.
                        generation
                            .request_id
                            .store(play_request_id, Ordering::SeqCst);
                        let at_ms =
                            generation.written.load(Ordering::SeqCst) * 1000 / BYTES_PER_SECOND;
                        log::info!("gapless boundary at {at_ms} ms of the stream");
                        self.shared.push_event(PcmSourceEvent::Boundary {
                            at_ms,
                            base_ms: position_ms,
                            duration_ms: self.duration_ms.take(),
                        });
                    } else {
                        self.shared.open_generation(
                            play_request_id,
                            position_ms,
                            self.duration_ms.take(),
                        );
                    }
                }
                _ => {}
            }
        }
    }
}

impl Sink for BridgeSink {
    fn write(&mut self, packet: AudioPacket, converter: &mut Converter) -> SinkResult<()> {
        self.write_counted(packet, converter).map(|_| ())
    }

    fn write_counted(
        &mut self,
        packet: AudioPacket,
        converter: &mut Converter,
    ) -> SinkResult<usize> {
        self.fence();
        let AudioPacket::Samples(samples) = packet else {
            return Ok(0);
        };
        let generation = self
            .shared
            .current
            .lock()
            .ok()
            .and_then(|current| current.as_ref().map(|(_, generation)| generation.clone()));
        if let Some(generation) = generation {
            if !self.logged {
                self.logged = true;
                log::info!("first PCM written");
            }
            let pcm = converter.f64_to_s16(&samples);
            let bytes: Vec<u8> = pcm.iter().flat_map(|sample| sample.to_le_bytes()).collect();
            return Ok(generation.push(&bytes) / 2);
        }
        Ok(0)
    }
}

/// Connect volume is kept, not applied: Apricot's own volume (mpv) is the
/// only gain stage, so there is no double volume (plan 8).
#[derive(Default)]
pub struct KeptVolumeMixer {
    volume: AtomicU64,
}

impl Mixer for KeptVolumeMixer {
    fn open(_config: MixerConfig) -> Result<Self, librespot_core::Error> {
        Ok(Self::default())
    }

    fn volume(&self) -> u16 {
        u16::try_from(self.volume.load(Ordering::SeqCst)).unwrap_or(u16::MAX)
    }

    fn set_volume(&self, volume: u16) {
        self.volume.store(u64::from(volume), Ordering::SeqCst);
    }

    fn get_soft_volume(&self) -> Box<dyn VolumeGetter + Send> {
        Box::new(NoOpVolume)
    }
}

/// The PCM source Apricot's player uses for Spotify items.
pub struct SpotifyPlayback {
    shared: Arc<Shared>,
    spirc: Mutex<Option<Spirc>>,
    /// Playback needs Premium; known once the session attributes arrived.
    premium: AtomicBool,
    /// The playlist that plays in smart shuffle, and the number of the next
    /// recommendation's UID.
    smart: Mutex<Option<String>>,
    next_smart_uid: AtomicU64,
}

impl SpotifyPlayback {
    pub fn new(bitrate_kbps: u32, notify: Notify) -> (Arc<Self>, Arc<Shared>) {
        let shared = Arc::new(Shared {
            crossfade: Mutex::default(),
            next_id: AtomicU64::new(0),
            generations: Mutex::default(),
            current: Mutex::default(),
            pending: Mutex::default(),
            events: Mutex::default(),
            notices: Mutex::default(),
            manual_revision: AtomicU64::new(0),
            selection_revision: AtomicU64::new(0),
            request_owner: Mutex::default(),
            player: Mutex::default(),
            requested: AtomicBool::new(false),
            key_limit_announced: AtomicBool::new(false),
            loading: AtomicBool::new(false),
            chosen_change: AtomicBool::new(false),
            track: Mutex::default(),
            item: Mutex::default(),
            ending_paused: AtomicBool::new(false),
            continuing: AtomicBool::new(false),
            held: AtomicBool::new(false),
            active: AtomicBool::new(false),
            reached: Mutex::default(),
            own_context: Mutex::default(),
            last_played: Mutex::default(),
            session: Mutex::default(),
            released: AtomicBool::new(false),
            bitrate_kbps,
            notify,
        });
        (
            Arc::new(Self {
                shared: shared.clone(),
                spirc: Mutex::new(None),
                premium: AtomicBool::new(false),
                smart: Mutex::new(None),
                next_smart_uid: AtomicU64::new(1),
            }),
            shared,
        )
    }

    pub fn sink(shared: Arc<Shared>, events: Arc<Mutex<Option<PlayerEventChannel>>>) -> BridgeSink {
        BridgeSink {
            shared,
            events,
            request_id: None,
            event_request: None,
            logged: false,
            ended: false,
            duration_ms: None,
        }
    }

    /// More rows of the list `context` loaded: while it plays, its next
    /// songs follow the rows (2.3 beta 6).
    pub fn more_songs_shown(&self, context: &str, rows: &[crate::CatalogItem]) {
        let plays = |spirc: &Spirc| spirc.player_state().borrow().context_uri == context;
        self.with_spirc(|spirc| {
            if plays(spirc) {
                crate::catalog::remember_shown_songs(context, rows);
                if let Some(shown) = crate::catalog::shown_songs(context) {
                    let _ = spirc.follow_shown_order(context.to_owned(), shown);
                }
            }
        });
    }

    /// The confirmed Connect state of this device (patched `librespot-connect`).
    pub fn player_state(&self) -> Option<PlayerState> {
        self.spirc
            .lock()
            .ok()?
            .as_ref()
            .map(|spirc| spirc.player_state().borrow().clone())
    }

    pub fn next(&self) {
        self.load_lost_song();
        let revision = self.shared.manual_selection(false);
        self.with_spirc(|spirc| {
            let _ = spirc.next_with_revision(revision);
        });
    }

    /// Previous; `restarts` when the song played 3 s or more, so Connect
    /// only returns to its start and no other song is chosen (review 5, B6).
    pub fn previous(&self, restarts: bool) {
        // Connect has already stopped after a song decoded to its end.
        if restarts && self.shared.finished_generation().is_some() {
            self.seek(0);
            return;
        }
        if self.load_lost_song() && restarts {
            return;
        }
        let revision = self.shared.manual_selection(false);
        if restarts {
            self.shared.chosen_change.store(false, Ordering::SeqCst);
        }
        self.with_spirc(|spirc| {
            let _ = spirc.prev_with_revision(revision);
        });
    }

    /// The first or (`last`) the last song of the playing list, in the
    /// list's own order (beta 17). It is a song the user chose: when it
    /// cannot load, the player says so instead of playing another.
    pub fn play_context_edge(&self, last: bool) {
        self.load_lost_song();
        let revision = self.shared.manual_selection(true);
        self.with_spirc(|spirc| {
            let _ = spirc.play_context_edge(last, revision);
        });
    }

    pub fn set_shuffle(&self, shuffle: bool) {
        // Beta 6 check (plan 4a.3): which context Spotify reports when the
        // user changes shuffle, e.g. Liked Songs from the menu or Library.
        log::info!(
            "shuffle {shuffle} in context {}",
            self.player_state()
                .map(|state| state.context_uri)
                .unwrap_or_default()
        );
        self.with_spirc(|spirc| {
            let _ = spirc.shuffle(shuffle);
        });
    }

    /// The playlist in smart shuffle, if any.
    pub fn smart_shuffle(&self) -> Option<String> {
        self.smart.lock().ok()?.clone()
    }

    /// Turns smart shuffle on for `playlist`, or off with `None`; off removes
    /// the recommendations from the upcoming tracks.
    pub fn set_smart_shuffle(&self, playlist: Option<String>) {
        log::info!("smart shuffle {playlist:?}");
        let off = playlist.is_none();
        if let Ok(mut smart) = self.smart.lock() {
            *smart = playlist;
        }
        if !off {
            return;
        }
        let Some(state) = self.player_state() else {
            return;
        };
        if let Some(next_tracks) = crate::smart_shuffle::without_smart(&state.next_tracks) {
            self.with_spirc(|spirc| {
                let _ = spirc.set_queue(next_tracks, state.queue_revision.clone());
            });
        }
    }

    /// Mixes recommendations into the upcoming tracks; `false` when the
    /// queue could not take them.
    pub fn add_smart_tracks(&self, tracks: &[crate::smart_shuffle::SmartTrack]) -> bool {
        let Some(state) = self.player_state() else {
            return false;
        };
        let first = self
            .next_smart_uid
            .fetch_add(tracks.len() as u64, Ordering::Relaxed);
        let next_tracks = crate::smart_shuffle::interleave(&state.next_tracks, tracks, first);
        if next_tracks.len() == state.next_tracks.len() {
            return false;
        }
        let mut sent = false;
        self.with_spirc(|spirc| {
            sent = spirc
                .set_queue(next_tracks, state.queue_revision.clone())
                .is_ok();
        });
        sent
    }

    /// Repeat off, the context, or the current track (plan 5.3).
    pub fn set_repeat(&self, mode: RepeatMode) {
        self.with_spirc(|spirc| {
            let _ = spirc.repeat(mode == RepeatMode::Context);
            let _ = spirc.repeat_track(mode == RepeatMode::Track);
        });
    }

    pub fn add_to_queue(&self, uri: String) {
        self.with_spirc(|spirc| {
            let _ = spirc.add_to_queue(uri);
        });
    }

    /// Applies `edit` to the confirmed queue. Edits name exact occurrences
    /// (UIDs); `false` when the occurrence is gone or nothing changes, and the
    /// view then reloads. The revision guards against a remote change that
    /// arrives between reading the state and applying the edit.
    pub fn edit_queue(&self, edit: &crate::queue::QueueEdit) -> bool {
        let Some(state) = self.player_state() else {
            return false;
        };
        let Some(next_tracks) = crate::queue::apply(&state.next_tracks, edit) else {
            return false;
        };
        let mut sent = false;
        self.with_spirc(|spirc| {
            sent = spirc
                .set_queue(next_tracks, state.queue_revision.clone())
                .is_ok();
        });
        sent
    }

    /// Plays an upcoming track now: a manual track or smart recommendation
    /// is moved first and skipped to; a context track starts at its occurrence
    /// (the manual queue stays, plan D16).
    pub fn play_queue_entry(&self, uid: &str) -> bool {
        log::info!("queue entry {uid} plays");
        let Some(state) = self.player_state() else {
            return false;
        };
        let Some(track) = state.next_tracks.iter().find(|track| track.uid == uid) else {
            return false;
        };
        if track.provider == "queue" || crate::smart_shuffle::is_smart(track) {
            let edit = crate::queue::QueueEdit::ToFront(uid.to_owned());
            if !self.edit_queue(&edit) {
                return false;
            }
            self.next();
            return true;
        }
        // A recommendation is not in the list's own context: it plays by
        // skipping to it, never by loading the list at its first song
        // (review 5, B5).
        if track.provider == "autoplay" {
            let revision = self.shared.manual_selection(false);
            let mut sent = false;
            let uid = uid.to_owned();
            self.with_spirc(|spirc| {
                sent = spirc.skip_to_upcoming(uid, revision).is_ok();
            });
            return sent;
        }
        if state.context_uri.is_empty() {
            return false;
        }
        let request = LoadRequest::from_context_uri(
            state.context_uri.clone(),
            LoadRequestOptions {
                start_playing: true,
                seek_to: 0,
                context_options: Some(LoadContextOptions::Options(ConnectOptions {
                    shuffle: crate::queue::shuffle(&state),
                    repeat: crate::queue::repeat_mode(&state) == RepeatMode::Context,
                    repeat_track: crate::queue::repeat_mode(&state) == RepeatMode::Track,
                })),
                playing_track: Some(PlayingTrack::Uid(uid.to_owned())),
            },
        );
        let revision = self.shared.manual_selection(true);
        let mut sent = false;
        self.with_spirc(|spirc| {
            sent = spirc.load_with_revision(request, revision).is_ok();
        });
        sent
    }

    /// The Connect devices of the account (patched `librespot-connect`).
    pub fn connect_devices(&self) -> Option<librespot_connect::ConnectDevices> {
        self.spirc
            .lock()
            .ok()?
            .as_ref()
            .map(|spirc| spirc.devices().borrow().clone())
    }

    /// Apricot's volume (0 to 100 percent) as the volume of its Connect
    /// device, so the phone shows it. Spotify reports it back unchanged.
    pub fn set_volume(&self, percent: f64) {
        let volume = volume_from_percent(percent);
        self.with_spirc(|spirc| {
            let _ = spirc.set_volume(volume);
        });
    }

    /// Announces volumes another device set for this one.
    pub async fn watch_remote_volume(
        shared: Arc<Shared>,
        mut volumes: tokio::sync::watch::Receiver<Option<u16>>,
    ) {
        while volumes.changed().await.is_ok() {
            let volume = *volumes.borrow_and_update();
            if let Some(volume) = volume {
                shared.push_notice(PlaybackNotice::Volume(volume));
            }
        }
    }

    /// Announces device list changes to the UI, at most a few times a second.
    pub async fn watch_devices(
        shared: Arc<Shared>,
        mut devices: tokio::sync::watch::Receiver<librespot_connect::ConnectDevices>,
    ) {
        let mut previous = None;
        while devices.changed().await.is_ok() {
            tokio::time::sleep(std::time::Duration::from_millis(150)).await;
            let key = {
                let connect = devices.borrow_and_update();
                let list: Vec<_> = connect
                    .devices
                    .iter()
                    .map(|device| {
                        (
                            device.device_id.clone(),
                            device.name.clone(),
                            device.is_offline,
                            device.can_play,
                        )
                    })
                    .collect();
                (connect.active_device_id.clone(), list)
            };
            if previous.as_ref() != Some(&key) {
                previous = Some(key);
                shared.push_notice(PlaybackNotice::DevicesChanged);
            }
        }
    }

    /// Announces changes of the confirmed state to the UI, at most a few
    /// times a second: a burst of updates becomes one reload.
    pub async fn watch_state(
        shared: Arc<Shared>,
        mut states: tokio::sync::watch::Receiver<PlayerState>,
    ) {
        let mut last = None;
        while states.changed().await.is_ok() {
            tokio::time::sleep(std::time::Duration::from_millis(150)).await;
            let key = {
                let state = states.borrow_and_update();
                if let Some(played) = LastPlayed::from_state(&state) {
                    shared.remember_state(played);
                }
                (
                    state.queue_revision.clone(),
                    state.track.as_ref().map(|track| track.uid.clone()),
                    state.context_uri.clone(),
                    crate::queue::shuffle(&state),
                    crate::queue::repeat_mode(&state),
                    state.is_playing || state.is_paused,
                )
            };
            if last.as_ref() != Some(&key) {
                last = Some(key);
                shared.push_notice(PlaybackNotice::QueueChanged);
            }
        }
    }

    /// Loads the song that this Connect device lost, so that Next and
    /// Previous know its list again; `true` when it was lost.
    fn load_lost_song(&self) -> bool {
        if self.shared.active.load(Ordering::SeqCst) {
            return false;
        }
        let loaded = self
            .resume_item()
            .is_some_and(|item| self.start(&item, 0, false, false).is_ok());
        if loaded {
            // The song that follows is Connect's, not this one.
            self.shared.requested.store(false, Ordering::SeqCst);
        }
        loaded
    }

    /// Whether Next goes to a song the user queued, also when the connection
    /// that knew the queue is lost.
    pub fn has_queued(&self) -> bool {
        if self.shared.active.load(Ordering::SeqCst) {
            return self
                .player_state()
                .is_some_and(|state| crate::queue::has_queued(&state));
        }
        self.shared
            .last_played
            .lock()
            .is_ok_and(|last| last.as_ref().is_some_and(|last| !last.queued.is_empty()))
    }

    /// The song of the connection before this one, which Play, Next and
    /// Previous go on from.
    pub fn continue_from(&self, previous: &Self) {
        let (old, new) = (&previous.shared, &self.shared);
        if let (Ok(from), Ok(mut to)) = (old.item.lock(), new.item.lock()) {
            to.clone_from(&from);
        }
        if let (Ok(from), Ok(mut to)) = (old.track.lock(), new.track.lock()) {
            to.clone_from(&from);
        }
        if let (Ok(from), Ok(mut to)) = (old.last_played.lock(), new.last_played.lock()) {
            to.clone_from(&from);
        }
        if let (Ok(from), Ok(mut to)) = (old.reached.lock(), new.reached.lock()) {
            to.clone_from(&from);
        }
        if let (Ok(from), Ok(mut to)) = (old.own_context.lock(), new.own_context.lock()) {
            to.clone_from(&from);
        }
    }

    /// The song that has just been decoded to its end: the started item, or
    /// the song of its list that Spotify reached since.
    fn finished_item(&self) -> Option<MediaItem> {
        let mut item = self.shared.item.lock().ok()?.clone()?;
        // They describe one start only.
        item.metadata.remove(RESUME_REPEAT);
        item.metadata.remove(RESUME_QUEUE);
        let track = self.shared.track.lock().ok()?.clone();
        Some(match track {
            Some(track) if track.uri != item.id.0 && plays_a_list(&item) => {
                in_list_of(item, &track)
            }
            _ => item,
        })
    }

    pub fn set_premium(&self, premium: bool) {
        self.premium.store(premium, Ordering::SeqCst);
    }

    pub fn set_spirc(&self, spirc: Option<Spirc>) {
        if let Ok(mut slot) = self.spirc.lock()
            && let Some(old) = std::mem::replace(&mut *slot, spirc)
        {
            let _ = old.shutdown();
        }
    }

    fn with_spirc(&self, action: impl FnOnce(&Spirc)) {
        if let Ok(slot) = self.spirc.lock()
            && let Some(spirc) = slot.as_ref()
        {
            action(spirc);
        }
    }

    /// Player events that are not fences: pause state, track changes, the
    /// end of playback and unavailable tracks. Runs on the Spotify runtime.
    #[allow(clippy::too_many_lines)]
    pub async fn listen(shared: Arc<Shared>, mut events: PlayerEventChannel) {
        let mut paused = false;
        let mut request_id = None;
        let mut ended_request = None;
        let mut availability = AvailabilityNotices::default();
        let mut event_request = None;
        let mut chosen = ChosenSong::default();
        while let Some(event) = events.recv().await {
            if let PlayerEvent::PlayRequestIdChanged { play_request_id } = &event {
                event_request = Some(*play_request_id);
            }
            // The device was given away or its connection ended, whichever
            // request played.
            if matches!(event, PlayerEvent::SessionDisconnected { .. }) {
                log::info!("the Connect device no longer has the song");
                shared.device_ended();
                continue;
            }
            if let PlayerEvent::LoadRequestFailed { revision } = event {
                if revision == shared.manual_revision.load(Ordering::SeqCst) {
                    shared.report_interrupted();
                }
                continue;
            }
            if !shared.request_is_current(event.get_play_request_id().or(event_request)) {
                continue;
            }
            if !matches!(event, PlayerEvent::PositionChanged { .. }) {
                let name = format!("{event:?}");
                log::info!(
                    "player event {}",
                    name.split([' ', '{', '(']).next().unwrap_or_default()
                );
            }
            let revision = shared.manual_revision.load(Ordering::SeqCst);
            if let Some(request) = event.get_play_request_id()
                && shared.owns_request(request, revision)
            {
                availability.adopt(request, revision);
            }
            chosen.observe(
                &event,
                revision,
                shared.selection_revision.load(Ordering::SeqCst),
            );
            let current_track_failed = availability.current_track_failed(&event, revision);
            if matches!(
                event,
                PlayerEvent::Playing { .. } | PlayerEvent::Paused { .. }
            ) && availability
                .active
                .as_ref()
                .is_some_and(|(_, _, active_revision)| *active_revision != revision)
            {
                continue;
            }
            if matches!(
                event,
                PlayerEvent::Playing { .. } | PlayerEvent::Paused { .. }
            ) {
                shared.held.store(true, Ordering::SeqCst);
            }
            if let PlayerEvent::Loading { track_id, .. }
            | PlayerEvent::Playing { track_id, .. }
            | PlayerEvent::Paused { track_id, .. } = &event
            {
                shared.active.store(true, Ordering::SeqCst);
                if let (Ok(mut reached), Ok(uri)) = (shared.reached.lock(), track_id.to_uri()) {
                    let heard = matches!(event, PlayerEvent::Playing { .. })
                        || reached
                            .as_ref()
                            .is_none_or(|last| last.heard && last.uri == uri);
                    *reached = Some(Reached { uri, heard });
                }
            }
            match &event {
                PlayerEvent::Loading { .. } => shared.loading.store(true, Ordering::SeqCst),
                PlayerEvent::Playing { .. }
                | PlayerEvent::Paused { .. }
                | PlayerEvent::Stopped { .. }
                | PlayerEvent::EndOfTrack { .. }
                | PlayerEvent::Unavailable { .. }
                | PlayerEvent::LoadingFailed { .. } => {
                    shared.loading.store(false, Ordering::SeqCst);
                }
                _ => {}
            }
            match event {
                PlayerEvent::EndOfTrack {
                    play_request_id, ..
                } => ended_request = Some(play_request_id),
                PlayerEvent::TrackChanged { audio_item } => {
                    if let Ok(mut track) = shared.track.lock() {
                        *track = Some(SpotifyTrack::from_audio_item(&audio_item));
                    }
                }
                PlayerEvent::Playing {
                    play_request_id,
                    position_ms,
                    ..
                } => {
                    // mpv can pause itself at the EOF of a replaced PCM
                    // generation while LibreSpot still considers playback
                    // active. Always synchronize its confirmed Playing state,
                    // including Next/Previous and a resumed generation.
                    paused = false;
                    // A failure reported for an earlier song that has not
                    // reached the player yet no longer applies (review 5, B2).
                    if let Ok(mut events) = shared.events.lock() {
                        events.retain(|event| !matches!(event, PcmSourceEvent::Failed(_)));
                    }
                    shared.push_event(PcmSourceEvent::Paused(false));
                    shared.key_limit_announced.store(false, Ordering::SeqCst);
                    if request_id != Some(play_request_id) {
                        request_id = Some(play_request_id);
                        let track = shared.track.lock().ok().and_then(|track| track.clone());
                        if let Some(track) = track {
                            let requested = shared.requested.swap(false, Ordering::SeqCst);
                            let chosen = shared.chosen_change.swap(false, Ordering::SeqCst);
                            shared.push_notice_at(
                                revision,
                                PlaybackNotice::Playing {
                                    track,
                                    position_ms,
                                    requested,
                                    chosen,
                                },
                            );
                        }
                    }
                }
                PlayerEvent::Paused { .. } => {
                    if !paused {
                        paused = true;
                        shared.push_event(PcmSourceEvent::Paused(true));
                    }
                }
                PlayerEvent::Stopped {
                    play_request_id, ..
                } => {
                    // The end of playback: the generation of that request
                    // ends, so mpv reports the item's end once.
                    if let Ok(current) = shared.current.lock()
                        && let Some((_, generation)) = current.as_ref()
                        && generation.request_id.load(Ordering::SeqCst) == play_request_id
                    {
                        log::info!("request {play_request_id} stopped; its generation ends");
                        if ended_request == Some(play_request_id) {
                            shared.ending_paused.store(false, Ordering::SeqCst);
                            generation.finished.store(true, Ordering::SeqCst);
                        }
                        generation.close();
                    }
                }
                PlayerEvent::LoadingFailed { .. } if current_track_failed => {
                    shared.report_interrupted();
                }
                PlayerEvent::LoadingDelayed {
                    play_request_id,
                    track_id,
                } if availability
                    .active
                    .as_ref()
                    .is_some_and(|(request, uri, _)| {
                        *request == play_request_id && *uri == track_id
                    }) =>
                {
                    shared.report_key_limit(revision);
                }
                PlayerEvent::ListStillLoading => {
                    shared.push_notice_at(revision, PlaybackNotice::ListStillLoading);
                }
                PlayerEvent::Unavailable {
                    track_id,
                    play_request_id,
                } if current_track_failed => shared.report_unavailable(
                    revision,
                    track_id.to_uri().unwrap_or_default(),
                    chosen.is_chosen(revision, play_request_id),
                ),
                _ => {}
            }
        }
    }
}

/// The Connect load request for an Apricot item: its context at the exact
/// occurrence (or the track), a whole album, playlist, artist or show, or a
/// single track.
fn load_request(
    item: &MediaItem,
    uri: String,
    position_ms: u32,
    paused: bool,
    repeat_mode: RepeatMode,
) -> (LoadRequest, bool) {
    let shuffle = item
        .metadata
        .get("spotify_shuffle")
        .and_then(serde_json::Value::as_bool)
        .unwrap_or(false);
    let text = |key: &str| {
        item.metadata
            .get(key)
            .and_then(serde_json::Value::as_str)
            .filter(|value| !value.is_empty())
            .map(str::to_owned)
    };
    // A song of an artist's All songs list continues with the next song of
    // that list (2.1.7); the list is known while the application runs.
    if text("spotify_context").is_none()
        && let Some(songs) = text("spotify_artist_songs")
            .and_then(|artist| crate::catalog::artist_song_uris(&artist))
            .filter(|songs| songs.contains(&uri))
    {
        log::info!("load artist songs ({} songs)", songs.len());
        let request = LoadRequest::from_tracks(
            songs,
            LoadRequestOptions {
                start_playing: !paused,
                seek_to: position_ms,
                context_options: Some(LoadContextOptions::Options(ConnectOptions {
                    shuffle,
                    repeat: matches!(repeat_mode, RepeatMode::Context),
                    repeat_track: matches!(repeat_mode, RepeatMode::Track),
                })),
                playing_track: Some(PlayingTrack::Uri(uri)),
            },
        );
        return (request, true);
    }
    // An album, playlist, artist or show saved as an item plays whole.
    let collection_uri = SpotifyRef::parse(&uri)
        .filter(|reference| {
            !matches!(
                reference.kind,
                SpotifyEntityKind::Track | SpotifyEntityKind::Episode
            )
        })
        .map(|_| uri.clone());
    if let Some(context) = text("spotify_context").or(collection_uri) {
        // The exact occurrence when known, otherwise the track itself; a
        // whole album or playlist lets Spotify choose (shuffle).
        let whole = item
            .metadata
            .get("spotify_collection")
            .and_then(serde_json::Value::as_bool)
            .unwrap_or(false)
            || context == uri;
        let playing_track = if whole {
            None
        } else {
            text("spotify_uid")
                .map(PlayingTrack::Uid)
                .or(Some(PlayingTrack::Uri(uri)))
        };
        let shown = crate::catalog::shown_songs(&context);
        log::info!(
            "load context {context} (whole {whole}, shuffle {shuffle}, {} rows shown)",
            shown.as_ref().map_or(0, Vec::len)
        );
        let names_song = playing_track.is_some();
        let mut request = LoadRequest::from_context_uri(
            context,
            LoadRequestOptions {
                start_playing: !paused,
                seek_to: position_ms,
                context_options: Some(LoadContextOptions::Options(ConnectOptions {
                    shuffle,
                    repeat: matches!(repeat_mode, RepeatMode::Context),
                    repeat_track: matches!(repeat_mode, RepeatMode::Track),
                })),
                playing_track,
            },
        );
        if let Some(shown) = shown {
            request = request.with_shown_order(shown);
        }
        (request, names_song)
    } else {
        // A single song: Connect has no next row to play in its place.
        let request = LoadRequest::from_tracks(
            vec![uri],
            LoadRequestOptions {
                start_playing: !paused,
                seek_to: position_ms,
                context_options: Some(LoadContextOptions::Options(ConnectOptions {
                    shuffle,
                    repeat: matches!(repeat_mode, RepeatMode::Context),
                    repeat_track: matches!(repeat_mode, RepeatMode::Track),
                })),
                ..LoadRequestOptions::default()
            },
        );
        (request, false)
    }
}

/// The request of a new start. A song of Apricot's own list ends with
/// itself: that list goes on, not Spotify's recommendations.
fn start_request(
    item: &MediaItem,
    uri: String,
    position_ms: u32,
    paused: bool,
    repeat_mode: RepeatMode,
) -> (LoadRequest, bool) {
    let (request, names_song) = load_request(item, uri, position_ms, paused, repeat_mode);
    let own_list = item
        .metadata
        .get("spotify_own_list")
        .and_then(serde_json::Value::as_bool)
        .unwrap_or(false);
    if own_list {
        (request.without_autoplay(), names_song)
    } else {
        (request, names_song)
    }
}

/// Item metadata that names a list whose songs follow the item.
const LIST_KEYS: [&str; 3] = [
    "spotify_context",
    "spotify_artist_songs",
    "spotify_collection",
];

fn plays_a_list(item: &MediaItem) -> bool {
    LIST_KEYS.iter().any(|key| item.metadata.contains_key(*key))
}

/// The song `reached` in the list that `item` started.
fn in_list_of(mut item: MediaItem, reached: &SpotifyTrack) -> MediaItem {
    let reached = reached.media_item();
    // An album saved as an item is itself the list of its songs.
    if item.metadata.remove("spotify_collection").is_some() {
        item.metadata
            .entry("spotify_context".to_owned())
            .or_insert_with(|| item.id.0.clone().into());
    }
    item.id = reached.id;
    item.url = reached.url;
    item.metadata.remove("spotify_uid");
    item
}

/// The Spotify URI that starting `item` asks for.
fn item_uri(item: &MediaItem) -> Option<String> {
    SpotifyRef::parse(&item.id.0)
        .or_else(|| SpotifyRef::parse(item.url.as_ref()?.as_str()))
        .map(|reference| reference.to_uri())
}

impl PcmSource for SpotifyPlayback {
    #[allow(
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss,
        clippy::cast_precision_loss
    )]
    fn configure_crossfade(&self, seconds: f64, manual: bool, equal_power: bool) {
        let bytes = if seconds.is_finite() && seconds > 0.0 {
            ((seconds.min(30.0) * BYTES_PER_SECOND as f64) as usize) & !3
        } else {
            0
        };
        if let Ok(mut options) = self.shared.crossfade.lock() {
            *options = CrossfadeOptions {
                bytes,
                manual,
                equal_power,
            };
        }
        if let Ok(current) = self.shared.current.lock()
            && let Some((_, generation)) = current.as_ref()
        {
            generation
                .capacity
                .store(bytes.max(RING_BYTES), Ordering::SeqCst);
            generation.cond.notify_all();
        }
    }
    fn start(
        &self,
        item: &MediaItem,
        position_ms: u32,
        paused: bool,
        attach: bool,
    ) -> Result<(), String> {
        let continuing = self.shared.continuing.swap(false, Ordering::SeqCst);
        if !self.premium.load(Ordering::SeqCst) {
            return Err("spotify_premium_required".to_owned());
        }
        let current = self.shared.current.lock().ok().and_then(|current| {
            current
                .as_ref()
                .and_then(|(id, generation)| (!generation.is_closed()).then_some(*id))
        });
        if attach {
            self.shared.held.store(true, Ordering::SeqCst);
            self.shared.active.store(true, Ordering::SeqCst);
            if let Ok(mut last) = self.shared.item.lock() {
                *last = Some(item.clone());
            }
            // The Connect device already plays it: load its current generation.
            if let Some(id) = current {
                let base_ms = position_ms;
                if let Ok(mut pending) = self.shared.pending.lock()
                    && pending.is_none()
                {
                    let duration_ms = self
                        .shared
                        .track
                        .lock()
                        .ok()
                        .and_then(|track| track.as_ref().map(|track| track.duration_ms));
                    *pending = Some(PcmGeneration {
                        id,
                        base_ms,
                        duration_ms,
                    });
                }
            }
            return Ok(());
        }
        let uri = item_uri(item).ok_or_else(|| "spotify_unplayable".to_owned())?;
        self.shared.requested.store(true, Ordering::SeqCst);
        log::info!("start requested at {position_ms} ms, paused {paused}");
        // Setting shuffle requires a complete Connect options object. Keep
        // repeat too when replacing a live item, rather than reset it as a
        // side effect; an actually closed player begins with defaults.
        let text = |key: &str| item.metadata.get(key).and_then(serde_json::Value::as_str);
        let repeat_mode = if let Some(repeat) = text(RESUME_REPEAT) {
            if repeat == "track" {
                RepeatMode::Track
            } else {
                RepeatMode::Context
            }
        } else if current.is_some() {
            self.player_state()
                .as_ref()
                .map_or(RepeatMode::Off, crate::queue::repeat_mode)
        } else {
            RepeatMode::Off
        };
        let (request, names_song) = start_request(item, uri, position_ms, paused, repeat_mode);
        let revision = self.shared.manual_selection(names_song);
        if !continuing {
            self.shared.close_current();
        }
        if let Ok(mut last) = self.shared.item.lock() {
            *last = Some(item.clone());
        }
        if let Ok(mut reached) = self.shared.reached.lock() {
            *reached = None;
        }
        if let Ok(mut own) = self.shared.own_context.lock() {
            *own = None;
        }
        if let Ok(mut pending) = self.shared.pending.lock() {
            *pending = None;
        }
        let mut result = Err("spotify_not_connected".to_owned());
        self.with_spirc(|spirc| {
            result = spirc
                .activate()
                .and_then(|()| spirc.load_with_revision(request, revision))
                .map_err(|_| "spotify_not_connected".to_owned());
            if result.is_ok()
                && let Some(queued) = item.metadata.get(RESUME_QUEUE).and_then(|v| v.as_array())
            {
                for uri in queued.iter().filter_map(serde_json::Value::as_str) {
                    let _ = spirc.add_to_queue(uri.to_owned());
                }
            }
        });
        if result.is_ok() {
            self.shared.held.store(true, Ordering::SeqCst);
            self.shared.active.store(true, Ordering::SeqCst);
        }
        result
    }

    fn holds_song(&self) -> bool {
        self.shared.held.load(Ordering::SeqCst) || self.shared.finished_generation().is_some()
    }

    fn connection_lost(&self) -> bool {
        !self.shared.released.load(Ordering::SeqCst)
            && self.shared.session.lock().is_ok_and(|session| {
                session
                    .as_ref()
                    .is_some_and(librespot_core::Session::is_invalid)
            })
    }

    fn resume_item(&self) -> Option<MediaItem> {
        let mut started = self.shared.item.lock().ok()?.clone()?;
        let Some(Reached { uri, .. }) = self.shared.reached.lock().ok()?.clone() else {
            // Nothing was loaded since the start: the same start again. The
            // device that took it already has the queue.
            if self.shared.active.load(Ordering::SeqCst) {
                started.metadata.remove(RESUME_QUEUE);
            }
            return Some(started);
        };
        started.metadata.remove(RESUME_REPEAT);
        started.metadata.remove(RESUME_QUEUE);
        let mut attached = started.metadata.remove("spotify_attach").is_some();
        // The state and track of an earlier song say nothing about this one.
        let last = self.shared.last_played.lock().ok()?.clone();
        let last = last.filter(|last| last.uri == uri);
        // The phone may have started another list on this device since then.
        let own = self.shared.own_context.lock().ok()?.clone();
        if let (Some(last), Some(own)) = (&last, own)
            && last.context_uri != own
        {
            attached = true;
            started.metadata.remove("spotify_own_list");
        }
        let track = self.shared.track.lock().ok()?.clone();
        let track = track
            .filter(|track| track.uri == uri)
            .unwrap_or_else(|| SpotifyTrack {
                uri: uri.clone(),
                ..SpotifyTrack::default()
            });
        let in_context = last.as_ref().is_none_or(|last| last.in_context);
        let mut item = if !attached && item_uri(&started).as_ref() == Some(&uri) {
            started
        } else if let Some(own_list) = started.metadata.get("spotify_own_list") {
            // A queued song between the songs of an Apricot list.
            let mut item = track.media_item();
            item.metadata
                .insert("spotify_own_list".to_owned(), own_list.clone());
            item
        } else if !in_context {
            // A queued or recommended song is not in the list, where asking
            // for it would start the first song instead.
            track.media_item()
        } else if !attached && plays_a_list(&started) {
            in_list_of(started, &track)
        } else {
            // Another device started this list; Connect knows which.
            let mut item = track.media_item();
            let context = last
                .as_ref()
                .map(|last| last.context_uri.clone().into())
                .or_else(|| started.metadata.remove("spotify_context"));
            if let Some(context) = context
                && context
                    .as_str()
                    .is_some_and(|text| !text.is_empty() && text != uri)
            {
                item.metadata.insert("spotify_context".to_owned(), context);
            }
            item
        };
        if let Some(last) = last {
            item.metadata
                .insert("spotify_shuffle".to_owned(), last.shuffle.into());
            if let Some(repeat) = last.repeat {
                item.metadata
                    .insert(RESUME_REPEAT.to_owned(), repeat.into());
            }
            // Connect keeps its queue while it is only the song that failed.
            if !last.queued.is_empty() && !self.shared.active.load(Ordering::SeqCst) {
                item.metadata
                    .insert(RESUME_QUEUE.to_owned(), last.queued.into());
            }
        }
        Some(item)
    }

    fn resumes_from_start(&self) -> bool {
        self.shared
            .reached
            .lock()
            .is_ok_and(|reached| reached.as_ref().is_some_and(|reached| !reached.heard))
    }

    fn ending(&self) -> bool {
        self.shared.finished_generation().is_some_and(|generation| {
            generation
                .data
                .lock()
                .is_ok_and(|guard| guard.1 && !guard.0.is_empty())
        })
    }

    fn continue_stream(&self) -> bool {
        let continues = self
            .shared
            .finished_generation()
            .is_some_and(|generation| generation.reopen());
        if continues {
            log::info!("the next song goes on in the current stream");
            self.shared.continuing.store(true, Ordering::SeqCst);
        }
        continues
    }

    fn set_paused(&self, paused: bool) {
        // Connect has already stopped after the last song it knows, so it
        // cannot pause the last sound, which still plays here.
        if self.shared.finished_generation().is_some() {
            self.shared.ending_paused.store(paused, Ordering::SeqCst);
            self.shared.push_event(PcmSourceEvent::Paused(paused));
            (self.shared.notify)();
            return;
        }
        // A song that still loads has no player state to pause until it
        // loads, which may take as long as Spotify's key limit; the sound
        // stops here at once. Its own Playing resumes it after a Play, and
        // Connect keeps the intent, so a later Play is never undone by this
        // pause (review 5, B1).
        if paused && self.shared.loading.load(Ordering::SeqCst) {
            log::info!("pause while the song loads");
            self.shared.push_event(PcmSourceEvent::Paused(true));
            (self.shared.notify)();
        }
        self.with_spirc(|spirc| {
            let _ = if paused { spirc.pause() } else { spirc.play() };
        });
    }

    fn seek(&self, position_ms: u32) {
        // Nor can it seek in a song that it has already stopped: the song
        // loads again at that position.
        if self.shared.finished_generation().is_some()
            && let Some(item) = self.finished_item()
        {
            let paused = self.shared.ending_paused.load(Ordering::SeqCst);
            if let Err(error) = self.start(&item, position_ms, paused, false) {
                self.shared.push_event(PcmSourceEvent::Failed(error));
                (self.shared.notify)();
            }
            return;
        }
        self.with_spirc(|spirc| {
            let _ = spirc.set_position_ms(position_ms);
        });
    }

    fn stop(&self) {
        // Another item replaces Spotify (beta 18). The decoder pauses first,
        // directly: a released decoder no longer waits for mpv, races to the
        // end of the song, and Connect, still busy with the network, could
        // start the next song before its own pause, which then took over the
        // player from the new item.
        self.shared.pause_decoder();
        self.shared.close_current();
        self.with_spirc(|spirc| {
            let _ = spirc.pause();
        });
        if let Ok(mut pending) = self.shared.pending.lock() {
            *pending = None;
        }
    }

    fn take_generation(&self) -> Option<PcmGeneration> {
        self.shared.pending.lock().ok()?.take()
    }

    fn open(&self, id: u64) -> Option<Arc<dyn PcmStream>> {
        log::info!("mpv opens generation {id}");
        let all = self.shared.generations.lock().ok()?;
        all.iter()
            .find(|(known, _)| *known == id)
            .map(|(_, generation)| {
                Arc::new(Reader {
                    generation: generation.clone(),
                    cancelled: AtomicBool::new(false),
                }) as Arc<dyn PcmStream>
            })
    }

    fn poll_event(&self) -> Option<PcmSourceEvent> {
        self.shared.events.lock().ok()?.pop_front()
    }

    fn format(&self) -> (String, Option<f64>) {
        (
            "vorbis".to_owned(),
            Some(f64::from(self.shared.bitrate_kbps) * 1000.0),
        )
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn shared() -> Arc<Shared> {
        SpotifyPlayback::new(320, Arc::new(|| {})).1
    }

    /// The song that plays when its decoder reaches the end, with `ring`
    /// bytes of it still to be heard.
    async fn at_the_end(shared: &Arc<Shared>, ring: &[u8]) {
        shared.open_generation(1, 0, Some(1000));
        shared.current.lock().unwrap().clone().unwrap().1.push(ring);
        let (sender, events) = tokio::sync::mpsc::unbounded_channel();
        let track_id =
            librespot_core::SpotifyUri::from_uri("spotify:track:0000000000000000000001").unwrap();
        sender
            .send(PlayerEvent::EndOfTrack {
                track_id: track_id.clone(),
                play_request_id: 1,
            })
            .unwrap();
        sender
            .send(PlayerEvent::Stopped {
                track_id,
                play_request_id: 1,
            })
            .unwrap();
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), events).await;
    }

    #[tokio::test]
    async fn the_next_song_of_an_own_list_starts_over_the_last_sound() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        *shared.crossfade.lock().unwrap() = CrossfadeOptions {
            bytes: 16,
            manual: false,
            equal_power: false,
        };
        assert!(!playback.ending());
        at_the_end(&shared, &[1; 16]).await;
        // Nothing pauses the player: the last sound plays on.
        assert_eq!(playback.poll_event(), None);
        assert!(playback.ending());
        let (id, first) = shared.current.lock().unwrap().clone().unwrap();
        let mut heard = [0_u8; 4];
        let reader = Reader {
            generation: first.clone(),
            cancelled: AtomicBool::new(false),
        };
        assert_eq!(reader.read(&mut heard), 4);
        assert!(playback.continue_stream());
        assert!(!playback.ending());

        let (sender, events) = tokio::sync::mpsc::unbounded_channel();
        let mut sink = SpotifyPlayback::sink(shared.clone(), Arc::new(Mutex::new(Some(events))));
        sender
            .send(PlayerEvent::Playing {
                track_id: librespot_core::SpotifyUri::from_uri(
                    "spotify:track:0000000000000000000002",
                )
                .unwrap(),
                play_request_id: 2,
                position_ms: 0,
            })
            .unwrap();
        sink.fence();
        let (current, generation) = shared.current.lock().unwrap().clone().unwrap();
        assert_eq!(current, id, "the same stream goes on");
        assert!(generation.crossfade.lock().unwrap().is_some());
        assert!(matches!(
            playback.poll_event(),
            Some(PcmSourceEvent::Boundary { base_ms: 0, .. })
        ));
    }

    #[tokio::test]
    async fn the_last_sound_can_be_paused_and_ends_by_itself() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        at_the_end(&shared, &[1; 8]).await;
        playback.set_paused(true);
        assert_eq!(playback.poll_event(), Some(PcmSourceEvent::Paused(true)));
        playback.set_paused(false);
        assert_eq!(playback.poll_event(), Some(PcmSourceEvent::Paused(false)));
        let generation = shared.current.lock().unwrap().clone().unwrap().1;
        let reader = Reader {
            generation,
            cancelled: AtomicBool::new(false),
        };
        let mut heard = [0_u8; 16];
        assert_eq!(reader.read(&mut heard), 8);
        assert_eq!(reader.read(&mut heard), 0, "then mpv reports the end");
        assert!(!playback.ending());
        assert!(!playback.continue_stream());
    }

    fn song(uri: &str, metadata: &[(&str, serde_json::Value)]) -> MediaItem {
        let mut item = SpotifyTrack {
            uri: uri.to_owned(),
            title: uri.to_owned(),
            ..SpotifyTrack::default()
        }
        .media_item();
        for (key, value) in metadata {
            item.metadata.insert((*key).to_owned(), value.clone());
        }
        item
    }

    #[allow(clippy::unnecessary_wraps)] // The value of `Shared::reached`.
    fn heard(uri: &str) -> Option<Reached> {
        Some(Reached {
            uri: uri.to_owned(),
            heard: true,
        })
    }

    /// The song `uri` plays from `provider` in a shuffled, repeated list.
    fn playing_state(uri: &str, provider: &str) -> PlayerState {
        use librespot_protocol::player::{ContextPlayerOptions, ProvidedTrack};
        PlayerState {
            is_playing: true,
            context_uri: "spotify:playlist:list".to_owned(),
            track: Some(ProvidedTrack {
                uri: uri.to_owned(),
                provider: provider.to_owned(),
                ..ProvidedTrack::default()
            })
            .into(),
            next_tracks: vec![ProvidedTrack {
                uri: "spotify:track:queued".to_owned(),
                uid: "q1".to_owned(),
                provider: "queue".to_owned(),
                ..ProvidedTrack::default()
            }],
            options: Some(ContextPlayerOptions {
                shuffling_context: true,
                repeating_context: true,
                ..ContextPlayerOptions::default()
            })
            .into(),
            ..PlayerState::default()
        }
    }

    #[test]
    fn a_lost_song_starts_again_where_its_list_was_in_the_next_connection() {
        let (first, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        *shared.item.lock().unwrap() = Some(song(
            "spotify:track:first",
            &[
                ("spotify_context", "spotify:playlist:list".into()),
                ("spotify_uid", "u1".into()),
            ],
        ));
        // Spotify went on to a later song of the list.
        let reached = SpotifyTrack {
            uri: "spotify:track:fifth".to_owned(),
            ..SpotifyTrack::default()
        };
        // Until Connect reaches a song, the start itself is repeated, also
        // while the player still names the song before it.
        *shared.track.lock().unwrap() = Some(reached);
        assert_eq!(first.resume_item().unwrap().id.0, "spotify:track:first");
        *shared.reached.lock().unwrap() = heard("spotify:track:fifth");
        *shared.last_played.lock().unwrap() =
            LastPlayed::from_state(&playing_state("spotify:track:fifth", "context"));
        // The empty state of the closing device says nothing.
        assert_eq!(LastPlayed::from_state(&PlayerState::default()), None);

        let (next, _) = SpotifyPlayback::new(320, Arc::new(|| {}));
        assert!(!next.holds_song());
        next.continue_from(&first);
        for playback in [&first, &next] {
            let item = playback.resume_item().unwrap();
            assert_eq!(item.id.0, "spotify:track:fifth");
            assert_eq!(item.metadata["spotify_context"], "spotify:playlist:list");
            assert!(!item.metadata.contains_key("spotify_uid"));
            assert_eq!(item.metadata["spotify_shuffle"], true);
            assert_eq!(item.metadata[RESUME_REPEAT], "context");
            assert_eq!(
                item.metadata[RESUME_QUEUE],
                serde_json::json!(["spotify:track:queued"])
            );
        }
    }

    #[test]
    fn a_lost_song_outside_its_list_starts_alone() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        let list = ("spotify_context", "spotify:playlist:list".into());
        *shared.item.lock().unwrap() = Some(song("spotify:track:first", &[list]));
        *shared.track.lock().unwrap() = Some(SpotifyTrack {
            uri: "spotify:track:queued".to_owned(),
            ..SpotifyTrack::default()
        });
        *shared.reached.lock().unwrap() = heard("spotify:track:queued");
        *shared.last_played.lock().unwrap() =
            LastPlayed::from_state(&playing_state("spotify:track:queued", "queue"));
        let item = playback.resume_item().unwrap();
        assert_eq!(item.id.0, "spotify:track:queued");
        assert!(!item.metadata.contains_key("spotify_context"));

        // Between the songs of an Apricot list, which goes on after it.
        let own_list = ("spotify_own_list", true.into());
        *shared.item.lock().unwrap() = Some(song("spotify:track:first", &[own_list]));
        let item = playback.resume_item().unwrap();
        assert_eq!(item.id.0, "spotify:track:queued");
        assert_eq!(item.metadata["spotify_own_list"], true);
        assert!(playback.has_queued(), "Next goes to the queued song");

        // The phone starts another list on this device.
        *shared.item.lock().unwrap() = Some(song(
            "spotify:track:first",
            &[("spotify_context", "spotify:playlist:own".into())],
        ));
        *shared.own_context.lock().unwrap() = Some("spotify:playlist:own".to_owned());
        shared.remember_state(
            LastPlayed::from_state(&playing_state("spotify:track:queued", "context")).unwrap(),
        );
        let item = playback.resume_item().unwrap();
        assert_eq!(item.metadata["spotify_context"], "spotify:playlist:list");
        *shared.own_context.lock().unwrap() = None;

        // A song another device started: Connect knows its list.
        *shared.item.lock().unwrap() = Some(song(
            "spotify:track:queued",
            &[("spotify_attach", true.into())],
        ));
        *shared.last_played.lock().unwrap() =
            LastPlayed::from_state(&playing_state("spotify:track:queued", "context"));
        let item = playback.resume_item().unwrap();
        assert_eq!(item.metadata["spotify_context"], "spotify:playlist:list");
        assert!(!item.metadata.contains_key("spotify_attach"));
    }

    #[tokio::test]
    async fn a_device_that_ends_or_is_given_away_no_longer_holds_its_song() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        let play = |shared: Arc<Shared>, end: Vec<PlayerEvent>| async move {
            let (sender, events) = tokio::sync::mpsc::unbounded_channel();
            sender
                .send(PlayerEvent::Playing {
                    track_id: librespot_core::SpotifyUri::from_uri(
                        "spotify:track:0000000000000000000001",
                    )
                    .unwrap(),
                    play_request_id: 1,
                    position_ms: 0,
                })
                .unwrap();
            for event in end {
                sender.send(event).unwrap();
            }
            drop(sender);
            SpotifyPlayback::listen(shared, events).await;
        };
        play(shared.clone(), Vec::new()).await;
        assert!(playback.holds_song());
        let ended = PlayerEvent::SessionDisconnected {
            connection_id: String::new(),
            user_name: String::new(),
        };
        play(shared.clone(), vec![ended]).await;
        assert!(!playback.holds_song());
        play(shared.clone(), Vec::new()).await;
        shared.report_interrupted();
        assert!(!playback.holds_song(), "Play loads a failed song again");
        // The next song that does not load starts at its beginning.
        assert!(!playback.resumes_from_start());
        let next = PlayerEvent::Loading {
            track_id: librespot_core::SpotifyUri::from_uri("spotify:track:0000000000000000000002")
                .unwrap(),
            play_request_id: 2,
            position_ms: 0,
        };
        let failed = PlayerEvent::LoadRequestFailed {
            revision: shared.manual_revision.load(Ordering::SeqCst),
        };
        play(shared.clone(), vec![next, failed]).await;
        assert!(!playback.holds_song());
        assert!(playback.resumes_from_start());
        play(shared.clone(), Vec::new()).await;
        shared.close_all();
        assert!(!playback.holds_song());
        // A song that played to its end is not lost.
        at_the_end(&shared, &[1; 8]).await;
        assert!(playback.holds_song());
    }

    #[test]
    fn a_replaced_generation_is_not_ended_by_the_source() {
        let shared = shared();
        shared.open_generation(1, 0, None);
        let first = shared.current.lock().unwrap().clone().unwrap().1;
        first.push(&[1, 2, 3, 4]);
        shared.open_generation(1, 60_000, None);
        // The old stream still has its data and is not closed.
        let mut buffer = [0_u8; 8];
        let reader = Reader {
            generation: first.clone(),
            cancelled: AtomicBool::new(false),
        };
        assert_eq!(reader.read(&mut buffer), 4);
        assert!(!first.data.lock().unwrap().1);
        let pending = shared.pending.lock().unwrap().take().unwrap();
        assert_eq!(pending.base_ms, 60_000);
        assert_eq!(pending.id, 2);
    }

    #[test]
    fn automatic_crossfade_overlaps_the_unplayed_tail_with_the_next_track() {
        let pcm = |samples: &[i16]| -> Vec<u8> {
            samples
                .iter()
                .flat_map(|sample| sample.to_le_bytes())
                .collect()
        };
        let shared = shared();
        // Two frames of crossfade: the ring keeps them of the first track.
        *shared.crossfade.lock().unwrap() = CrossfadeOptions {
            bytes: 8,
            manual: false,
            equal_power: false,
        };
        shared.open_generation(1, 0, None);
        let generation = shared.current.lock().unwrap().clone().unwrap().1;
        generation.push(&pcm(&[1000, -1000, 1000, -1000, 1000, -1000]));
        // The next track continues in the same stream, as in a gapless
        // transition: its first frames mix with the tail.
        let options = *shared.crossfade.lock().unwrap();
        let tail = generation.take_tail(options.bytes);
        assert_eq!(tail.len(), 8);
        generation.begin_crossfade(&tail, options.equal_power);
        generation.push(&pcm(&[3000, -3000, 3000, -3000, 3000, -3000]));
        let reader = Reader {
            generation: generation.clone(),
            cancelled: AtomicBool::new(false),
        };
        let mut buffer = [0_u8; 64];
        let read = reader.read(&mut buffer);
        // Four frames: one of the first track, the two mixed frames and the
        // rest of the second; the overlap shortened the stream by two.
        assert_eq!(
            &buffer[..read],
            pcm(&[1000, -1000, 1000, -1000, 3000, -3000, 3000, -3000]).as_slice()
        );
    }

    #[tokio::test]
    async fn first_delayed_old_callback_cannot_become_the_new_selection() {
        let shared = shared();
        let revision = shared.manual_navigation();
        *shared.request_owner.lock().unwrap() = Some(Arc::new(move |id| match id {
            1 => Some(0),
            2 | 3 => Some(revision),
            _ => None,
        }));
        let old =
            librespot_core::SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap();
        let chosen =
            librespot_core::SpotifyUri::from_uri("spotify:track:6rqhFgbbKwnb9MLmUQDhG6").unwrap();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        // The OLD Loading event itself arrives after manual navigation; there
        // is no earlier active request to infer its revision from.
        for event in [
            PlayerEvent::PlayRequestIdChanged { play_request_id: 1 },
            PlayerEvent::Loading {
                play_request_id: 1,
                track_id: old.clone(),
                position_ms: 0,
            },
            PlayerEvent::Playing {
                play_request_id: 1,
                track_id: old.clone(),
                position_ms: 0,
            },
            PlayerEvent::Unavailable {
                play_request_id: 1,
                track_id: old,
            },
            PlayerEvent::Loading {
                play_request_id: 2,
                track_id: chosen.clone(),
                position_ms: 0,
            },
            PlayerEvent::Unavailable {
                play_request_id: 2,
                track_id: chosen.clone(),
            },
            // Automatic advancement inherits the same manual revision, so it
            // cannot suppress the real failure that preceded it.
            PlayerEvent::Loading {
                play_request_id: 3,
                track_id: chosen.clone(),
                position_ms: 0,
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        assert!(
            matches!(shared.take_notice(), Some(PlaybackNotice::Unavailable { uri }) if uri == chosen.to_uri().unwrap())
        );
        assert!(shared.take_notice().is_none());
    }

    #[test]
    fn old_pcm_callback_does_not_reopen_a_cancelled_generation() {
        let shared = shared();
        let revision = shared.manual_navigation();
        *shared.request_owner.lock().unwrap() = Some(Arc::new(move |id| match id {
            1 => Some(0),
            2 => Some(revision),
            _ => None,
        }));
        let track =
            librespot_core::SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        let mut sink = SpotifyPlayback::sink(shared.clone(), Arc::new(Mutex::new(Some(receiver))));
        sender
            .send(PlayerEvent::PlayRequestIdChanged { play_request_id: 1 })
            .unwrap();
        sender
            .send(PlayerEvent::Playing {
                play_request_id: 1,
                track_id: track.clone(),
                position_ms: 0,
            })
            .unwrap();
        sink.fence();
        assert!(shared.current.lock().unwrap().is_none());
        sender
            .send(PlayerEvent::PlayRequestIdChanged { play_request_id: 2 })
            .unwrap();
        sender
            .send(PlayerEvent::Playing {
                play_request_id: 2,
                track_id: track,
                position_ms: 0,
            })
            .unwrap();
        sink.fence();
        let current = shared.current.lock().unwrap();
        assert_eq!(
            current
                .as_ref()
                .unwrap()
                .1
                .request_id
                .load(Ordering::SeqCst),
            2
        );
    }

    #[test]
    fn manual_navigation_discards_queued_failures_but_automatic_skip_keeps_them() {
        let shared = shared();
        shared.push_notice(PlaybackNotice::Unavailable { uri: "old".into() });
        shared.manual_navigation();
        assert!(shared.take_notice().is_none());
        shared.push_notice(PlaybackNotice::Unavailable {
            uri: "genuine".into(),
        });
        // An automatic skip does not create a new manual intent.
        assert!(
            matches!(shared.take_notice(), Some(PlaybackNotice::Unavailable { uri }) if uri == "genuine")
        );
    }

    #[test]
    fn previous_that_only_seeks_keeps_the_songs_pause_events() {
        let uri =
            librespot_core::SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap();
        let mut guard = AvailabilityNotices::default();
        let playing = PlayerEvent::Playing {
            play_request_id: 1,
            track_id: uri.clone(),
            position_ms: 0,
        };
        guard.current_track_failed(&playing, 2);
        // Ctrl+PageUp later in the song: the player hands request 1 to revision 3.
        guard.adopt(1, 3);
        guard.current_track_failed(&playing, 3);
        assert!(
            guard
                .active
                .as_ref()
                .is_some_and(|(_, _, revision)| *revision == 3),
            "the restarted song's play and pause events stay current"
        );
        guard.adopt(7, 4);
        assert!(
            guard
                .active
                .as_ref()
                .is_some_and(|(_, _, revision)| *revision == 3)
        );
    }

    #[test]
    fn delayed_failure_after_rapid_manual_next_is_not_the_current_request() {
        let uri =
            librespot_core::SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap();
        let mut guard = AvailabilityNotices::default();
        assert!(!guard.current_track_failed(
            &PlayerEvent::Loading {
                play_request_id: 1,
                track_id: uri.clone(),
                position_ms: 0
            },
            0
        ));
        // Late play/pause from the old request cannot acquire the new manual revision.
        assert!(!guard.current_track_failed(
            &PlayerEvent::Playing {
                play_request_id: 1,
                track_id: uri.clone(),
                position_ms: 0
            },
            3
        ));
        assert!(!guard.current_track_failed(
            &PlayerEvent::Unavailable {
                play_request_id: 1,
                track_id: uri.clone()
            },
            3
        ));
        assert!(!guard.current_track_failed(
            &PlayerEvent::Loading {
                play_request_id: 4,
                track_id: uri.clone(),
                position_ms: 0
            },
            3
        ));
        assert!(guard.current_track_failed(
            &PlayerEvent::Unavailable {
                play_request_id: 4,
                track_id: uri
            },
            3
        ));
    }

    #[test]
    fn listening_counts_only_pcm_accepted_by_the_bridge() {
        let shared = shared();
        let mut sink = SpotifyPlayback::sink(shared.clone(), Arc::new(Mutex::new(None)));
        let mut converter = Converter::new(None);
        assert_eq!(
            sink.write_counted(AudioPacket::Samples(vec![0.0; 8]), &mut converter)
                .unwrap(),
            0
        );
        shared.open_generation(1, 0, None);
        assert_eq!(
            sink.write_counted(AudioPacket::Samples(vec![0.0; 8]), &mut converter)
                .unwrap(),
            8
        );
        shared.close_all();
        assert_eq!(
            sink.write_counted(AudioPacket::Samples(vec![0.0; 8]), &mut converter)
                .unwrap(),
            0
        );
    }

    #[test]
    fn cancelled_ring_reports_only_the_partial_packet_it_accepted() {
        let generation = Generation::new(7);
        let waiting = generation.clone();
        let writer = std::thread::spawn(move || waiting.push(&vec![0; RING_BYTES + 4]));
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(2);
        while generation.written.load(Ordering::SeqCst) < RING_BYTES as u64 {
            assert!(
                std::time::Instant::now() < deadline,
                "writer did not fill the ring"
            );
            std::thread::yield_now();
        }
        generation.close();
        assert_eq!(writer.join().unwrap(), RING_BYTES);
        assert_eq!(generation.push(&[0; 4]), 0);
    }

    #[test]
    fn closing_ends_reads_after_the_buffered_data() {
        let generation = Generation::new(7);
        generation.push(&[0; 8]);
        let probe = Reader {
            generation: generation.clone(),
            cancelled: AtomicBool::new(false),
        };
        probe.cancel();
        let reader = Reader {
            generation: generation.clone(),
            cancelled: AtomicBool::new(false),
        };
        generation.close();
        let mut buffer = [0_u8; 6];
        assert_eq!(probe.read(&mut buffer), 0, "a closed handle reads nothing");
        assert_eq!(reader.read(&mut buffer), 4, "whole frames only");
        assert_eq!(reader.read(&mut buffer), 4, "another handle still reads");
        assert_eq!(reader.read(&mut buffer), 0);
    }

    #[test]
    fn closing_the_session_releases_a_writer_waiting_for_ring_space() {
        let shared = shared();
        shared.open_generation(1, 0, None);
        let generation = shared.current.lock().unwrap().clone().unwrap().1;
        generation.push(&vec![0; RING_BYTES]);
        // Nobody reads: the player thread would wait here forever.
        let writer = std::thread::spawn(move || generation.push(&[0; 4]));
        std::thread::sleep(std::time::Duration::from_millis(50));
        assert!(!writer.is_finished());
        shared.close_all();
        writer.join().unwrap();
    }

    #[test]
    fn stopping_playback_releases_the_decoder_when_mpv_stops_reading() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        shared.open_generation(1, 0, None);
        let generation = shared.current.lock().unwrap().clone().unwrap().1;
        generation.push(&vec![0; RING_BYTES]);
        let (done, received) = std::sync::mpsc::channel();
        let writer = std::thread::spawn(move || {
            generation.push(&[0; 4]);
            done.send(()).unwrap();
        });
        playback.stop();
        let released = received
            .recv_timeout(std::time::Duration::from_secs(1))
            .is_ok();
        shared.close_all();
        writer.join().unwrap();
        assert!(
            released,
            "stop must release the decoder before another track can load"
        );
    }

    /// Review 5, B6: each new song says whether the user chose it, however
    /// long it took; a song that follows by itself, also after a Previous
    /// that only returned to the start, is a natural end.
    #[tokio::test]
    async fn each_song_change_tells_whether_the_user_chose_it() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        *shared.track.lock().unwrap() = Some(SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Title".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        });
        let track =
            librespot_core::SpotifyUri::from_uri("spotify:track:4u7EnebtmKWzUH433cf5Qv").unwrap();
        let play = |play_request_id| {
            let shared = shared.clone();
            let track = track.clone();
            async move {
                let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
                sender
                    .send(PlayerEvent::Playing {
                        play_request_id,
                        track_id: track,
                        position_ms: 0,
                    })
                    .unwrap();
                drop(sender);
                SpotifyPlayback::listen(shared.clone(), receiver).await;
                match shared.take_notice() {
                    Some(PlaybackNotice::Playing { chosen, .. }) => chosen,
                    other => panic!("{other:?}"),
                }
            }
        };
        playback.next();
        assert!(play(1).await, "Next");
        assert!(!play(2).await, "the next song by itself");
        playback.previous(true);
        assert!(!play(3).await, "a restart chose no song");
        playback.previous(false);
        assert!(play(4).await, "Previous");
    }

    /// Review 5, B1: Pause while a song loads stops the sound at once
    /// without a made-up player event; Play then waits for the song's own
    /// Playing, and a pause after the song played waits for Connect.
    #[tokio::test]
    async fn pause_while_loading_stops_the_sound_without_a_player_event() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        let track =
            librespot_core::SpotifyUri::from_uri("spotify:track:4u7EnebtmKWzUH433cf5Qv").unwrap();
        let run = |event: PlayerEvent| {
            let shared = shared.clone();
            async move {
                let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
                sender.send(event).unwrap();
                drop(sender);
                SpotifyPlayback::listen(shared, receiver).await;
            }
        };
        run(PlayerEvent::Loading {
            play_request_id: 1,
            track_id: track.clone(),
            position_ms: 0,
        })
        .await;
        shared.events.lock().unwrap().clear();
        playback.set_paused(true);
        playback.set_paused(false);
        let events: Vec<_> = shared.events.lock().unwrap().drain(..).collect();
        assert!(
            matches!(events.as_slice(), [PcmSourceEvent::Paused(true)]),
            "{events:?}"
        );
        run(PlayerEvent::Playing {
            play_request_id: 1,
            track_id: track,
            position_ms: 0,
        })
        .await;
        let events: Vec<_> = shared.events.lock().unwrap().drain(..).collect();
        assert!(
            events
                .iter()
                .any(|event| matches!(event, PcmSourceEvent::Paused(false)))
        );
        playback.set_paused(true);
        assert!(
            shared.events.lock().unwrap().is_empty(),
            "a playing song waits for Connect"
        );
    }

    #[test]
    fn resuming_a_stopped_request_opens_a_fresh_pcm_generation() {
        let (playback, shared) = SpotifyPlayback::new(320, Arc::new(|| {}));
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        let mut sink = SpotifyPlayback::sink(shared.clone(), Arc::new(Mutex::new(Some(receiver))));
        let playing = |position_ms| PlayerEvent::Playing {
            play_request_id: 1,
            track_id: librespot_core::SpotifyUri::from_uri("spotify:track:4u7EnebtmKWzUH433cf5Qv")
                .unwrap(),
            position_ms,
        };
        sender.send(playing(0)).unwrap();
        sink.fence();
        assert_eq!(shared.pending.lock().unwrap().take().unwrap().id, 1);
        playback.stop();
        sender.send(playing(500)).unwrap();
        sink.fence();
        let resumed = shared
            .pending
            .lock()
            .unwrap()
            .take()
            .expect("resume must not reuse the closed stream");
        assert_eq!(resumed.id, 2);
        assert_eq!(resumed.base_ms, 500);
        assert!(
            !shared
                .current
                .lock()
                .unwrap()
                .as_ref()
                .unwrap()
                .1
                .is_closed()
        );
    }

    #[tokio::test]
    async fn preload_and_stale_failures_do_not_announce_that_the_playing_track_was_skipped() {
        let shared = shared();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        let first =
            librespot_core::SpotifyUri::from_uri("spotify:track:4u7EnebtmKWzUH433cf5Qv").unwrap();
        let next =
            librespot_core::SpotifyUri::from_uri("spotify:track:6rqhFgbbKwnb9MLmUQDhG6").unwrap();
        for event in [
            PlayerEvent::Playing {
                play_request_id: 1,
                track_id: first.clone(),
                position_ms: 0,
            },
            // A failed future preload carries the CURRENT request ID.
            PlayerEvent::Unavailable {
                play_request_id: 1,
                track_id: next.clone(),
            },
            PlayerEvent::Loading {
                play_request_id: 2,
                track_id: next.clone(),
                position_ms: 0,
            },
            PlayerEvent::Unavailable {
                play_request_id: 1,
                track_id: first.clone(),
            },
            // An actual current load failure must still be announced once.
            PlayerEvent::Unavailable {
                play_request_id: 2,
                track_id: next.clone(),
            },
            PlayerEvent::Unavailable {
                play_request_id: 2,
                track_id: next.clone(),
            },
            PlayerEvent::Paused {
                play_request_id: 3,
                track_id: first.clone(),
                position_ms: 0,
            },
            PlayerEvent::Stopped {
                play_request_id: 3,
                track_id: first.clone(),
            },
            PlayerEvent::Unavailable {
                play_request_id: 3,
                track_id: first,
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        let notices = shared.notices.lock().unwrap();
        assert_eq!(notices.len(), 1);
        assert!(
            matches!(&notices[0].1, PlaybackNotice::Unavailable { uri } if *uri == next.to_uri().unwrap())
        );
    }

    #[tokio::test]
    async fn every_playing_event_resynchronizes_mpv_after_its_automatic_eof_pause() {
        let shared = shared();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        let track_id =
            librespot_core::SpotifyUri::from_uri("spotify:track:4u7EnebtmKWzUH433cf5Qv").unwrap();
        // First track, Next, then Previous: mpv may have applied its own EOF
        // pause between generations without LibreSpot reporting Paused.
        for play_request_id in [1, 2, 3] {
            sender
                .send(PlayerEvent::Playing {
                    play_request_id,
                    track_id: track_id.clone(),
                    position_ms: 0,
                })
                .unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        let events = shared.events.lock().unwrap();
        assert_eq!(
            events.len(),
            3,
            "every confirmed Playing must clear mpv's own EOF pause"
        );
        assert!(
            events
                .iter()
                .all(|event| matches!(event, PcmSourceEvent::Paused(false)))
        );
    }

    #[test]
    fn whole_percent_volumes_survive_the_round_trip() {
        for percent in 0_u16..=100 {
            let back = percent_from_volume(volume_from_percent(f64::from(percent)));
            assert!((back - f64::from(percent)).abs() < f64::EPSILON);
        }
        assert_eq!(volume_from_percent(250.0), u16::MAX);
    }

    #[test]
    fn a_new_single_track_load_carries_shuffle_and_repeat() {
        let mut item = SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Title".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        item.metadata.insert("spotify_shuffle".into(), true.into());
        let (request, names_song) =
            load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Track);
        assert!(!names_song, "a single song has no next row to protect");
        // LibreSpot exposes the request's Debug representation but keeps
        // its fields private. Check the actual outbound request's mode.
        let request = format!("{request:?}");
        assert!(request.contains("shuffle: true"));
        assert!(request.contains("repeat_track: true"));
    }

    fn context_song() -> MediaItem {
        let mut item = SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Title".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        item.metadata.insert(
            "spotify_context".into(),
            "spotify:album:1DFixLWuPkv3KT3TnV35m3".into(),
        );
        item
    }

    #[test]
    fn a_row_of_a_list_names_its_song_but_a_whole_album_does_not() {
        let item = context_song();
        let (_, names_song) = load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Off);
        assert!(names_song);
        let mut whole = context_song();
        whole
            .metadata
            .insert("spotify_collection".into(), true.into());
        let (_, names_song) = load_request(&whole, whole.id.0.clone(), 0, false, RepeatMode::Off);
        assert!(!names_song);
    }

    #[test]
    fn a_list_plays_in_the_order_its_rows_were_shown_in() {
        let context = "spotify:playlist:shown-rows-test";
        let mut item = context_song();
        item.metadata
            .insert("spotify_context".into(), context.into());
        let load = || load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Off).0;
        assert!(!format!("{:?}", load()).contains("ShownTrack"));
        let row = |uri: &str, uid: &str| crate::CatalogItem {
            kind: crate::ItemKind::Track,
            uri: uri.into(),
            name: String::new(),
            subtitle: String::new(),
            album: String::new(),
            album_uri: String::new(),
            artist_uri: String::new(),
            duration_ms: None,
            playable: true,
            explicit: false,
            uid: Some(uid.into()),
            saved: None,
            count: None,
            editable: false,
            format: String::new(),
            added: None,
            bpm: None,
            about_bpm: false,
        };
        crate::catalog::remember_shown_songs(context, &[row("b", "2"), row("a", "1")]);
        let request = format!("{:?}", load());
        let place = |uri: &str| request.find(&format!("uri: \"{uri}\"")).expect("a row");
        assert!(place("b") < place("a"), "{request}");
    }

    #[test]
    fn a_song_of_all_songs_continues_with_the_next_song_of_that_list() {
        let artist = "spotify:artist:all-songs-test";
        let song = |uri: &str| crate::CatalogItem {
            kind: crate::ItemKind::Track,
            uri: uri.into(),
            name: String::new(),
            subtitle: String::new(),
            album: String::new(),
            album_uri: String::new(),
            artist_uri: String::new(),
            duration_ms: None,
            playable: true,
            explicit: false,
            uid: None,
            saved: None,
            count: None,
            editable: false,
            format: String::new(),
            added: None,
            bpm: None,
            about_bpm: false,
        };
        let mut item = SpotifyTrack {
            uri: "spotify:track:second".into(),
            title: "Second".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        item.metadata
            .insert("spotify_artist_songs".into(), artist.into());
        // Not read in this run: the song plays alone.
        let (request, names_song) =
            load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Off);
        assert!(!names_song);
        assert!(request.playing_track.is_none());
        crate::catalog::remember_artist_songs(
            artist,
            vec![
                song("spotify:track:first"),
                song("spotify:track:second"),
                song("spotify:track:third"),
            ],
        );
        let (request, names_song) =
            load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Off);
        assert!(names_song);
        assert!(matches!(
            &request.playing_track,
            Some(PlayingTrack::Uri(uri)) if uri == "spotify:track:second"
        ));
        let described = format!("{request:?}");
        assert!(
            described.contains("spotify:track:first") && described.contains("spotify:track:third")
        );
        // A song of another list (a context) keeps that context.
        item.metadata.insert(
            "spotify_context".into(),
            "spotify:album:1DFixLWuPkv3KT3TnV35m3".into(),
        );
        let (request, _) = load_request(&item, item.id.0.clone(), 0, false, RepeatMode::Off);
        assert!(format!("{request:?}").contains("spotify:album:1DFixLWuPkv3KT3TnV35m3"));
    }

    #[tokio::test]
    async fn interrupted_track_reports_retryable_failure_without_unavailable_notice() {
        let shared = shared();
        let revision = shared.manual_selection(true);
        *shared.request_owner.lock().unwrap() = Some(Arc::new(move |_| Some(revision)));
        let uri =
            librespot_core::SpotifyUri::from_uri("spotify:track:6rqhFgbbKwnb9MLmUQDhG6").unwrap();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        for event in [
            PlayerEvent::PlayRequestIdChanged { play_request_id: 2 },
            PlayerEvent::Loading {
                play_request_id: 2,
                track_id: uri.clone(),
                position_ms: 0,
            },
            // A failed preload cannot stop the current song.
            PlayerEvent::LoadingFailed {
                play_request_id: 2,
                track_id: librespot_core::SpotifyUri::from_uri(
                    "spotify:track:72AZ3V52rs9NfgMNhALxln",
                )
                .unwrap(),
            },
            PlayerEvent::LoadingFailed {
                play_request_id: 2,
                track_id: uri.clone(),
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        assert!(shared.take_notice().is_none());
        {
            let events = shared.events.lock().unwrap();
            assert_eq!(
                events
                    .iter()
                    .filter(|event| matches!(event, PcmSourceEvent::Failed(_)))
                    .count(),
                1
            );
            assert!(events.contains(&PcmSourceEvent::Failed(
                "spotify_playback_interrupted".to_owned()
            )));
        }
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        for event in [
            // Replaying exactly the same URI is a fresh, valid request.
            PlayerEvent::PlayRequestIdChanged { play_request_id: 3 },
            PlayerEvent::Loading {
                play_request_id: 3,
                track_id: uri,
                position_ms: 0,
            },
            PlayerEvent::Playing {
                play_request_id: 3,
                track_id: librespot_core::SpotifyUri::from_uri(
                    "spotify:track:6rqhFgbbKwnb9MLmUQDhG6",
                )
                .unwrap(),
                position_ms: 0,
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        let events = shared.events.lock().unwrap();
        // Review 5, B2: a failure the player has not taken yet no longer
        // applies once a new song plays.
        assert!(
            !events
                .iter()
                .any(|event| matches!(event, PcmSourceEvent::Failed(_)))
        );
        assert!(
            events.contains(&PcmSourceEvent::Paused(false)),
            "replay can resume without restarting the app"
        );
    }

    /// Beta 16: a chosen song that cannot load is reported by the player;
    /// Connect stops on it, so no other song is announced as playing.
    #[tokio::test]
    async fn a_chosen_song_that_cannot_load_fails_the_player_instead_of_a_skip_notice() {
        let shared = shared();
        let revision = shared.manual_selection(true);
        *shared.request_owner.lock().unwrap() = Some(Arc::new(move |id| match id {
            1 => Some(0),
            2 | 3 => Some(revision),
            _ => None,
        }));
        let chosen =
            librespot_core::SpotifyUri::from_uri("spotify:track:6rqhFgbbKwnb9MLmUQDhG6").unwrap();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        for event in [
            PlayerEvent::PlayRequestIdChanged { play_request_id: 2 },
            PlayerEvent::Loading {
                play_request_id: 2,
                track_id: chosen.clone(),
                position_ms: 0,
            },
            PlayerEvent::Unavailable {
                play_request_id: 2,
                track_id: chosen,
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        assert!(shared.take_notice().is_none());
        assert_eq!(
            shared.events.lock().unwrap().pop_front(),
            Some(PcmSourceEvent::Failed("spotify_unplayable".to_owned()))
        );
    }

    #[tokio::test]
    async fn a_song_spotify_chose_after_the_chosen_one_still_announces_its_skip() {
        let shared = shared();
        let revision = shared.manual_selection(true);
        *shared.request_owner.lock().unwrap() = Some(Arc::new(move |id| match id {
            2 | 3 => Some(revision),
            _ => None,
        }));
        let chosen =
            librespot_core::SpotifyUri::from_uri("spotify:track:6rqhFgbbKwnb9MLmUQDhG6").unwrap();
        let next =
            librespot_core::SpotifyUri::from_uri("spotify:track:72AZ3V52rs9NfgMNhALxln").unwrap();
        let (sender, receiver) = tokio::sync::mpsc::unbounded_channel();
        // The chosen song was preloaded: it plays without a Loading event.
        for event in [
            PlayerEvent::PlayRequestIdChanged { play_request_id: 2 },
            PlayerEvent::Playing {
                play_request_id: 2,
                track_id: chosen,
                position_ms: 0,
            },
            PlayerEvent::PlayRequestIdChanged { play_request_id: 3 },
            PlayerEvent::Loading {
                play_request_id: 3,
                track_id: next.clone(),
                position_ms: 0,
            },
            PlayerEvent::Unavailable {
                play_request_id: 3,
                track_id: next.clone(),
            },
        ] {
            sender.send(event).unwrap();
        }
        drop(sender);
        SpotifyPlayback::listen(shared.clone(), receiver).await;
        let notices: Vec<_> = std::iter::from_fn(|| shared.take_notice()).collect();
        assert!(
            notices.iter().any(
                |notice| matches!(notice, PlaybackNotice::Unavailable { uri } if *uri == next.to_uri().unwrap())
            ),
            "{notices:?}"
        );
        assert!(
            !shared
                .events
                .lock()
                .unwrap()
                .iter()
                .any(|event| matches!(event, PcmSourceEvent::Failed(_)))
        );
    }
}
