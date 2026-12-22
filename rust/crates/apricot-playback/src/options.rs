//! How the player starts: output, cache, rates, repeat and transitions.

use std::path::PathBuf;

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct MpvCacheConfig {
    pub megabytes: u32,
}

impl MpvCacheConfig {
    #[must_use]
    pub fn normalized(self) -> Self {
        Self {
            megabytes: self.megabytes.clamp(128, 4_096),
        }
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum MpvVideoMode {
    Detached,
    Embedded(isize),
    /// libmpv draws through its render API into the
    /// [`crate::MpvRenderHost`] with this id (macOS).
    RenderApi(u64),
    AudioOnly,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum InitialPlaybackState {
    Playing,
    Paused,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RepeatMode {
    Off,
    One,
}

#[derive(Clone, Debug, PartialEq)]
pub struct MpvLaunchOptions {
    pub transitions: PlaybackTransitionOptions,
    pub executable: PathBuf,
    pub library: Option<PathBuf>,
    pub log_file: Option<PathBuf>,
    pub video_mode: MpvVideoMode,
    pub initial_volume: f64,
    pub volume_max: u16,
    pub initial_speed: f64,
    pub initial_pitch: f64,
    pub audio_pitch_correction: bool,
    pub initial_playback_state: InitialPlaybackState,
    pub initial_position_seconds: Option<f64>,
    pub repeat_mode: RepeatMode,
    pub gapless: bool,
    pub replay_gain: String,
    pub audio_device: Option<String>,
    pub audio_driver: Option<String>,
    pub cache: Option<MpvCacheConfig>,
    pub initial_audio_filter: Option<String>,
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct PlaybackTransitionOptions {
    /// Zero starts the next item without overlap.
    pub crossfade_seconds: f64,
    pub equal_power: bool,
    pub seek_fade_seconds: f64,
    pub pause_fade_seconds: f64,
    pub start_fade_seconds: f64,
    /// Volume falls over the last seconds of a file.
    pub end_fade_seconds: f64,
}

impl MpvLaunchOptions {
    pub fn new(executable: impl Into<PathBuf>) -> Self {
        Self {
            transitions: PlaybackTransitionOptions::default(),
            executable: executable.into(),
            library: None,
            log_file: None,
            video_mode: MpvVideoMode::Detached,
            initial_volume: 100.0,
            volume_max: 100,
            initial_speed: 1.0,
            initial_pitch: 1.0,
            audio_pitch_correction: true,
            initial_playback_state: InitialPlaybackState::Playing,
            initial_position_seconds: None,
            repeat_mode: RepeatMode::Off,
            gapless: true,
            replay_gain: "no".to_owned(),
            audio_device: None,
            audio_driver: None,
            cache: Some(MpvCacheConfig { megabytes: 512 }),
            initial_audio_filter: None,
        }
    }
}
