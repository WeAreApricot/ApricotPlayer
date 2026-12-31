//! Tempo estimation from decoded PCM, a line-by-line port of Python
//! `apricot/media/tempo.py`.
//!
//! Python's `round` rounds halves to even, so every `round` below is
//! `round_ties_even`. Sums run left to right like Python 3.11 `sum`.

use std::collections::BTreeMap;

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct TempoEstimate {
    pub bpm: f64,
    pub confidence: f64,
    pub supporting_segments: usize,
}

/// Python `sample_rate` default of the tempo analysis.
pub const TEMPO_SAMPLE_RATE: usize = 11_025;
const FRAME_SIZE: usize = 256;
const HOP_SIZE: usize = 128;

#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)]
fn python_round(value: f64) -> i64 {
    value.round_ties_even() as i64
}

#[allow(clippy::cast_precision_loss)]
fn percentile(values: &[f64], fraction: f64) -> f64 {
    if values.is_empty() {
        return 0.0;
    }
    let mut ordered = values.to_vec();
    ordered.sort_by(f64::total_cmp);
    let last = ordered.len() - 1;
    let index = python_round(last as f64 * fraction).clamp(0, i64::try_from(last).unwrap_or(0));
    ordered[usize::try_from(index).unwrap_or(0)]
}

/// Python `statistics.median`.
fn median(values: &[f64]) -> f64 {
    let mut ordered = values.to_vec();
    ordered.sort_by(f64::total_cmp);
    let middle = ordered.len() / 2;
    if ordered.len() % 2 == 1 {
        ordered[middle]
    } else {
        f64::midpoint(ordered[middle - 1], ordered[middle])
    }
}

fn onset_flux(energies: &[f64]) -> Vec<f64> {
    if energies.len() < 3 {
        return Vec::new();
    }
    let mut flux = vec![0.0, 0.0];
    for index in 2..energies.len() {
        let reference = f64::midpoint(energies[index - 1], energies[index - 2]);
        flux.push((energies[index] - reference).max(0.0));
    }
    let floor = median(&flux);
    let absolute_strength = percentile(&flux, 0.99) - floor;
    if absolute_strength < 0.025 {
        return vec![0.0; flux.len()];
    }
    let scale = 1e-7_f64
        .max(percentile(&flux, 0.90) - floor)
        .max(absolute_strength * 0.35);
    let normalized: Vec<f64> = flux
        .iter()
        .map(|value| ((value - floor) / scale).max(0.0))
        .collect();
    let last = normalized.len() - 1;
    let mut smoothed = Vec::with_capacity(normalized.len());
    smoothed.push(normalized[0]);
    for index in 1..last {
        smoothed.push(
            normalized[index - 1] * 0.2 + normalized[index] * 0.6 + normalized[index + 1] * 0.2,
        );
    }
    smoothed.push(normalized[last]);
    smoothed
}

/// Python `onset_envelope_from_pcm16_stereo`: interleaved little-endian
/// 16-bit stereo, the left channel full band and the right channel low band.
#[allow(clippy::cast_precision_loss)]
pub fn onset_envelope_from_pcm16_stereo(pcm: &[u8], sample_rate: usize) -> (Vec<f64>, f64) {
    let frame_rate = sample_rate as f64 / HOP_SIZE as f64;
    let samples: Vec<i32> = pcm
        .as_chunks::<2>()
        .0
        .iter()
        .map(|pair| i32::from(i16::from_le_bytes([pair[0], pair[1]])))
        .collect();
    let channel_samples = samples.len() / 2;
    if channel_samples < sample_rate * 6 {
        return (Vec::new(), frame_rate);
    }
    let mut full_energy = Vec::new();
    let mut low_energy = Vec::new();
    let last_start = channel_samples - FRAME_SIZE;
    for start in (0..=last_start).step_by(HOP_SIZE) {
        let mut full_sum: i64 = 0;
        let mut low_sum: i64 = 0;
        let interleaved = start * 2;
        for offset in 0..FRAME_SIZE {
            full_sum += i64::from(samples[interleaved + offset * 2].abs());
            low_sum += i64::from(samples[interleaved + offset * 2 + 1].abs());
        }
        full_energy.push((full_sum as f64 / FRAME_SIZE as f64).ln_1p());
        low_energy.push((low_sum as f64 / FRAME_SIZE as f64).ln_1p());
    }
    let full_flux = onset_flux(&full_energy);
    let low_flux = onset_flux(&low_energy);
    let envelope = full_flux
        .iter()
        .zip(&low_flux)
        .map(|(&full, &low)| (full * 0.65).max(low * 0.85) + full.min(low) * 0.15)
        .collect();
    (envelope, frame_rate)
}

#[allow(clippy::cast_precision_loss)]
fn autocorrelation_scores(envelope: &[f64], frame_rate: f64) -> (BTreeMap<i64, f64>, i64, i64) {
    let minimum_lag = python_round(frame_rate * 60.0 / 220.0).max(2);
    let maximum_lag = i64::try_from(envelope.len() / 3)
        .unwrap_or(i64::MAX)
        .min(python_round(frame_rate * 60.0 / 45.0));
    let mut scores = BTreeMap::new();
    if maximum_lag <= minimum_lag {
        return (scores, minimum_lag, maximum_lag);
    }
    let mean = envelope.iter().sum::<f64>() / envelope.len() as f64;
    let centered: Vec<f64> = envelope.iter().map(|value| value - mean).collect();
    for lag in minimum_lag..=maximum_lag {
        let lag_index = usize::try_from(lag).unwrap_or(0);
        let left = &centered[..centered.len() - lag_index];
        let right = &centered[lag_index..];
        let numerator: f64 = left.iter().zip(right).map(|(a, b)| a * b).sum();
        let left_energy: f64 = left.iter().map(|value| value * value).sum();
        let right_energy: f64 = right.iter().map(|value| value * value).sum();
        let denominator = (left_energy * right_energy).sqrt();
        scores.insert(
            lag,
            if denominator > 1e-12 {
                numerator / denominator
            } else {
                0.0
            },
        );
    }
    (scores, minimum_lag, maximum_lag)
}

fn score_near(scores: &BTreeMap<i64, f64>, center: i64) -> f64 {
    [-1, 0, 1]
        .iter()
        .map(|offset| scores.get(&(center + offset)).copied().unwrap_or(0.0))
        .fold(0.0, f64::max)
}

#[allow(clippy::cast_precision_loss)]
fn tempo_candidate(envelope: &[f64], frame_rate: f64) -> Option<(f64, f64, f64)> {
    if (envelope.len() as f64) < (python_round(frame_rate * 6.0) as f64) {
        return None;
    }
    let (scores, minimum_lag, maximum_lag) = autocorrelation_scores(envelope, frame_rate);
    if scores.is_empty() {
        return None;
    }
    let mut ranked: Vec<(f64, i64)> = Vec::with_capacity(scores.len());
    for (&lag, &correlation) in &scores {
        let bpm = frame_rate * 60.0 / lag as f64;
        let slower_harmonic = if lag * 2 <= maximum_lag {
            score_near(&scores, lag * 2)
        } else {
            0.0
        };
        let half_lag = python_round(lag as f64 * 0.5);
        let faster_harmonic = if half_lag >= minimum_lag {
            score_near(&scores, half_lag)
        } else {
            0.0
        };
        let prior = (-0.5 * ((bpm / 120.0).max(1e-6).log2() / 1.25).powi(2)).exp();
        ranked.push((
            correlation + slower_harmonic * 0.28 + faster_harmonic * 0.03 + prior * 0.015,
            lag,
        ));
    }
    // Python `ranked.sort(reverse=True)`: highest score, then the larger lag.
    ranked.sort_by(|left, right| {
        right
            .0
            .total_cmp(&left.0)
            .then_with(|| right.1.cmp(&left.1))
    });
    let mut lag = ranked[0].1;
    let half = python_round(lag as f64 * 0.5);
    let faster_lags: Vec<i64> = [half - 1, half, half + 1]
        .into_iter()
        .filter(|candidate| scores.contains_key(candidate))
        .collect();
    // Python `max(..., key=...)` keeps the first of equal scores.
    let faster_lag = faster_lags
        .iter()
        .copied()
        .fold(None, |best: Option<i64>, candidate| match best {
            Some(best) if scores[&best] >= scores[&candidate] => Some(best),
            _ => Some(candidate),
        });
    if let Some(faster_lag) = faster_lag
        && scores[&faster_lag] >= scores[&lag] * 0.90
    {
        lag = faster_lag;
    }
    let correlation = scores[&lag];
    let neighboring: Vec<f64> = scores
        .iter()
        .filter(|(candidate, _)| (*candidate - lag).abs() > 2)
        .map(|(_, value)| *value)
        .collect();
    let contrast = correlation
        - if neighboring.is_empty() {
            0.0
        } else {
            median(&neighboring)
        };
    let previous_score = scores.get(&(lag - 1)).copied().unwrap_or(correlation);
    let next_score = scores.get(&(lag + 1)).copied().unwrap_or(correlation);
    let curvature = previous_score - 2.0 * correlation + next_score;
    let offset = if curvature.abs() < 1e-9 {
        0.0
    } else {
        0.5 * (previous_score - next_score) / curvature
    };
    let refined_lag = lag as f64 + offset.clamp(-0.5, 0.5);
    Some((frame_rate * 60.0 / refined_lag, correlation, contrast))
}

fn harmonic_distance(first: f64, second: f64) -> f64 {
    [0.5, 1.0, 2.0]
        .iter()
        .map(|multiplier| {
            let adjusted = second * multiplier;
            (first - adjusted).abs() / first.max(adjusted).max(1e-9)
        })
        .fold(f64::INFINITY, f64::min)
}

/// Python `estimate_tempo_from_envelope`.
#[allow(
    clippy::cast_precision_loss,
    clippy::cast_possible_truncation,
    clippy::cast_sign_loss
)]
pub fn estimate_tempo_from_envelope(envelope: &[f64], frame_rate: f64) -> Option<TempoEstimate> {
    if envelope.is_empty() || percentile(envelope, 0.95) < 0.08 {
        return None;
    }
    let (bpm, correlation, contrast) = tempo_candidate(envelope, frame_rate)?;
    if correlation < 0.105 || contrast < 0.035 {
        return None;
    }
    let segment_frames = usize::try_from(python_round(frame_rate * 14.0).max(1)).unwrap_or(1);
    let minimum_segment = python_round(frame_rate * 8.0);
    let segments: Vec<(f64, f64, f64)> = envelope
        .chunks(segment_frames)
        .filter(|segment| i64::try_from(segment.len()).unwrap_or(i64::MAX) >= minimum_segment)
        .filter_map(|segment| tempo_candidate(segment, frame_rate))
        .filter(|candidate| candidate.1 >= 0.075 && candidate.2 >= 0.02)
        .collect();
    let duration = envelope.len() as f64 / frame_rate;
    let supporting = segments
        .iter()
        .filter(|(segment_bpm, _, _)| harmonic_distance(bpm, *segment_bpm) <= 0.055)
        .count();
    if duration >= 24.0
        && (supporting < 2 || (supporting as f64) < (segments.len() as f64 * 0.5).ceil())
    {
        return None;
    }
    if duration < 24.0 && correlation < 0.16 {
        return None;
    }
    let stability = supporting as f64 / segments.len().max(1) as f64;
    let confidence = ((correlation / 0.42).max(0.0) * 0.45
        + (contrast / 0.24).max(0.0) * 0.25
        + stability * 0.30)
        .min(1.0);
    if confidence < 0.42 {
        return None;
    }
    Some(TempoEstimate {
        bpm,
        confidence,
        supporting_segments: supporting,
    })
}

/// Python `estimate_tempo_from_pcm16_stereo`.
pub fn estimate_tempo_from_pcm16_stereo(pcm: &[u8], sample_rate: usize) -> Option<TempoEstimate> {
    let (envelope, frame_rate) = onset_envelope_from_pcm16_stereo(pcm, sample_rate);
    estimate_tempo_from_envelope(&envelope, frame_rate)
}

/// How many sections of a song are measured on their own.
pub const TEMPO_SECTIONS: usize = 3;
/// The tempo of each section; `None` where it is not clear.
pub type SectionTempos = [Option<f64>; TEMPO_SECTIONS];
/// The shortest section, in seconds. Sections of short audio overlap.
const SECTION_SECONDS: usize = 8;

/// The tempos of sections spread evenly over the audio, each measured on its
/// own, so one break or one wrong multiple does not decide for the song.
#[must_use]
pub fn section_tempos_from_pcm16_stereo(pcm: &[u8], sample_rate: usize) -> SectionTempos {
    let frames = pcm.len() / 4;
    let length = (frames / TEMPO_SECTIONS)
        .max(sample_rate * SECTION_SECONDS)
        .min(frames);
    std::array::from_fn(|section| {
        let start = (frames - length) * section / (TEMPO_SECTIONS - 1);
        section_tempo_from_pcm16_stereo(&pcm[start * 4..(start + length) * 4], sample_rate)
    })
}

/// The tempo of one section; `None` when it is not clear.
#[must_use]
pub fn section_tempo_from_pcm16_stereo(pcm: &[u8], sample_rate: usize) -> Option<f64> {
    let (envelope, frame_rate) = onset_envelope_from_pcm16_stereo(pcm, sample_rate);
    if envelope.is_empty() || percentile(&envelope, 0.95) < 0.08 {
        return None;
    }
    tempo_candidate(&envelope, frame_rate)
        .filter(|(_, correlation, contrast)| *correlation >= 0.12 && *contrast >= 0.035)
        .map(|(bpm, _, _)| bpm)
}

/// How far two measurements of the same tempo may be apart.
const SAME_TEMPO: f64 = 0.04;

fn same_tempo(a: f64, b: f64) -> bool {
    (a - b).abs() <= a.max(b) * SAME_TEMPO
}

/// Slower measurements are doubted. Of 13,875 songs, measured at half the
/// tempo Spotify names were 30 % of those named 90 to 99, falling to 3 % of
/// those named 150 to 159. From 170 the share rises again, because there the
/// named tempo is often twice the true one.
const DOUBTFUL_TEMPO: f64 = 70.0;
/// Below this, one of 831 songs had the tempo its source names.
const UNLIKELY_TEMPO: f64 = 60.0;

/// What the measured tempo of a section most likely means. A section often
/// hears only every second or fourth beat of a song; `named` shows it. `None`
/// when it is too slow to be true and `named` does not explain it.
#[must_use]
pub fn likely_tempo(measured: f64, named: Option<f64>) -> Option<f64> {
    if measured >= DOUBTFUL_TEMPO {
        return Some(measured);
    }
    let Some(named) = named else {
        let halved = measured < UNLIKELY_TEMPO;
        return Some(if halved { measured * 2.0 } else { measured });
    };
    let is_named = |times: f64| same_tempo(measured * times, named);
    if is_named(1.0) {
        Some(measured)
    } else if is_named(2.0) || is_named(4.0) {
        Some(measured * 2.0)
    } else {
        // Three named beats to one are a slow song in triplets.
        let triplets = measured >= 50.0 && is_named(3.0);
        (measured >= UNLIKELY_TEMPO || triplets).then_some(measured)
    }
}

fn likely_tempos(sections: &SectionTempos, named: Option<f64>) -> impl Iterator<Item = f64> {
    sections
        .iter()
        .flatten()
        .filter_map(move |tempo| likely_tempo(*tempo, named))
}

/// The one tempo of a song: what two of its sections agree on, or else one
/// section with `named`, the tempo its source names. `None` when nothing
/// agrees, because each of them alone is often a multiple of the true one.
#[must_use]
pub fn agreed_tempo(sections: &SectionTempos, named: Option<f64>) -> Option<f64> {
    let measured: Vec<f64> = likely_tempos(sections, named).collect();
    let pairs = measured
        .iter()
        .enumerate()
        .flat_map(|(at, a)| measured[at + 1..].iter().map(move |b| (*a, *b)));
    let closest = pairs
        .filter(|(a, b)| same_tempo(*a, *b))
        .min_by(|(a, b), (c, d)| (a - b).abs().total_cmp(&(c - d).abs()));
    if let Some((a, b)) = closest {
        return Some(f64::midpoint(a, b));
    }
    measured
        .into_iter()
        .find(|tempo| named.is_some_and(|named| same_tempo(*tempo, named)))
}

/// The tempo a song has in a list sorted by tempo.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct SongTempo {
    pub bpm: f64,
    /// Only its source names it, so it can be a multiple of the true one.
    pub about: bool,
}

impl SongTempo {
    /// A tempo that was measured or chosen by the user.
    #[must_use]
    pub const fn sure(bpm: f64) -> Self {
        Self { bpm, about: false }
    }
}

/// What `sections` agree on, or else about `named`: a song that cannot be
/// measured clearly still gets a place among the others.
#[must_use]
pub fn sorting_tempo(sections: Option<&SectionTempos>, named: Option<f64>) -> Option<SongTempo> {
    sections
        .and_then(|sections| agreed_tempo(sections, named))
        .map(SongTempo::sure)
        .or_else(|| named.map(|bpm| SongTempo { bpm, about: true }))
}

/// The tempos a song can have when the one it has is wrong.
const POSSIBLE_TEMPO: std::ops::RangeInclusive<f64> = 40.0..=250.0;

/// Another tempo for a song when `now` is wrong: what the other sections
/// measured, what its source names, then twice and half the tempo. Asking
/// again goes on to the next one and at last back to the first.
#[must_use]
pub fn other_tempo(sections: &SectionTempos, named: Option<f64>, now: Option<f64>) -> Option<f64> {
    let mut tempos: Vec<f64> = Vec::new();
    let mut add = |tempo: f64| {
        if !tempos.iter().any(|known| same_tempo(*known, tempo)) {
            tempos.push(tempo);
        }
    };
    agreed_tempo(sections, named)
        .into_iter()
        .chain(likely_tempos(sections, named))
        .chain(named)
        .for_each(&mut add);
    if tempos.is_empty() {
        tempos.extend(now);
    }
    let first = *tempos.first()?;
    // A slow tempo is more often half of the true one, a fast one twice it.
    let multiples = if first < 110.0 {
        [first * 2.0, first / 2.0]
    } else {
        [first / 2.0, first * 2.0]
    };
    for tempo in multiples {
        if POSSIBLE_TEMPO.contains(&tempo) && !tempos.iter().any(|known| same_tempo(*known, tempo))
        {
            tempos.push(tempo);
        }
    }
    let Some(now) = now else {
        return Some(first);
    };
    let next = tempos
        .iter()
        .position(|tempo| same_tempo(*tempo, now))
        .map_or(0, |place| (place + 1) % tempos.len());
    Some(tempos[next]).filter(|tempo| !same_tempo(*tempo, now))
}

#[cfg(test)]
mod tests {
    use super::{
        SongTempo, TEMPO_SAMPLE_RATE, agreed_tempo, estimate_tempo_from_pcm16_stereo, other_tempo,
        section_tempos_from_pcm16_stereo, sorting_tempo,
    };

    /// A click track: short full-band bursts on every beat, with a matching
    /// low-band burst in the right channel, like the decoder filter output.
    #[allow(
        clippy::cast_precision_loss,
        clippy::cast_possible_truncation,
        clippy::cast_sign_loss
    )]
    fn click_track(bpm: f64, seconds: f64) -> Vec<u8> {
        let rate = TEMPO_SAMPLE_RATE as f64;
        let total = (rate * seconds) as usize;
        let beat = rate * 60.0 / bpm;
        let mut pcm = Vec::with_capacity(total * 4);
        for index in 0..total {
            let phase = (index as f64) % beat;
            let value: i16 = if phase < 220.0 {
                let decay = 1.0 - phase / 220.0;
                let wave = if (index / 6) % 2 == 0 { 1.0 } else { -1.0 };
                (wave * decay * 20_000.0) as i16
            } else {
                0
            };
            pcm.extend_from_slice(&value.to_le_bytes());
            pcm.extend_from_slice(&value.to_le_bytes());
        }
        pcm
    }

    #[test]
    fn click_tracks_report_their_tempo() {
        for bpm in [90.0, 120.0, 128.0, 140.0] {
            let estimate = estimate_tempo_from_pcm16_stereo(&click_track(bpm, 40.0), 11_025)
                .expect("tempo estimate");
            assert!(
                (estimate.bpm - bpm).abs() < 1.5,
                "expected {bpm}, got {}",
                estimate.bpm
            );
            assert!(estimate.confidence >= 0.42);
        }
    }

    #[test]
    fn each_section_has_its_own_tempo() {
        let mut pcm = click_track(180.0, 20.0);
        pcm.extend(vec![0; TEMPO_SAMPLE_RATE * 4 * 10]);
        let [first, second, last] = section_tempos_from_pcm16_stereo(&pcm, TEMPO_SAMPLE_RATE);
        for tempo in [first, second] {
            let tempo = tempo.expect("tempo of the section");
            assert!((tempo - 180.0).abs() < 2.0, "got {tempo}");
        }
        assert_eq!(last, None, "silence");
        // Sections of a short preview overlap; much shorter audio has none.
        let short = section_tempos_from_pcm16_stereo(&click_track(150.0, 15.0), 11_025);
        assert!(short.iter().all(Option::is_some), "{short:?}");
        assert_eq!(
            section_tempos_from_pcm16_stereo(&click_track(150.0, 3.0), 11_025),
            [None; 3]
        );
        assert_eq!(section_tempos_from_pcm16_stereo(&[], 11_025), [None; 3]);
    }

    #[test]
    fn silence_and_short_audio_have_no_tempo() {
        assert!(estimate_tempo_from_pcm16_stereo(&vec![0; 11_025 * 4 * 30], 11_025).is_none());
        assert!(estimate_tempo_from_pcm16_stereo(&click_track(120.0, 5.0), 11_025).is_none());
    }

    /// Sections of real songs, with the tempo Spotify names.
    #[test]
    fn a_song_has_the_tempo_two_measurements_agree_on() {
        let tempo =
            |a, b, c, named| agreed_tempo(&[Some(a), Some(b), Some(c)], named).map(f64::round);
        assert_eq!(tempo(87.0, 174.0, 174.4, Some(87.0)), Some(174.0));
        assert_eq!(tempo(119.0, 140.0, 155.0, Some(155.0)), Some(155.0));
        assert_eq!(tempo(103.0, 140.0, 61.0, Some(155.0)), None);
        assert_eq!(agreed_tempo(&[None, Some(125.0), None], None), None);
        // Without agreement or a preview the named one counts, but not as sure.
        let about = |bpm| Some(SongTempo { bpm, about: true });
        let unclear = [Some(103.0), Some(140.0), Some(61.0)];
        assert_eq!(sorting_tempo(Some(&unclear), Some(155.0)), about(155.0));
        assert_eq!(sorting_tempo(None, Some(155.0)), about(155.0));
        assert_eq!(sorting_tempo(Some(&unclear), None), None);
        assert_eq!(
            sorting_tempo(Some(&[Some(100.0); 3]), Some(200.0)),
            Some(SongTempo::sure(100.0))
        );
    }

    /// 2.3 beta 10: many songs of about 90 BPM were in a list at 45.
    #[test]
    fn a_song_measured_at_every_second_beat_has_its_whole_tempo() {
        let tempo = |a, b, c, named| {
            sorting_tempo(Some(&[Some(a), Some(b), Some(c)]), named)
                .map(|tempo| (tempo.bpm.round(), tempo.about))
        };
        assert_eq!(tempo(44.7, 44.7, 44.7, Some(90.0)), Some((89.0, false)));
        assert_eq!(tempo(90.1, 44.7, 80.0, Some(90.1)), Some((90.0, false)));
        assert_eq!(tempo(65.0, 65.0, 65.0, Some(130.0)), Some((130.0, false)));
        // Spotify can name twice the true tempo: 180 is not taken for 45.
        assert_eq!(tempo(45.0, 45.0, 45.0, Some(180.0)), Some((90.0, false)));
        assert_eq!(tempo(87.0, 87.0, 87.0, Some(174.0)), Some((87.0, false)));
        // Slow songs stay slow when that is likely.
        assert_eq!(tempo(65.0, 65.0, 65.0, Some(65.0)), Some((65.0, false)));
        assert_eq!(tempo(55.0, 55.0, 55.0, Some(165.0)), Some((55.0, false)));
        // Too slow and not explained: about what the source names.
        assert_eq!(tempo(45.0, 45.0, 45.0, Some(120.0)), Some((120.0, true)));
        assert_eq!(tempo(50.0, 50.0, 50.0, None), Some((100.0, false)));
        // The slow tempo can still be chosen.
        let halves = [Some(45.0); 3];
        let next = |now| other_tempo(&halves, Some(90.0), Some(now));
        assert_eq!((next(90.0), next(180.0)), (Some(180.0), Some(45.0)));
    }

    #[test]
    fn a_wrong_tempo_gives_way_to_the_measurement_that_was_alone() {
        let sections = [Some(87.0), Some(174.0), Some(174.4)];
        assert_eq!(other_tempo(&sections, None, Some(174.0)), Some(87.0));
        // Asked again, the first one comes back.
        let first = other_tempo(&sections, None, Some(87.0)).unwrap();
        assert!((first - 174.2).abs() < 0.01);
        // When all sections agree, the source and the multiples follow.
        let same = [Some(100.0); 3];
        let mut now = Some(100.0);
        let mut heard = Vec::new();
        for _ in 0..4 {
            now = other_tempo(&same, Some(133.0), now);
            heard.extend(now);
        }
        assert_eq!(heard, [133.0, 200.0, 50.0, 100.0]);
        // A song without a clear tempo gets one if anything was measured.
        let unclear = [Some(103.0), Some(140.0), Some(61.0)];
        assert_eq!(other_tempo(&unclear, None, None), Some(103.0));
        assert_eq!(other_tempo(&[None; 3], None, None), None);
    }
}
