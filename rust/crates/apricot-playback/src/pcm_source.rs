//! External PCM sources played through libmpv (Spotify, `docs/SPOTIFY_PLAN.md` 8).
//!
//! The source owns decoding, seeking and the transport of its items; mpv only
//! plays the PCM through Apricot's own filters (EQ, speed, pitch, boost) and
//! output device. Every seek or new track opens a new stream generation, so
//! mpv never plays PCM of an old position.

use std::sync::{Arc, RwLock};

use apricot_core::MediaItem;

/// Fixed PCM layout of every generation: signed 16-bit little-endian stereo.
pub const PCM_RATE: u32 = 44_100;
pub const PCM_CHANNELS: u32 = 2;
/// mpv protocol of PCM generations, `apricot-pcm://<generation>`.
pub const PCM_PROTOCOL: &str = "apricot-pcm";

/// One generation of PCM: a blocking reader that ends (returns 0) when the
/// generation is closed. mpv reads it on its own thread and may cancel it
/// from another one, so the reader is shared.
pub trait PcmStream: Send + Sync {
    /// Blocks until data is available; `0` ends the stream.
    fn read(&self, buffer: &mut [u8]) -> usize;
    /// Unblocks a pending read; later reads return `0`.
    fn cancel(&self);
}

/// Something the engine reports back from the source.
#[derive(Clone, Debug, PartialEq)]
pub enum PcmSourceEvent {
    /// The source paused or resumed by itself (a remote device, Connect).
    Paused(bool),
    /// The item cannot be played; a short localized reason key or text.
    Failed(String),
    /// Gapless: the next track starts `at_ms` into the current generation's
    /// stream, at `base_ms` of that track, which is `duration_ms` long.
    Boundary {
        at_ms: u64,
        base_ms: u32,
        duration_ms: Option<u32>,
    },
}

/// A PCM generation mpv should load now, starting at `base_ms` of the item.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct PcmGeneration {
    pub id: u64,
    pub base_ms: u32,
    /// Length of the track when the generation starts a new one; a seek
    /// keeps the length it had.
    pub duration_ms: Option<u32>,
}

pub trait PcmSource: Send + Sync {
    /// Optional bounded decoder lookahead and unplayed-tail mixing. Sources
    /// that have no decoded PCM transition path leave this disabled.
    fn configure_crossfade(&self, _seconds: f64, _manual: bool, _equal_power: bool) {}
    /// Starts `item` at `position_ms`. When `attach` is true the source is
    /// already playing it (for example after a Connect transfer) and only the
    /// current generation is reused.
    ///
    /// # Errors
    ///
    /// Returns a short reason when the item cannot be started.
    fn start(
        &self,
        item: &MediaItem,
        position_ms: u32,
        paused: bool,
        attach: bool,
    ) -> Result<(), String>;
    /// The item is decoded to its end and only its last sound still plays,
    /// so the next item can start over it.
    fn ending(&self) -> bool {
        false
    }
    /// Keeps the stream of an ending item open: the item started next goes on
    /// in it from a [`PcmSourceEvent::Boundary`], over the last sound of this
    /// one. `false` when that sound is over or was cut off.
    fn continue_stream(&self) -> bool {
        false
    }
    fn set_paused(&self, paused: bool);
    fn seek(&self, position_ms: u32);
    fn stop(&self);
    /// `false` once the song the player shows is no longer loaded here: the
    /// connection was lost, Connect gave playback to another device, or the
    /// song could not load. A song that played to its end still counts.
    fn holds_song(&self) -> bool {
        true
    }
    /// The connection ended by itself: nobody logged out, changed the account
    /// or gave playback to another device.
    fn connection_lost(&self) -> bool {
        false
    }
    /// The song that played last, as an item that starts it again. The source
    /// of the next connection of the same account knows it too.
    fn resume_item(&self) -> Option<MediaItem> {
        None
    }
    /// Nothing was heard yet of the song in [`Self::resume_item`], which
    /// followed another one: it starts at its beginning.
    fn resumes_from_start(&self) -> bool {
        false
    }
    /// The next generation to load, once per generation.
    fn take_generation(&self) -> Option<PcmGeneration>;
    /// The reader of generation `id`; `None` when it is already replaced.
    fn open(&self, id: u64) -> Option<Arc<dyn PcmStream>>;
    fn poll_event(&self) -> Option<PcmSourceEvent>;
    /// Codec and bitrate for the format status (`F`).
    fn format(&self) -> (String, Option<f64>);
}

static SOURCE: RwLock<Option<Arc<dyn PcmSource>>> = RwLock::new(None);

/// Installs (or with `None` removes) the source behind `apricot-pcm://`.
pub fn set_pcm_source(source: Option<Arc<dyn PcmSource>>) {
    if let Ok(mut slot) = SOURCE.write() {
        *slot = source;
    }
}

#[must_use]
pub fn pcm_source() -> Option<Arc<dyn PcmSource>> {
    SOURCE.read().ok().and_then(|slot| slot.clone())
}

/// Whether `source` is the installed one.
#[must_use]
pub(crate) fn is_installed(source: &Arc<dyn PcmSource>) -> bool {
    pcm_source()
        .is_some_and(|installed| std::ptr::addr_eq(Arc::as_ptr(&installed), Arc::as_ptr(source)))
}

/// Items with this source play as PCM.
#[must_use]
pub fn is_pcm_item(item: &MediaItem) -> bool {
    item.source == apricot_core::MediaSource::Spotify
}

/// Per-file mpv options of a PCM generation.
#[must_use]
pub fn pcm_file_options() -> String {
    format!(
        "demuxer=rawaudio,demuxer-rawaudio-format=s16le,demuxer-rawaudio-rate={PCM_RATE},demuxer-rawaudio-channels={PCM_CHANNELS},cache=no,demuxer-readahead-secs=0.1"
    )
}
