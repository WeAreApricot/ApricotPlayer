//! Listening lists use durable item locations, never the temporary stream address.
use crate::Application;
use apricot_core::{MediaItem, MediaKind, MediaSource, SongOrder, SpotifyEntityKind, SpotifyRef};
use apricot_storage::{MediaListFile, read_json, write_json_atomic};
use rand::seq::SliceRandom;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{
    collections::{BTreeMap, HashSet},
    path::{Path, PathBuf},
};

const DAY: f64 = 86400.0;

/// A path without the verbatim prefix folder scans give it, so a file is the
/// same item however it was found. Anything else stays as it is.
#[must_use]
pub fn plain_location(location: &str) -> String {
    location.strip_prefix(r"\\?\UNC\").map_or_else(
        || {
            location
                .strip_prefix(r"\\?\")
                .unwrap_or(location)
                .to_owned()
        },
        |share| format!(r"\\{share}"),
    )
}

fn segment(item: &MediaItem) -> Option<&Value> {
    item.metadata.get("apricot_segment_start")
}

/// What makes an item of these lists the same one. The tracks of a CUE sheet
/// share a file and differ by their start.
#[must_use]
pub fn identity(item: &MediaItem) -> Option<String> {
    let location = plain_location(&item.copy_location()?);
    Some(match segment(item) {
        Some(start) => format!("{location}#{start}"),
        None => location,
    })
}

/// The URI of a Spotify song, wherever the item was saved.
#[must_use]
pub fn song_uri(item: &MediaItem) -> Option<String> {
    if item.source != MediaSource::Spotify {
        return None;
    }
    SpotifyRef::parse(&item.id.0)
        .or_else(|| SpotifyRef::parse(&item.copy_location()?))
        .filter(|reference| reference.kind == SpotifyEntityKind::Track)
        .map(|reference| reference.to_uri())
}

/// What a tempo chosen for `item` is kept under.
#[must_use]
pub fn tempo_key(item: &MediaItem) -> Option<String> {
    song_uri(item).or_else(|| identity(item))
}

fn same_item(a: &MediaItem, b: &MediaItem) -> bool {
    identity(a) == identity(b)
        || (segment(a).is_none()
            && segment(b).is_none()
            && a.stable_identity() == b.stable_identity())
}

fn event(item: &MediaItem, prefix: &str) -> Option<f64> {
    let v = item.metadata.get(if prefix == "played" {
        "apricot_last_play"
    } else {
        "apricot_download"
    });
    v.or_else(|| {
        item.metadata
            .get("action")?
            .as_str()?
            .starts_with(prefix)
            .then(|| item.metadata.get("timestamp"))?
    })
    .and_then(Value::as_f64)
}

// History already deduplicates items. Retain a bounded, rolling set of play dates
// in that same entry, so clearing history also clears listening statistics.
pub(crate) fn remember(item: &mut MediaItem, previous: Option<&MediaItem>, action: &str, now: f64) {
    for k in [
        "apricot_plays",
        "apricot_last_play",
        "apricot_download",
        "apricot_bpm",
    ] {
        item.metadata.remove(k);
        if let Some(value) = previous.and_then(|p| p.metadata.get(k)) {
            item.metadata.insert(k.into(), value.clone());
        }
    }
    for (name, key) in [
        ("played", "apricot_last_play"),
        ("downloaded", "apricot_download"),
    ] {
        if let Some(t) = previous.and_then(|p| event(p, name)) {
            item.metadata.insert(key.into(), t.into());
        }
        if action.starts_with(name) {
            item.metadata.insert(key.into(), now.into());
        }
    }
    if action == "played" {
        let mut plays = previous.map(|p| recent(p, now)).unwrap_or_default();
        plays.push(now);
        item.metadata.insert("apricot_plays".into(), plays.into());
    }
}

fn recent(item: &MediaItem, now: f64) -> Vec<f64> {
    let mut dates: Vec<f64> = match item.metadata.get("apricot_plays").and_then(Value::as_array) {
        Some(plays) => plays.iter().filter_map(Value::as_f64).collect(),
        None => event(item, "played").into_iter().collect(),
    };
    dates.retain(|d| *d >= now - 30.0 * DAY && *d <= now);
    dates
}

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
pub enum Rule {
    NotPlayed(f64),
    TopMonth,
    Downloads,
    UnplayedEpisodes,
    Tempo(f64, f64),
    Surprise,
}
impl Rule {
    /// Whether the rule chooses from all music and not only from what Apricot
    /// played or downloaded.
    #[must_use]
    pub const fn uses_library(&self) -> bool {
        matches!(self, Self::NotPlayed(_) | Self::Tempo(..) | Self::Surprise)
    }
    pub fn select(&self, mut items: Vec<MediaItem>, now: f64) -> Vec<MediaItem> {
        let mut seen = HashSet::new();
        items.retain(|i| {
            i.is_playable()
                && identity(i).is_some_and(|k| seen.insert(k))
                && match self {
                    Self::NotPlayed(days) => {
                        i.kind == MediaKind::Audio
                            // A Spotify song that never played here waits
                            // since it was added.
                            && event(i, "played")
                                .or_else(|| i.metadata.get("apricot_added")?.as_f64())
                                .is_some_and(|t| t <= now - days * DAY)
                    }
                    Self::TopMonth => !recent(i, now).is_empty(),
                    Self::Downloads => event(i, "downloaded").is_some_and(|t| t >= now - 7.0 * DAY),
                    Self::UnplayedEpisodes => {
                        i.source == MediaSource::Podcast
                            && !i
                                .metadata
                                .get("played")
                                .and_then(Value::as_bool)
                                .unwrap_or_default()
                    }
                    Self::Tempo(lo, hi) => known_tempo(i, true)
                        .or_else(|| known_tempo(i, false))
                        .is_some_and(|n| (*lo..=*hi).contains(&n)),
                    Self::Surprise => i.kind == MediaKind::Audio && event(i, "played").is_none(),
                }
        });
        match self {
            Self::TopMonth => items.sort_by_cached_key(|i| std::cmp::Reverse(recent(i, now).len())),
            Self::Surprise => {
                items.shuffle(&mut rand::rng());
                items.truncate(50);
            }
            Self::Downloads => items.sort_by(|a, b| {
                event(b, "downloaded")
                    .partial_cmp(&event(a, "downloaded"))
                    .unwrap_or(std::cmp::Ordering::Equal)
            }),
            _ => {}
        }
        items
    }
}

#[derive(Default, Serialize, Deserialize, Clone)]
#[serde(default)]
pub struct Preferences {
    pub folders: Vec<PathBuf>,
    pub remove_finished: bool,
    pub rules: Vec<(String, Rule)>,
    /// How the songs of smart playlists are sorted, by the name of the
    /// playlist, or by its text key when Apricot made it.
    pub orders: BTreeMap<String, SongOrder>,
}

impl Preferences {
    /// # Errors
    ///
    /// Returns a message when the file cannot be read or saved.
    pub fn load(dir: &Path) -> Result<Self, String> {
        let path = dir.join("listening.json");
        if !path.try_exists().map_err(|e| e.to_string())? {
            return Ok(Self::default());
        }
        read_json(&path).map_err(|e| e.to_string())
    }
    /// # Errors
    ///
    /// Returns a message when the file cannot be read or saved.
    pub fn save(&self, dir: &Path) -> Result<(), String> {
        write_json_atomic(&dir.join("listening.json"), self).map_err(|e| e.to_string())
    }
}

/// When an item that is not in a Spotify library came to this device: its
/// download, the time of its file, or the entry it was saved with.
#[must_use]
pub fn date_added(item: &MediaItem) -> Option<f64> {
    event(item, "downloaded")
        .or_else(|| {
            let changed = item.local_path.as_ref()?;
            let changed = std::fs::metadata(changed).ok()?.modified().ok()?;
            let since = changed.duration_since(std::time::UNIX_EPOCH).ok()?;
            Some(since.as_secs_f64())
        })
        .or_else(|| item.metadata.get("timestamp")?.as_f64())
}

/// The tempo the user measured in the player, or else the one its source or
/// file names.
#[must_use]
pub fn known_tempo(item: &MediaItem, measured: bool) -> Option<f64> {
    let tempo = item
        .metadata
        .get(if measured { "apricot_bpm" } else { "bpm" })?;
    let tempo: f64 = tempo.as_f64().or_else(|| tempo.as_str()?.parse().ok())?;
    (tempo.is_finite() && tempo > 0.0).then_some(tempo)
}

/// Where a track of a CUE sheet begins in its file.
#[must_use]
pub fn segment_start(item: &MediaItem) -> f64 {
    segment(item).and_then(Value::as_f64).unwrap_or(0.0)
}

/// Saving, removing and naming run on different threads; none may write
/// over another's change.
static INBOX_CHANGES: std::sync::Mutex<()> = std::sync::Mutex::new(());

/// Keeps Listen later as it is on disk while a sync writes it.
pub fn hold_inbox() -> std::sync::MutexGuard<'static, ()> {
    INBOX_CHANGES
        .lock()
        .unwrap_or_else(std::sync::PoisonError::into_inner)
}
fn inbox(dir: &Path) -> MediaListFile {
    MediaListFile::new(dir.join("listen-later.json"))
}
/// # Errors
///
/// Returns a message when the file cannot be read or saved.
pub fn inbox_items(dir: &Path) -> Result<Vec<MediaItem>, String> {
    inbox(dir).load().map_err(|e| e.to_string())
}
/// # Errors
///
/// Returns a message when the file cannot be read or saved.
pub fn change_inbox(dir: &Path, item: &MediaItem, add: bool) -> Result<bool, String> {
    if !item.is_playable() || item.has_private_address() || item.copy_location().is_none() {
        return Ok(false);
    }
    let _changes = hold_inbox();
    let mut items = inbox_items(dir)?;
    let len = items.len();
    items.retain(|i| !same_item(i, item));
    if (items.len() == len) != add {
        return Ok(false);
    }
    if add {
        let mut saved = item.clone();
        saved.stream_url = None;
        saved.external_audio_url = None;
        for key in ["stream_url", "http_headers", "cookies", "apricot_plays"] {
            saved.metadata.remove(key);
        }
        // Keeps the order of the list on every device it syncs to.
        saved.metadata.insert(
            "apricot_saved_ms".into(),
            chrono::Utc::now().timestamp_millis().into(),
        );
        items.push(saved);
    }
    inbox(dir).save(&items).map_err(|e| e.to_string())?;
    Ok(true)
}
/// Names a saved bare link once its page answered. An item removed in the
/// meantime stays removed, and a name it already has is kept.
///
/// # Errors
///
/// Returns a message when the list cannot be read or saved.
pub fn name_inbox_item(dir: &Path, link: &MediaItem, found: &MediaItem) -> Result<(), String> {
    let _changes = hold_inbox();
    let mut items = inbox_items(dir)?;
    let Some(saved) = items
        .iter_mut()
        .find(|item| item.copy_location() == link.copy_location() && item.title == link.title)
    else {
        return Ok(());
    };
    if found.title.trim().is_empty() {
        return Ok(());
    }
    saved.title.clone_from(&found.title);
    saved.channel.clone_from(&found.channel);
    saved.duration_seconds = found.duration_seconds.or(saved.duration_seconds);
    inbox(dir).save(&items).map_err(|e| e.to_string())
}
pub fn finish_inbox_item(app: &Application) {
    let dir = app.app_data_folder();
    if let Some(item) = app.player_session().current_item()
        && Preferences::load(&dir).is_ok_and(|prefs| prefs.remove_finished)
    {
        let _ = change_inbox(&dir, item, false);
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn track(id: usize) -> MediaItem {
        let mut item = MediaItem::from_direct_link(&format!("https://example.org/{id}")).unwrap();
        item.kind = MediaKind::Audio;
        item
    }
    #[test]
    fn one_file_is_one_item_and_cue_tracks_are_their_own() {
        assert_eq!(plain_location(r"\\?\C:\a.mp3"), r"C:\a.mp3");
        assert_eq!(plain_location(r"\\?\UNC\nas\a.mp3"), r"\\nas\a.mp3");
        assert_eq!(plain_location("https://a.test/b"), "https://a.test/b");
        let dir = tempfile::tempdir().unwrap();
        let cue = |start: f64| {
            let mut item = track(1);
            item.metadata
                .insert("apricot_segment_start".into(), start.into());
            item
        };
        assert!(change_inbox(dir.path(), &cue(0.0), true).unwrap());
        assert!(change_inbox(dir.path(), &cue(180.0), true).unwrap());
        assert!(!change_inbox(dir.path(), &cue(180.0), true).unwrap());
        assert_eq!(
            Rule::Surprise
                .select(inbox_items(dir.path()).unwrap(), 1.0)
                .len(),
            2
        );
        assert!(change_inbox(dir.path(), &cue(0.0), false).unwrap());
        assert_eq!(inbox_items(dir.path()).unwrap().len(), 1);
    }
    #[test]
    fn history_retains_both_events_and_expires_old_plays() {
        let mut a = track(1);
        for (day, action) in [
            (0, "played"),
            (35, "played"),
            (36, "played"),
            (37, "downloaded audio"),
        ] {
            let old = a.clone();
            remember(&mut a, Some(&old), action, f64::from(day) * DAY);
        }
        assert_eq!(recent(&a, 38.0 * DAY).len(), 2);
        assert_eq!(Rule::Downloads.select(vec![a.clone()], 38.0 * DAY).len(), 1);
        assert_eq!(Rule::NotPlayed(180.0).select(vec![a], 220.0 * DAY).len(), 1);
    }
    #[test]
    fn inbox_survives_reload_never_replaces_corrupt_data() {
        let tmp = tempfile::tempdir().unwrap();
        let dir = tmp.path();
        let mut a = track(1);
        a.stream_url = track(2).url;
        assert!(change_inbox(dir, &a, true).unwrap());
        assert!(!change_inbox(dir, &a, true).unwrap());
        assert!(inbox_items(dir).unwrap()[0].stream_url.is_none());
        assert!(change_inbox(dir, &a, false).unwrap());
        std::fs::write(inbox(dir).path(), "broken").unwrap();
        assert!(change_inbox(dir, &a, true).is_err());
        assert_eq!(
            std::fs::read_to_string(inbox(dir).path()).unwrap(),
            "broken"
        );
    }
    #[test]
    fn a_saved_link_gets_its_name_only_while_it_is_still_saved() {
        let tmp = tempfile::tempdir().unwrap();
        let link = track(1);
        let mut found = track(2);
        found.title = "Podcast 12".into();
        found.duration_seconds = Some(90.0);
        change_inbox(tmp.path(), &link, true).unwrap();
        name_inbox_item(tmp.path(), &link, &found).unwrap();
        let saved = inbox_items(tmp.path()).unwrap();
        assert_eq!(saved[0].title, "Podcast 12");
        assert_eq!(saved[0].copy_location(), link.copy_location());
        change_inbox(tmp.path(), &link, false).unwrap();
        name_inbox_item(tmp.path(), &link, &found).unwrap();
        assert!(inbox_items(tmp.path()).unwrap().is_empty());
    }
    #[test]
    fn surprise_and_tempo_apply_filters() {
        let mut all: Vec<_> = (0..60).map(track).collect();
        all[0].metadata.insert("apricot_bpm".into(), 125.into());
        assert_eq!(Rule::Tempo(120.0, 130.0).select(all.clone(), 0.0).len(), 1);
        assert_eq!(Rule::Surprise.select(all, 0.0).len(), 50);
    }
}
