//! The songs of the Spotify library, for smart playlists (2.3 beta 6): Liked
//! Songs and every playlist of the library, their tempos and their titles.
//!
//! The functions of [`SpotifyService`] here wait for Spotify, so they belong
//! on a worker thread. Setting `cancel` ends the wait.

use std::{
    collections::{HashMap, HashSet},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex, PoisonError,
        atomic::{AtomicBool, AtomicUsize, Ordering},
    },
    time::{Duration, Instant},
};

use librespot_core::{SpotifyUri, session::Session};
use librespot_protocol::{
    extended_metadata::{BatchedEntityRequest, EntityRequest, ExtensionQuery},
    extension_kind::ExtensionKind,
    metadata::{Track, audio_file::Format},
    playlist4_external::SelectedListContent,
};
use protobuf::{EnumOrUnknown, Message};

use apricot_platform::SectionTempos;

use crate::{
    CatalogItem, EditOutcome, SpotifyService, SpotifyTrack,
    api::{Api, ApiError},
};

/// The library is read again after this time.
const FRESH: Duration = Duration::from_secs(600);
/// One request, with the retries `LibreSpot` makes itself.
const REQUEST_LIMIT: Duration = Duration::from_secs(30);
/// Everything of one question; many requests may be part of it.
const WHOLE_LIMIT: Duration = Duration::from_secs(600);
/// The marks "liked" of a list hold it up no longer than this.
const LIKED_LIMIT: Duration = Duration::from_secs(5);
/// The time one song may take on a slow connection, for long lists.
const MEASURING_LIMIT: Duration = Duration::from_millis(300);
/// How many playlists or batches load at once: playback and the browser use
/// the same connection.
pub(crate) const AT_ONCE: usize = 4;
/// How many songs one metadata request names.
const BATCH: usize = 500;
/// How many previews are measured at once.
const MEASURED_AT_ONCE: usize = 6;
/// The measured tempos are kept after every so many songs, and at the end.
const KEPT_AFTER: usize = 200;
/// Tempos measured in another way are not read back.
const MEASURED_VERSION: u32 = 1;
/// `spotify.playlistmixing.extensions.audio_attributes.v2.AudioAttributes`,
/// which `LibreSpot`'s list of kinds does not have yet.
const AUDIO_ATTRIBUTES_V2: i32 = 222;

const TRACK: &str = "spotify:track:";

/// A song of the library.
#[derive(Clone, Debug, PartialEq)]
pub struct LibrarySong {
    pub uri: String,
    /// When it was first added (Unix seconds), if Spotify says so.
    pub added: Option<f64>,
}

/// What was read, and whether that is all there is.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct Found<T> {
    pub found: T,
    pub complete: bool,
}

/// What was read already. Tempos and titles do not change.
#[derive(Default)]
pub(crate) struct Known {
    /// By account, with the time it was read.
    library: Option<(String, Instant, Arc<Vec<LibrarySong>>)>,
    /// The songs in Liked Songs, by account like the library.
    liked: Option<(String, Instant, Arc<HashSet<String>>)>,
    /// `None` when Spotify has no tempo for the song.
    tempos: HashMap<String, Option<f64>>,
    tracks: HashMap<String, SpotifyTrack>,
    /// The preview of a song, or `None` when it has none.
    previews: HashMap<String, Option<String>>,
    /// Songs the user removed here: the URI from Liked Songs, the uid from a
    /// playlist. A kept list may still have them.
    removed: HashSet<String>,
    measured: Measured,
}

/// The tempos measured in the sections of songs. They do not change, so they
/// are kept in a file and no song is measured twice.
#[derive(Default)]
struct Measured {
    file: PathBuf,
    /// `None` until the file is read.
    songs: Option<HashMap<String, SectionTempos>>,
    unsaved: usize,
}

#[derive(serde::Deserialize, serde::Serialize)]
struct MeasuredFile<T> {
    version: u32,
    songs: T,
}

impl Measured {
    fn songs(&mut self) -> &mut HashMap<String, SectionTempos> {
        let file = &self.file;
        self.songs.get_or_insert_with(|| read_measured(file))
    }

    fn insert(&mut self, uri: String, tempos: SectionTempos) {
        self.songs().insert(uri, tempos);
        self.unsaved += 1;
        if self.unsaved >= KEPT_AFTER {
            self.save();
        }
    }

    fn save(&mut self) {
        if std::mem::take(&mut self.unsaved) == 0 {
            return;
        }
        let file = MeasuredFile {
            version: MEASURED_VERSION,
            songs: self.songs.as_ref(),
        };
        let saved = serde_json::to_vec(&file)
            .map_err(|error| error.to_string())
            .and_then(|bytes| {
                apricot_storage::write_bytes_atomic(&self.file, &bytes)
                    .map_err(|error| error.to_string())
            });
        if let Err(error) = saved {
            log::warn!("smart playlists: the measured tempos were not saved: {error}");
        }
    }
}

/// A missing or unreadable file only means that songs are measured again.
fn read_measured(file: &Path) -> HashMap<String, SectionTempos> {
    apricot_storage::read_json::<MeasuredFile<_>>(file)
        .ok()
        .filter(|kept| kept.version == MEASURED_VERSION)
        .map_or_else(HashMap::new, |kept| kept.songs)
}

/// An empty [`Known`] that keeps the measured tempos in `file`.
pub(crate) fn known(file: PathBuf) -> KnownSlot {
    Arc::new(Mutex::new(Known {
        measured: Measured {
            file,
            ..Measured::default()
        },
        ..Known::default()
    }))
}

impl Known {
    fn set_liked(&mut self, account: String, uris: HashSet<String>) {
        self.liked = Some((account, Instant::now(), Arc::new(uris)));
    }

    fn liked_of(&self, account: &str) -> Option<Arc<HashSet<String>>> {
        self.liked
            .as_ref()
            .filter(|(of, read, _)| of == account && read.elapsed() < FRESH)
            .map(|(_, _, uris)| Arc::clone(uris))
    }

    /// The user removed these places of a playlist.
    pub(crate) fn follow_removal(&mut self, uids: &[String]) {
        self.removed.extend(uids.iter().cloned());
    }

    /// The user liked songs here or took their like back.
    pub(crate) fn follow_edit(&mut self, account: &str, outcome: &EditOutcome) {
        let (uris, saved) = match outcome {
            EditOutcome::Saved { uri, saved } => (std::slice::from_ref(uri), *saved),
            EditOutcome::SavedBatch { uris, saved } => (uris.as_slice(), *saved),
            _ => return,
        };
        for uri in uris.iter().filter(|uri| uri.starts_with(TRACK)) {
            if saved {
                self.removed.remove(uri);
            } else {
                self.removed.insert(uri.clone());
            }
        }
        let Some((_, _, liked)) = self.liked.as_mut().filter(|(of, ..)| of == account) else {
            return;
        };
        let liked = Arc::make_mut(liked);
        for uri in uris.iter().filter(|uri| uri.starts_with(TRACK)) {
            if saved {
                liked.insert(uri.clone());
            } else {
                liked.remove(uri);
            }
        }
    }
}

impl SpotifyService {
    /// The songs in Liked Songs, for the word "liked" in lists.
    ///
    /// # Errors
    ///
    /// Returns a message when they did not load in a short time.
    pub fn liked_uris(&self, cancel: &AtomicBool) -> Result<Arc<HashSet<String>>, String> {
        self.waiting(cancel, LIKED_LIMIT, |session| async move {
            let account = session.username();
            if let Some(liked) = self.known().liked_of(&account) {
                return Ok(liked);
            }
            let songs = liked_songs(&session)
                .await
                .map_err(|error| error.to_string())?;
            let mut known = self.known();
            known.set_liked(account.clone(), uris_of(&songs));
            known.liked_of(&account).ok_or_else(String::new)
        })
    }

    /// The songs of the library, each one once.
    ///
    /// # Errors
    ///
    /// Returns a message when no account is connected or nothing loaded.
    pub fn library_songs(
        &self,
        cancel: &AtomicBool,
    ) -> Result<Found<Arc<Vec<LibrarySong>>>, String> {
        self.waiting(cancel, WHOLE_LIMIT, |session| async move {
            let account = session.username();
            if let Some((_, _, songs)) = self
                .known()
                .library
                .as_ref()
                .filter(|(of, read, _)| *of == account && read.elapsed() < FRESH)
            {
                return Ok(Found {
                    found: Arc::clone(songs),
                    complete: true,
                });
            }
            let started = Instant::now();
            let (library, liked) = read_library(self.library_api(), &session).await?;
            if let Some(liked) = liked {
                self.known().set_liked(account.clone(), liked);
            }
            log::info!(
                "smart playlists: {} library songs in {} ms, complete {}",
                library.found.len(),
                started.elapsed().as_millis(),
                library.complete
            );
            let songs = Arc::new(library.found);
            if library.complete {
                self.known().library = Some((account, Instant::now(), Arc::clone(&songs)));
            }
            Ok(Found {
                found: songs,
                complete: library.complete,
            })
        })
    }

    /// The tempos (BPM) Spotify knows for these songs.
    ///
    /// # Errors
    ///
    /// Returns a message when no account is connected.
    pub fn song_tempos(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, f64>>, String> {
        self.waiting(cancel, WHOLE_LIMIT, |session| async move {
            let missing = missing(uris, |uri| self.known().tempos.contains_key(uri));
            let answers = read_tempos(&session, missing).await;
            let mut known = self.known();
            known.tempos.extend(answers.found);
            Ok(Found {
                found: uris
                    .iter()
                    .filter_map(|uri| Some((uri.clone(), (*known.tempos.get(uri)?)?)))
                    .collect(),
                complete: answers.complete,
            })
        })
    }

    /// The tempos of three sections of each song, measured in the preview
    /// Spotify has for it. A song without a preview has no answer. `progress`
    /// tells how many percent are done.
    pub fn measured_tempos(
        &self,
        uris: &[String],
        ffmpeg: &Path,
        cancel: &AtomicBool,
        progress: &Arc<AtomicUsize>,
    ) -> Found<HashMap<String, SectionTempos>> {
        let unmeasured = {
            let mut known = self.known();
            let songs = known.measured.songs();
            missing(uris, |uri| songs.contains_key(uri))
        };
        let measured = if unmeasured.is_empty() {
            Ok(true)
        } else {
            let songs = u32::try_from(unmeasured.len()).unwrap_or(u32::MAX);
            let limit = WHOLE_LIMIT.max(MEASURING_LIMIT.saturating_mul(songs));
            self.waiting(cancel, limit, |session| async move {
                let asked = missing(&unmeasured, |uri| self.known().previews.contains_key(uri));
                let answers = read_previews(&session, asked).await;
                let songs: Vec<(String, String)> = {
                    let mut known = self.known();
                    known.previews.extend(answers.found);
                    unmeasured
                        .into_iter()
                        .filter_map(|uri| {
                            let preview = known.previews.get(&uri)?.clone()?;
                            Some((uri, preview))
                        })
                        .collect()
                };
                let started = Instant::now();
                let all = songs.len();
                let done = Arc::new(AtomicUsize::new(0));
                let results = at_once(songs, MEASURED_AT_ONCE, |(uri, preview)| {
                    let (api, slot) = (self.library_api_shared(), Arc::clone(&self.library_known));
                    let (done, progress) = (Arc::clone(&done), Arc::clone(progress));
                    let ffmpeg = ffmpeg.to_owned();
                    async move {
                        let result = measure(&api, &preview, ffmpeg).await;
                        let done = done.fetch_add(1, Ordering::AcqRel) + 1;
                        progress.store(done * 100 / all, Ordering::Release);
                        slot.lock()
                            .unwrap_or_else(PoisonError::into_inner)
                            .measured
                            .insert(uri, result?);
                        Ok(())
                    }
                })
                .await;
                let failed = results.iter().filter(|result| result.is_err()).count();
                log::info!(
                    "smart playlists: measured {all} songs in {} ms, {failed} failed",
                    started.elapsed().as_millis()
                );
                Ok(answers.complete && failed == 0)
            })
        };
        let mut known = self.known();
        known.measured.save();
        let songs = known.measured.songs();
        Found {
            found: uris
                .iter()
                .filter_map(|uri| Some((uri.clone(), *songs.get(uri)?)))
                .collect(),
            complete: measured.unwrap_or(false),
        }
    }

    /// "Incorrect tempo" of a song that has the tempo `now`: another one from
    /// what is known of it, kept from now on. `None` when there is no other.
    ///
    /// # Errors
    ///
    /// The tempo could not be saved.
    pub fn correct_tempo(
        &self,
        uri: &str,
        now: Option<f64>,
    ) -> Result<Option<f64>, apricot_storage::JsonFileError> {
        let (sections, named) = {
            let mut known = self.known();
            let sections = known.measured.songs().get(uri).copied();
            (
                sections.unwrap_or_default(),
                known.tempos.get(uri).copied().flatten(),
            )
        };
        let tempo = apricot_platform::other_tempo(&sections, named, now);
        if let Some(tempo) = tempo {
            self.tempo_corrections.keep(uri, tempo)?;
        }
        Ok(tempo)
    }

    /// How many songs are measured already.
    pub(crate) fn measured_count(&self) -> u64 {
        self.known().measured.songs().len() as u64
    }

    /// How many of these songs are not measured yet.
    pub(crate) fn unmeasured<'a>(&self, uris: impl Iterator<Item = &'a str>) -> u64 {
        let mut known = self.known();
        let songs = known.measured.songs();
        uris.filter(|uri| !songs.contains_key(*uri)).count() as u64
    }

    /// Title, artists, album and length of these songs.
    ///
    /// # Errors
    ///
    /// Returns a message when no account is connected.
    pub fn song_details(
        &self,
        uris: &[String],
        cancel: &AtomicBool,
    ) -> Result<Found<HashMap<String, SpotifyTrack>>, String> {
        self.waiting(cancel, WHOLE_LIMIT, |session| async move {
            let missing = missing(uris, |uri| self.known().tracks.contains_key(uri));
            let answers = read_details(&session, missing).await;
            let mut known = self.known();
            known.tracks.extend(answers.found);
            Ok(Found {
                found: uris
                    .iter()
                    .filter_map(|uri| Some((uri.clone(), known.tracks.get(uri)?.clone())))
                    .collect(),
                complete: answers.complete,
            })
        })
    }

    /// Leaves out the songs of a kept list that the user removed since.
    pub(crate) fn drop_removed(&self, list: &crate::CatalogRequest, rows: &mut Vec<CatalogItem>) {
        let known = self.known();
        let liked = matches!(list, crate::CatalogRequest::LikedSongs { .. });
        rows.retain(|row| {
            let place = if liked {
                Some(&row.uri)
            } else {
                row.uid.as_ref()
            };
            place.is_none_or(|place| !known.removed.contains(place))
        });
    }

    fn known(&self) -> std::sync::MutexGuard<'_, Known> {
        self.library_known
            .lock()
            .unwrap_or_else(PoisonError::into_inner)
    }

    /// Runs `work` with the connected session until it is done, cancelled or
    /// over its time.
    pub(crate) fn waiting<T, F: Future<Output = Result<T, String>>>(
        &self,
        cancel: &AtomicBool,
        limit: Duration,
        work: impl FnOnce(Session) -> F,
    ) -> Result<T, String> {
        self.runtime().block_on(async {
            let work = async {
                let session = self
                    .library_session()
                    .await
                    .ok_or_else(|| "Spotify".to_owned())?;
                work(session).await
            };
            let cancelled = async {
                while !cancel.load(Ordering::Acquire) {
                    tokio::time::sleep(Duration::from_millis(50)).await;
                }
            };
            tokio::select! {
                result = work => result,
                () = cancelled => Err(String::new()),
                () = tokio::time::sleep(limit) => Err("no answer in time".to_owned()),
            }
        })
    }
}

/// Liked Songs and the songs of every playlist in the library; the second
/// part names those in Liked Songs, if they loaded.
///
/// # Errors
///
/// Returns a message when nothing loaded.
pub async fn read_library(
    api: &Api,
    session: &Session,
) -> Result<(Found<Vec<LibrarySong>>, Option<HashSet<String>>), String> {
    let (liked, playlists) = tokio::join!(
        limited(liked_songs(session)),
        crate::catalog::library_playlists(api, session)
    );
    let mut complete = true;
    let mut lists = Vec::new();
    let mut last_error = String::new();
    let mut liked_uris = None;
    match liked {
        Ok(songs) => {
            liked_uris = Some(uris_of(&songs));
            lists.push(songs);
        }
        Err(error) => {
            log::warn!("smart playlists: Liked Songs did not load: {error}");
            complete = false;
            last_error = error;
        }
    }
    match playlists {
        Ok((playlists, all)) => {
            complete &= all;
            let uris: Vec<_> = playlists.into_iter().map(|item| item.uri).collect();
            let answers = at_once(uris, AT_ONCE, |uri| {
                let session = session.clone();
                async move { limited(playlist_songs(&session, &uri)).await }
            })
            .await;
            for answer in answers {
                match answer {
                    Ok((songs, all)) => {
                        complete &= all;
                        lists.push(songs);
                    }
                    Err(error) => {
                        log::warn!("smart playlists: a playlist did not load: {error}");
                        complete = false;
                        last_error = error;
                    }
                }
            }
        }
        Err(error) => {
            log::warn!("smart playlists: the library did not load: {error}");
            complete = false;
            last_error = error.to_string();
        }
    }
    if lists.is_empty() {
        return Err(last_error);
    }
    let library = Found {
        found: merged(lists),
        complete,
    };
    Ok((library, liked_uris))
}

/// The tempo of each song that was answered; `None` when Spotify has none.
pub async fn read_tempos(
    session: &Session,
    uris: Vec<String>,
) -> Found<HashMap<String, Option<f64>>> {
    let answers = in_batches(session, uris, AUDIO_ATTRIBUTES_V2).await;
    Found {
        found: answers
            .found
            .into_iter()
            .map(|(uri, answer)| (uri, tempo(&answer)))
            .collect(),
        complete: answers.complete,
    }
}

/// The songs Spotify can name.
pub async fn read_details(
    session: &Session,
    uris: Vec<String>,
) -> Found<HashMap<String, SpotifyTrack>> {
    let kind = EnumOrUnknown::new(ExtensionKind::TRACK_V4).value();
    let answers = in_batches(session, uris, kind).await;
    Found {
        found: answers
            .found
            .into_iter()
            .filter_map(|(uri, answer)| {
                let track = track(&uri, &answer)?;
                Some((uri, track))
            })
            .collect(),
        complete: answers.complete,
    }
}

/// The preview of each song that was answered; `None` when it has none.
pub async fn read_previews(
    session: &Session,
    uris: Vec<String>,
) -> Found<HashMap<String, Option<String>>> {
    let kind = EnumOrUnknown::new(ExtensionKind::TRACK_V4).value();
    let answers = in_batches(session, uris, kind).await;
    Found {
        found: answers
            .found
            .into_iter()
            .map(|(uri, answer)| (uri, preview(&answer)))
            .collect(),
        complete: answers.complete,
    }
}

/// The MP3 preview of a track, or of the same song in another market.
fn preview(answer: &[u8]) -> Option<String> {
    let track = Track::parse_from_bytes(answer).ok()?;
    std::iter::once(&track)
        .chain(&track.alternative)
        .flat_map(|track| &track.preview)
        .find(|file| file.format() == Format::MP3_96 && !file.file_id().is_empty())
        .map(|file| {
            use std::fmt::Write;
            file.file_id().iter().fold(String::new(), |mut name, byte| {
                let _ = write!(name, "{byte:02x}");
                name
            })
        })
}

/// Loads a preview and measures the tempos of its sections.
async fn measure(api: &Api, preview: &str, ffmpeg: PathBuf) -> Result<SectionTempos, String> {
    let file = match tokio::time::timeout(REQUEST_LIMIT, api.preview(preview)).await {
        Ok(Ok(file)) => file,
        // Spotify has no sound for it any more.
        Ok(Err(ApiError::Status(404))) => return Ok(SectionTempos::default()),
        Ok(Err(error)) => return Err(error.to_string()),
        Err(_) => return Err("no answer in time".to_owned()),
    };
    tokio::task::spawn_blocking(move || {
        apricot_platform::analyze_file_sections(&ffmpeg, file, &AtomicBool::new(false))
    })
    .await
    .map_err(|error| error.to_string())?
    .ok_or_else(|| "FFmpeg".to_owned())
}

fn uris_of(songs: &[LibrarySong]) -> HashSet<String> {
    songs.iter().map(|song| song.uri.clone()).collect()
}

/// The songs of all lists, each one once with its first date.
fn merged(lists: Vec<Vec<LibrarySong>>) -> Vec<LibrarySong> {
    let mut places: HashMap<String, usize> = HashMap::new();
    let mut songs: Vec<LibrarySong> = Vec::new();
    for song in lists.into_iter().flatten() {
        if let Some(place) = places.get(&song.uri) {
            let known = &mut songs[*place].added;
            *known = match (*known, song.added) {
                (Some(a), Some(b)) => Some(a.min(b)),
                (a, b) => a.or(b),
            };
        } else {
            places.insert(song.uri.clone(), songs.len());
            songs.push(song);
        }
    }
    songs
}

/// A date Spotify gives in milliseconds; 0 means it has none.
fn seconds(milliseconds: i64) -> Option<f64> {
    #[allow(clippy::cast_precision_loss)] // Dates stay exact far beyond today.
    (milliseconds > 0).then(|| milliseconds as f64 / 1000.0)
}

pub(crate) async fn limited<T, E: std::fmt::Display>(
    request: impl Future<Output = Result<T, E>>,
) -> Result<T, String> {
    match tokio::time::timeout(REQUEST_LIMIT, request).await {
        Ok(answer) => answer.map_err(|error| error.to_string()),
        Err(_) => Err("no answer in time".to_owned()),
    }
}

/// Runs `work` for every part, at most `limit` at a time. The answers come in
/// the order of the parts.
pub(crate) async fn at_once<P, T, F>(
    parts: Vec<P>,
    limit: usize,
    work: impl Fn(P) -> F,
) -> Vec<Result<T, String>>
where
    T: Send + 'static,
    F: Future<Output = Result<T, String>> + Send + 'static,
{
    let room = Arc::new(tokio::sync::Semaphore::new(limit));
    let mut tasks = tokio::task::JoinSet::new();
    for (place, part) in parts.into_iter().enumerate() {
        let room = Arc::clone(&room);
        let work = work(part);
        tasks.spawn(async move {
            let _room = room.acquire().await;
            (place, work.await)
        });
    }
    let mut answers = Vec::new();
    while let Some(done) = tasks.join_next().await {
        answers.push(done.unwrap_or_else(|error| (usize::MAX, Err(error.to_string()))));
    }
    answers.sort_by_key(|(place, _)| *place);
    answers.into_iter().map(|(_, answer)| answer).collect()
}

async fn liked_songs(session: &Session) -> Result<Vec<LibrarySong>, librespot_core::Error> {
    let uri = format!("spotify:user:{}:collection", session.username());
    let context = session.spclient().get_context(&uri).await?;
    Ok(context
        .pages
        .iter()
        .flat_map(|page| &page.tracks)
        .filter(|track| track.uri().starts_with(TRACK))
        .map(|track| LibrarySong {
            uri: track.uri().to_owned(),
            added: track
                .metadata
                .get("added_at")
                .and_then(|added| added.parse().ok())
                .and_then(seconds),
        })
        .collect())
}

/// The songs of a playlist, and whether the answer holds all of them.
async fn playlist_songs(
    session: &Session,
    uri: &str,
) -> Result<(Vec<LibrarySong>, bool), librespot_core::Error> {
    let SpotifyUri::Playlist { id, .. } = SpotifyUri::from_uri(uri)? else {
        return Ok((Vec::new(), true));
    };
    let answer = session.spclient().get_playlist(&id).await?;
    let playlist = SelectedListContent::parse_from_bytes(&answer)?;
    let songs = playlist
        .contents
        .items
        .iter()
        .filter(|item| item.uri().starts_with(TRACK))
        .map(|item| LibrarySong {
            uri: item.uri().to_owned(),
            added: seconds(item.attributes.timestamp()),
        })
        .collect();
    let held = playlist.contents.items.len();
    let all = usize::try_from(playlist.length()).is_ok_and(|length| length <= held);
    Ok((songs, all && !playlist.contents.truncated()))
}

/// The songs still to ask Spotify for, each one once.
fn missing(uris: &[String], known: impl Fn(&str) -> bool) -> Vec<String> {
    let mut seen = HashSet::new();
    uris.iter()
        .filter(|uri| uri.starts_with(TRACK) && seen.insert(uri.as_str()) && !known(uri))
        .cloned()
        .collect()
}

/// One kind of metadata for many songs. A song Spotify answers without data
/// has an empty answer; songs of a failed request have none.
async fn in_batches(
    session: &Session,
    uris: Vec<String>,
    kind: i32,
) -> Found<HashMap<String, Vec<u8>>> {
    let batches: Vec<_> = uris.chunks(BATCH).map(<[String]>::to_vec).collect();
    let answers = at_once(batches, AT_ONCE, |uris| {
        let session = session.clone();
        async move {
            let request = BatchedEntityRequest {
                entity_request: uris
                    .into_iter()
                    .map(|entity_uri| EntityRequest {
                        entity_uri,
                        query: vec![ExtensionQuery {
                            extension_kind: EnumOrUnknown::from_i32(kind),
                            ..Default::default()
                        }],
                        ..Default::default()
                    })
                    .collect(),
                ..Default::default()
            };
            limited(session.spclient().get_extended_metadata(request)).await
        }
    })
    .await;
    let mut all = Found {
        found: HashMap::new(),
        complete: true,
    };
    for answer in answers {
        match answer {
            Ok(answer) => all.found.extend(
                answer
                    .extended_metadata
                    .into_iter()
                    .flat_map(|array| array.extension_data)
                    .map(|data| {
                        let value = data.extension_data.into_option().unwrap_or_default().value;
                        (data.entity_uri, value)
                    }),
            ),
            Err(error) => {
                log::warn!("smart playlists: song data {kind} did not load: {error}");
                all.complete = false;
            }
        }
    }
    all
}

/// Field 1 of the attributes, a double, is the tempo in BPM.
fn tempo(attributes: &[u8]) -> Option<f64> {
    let mut input = protobuf::CodedInputStream::from_bytes(attributes);
    while let Ok(Some(tag)) = input.read_raw_tag_or_eof() {
        let (field, kind) = (tag >> 3, tag & 7);
        if (field, kind) == (1, 1) {
            let tempo = input.read_double().ok()?;
            return (20.0..=400.0).contains(&tempo).then_some(tempo);
        }
        let kind = protobuf::rt::WireType::new(kind)?;
        input.skip_field(kind).ok()?;
    }
    None
}

fn track(uri: &str, answer: &[u8]) -> Option<SpotifyTrack> {
    let track = Track::parse_from_bytes(answer).ok()?;
    if track.name().is_empty() {
        return None;
    }
    let artist_uri = track
        .artist
        .first()
        .and_then(|artist| librespot_core::SpotifyId::from_raw(artist.gid()).ok())
        .and_then(|id| SpotifyUri::Artist { id }.to_uri().ok())
        .unwrap_or_default();
    Some(SpotifyTrack {
        uri: uri.to_owned(),
        title: track.name().to_owned(),
        artists: track
            .artist
            .iter()
            .map(librespot_protocol::metadata::Artist::name)
            .collect::<Vec<_>>()
            .join(", "),
        artist_uri,
        album: track.album.name().to_owned(),
        duration_ms: u32::try_from(track.duration()).unwrap_or_default(),
    })
}

/// The slot the service keeps for [`Known`].
pub(crate) type KnownSlot = Arc<Mutex<Known>>;

#[cfg(test)]
mod tests {
    use super::*;

    fn song(uri: &str, added: Option<f64>) -> LibrarySong {
        LibrarySong {
            uri: uri.to_owned(),
            added,
        }
    }

    #[test]
    fn a_song_of_many_lists_counts_once_with_its_first_date() {
        let songs = merged(vec![
            vec![song("a", Some(50.0)), song("b", None)],
            vec![song("b", Some(7.0)), song("a", Some(20.0)), song("c", None)],
            vec![song("a", None)],
        ]);
        assert_eq!(
            songs,
            [song("a", Some(20.0)), song("b", Some(7.0)), song("c", None)]
        );
        assert_eq!(seconds(0), None);
        assert_eq!(seconds(1_500), Some(1.5));
    }

    #[test]
    fn a_like_made_here_changes_the_marks_of_that_account_only() {
        let uri = |name: &str| format!("{TRACK}{name}");
        let mut known = Known::default();
        let like = |uris: &[&str], saved| EditOutcome::SavedBatch {
            uris: uris.iter().map(|name| uri(name)).collect(),
            saved,
        };
        // Nothing is read yet, so there is nothing to keep up to date.
        known.follow_edit("me", &like(&["a"], true));
        assert!(known.liked_of("me").is_none());
        known.set_liked("me".into(), HashSet::from([uri("a"), uri("b")]));
        known.follow_edit("me", &like(&["b", "c"], true));
        known.follow_edit("other", &like(&["b"], false));
        known.follow_edit(
            "me",
            &EditOutcome::Saved {
                uri: uri("a"),
                saved: false,
            },
        );
        let liked = known.liked_of("me").unwrap();
        assert_eq!(*liked, HashSet::from([uri("b"), uri("c")]));
        assert!(known.liked_of("other").is_none());
    }

    #[test]
    fn the_tempo_is_found_between_other_fields() {
        let mut answer = vec![0x12, 0x02, 0x08, 0x01, 0x09];
        answer.extend(155.0_f64.to_le_bytes());
        assert_eq!(tempo(&answer), Some(155.0));
        // No data, a broken answer and an impossible value.
        assert_eq!(tempo(&[]), None);
        assert_eq!(tempo(&[0x09, 1, 2]), None);
        let mut zero = vec![0x09];
        zero.extend(0.0_f64.to_le_bytes());
        assert_eq!(tempo(&zero), None);
    }

    #[test]
    fn a_song_gets_its_title_artists_and_album() {
        use librespot_protocol::metadata::{Album, Artist};
        let artist = |name: &str| Artist {
            name: Some(name.to_owned()),
            gid: Some(vec![1; 16]),
            ..Default::default()
        };
        let answer = Track {
            name: Some("Time".to_owned()),
            artist: vec![artist("Pink Floyd"), artist("Guest")],
            album: Some(Album {
                name: Some("Live".to_owned()),
                ..Default::default()
            })
            .into(),
            duration: Some(413_000),
            ..Default::default()
        }
        .write_to_bytes()
        .unwrap();
        let found = track("spotify:track:4uLU6hMCjMI75M1A2tKUQC", &answer).unwrap();
        assert_eq!(found.title, "Time");
        assert_eq!(found.artists, "Pink Floyd, Guest");
        assert_eq!(found.album, "Live");
        assert_eq!(found.duration_ms, 413_000);
        assert!(found.artist_uri.starts_with("spotify:artist:"));
        assert!(track("spotify:track:4uLU6hMCjMI75M1A2tKUQC", &[]).is_none());
    }

    #[test]
    fn a_song_is_measured_in_its_own_preview_or_that_of_another_market() {
        use librespot_protocol::metadata::AudioFile;
        let file = |format, id: u8| AudioFile {
            file_id: Some(vec![id, 0x0f]),
            format: Some(EnumOrUnknown::new(format)),
            ..Default::default()
        };
        let mut song = Track {
            alternative: vec![Track {
                preview: vec![file(Format::MP3_96, 0xab)],
                ..Default::default()
            }],
            ..Default::default()
        };
        assert_eq!(
            preview(&song.write_to_bytes().unwrap()).as_deref(),
            Some("ab0f")
        );
        song.preview = vec![file(Format::OGG_VORBIS_96, 1), file(Format::MP3_96, 2)];
        assert_eq!(
            preview(&song.write_to_bytes().unwrap()).as_deref(),
            Some("020f")
        );
        assert_eq!(preview(&[]), None);
    }

    #[test]
    fn measured_tempos_are_kept_between_runs() {
        let folder = tempfile::tempdir().unwrap();
        let file = folder.path().join("spotify").join("tempos.json");
        let tempos = [Some(180.25), None, Some(181.0)];
        let slot = known(file.clone());
        {
            let mut first = slot.lock().unwrap();
            first.measured.insert("spotify:track:a".into(), tempos);
            first.measured.save();
        }
        let again = known(file.clone());
        assert_eq!(
            again.lock().unwrap().measured.songs()["spotify:track:a"],
            tempos
        );
        // A damaged file only means measuring again.
        std::fs::write(&file, b"{").unwrap();
        assert!(known(file).lock().unwrap().measured.songs().is_empty());
    }

    #[test]
    fn only_unknown_songs_are_asked_for_and_once() {
        let uris = ["spotify:track:a", "spotify:track:b", "spotify:episode:c"]
            .iter()
            .chain(&["spotify:track:b"])
            .map(|uri| (*uri).to_owned())
            .collect::<Vec<_>>();
        assert_eq!(
            missing(&uris, |uri| uri.ends_with('a')),
            ["spotify:track:b"]
        );
    }

    #[test]
    fn answers_keep_the_order_of_their_parts() {
        let runtime = tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap();
        let answers =
            runtime.block_on(at_once((0..12_u64).collect(), AT_ONCE, |part| async move {
                tokio::time::sleep(Duration::from_millis(12 - part)).await;
                if part == 3 {
                    Err("three".to_owned())
                } else {
                    Ok(part)
                }
            }));
        assert_eq!(answers.len(), 12);
        assert_eq!(answers[3], Err("three".to_owned()));
        assert_eq!(answers[11], Ok(11));
    }
}
