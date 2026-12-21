//! Per-item navigation and spoken-word playback on both native players.
use std::time::{Duration, Instant};

use apricot_core::{MediaItem, MediaKind, MediaSource};
use serde::{Deserialize, Serialize};

use crate::{Application, PlaybackPhase};

pub const REWIND_KEY: &str = "resume_rewind_seconds_v1";
pub(crate) const TRIM_KEY: &str = "episode_trim_v1";

#[derive(Clone, Copy, Debug, Default, PartialEq, Deserialize, Serialize)]
pub struct EpisodeTrim {
    pub intro: f64,
    pub outro: f64,
}

impl EpisodeTrim {
    /// If the duration is unknown, defer the skip until the engine reports
    /// it. This keeps short trailers playable even with a long intro preset.
    pub(crate) fn intro_start(self, duration: Option<f64>) -> Option<f64> {
        (self.intro > 0.0 && self.fits(duration?)).then_some(self.intro)
    }

    fn fits(self, duration: f64) -> bool {
        (0.0..=3600.0).contains(&self.intro)
            && (0.0..=3600.0).contains(&self.outro)
            && duration.is_finite()
            && duration > self.intro + self.outro
    }
}

#[derive(Default, Debug)]
pub(crate) struct SpeechSession {
    pub(crate) trim: EpisodeTrim,
    check_intro: bool,
    outro_sent: bool,
    pause_start: Option<Instant>,
    undo: Option<f64>,
    last_step: Option<Instant>,
}

impl SpeechSession {
    pub(crate) fn start(&mut self, trim: EpisodeTrim, initial: Option<f64>) {
        self.trim = trim;
        self.check_intro = trim.intro > 0.0 && initial.is_none();
    }

    pub(crate) fn paused(&mut self, before: PlaybackPhase, paused: bool, now: Instant) {
        if paused && before == PlaybackPhase::Playing {
            self.pause_start = Some(now);
        } else if !paused {
            self.pause_start = None;
        }
    }

    fn resume(&mut self, now: Instant, position: f64, seconds: f64) -> Option<f64> {
        let start = self.pause_start.take()?;
        if now.saturating_duration_since(start) < Duration::from_secs(30) || seconds <= 0.0 {
            return None;
        }
        let target = (position - seconds).max(0.0);
        (target < position).then_some(target)
    }

    fn manual(&mut self, position: f64, step: bool, now: Instant) {
        // Auto-repeat is one gesture. Absolute jumps always start a new one.
        if !step
            || self
                .last_step
                .is_none_or(|last| now.saturating_duration_since(last) > Duration::from_millis(650))
        {
            self.undo = Some(position);
        }
        self.last_step = step.then_some(now);
        self.pause_start = None;
        self.check_intro = false;
    }

    fn trim_target(&mut self, position: f64, duration: f64) -> Option<f64> {
        if !self.trim.fits(duration) {
            return None;
        }
        if std::mem::take(&mut self.check_intro) && position < self.trim.intro {
            return Some(self.trim.intro);
        }
        let boundary = duration - self.trim.outro;
        if position < boundary {
            self.outro_sent = false;
        } else if self.trim.outro > 0.0 && !self.outro_sent && position < duration {
            // Seeking to EOF lets mpv deliver its usual end event, preserving
            // played state, automatic next and end-of-item sleep timers.
            self.outro_sent = true;
            return Some(duration);
        }
        None
    }
}

impl Application {
    pub fn playing_feed_index(&self) -> Option<usize> {
        let item = self.player_session().current_item()?;
        if item.source != MediaSource::Podcast {
            return None;
        }
        self.rss_episode_location(item).map(|(index, _)| index)
    }

    pub(crate) fn episode_trim(&self, item: &MediaItem) -> EpisodeTrim {
        if item.source != MediaSource::Podcast {
            return EpisodeTrim::default();
        }
        self.rss_episode_location(item)
            .and_then(|(index, _)| self.rss_feeds().get(index))
            .and_then(|feed| feed.metadata.get(TRIM_KEY))
            .and_then(|value| serde_json::from_value(value.clone()).ok())
            .unwrap_or_default()
    }

    pub fn current_episode_trim(&self) -> EpisodeTrim {
        self.player_session().speech.trim
    }

    pub fn episode_trim_target(&mut self) -> Option<f64> {
        let player = self.player_session();
        if player.phase() != PlaybackPhase::Playing
            || self.playback_features().ranges.active.is_some()
        {
            return None;
        }
        let duration = player.duration_seconds()?;
        let position = player.position_seconds();
        self.speech_mut().trim_target(position, duration)
    }

    pub fn remember_seek(&mut self, step: bool) {
        let player = self.player_session();
        if !matches!(
            player.phase(),
            PlaybackPhase::Playing | PlaybackPhase::Paused
        ) || player
            .current_item()
            .is_none_or(|item| item.kind == MediaKind::LiveStream)
        {
            return;
        }
        let position = player.position_seconds();
        self.speech_mut().manual(position, step, Instant::now());
        self.playback_features_mut().note_manual_seek();
    }

    pub fn undo_seek(&mut self) -> Option<f64> {
        let target = self.speech_mut().undo.take()?;
        self.speech_mut().last_step = None;
        self.speech_mut().pause_start = None;
        let features = self.playback_features_mut();
        features.note_manual_seek();
        if features
            .ranges
            .active
            .is_some_and(|range| target < range.start || target >= range.end)
        {
            features.ranges.active = None;
            features.ranges.repeat = false;
        }
        Some(target)
    }

    pub fn rewind_seconds(&self) -> f64 {
        self.settings()
            .preserved
            .get(REWIND_KEY)
            .and_then(serde_json::Value::as_f64)
            .filter(|value| (0.0..=60.0).contains(value))
            .unwrap_or_default()
    }

    /// Only explicit Play after a pause triggers this. A preview restoring
    /// the transport, a seek while paused or a new track must not rewind.
    pub fn explicit_resume_target(&mut self) -> Option<f64> {
        let player = self.player_session();
        if player.current_item()?.kind == MediaKind::LiveStream {
            return None;
        }
        let position = player.position_seconds();
        let seconds = self.rewind_seconds();
        let target = self
            .speech_mut()
            .resume(Instant::now(), position, seconds)?;
        let target = self.playback_features().ranges.constrain(target);
        Some(crate::playback_features::segment_target(self, target).unwrap_or(target))
    }

    pub fn listening_seconds(&self, media_seconds: f64) -> f64 {
        let rate = self
            .player_session()
            .audio()
            .map_or(1.0, |audio| audio.speed);
        media_seconds.max(0.0)
            / if rate.is_finite() && rate > 0.0 {
                rate
            } else {
                1.0
            }
    }

    pub fn remaining_seconds(&self, elapsed: f64, duration: f64) -> f64 {
        let trim = self.current_episode_trim();
        let skip = if trim.fits(duration) && crate::playback_features::chapter_span(self).is_none()
        {
            trim.outro
        } else {
            0.0
        };
        self.listening_seconds(duration - elapsed - skip)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn short_episodes_explicit_starts_and_repeat_are_safe() {
        let mut state = SpeechSession::default();
        let trim = EpisodeTrim {
            intro: 12.0,
            outro: 24.0,
        };
        assert_eq!(trim.intro_start(None), None);
        assert_eq!(trim.intro_start(Some(15.0)), None);
        assert_eq!(trim.intro_start(Some(120.0)), Some(12.0));
        state.start(trim, None);
        assert_eq!(state.trim_target(0.0, 35.0), None);
        assert_eq!(state.trim_target(0.1, 200.0), Some(12.0));
        assert_eq!(state.trim_target(0.2, 200.0), None);
        assert_eq!(state.trim_target(176.1, 200.0), Some(200.0));
        assert_eq!(state.trim_target(176.2, 200.0), None);
        assert_eq!(state.trim_target(120.0, 200.0), None);
        assert_eq!(state.trim_target(180.0, 200.0), Some(200.0));
        state.start(trim, Some(2.0));
        assert_eq!(state.trim_target(2.0, 200.0), None);
    }

    #[test]
    fn rewind_is_bounded_and_cancelled_by_a_manual_seek() {
        let now = Instant::now();
        let mut state = SpeechSession::default();
        let later = now + Duration::from_secs(31);
        state.paused(PlaybackPhase::Playing, true, now);
        assert_eq!(state.resume(now, 3.0, 5.0), None);
        state.paused(PlaybackPhase::Playing, true, now);
        assert_eq!(state.resume(later, 3.0, 5.0), Some(0.0));
        state.paused(PlaybackPhase::Playing, true, now);
        state.manual(20.0, false, now);
        assert_eq!(state.resume(later, 30.0, 5.0), None);
    }

    #[test]
    fn held_steps_are_one_seek_but_new_jumps_are_distinct() {
        let now = Instant::now();
        let mut state = SpeechSession::default();
        state.manual(130.0, true, now);
        state.manual(140.0, true, now + Duration::from_millis(150));
        assert_eq!(state.undo, Some(130.0));
        state.manual(150.0, false, now + Duration::from_millis(300));
        assert_eq!(state.undo, Some(150.0));
    }
}
