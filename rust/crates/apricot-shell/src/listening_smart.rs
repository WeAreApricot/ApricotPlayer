//! Smart playlists with the Spotify library: Liked Songs and the playlists of
//! the library count like the music Apricot knows itself. They load on a
//! worker; the labels of the list tell how far that is.
use crate::listening::Job;
use apricot_app::listening::Rule;
use apricot_core::{
    MediaItem, MediaSource, SpotifyRef, TranslationCatalog, spotify::SpotifyEntityKind,
};
use apricot_platform::SectionTempos;
use apricot_spotify::{Found, LibrarySong, SpotifyService, SpotifyTrack};
use std::{
    collections::{HashMap, HashSet},
    path::PathBuf,
    sync::{
        Arc,
        atomic::{AtomicBool, AtomicUsize, Ordering},
    },
    thread,
    time::{Duration, Instant},
};

/// How long opening waits, so a playlist that is ready opens with one Enter.
const AT_ONCE: Duration = Duration::from_millis(300);

/// How far a tempo measured in a short section may be from the true one.
const MEASURING_ERROR: f64 = 0.02;
/// Faster tempos are beyond what is measured.
const MEASURED_UP_TO: f64 = 215.0;

/// What smart playlists read from Spotify.
pub(crate) trait SpotifyLibrary: Send + Sync {
    fn songs(&self, cancel: &AtomicBool) -> Result<Found<Arc<Vec<LibrarySong>>>, String>;
    fn tempos(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, f64>>, String>;
    /// The tempos of three sections of each song, or `None` when nothing can
    /// be measured here. A song without a preview has no answer.
    fn sections(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Option<Found<HashMap<String, SectionTempos>>>;
    fn details(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, SpotifyTrack>>, String>;
    fn liked(&self, cancel: &AtomicBool) -> Result<Arc<HashSet<String>>, String>;
}

/// The library of the connected account.
pub(crate) struct AccountLibrary {
    pub service: Arc<SpotifyService>,
    pub ffmpeg: Option<PathBuf>,
    /// How many percent of the songs are measured.
    pub progress: Arc<AtomicUsize>,
}

impl SpotifyLibrary for AccountLibrary {
    fn songs(&self, cancel: &AtomicBool) -> Result<Found<Arc<Vec<LibrarySong>>>, String> {
        self.service.library_songs(cancel)
    }
    fn tempos(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, f64>>, String> {
        self.service.song_tempos(uris, cancel)
    }
    fn sections(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Option<Found<HashMap<String, SectionTempos>>> {
        let ffmpeg = self.ffmpeg.as_ref()?;
        Some(
            self.service
                .measured_tempos(uris, ffmpeg, cancel, &self.progress),
        )
    }
    fn details(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, SpotifyTrack>>, String> {
        self.service.song_details(uris, cancel)
    }
    fn liked(&self, cancel: &AtomicBool) -> Result<Arc<HashSet<String>>, String> {
        self.service.liked_uris(cancel)
    }
}

/// The songs of a smart playlist.
#[derive(Debug, PartialEq)]
pub(crate) struct SmartRows {
    pub items: Vec<MediaItem>,
    /// The Spotify songs in Liked Songs.
    pub liked: Arc<HashSet<String>>,
    /// `false` when something from Spotify is missing.
    pub complete: bool,
}

impl SmartRows {
    /// Songs from what Apricot knows itself. As in the Spotify lists, a
    /// missing mark "liked" is no reason to say that something failed.
    pub fn own(mut items: Vec<MediaItem>, liked: Option<Arc<HashSet<String>>>) -> Self {
        leave_context(&mut items);
        Self {
            items,
            liked: liked.unwrap_or_default(),
            complete: true,
        }
    }
}

pub(crate) fn has_spotify_songs(items: &[MediaItem]) -> bool {
    items.iter().any(|item| song_uri(item).is_some())
}

/// A row of a smart playlist. Spotify songs read as in the Spotify lists:
/// title, artists, length and "liked".
pub(crate) fn row_label(
    item: &MediaItem,
    liked: &HashSet<String>,
    catalog: &TranslationCatalog,
) -> String {
    let uri = song_uri(item);
    let mut parts = vec![item.title.clone(), item.channel.clone()];
    if let Some(uri) = uri {
        if let Some(length) = item
            .duration_seconds
            .and_then(|seconds| Duration::try_from_secs_f64(seconds).ok())
        {
            parts.push(apricot_app::spotify::duration_text(
                length.as_secs().saturating_mul(1000),
            ));
        }
        if liked.contains(&uri) {
            parts.push(catalog.text("spotify_liked").to_owned());
        }
    }
    parts.retain(|part| !part.is_empty());
    parts.join(", ")
}

/// The URI of a Spotify song, wherever the item was saved.
fn song_uri(item: &MediaItem) -> Option<String> {
    if item.source != MediaSource::Spotify {
        return None;
    }
    SpotifyRef::parse(&item.id.0)
        .or_else(|| SpotifyRef::parse(&item.copy_location()?))
        .filter(|reference| reference.kind == SpotifyEntityKind::Track)
        .map(|reference| reference.to_uri())
}

/// A song in a smart playlist continues with the next song of that playlist,
/// not of the Spotify list it once played from.
fn leave_context(items: &mut [MediaItem]) {
    for item in items {
        if song_uri(item).is_some() {
            for key in [
                "spotify_context",
                "spotify_uid",
                "spotify_collection",
                "spotify_artist_songs",
                "spotify_shuffle",
                "spotify_smart_shuffle",
            ] {
                item.metadata.remove(key);
            }
        }
    }
}

/// The tempo Spotify names is often two or three times that of a slower song,
/// so its songs stay only when at least two of three sections measured in the
/// sound are in the range as well. A tempo the user measured counts alone.
/// `false` when some songs could not be measured now.
fn keep_measured(
    items: &mut Vec<MediaItem>,
    low: f64,
    high: f64,
    library: &dyn SpotifyLibrary,
    cancel: &AtomicBool,
) -> bool {
    let unsure =
        |item: &MediaItem| song_uri(item).filter(|_| !item.metadata.contains_key("apricot_bpm"));
    let uris: Vec<_> = items.iter().filter_map(unsure).collect();
    if uris.is_empty() {
        return true;
    }
    let Some(sections) = library.sections(&uris, cancel) else {
        return true;
    };
    let range = low * (1.0 - MEASURING_ERROR)..=high * (1.0 + MEASURING_ERROR);
    items.retain(|item| {
        unsure(item).is_none_or(|uri| {
            sections.found.get(&uri).is_some_and(|tempos| {
                let inside = tempos.iter().flatten();
                inside.filter(|tempo| range.contains(tempo)).count() >= 2
            })
        })
    });
    sections.complete
}

/// The songs `rule` chooses from `items` and the Spotify library.
pub(crate) fn select(
    rule: &Rule,
    mut items: Vec<MediaItem>,
    library: &dyn SpotifyLibrary,
    now: f64,
    cancel: &AtomicBool,
) -> SmartRows {
    let mut complete = true;
    let mut places: HashMap<String, Vec<usize>> = HashMap::new();
    for (place, item) in items.iter().enumerate() {
        if let Some(uri) = song_uri(item) {
            places.entry(uri).or_default().push(place);
        }
    }
    match library.songs(cancel) {
        Ok(songs) => {
            complete &= songs.complete;
            for song in songs.found.iter() {
                let known = places.entry(song.uri.clone()).or_default();
                if known.is_empty() {
                    known.push(items.len());
                    // Only the chosen songs get their titles, below.
                    items.push(
                        SpotifyTrack {
                            uri: song.uri.clone(),
                            title: String::new(),
                            artists: String::new(),
                            artist_uri: String::new(),
                            album: String::new(),
                            duration_ms: 0,
                        }
                        .media_item(),
                    );
                }
                if let Some(added) = song.added {
                    for place in known {
                        items[*place]
                            .metadata
                            .insert("apricot_added".into(), added.into());
                    }
                }
            }
        }
        Err(_) => complete = false,
    }
    if matches!(rule, Rule::Tempo(..)) {
        let uris: Vec<_> = places.keys().cloned().collect();
        match library.tempos(&uris, cancel) {
            Ok(tempos) => {
                complete &= tempos.complete;
                for (uri, tempo) in tempos.found {
                    for place in places.get(&uri).into_iter().flatten() {
                        items[*place].metadata.insert("bpm".into(), tempo.into());
                    }
                }
            }
            Err(_) => complete = false,
        }
    }
    let mut items = rule.select(items, now);
    if let Rule::Tempo(low, high) = *rule
        && low <= MEASURED_UP_TO
    {
        complete &= keep_measured(&mut items, low, high, library, cancel);
    }
    let untitled: Vec<_> = items
        .iter()
        .filter(|item| item.title.is_empty())
        .filter_map(song_uri)
        .collect();
    if !untitled.is_empty() {
        match library.details(&untitled, cancel) {
            Ok(details) => {
                complete &= details.complete;
                for item in &mut items {
                    if item.title.is_empty()
                        && let Some(track) = song_uri(item).and_then(|uri| details.found.get(&uri))
                    {
                        *item = track.media_item();
                    }
                }
            }
            Err(_) => complete = false,
        }
        // Spotify no longer has a song it cannot name.
        items.retain(|item| !item.title.is_empty() || song_uri(item).is_none());
    }
    for item in &mut items {
        if song_uri(item).is_some() {
            item.metadata.remove("apricot_added");
            item.metadata.remove("bpm");
        }
    }
    let liked = if has_spotify_songs(&items) {
        library.liked(cancel).ok()
    } else {
        None
    };
    SmartRows {
        complete,
        ..SmartRows::own(items, liked)
    }
}

/// The smart playlists of the open list that load, by row.
pub(crate) struct SmartLists {
    names: Vec<String>,
    jobs: HashMap<usize, Job<SmartRows>>,
    /// How many percent of a list are measured.
    progress: HashMap<usize, Arc<AtomicUsize>>,
    loading: String,
    failed: String,
}

impl SmartLists {
    pub fn new(loading: String, failed: String) -> Self {
        Self {
            names: Vec::new(),
            jobs: HashMap::new(),
            progress: HashMap::new(),
            loading,
            failed,
        }
    }

    /// The rows without what they load.
    pub fn set_names(&mut self, names: Vec<String>) {
        self.names = names;
    }

    /// The rows change places: nothing that loads belongs to them any more.
    pub fn clear(&mut self) {
        self.jobs.clear();
        self.progress.clear();
    }

    pub fn labels(&mut self) -> Vec<String> {
        self.names
            .iter()
            .enumerate()
            .map(|(row, name)| {
                let Some(job) = self.jobs.get_mut(&row) else {
                    return name.clone();
                };
                match job.get() {
                    None => format!("{name}, {}", self.loading),
                    Some(Ok(rows)) if rows.complete => format!("{name}, {}", rows.items.len()),
                    Some(Ok(rows)) => {
                        format!("{name}, {}, Spotify: {}", rows.items.len(), self.failed)
                    }
                    Some(Err(_)) => format!("{name}, {}", self.failed),
                }
            })
            .collect()
    }

    /// Where the work on `row` tells how far it is.
    pub fn progress(&mut self, row: usize) -> Arc<AtomicUsize> {
        Arc::clone(self.progress.entry(row).or_default())
    }

    /// What to say when a list that still loads is opened again.
    pub fn loading_text(&self, row: usize) -> String {
        match self
            .progress
            .get(&row)
            .map_or(0, |done| done.load(Ordering::Acquire))
        {
            0 => self.loading.clone(),
            percent => format!("{} {percent} %", self.loading),
        }
    }

    pub fn is_loading(&mut self, row: usize) -> bool {
        self.jobs
            .get_mut(&row)
            .is_some_and(|job| job.get().is_none())
    }

    /// The songs of the playlist in `row`, or `None` while they load. The
    /// next opening chooses again.
    pub fn open(&mut self, row: usize, load: impl FnOnce() -> Job<SmartRows>) -> Option<SmartRows> {
        let job = self.jobs.entry(row).or_insert_with(load);
        let deadline = Instant::now() + AT_ONCE;
        while job.get().is_none() {
            if Instant::now() >= deadline {
                return None;
            }
            thread::sleep(Duration::from_millis(10));
        }
        self.progress.remove(&row);
        self.jobs.remove(&row)?.take()?.ok()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    const DAY: f64 = 86_400.0;
    const NOW: f64 = 1000.0 * DAY;

    fn uri(n: usize) -> String {
        format!("spotify:track:{n:022}")
    }

    fn track(n: usize) -> SpotifyTrack {
        SpotifyTrack {
            uri: uri(n),
            title: format!("Song {n}"),
            artists: "Band".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 355_000,
        }
    }

    fn played(n: usize, days_ago: f64) -> MediaItem {
        let mut item = track(n).media_item();
        item.metadata.insert("action".into(), "played".into());
        item.metadata
            .insert("timestamp".into(), (NOW - days_ago * DAY).into());
        item.metadata
            .insert("spotify_context".into(), "spotify:playlist:x".into());
        item
    }

    /// Songs 1, 2 and 3 were added 400, 300 and 10 days ago; song 4 has no
    /// title any more. Song 2 is liked. Song 1 has 100 BPM, 2 has 150, 3 and 4 have 128.
    #[derive(Default)]
    struct Fake {
        offline: bool,
        measured: Option<HashMap<String, SectionTempos>>,
        asked: std::sync::Mutex<Vec<String>>,
    }

    impl SpotifyLibrary for Fake {
        fn songs(&self, _: &AtomicBool) -> Result<Found<Arc<Vec<LibrarySong>>>, String> {
            if self.offline {
                return Err("offline".into());
            }
            Ok(Found {
                found: Arc::new(
                    [(1, 400.0), (2, 300.0), (3, 10.0), (4, 500.0)]
                        .map(|(n, days)| LibrarySong {
                            uri: uri(n),
                            added: Some(NOW - days * DAY),
                        })
                        .into(),
                ),
                complete: true,
            })
        }
        fn tempos(
            &self,
            uris: &[String],
            _: &AtomicBool,
        ) -> Result<Found<HashMap<String, f64>>, String> {
            if self.offline {
                return Err("offline".into());
            }
            let known = [(1, 100.0), (2, 150.0), (3, 128.0), (4, 128.0), (9, 129.0)];
            Ok(Found {
                found: known
                    .into_iter()
                    .map(|(n, tempo)| (uri(n), tempo))
                    .filter(|(uri, _)| uris.contains(uri))
                    .collect(),
                complete: true,
            })
        }
        fn sections(
            &self,
            uris: &[String],
            _: &AtomicBool,
        ) -> Option<Found<HashMap<String, SectionTempos>>> {
            let mut found = self.measured.clone()?;
            found.retain(|uri, _| uris.contains(uri));
            Some(Found {
                found,
                complete: true,
            })
        }
        fn details(
            &self,
            uris: &[String],
            _: &AtomicBool,
        ) -> Result<Found<HashMap<String, SpotifyTrack>>, String> {
            self.asked.lock().unwrap().extend_from_slice(uris);
            Ok(Found {
                found: (1..4)
                    .map(|n| (uri(n), track(n)))
                    .filter(|(uri, _)| uris.contains(uri))
                    .collect(),
                complete: true,
            })
        }
        fn liked(&self, _: &AtomicBool) -> Result<Arc<HashSet<String>>, String> {
            if self.offline {
                return Err("offline".into());
            }
            Ok(Arc::new(HashSet::from([uri(2)])))
        }
    }

    fn chosen(rule: &Rule, items: Vec<MediaItem>, library: &Fake) -> (Vec<String>, bool) {
        let rows = select(rule, items, library, NOW, &AtomicBool::new(false));
        assert!(rows.items.iter().all(|item| {
            ["spotify_context", "apricot_added", "bpm"]
                .iter()
                .all(|key| !item.metadata.contains_key(*key))
        }));
        let mut titles: Vec<_> = rows.items.into_iter().map(|item| item.title).collect();
        titles.sort_unstable();
        (titles, rows.complete)
    }

    #[test]
    fn songs_added_long_ago_and_never_played_are_not_played_for_long() {
        // Song 2 played last week, so it is not old although it was added
        // long ago. Song 8 is only in the history.
        let items = vec![played(2, 7.0), played(8, 200.0)];
        let library = Fake::default();
        assert_eq!(
            chosen(&Rule::NotPlayed(180.0), items, &library),
            (vec!["Song 1".to_owned(), "Song 8".to_owned()], true)
        );
        // Titles load only for the chosen songs without one.
        let mut asked = library.asked.lock().unwrap().clone();
        asked.sort_unstable();
        assert_eq!(asked, [uri(1), uri(4)]);
    }

    #[test]
    fn tempo_comes_from_spotify_for_every_song_unless_it_was_measured() {
        // Song 9 is a favorite outside the library, song 1 was measured.
        let mut measured = played(1, 1.0);
        measured.metadata.insert("apricot_bpm".into(), 126.into());
        let items = vec![measured, played(9, 1.0)];
        let (titles, complete) = chosen(&Rule::Tempo(120.0, 130.0), items, &Fake::default());
        assert_eq!(titles, ["Song 1", "Song 3", "Song 9"]);
        assert!(complete);
    }

    /// 2.3 beta 9: waltzes and slow songs were in a list of hardcore, because
    /// Spotify names three times or twice their tempo.
    #[test]
    fn a_song_needs_two_of_three_measured_sections_in_the_range() {
        let rule = Rule::Tempo(95.0, 155.0);
        let with = |sections: [SectionTempos; 3]| Fake {
            measured: Some(
                sections
                    .into_iter()
                    .enumerate()
                    .map(|(n, tempos)| (uri(n + 1), tempos))
                    .collect(),
            ),
            ..Fake::default()
        };
        // The edge of the range counts although the measuring is not exact.
        let library = with([
            [Some(94.0), Some(50.0), Some(100.0)],
            [Some(150.0), Some(75.0), Some(75.0)],
            [None, Some(128.0), Some(128.0)],
        ]);
        let (titles, complete) = chosen(&rule, Vec::new(), &library);
        assert_eq!(titles, ["Song 1", "Song 3"]);
        assert!(complete);
        // What the user measured counts; a song without a preview does not.
        let mut mine = played(2, 1.0);
        mine.metadata.insert("apricot_bpm".into(), 150.into());
        let library = with([[None; 3]; 3]);
        assert_eq!(chosen(&rule, vec![mine], &library).0, ["Song 2"]);
        // Without FFmpeg Spotify's own tempo decides, as before.
        assert_eq!(chosen(&rule, Vec::new(), &Fake::default()).0.len(), 3);
    }

    #[test]
    fn a_spotify_song_reads_as_in_the_spotify_lists() {
        let catalog = apricot_app::embedded_catalog("en");
        let rows = select(
            &Rule::Surprise,
            Vec::new(),
            &Fake::default(),
            NOW,
            &AtomicBool::new(false),
        );
        let mut labels: Vec<_> = rows
            .items
            .iter()
            .map(|item| row_label(item, &rows.liked, &catalog))
            .collect();
        labels.sort_unstable();
        assert_eq!(
            labels,
            [
                "Song 1, Band, 5:55",
                "Song 2, Band, 5:55, liked",
                "Song 3, Band, 5:55"
            ]
        );
        // Other sources stay as they were.
        let mut video = track(1).media_item();
        video.source = MediaSource::Youtube;
        assert_eq!(row_label(&video, &rows.liked, &catalog), "Song 1, Band");
    }

    #[test]
    fn surprise_offers_library_songs_that_never_played() {
        let (titles, _) = chosen(&Rule::Surprise, vec![played(1, 1.0)], &Fake::default());
        assert_eq!(titles, ["Song 2", "Song 3"]);
    }

    #[test]
    fn without_spotify_the_own_music_is_still_listed() {
        let library = Fake {
            offline: true,
            ..Fake::default()
        };
        assert_eq!(
            chosen(&Rule::NotPlayed(180.0), vec![played(8, 200.0)], &library),
            (vec!["Song 8".to_owned()], false)
        );
    }

    #[test]
    fn a_playlist_tells_that_it_loads_then_how_much_it_has() {
        let mut lists = SmartLists::new("Loading".into(), "Error".into());
        lists.set_names(vec!["Old".into(), "Tempo".into()]);
        assert_eq!(lists.labels(), ["Old", "Tempo"]);
        let (send, receive) = mpsc::channel();
        assert!(!lists.is_loading(1));
        assert!(lists.open(1, || Job::new(receive)).is_none());
        assert!(lists.is_loading(1));
        assert_eq!(lists.labels(), ["Old", "Tempo, Loading"]);
        send.send(Ok(SmartRows {
            items: vec![track(1).media_item()],
            liked: Arc::default(),
            complete: false,
        }))
        .unwrap();
        assert_eq!(lists.labels(), ["Old", "Tempo, 1, Spotify: Error"]);
        // The second Enter opens what loaded and does not load it again.
        let rows = lists.open(1, || panic!("already loaded")).unwrap();
        assert_eq!(rows.items.len(), 1);
        assert_eq!(lists.labels(), ["Old", "Tempo"]);
    }

    #[test]
    fn a_playlist_that_is_ready_opens_at_once() {
        let mut lists = SmartLists::new("Loading".into(), "Error".into());
        lists.set_names(vec!["Old".into()]);
        let rows = lists.open(0, || {
            Job::spawn(|_| {
                Ok(SmartRows {
                    items: Vec::new(),
                    liked: Arc::default(),
                    complete: true,
                })
            })
        });
        assert!(rows.is_some_and(|rows| rows.items.is_empty()));
    }
}
