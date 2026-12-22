//! A playlist or Liked Songs, whole and sorted (2.3 beta 10). Nothing changes
//! on Spotify: only the rows Apricot shows and plays have another order.

use std::{
    collections::{BTreeMap, HashMap},
    path::{Path, PathBuf},
    sync::{
        Arc, Mutex, PoisonError,
        atomic::{AtomicBool, AtomicUsize, Ordering},
    },
    time::Duration,
};

use apricot_core::{SongFacts, SongOrder, SpotifyStamp, sort_songs};
use apricot_platform::{SongTempo, sorting_tempo};
use librespot_core::session::Session;

use crate::{
    CatalogItem, CatalogRequest, CatalogResult, Collection, Found, ItemKind, SpotifyError,
    SpotifyService,
    api::{Api, ApiError},
    catalog,
    library_songs::{AT_ONCE, at_once},
};

/// Loading the rows of the longest lists.
const ROWS_LIMIT: Duration = Duration::from_secs(600);
/// A page that Spotify did not give is asked for again so many times.
const PAGE_ATTEMPTS: u32 = 3;

/// A list that is being sorted. Dropping it ends the work.
#[derive(Debug, Default)]
pub struct Sorting {
    /// The order the list will have.
    pub order: SongOrder,
    cancel: Arc<AtomicBool>,
    measured: Arc<AtomicUsize>,
}

impl Sorting {
    /// How many percent of the tempos are measured.
    #[must_use]
    pub fn percent(&self) -> usize {
        self.measured.load(Ordering::Acquire)
    }
}

impl Drop for Sorting {
    fn drop(&mut self) {
        self.cancel.store(true, Ordering::Release);
    }
}

/// The answer: every row of the list in `order`.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SortedList {
    pub collection: Collection,
    pub order: SongOrder,
    /// Its songs in their own order, for [`restore_order`].
    pub original: Vec<Occurrence>,
    /// `false` when some tempos could not be read or measured now.
    pub complete: bool,
}

impl SortedList {
    /// How many songs are at the end because their tempo is not known.
    #[must_use]
    pub fn without_tempo(&self) -> usize {
        if !self.order.by_tempo() {
            return 0;
        }
        let rows = self.collection.page.items.iter();
        rows.filter(|row| row.bpm.is_none()).count()
    }
}

impl SpotifyService {
    /// Reads all of `list` (a playlist or Liked Songs) and sorts it. The
    /// answer is `SpotifyEvent::Catalog` with `stamp`, unless the returned
    /// [`Sorting`] was dropped.
    #[must_use]
    pub fn load_sorted(
        self: &Arc<Self>,
        stamp: SpotifyStamp,
        list: CatalogRequest,
        order: SongOrder,
        ffmpeg: Option<PathBuf>,
    ) -> Sorting {
        let mut sorting = Sorting::default();
        sorting.order = order;
        let service = Arc::clone(self);
        let cancel = Arc::clone(&sorting.cancel);
        let measured = Arc::clone(&sorting.measured);
        std::thread::spawn(move || {
            let result = service.sorted(&list, order, ffmpeg.as_deref(), &cancel, &measured);
            if cancel.load(Ordering::Acquire) {
                return;
            }
            if let Err(error) = &result {
                log::warn!("sorting a list failed: {error:?}");
            }
            service.emit_catalog(stamp, result.map(CatalogResult::Sorted));
        });
        sorting
    }

    fn sorted(
        &self,
        list: &CatalogRequest,
        order: SongOrder,
        ffmpeg: Option<&Path>,
        cancel: &AtomicBool,
        measured: &Arc<AtomicUsize>,
    ) -> Result<SortedList, SpotifyError> {
        if self.connected_account().is_none() {
            return Err(SpotifyError::NoCredentials);
        }
        let api = self.library_api_shared();
        let mut collection = self
            .waiting(cancel, ROWS_LIMIT, |session| {
                whole_list(api, session, list.clone())
            })
            .map_err(SpotifyError::Service)?;
        let rows = &mut collection.page.items;
        // One request marks all rows "liked"; without it they do not say so.
        if rows.iter().any(|row| row.saved.is_none())
            && let Ok(liked) = self.liked_uris(cancel)
        {
            for row in rows.iter_mut().filter(|row| row.kind == ItemKind::Track) {
                row.saved.get_or_insert(liked.contains(&row.uri));
            }
        }
        let mut complete = true;
        let mut tempos = HashMap::new();
        if order.by_tempo() {
            let uris: Vec<_> = rows.iter().map(|row| row.uri.clone()).collect();
            let answer = self.sorting_tempos(&uris, ffmpeg, cancel, measured);
            complete = answer.complete;
            tempos = answer.found;
        }
        let original = rows.iter().map(occurrence).collect();
        sort_rows(rows, order, &tempos);
        Ok(SortedList {
            collection,
            order,
            original,
            complete,
        })
    }

    /// One tempo for each song: the one the user chose, or as three measured sections agree, or
    /// about the one Spotify names when the song has no preview, nothing agrees or `ffmpeg` is
    /// missing.
    pub fn sorting_tempos(
        &self,
        uris: &[String],
        ffmpeg: Option<&Path>,
        cancel: &AtomicBool,
        measured: &Arc<AtomicUsize>,
    ) -> Found<HashMap<String, SongTempo>> {
        let named = self.song_tempos(uris, cancel).unwrap_or_default();
        let sections = ffmpeg.map(|ffmpeg| self.measured_tempos(uris, ffmpeg, cancel, measured));
        let mut found: HashMap<_, _> = uris
            .iter()
            .filter_map(|uri| {
                let sections = sections.as_ref().and_then(|known| known.found.get(uri));
                let tempo = sorting_tempo(sections, named.found.get(uri).copied())?;
                Some((uri.clone(), tempo))
            })
            .collect();
        let chosen = self.tempo_corrections.load().into_iter();
        found.extend(
            chosen
                .filter(|(uri, _)| uri.starts_with("spotify:"))
                .map(|(uri, tempo)| (uri, SongTempo::sure(tempo))),
        );
        Found {
            found,
            complete: named.complete && sections.is_none_or(|sections| sections.complete),
        }
    }
}

/// One song of a list: its place there when Spotify names it, and its URI.
pub type Occurrence = (Option<String>, String);

#[must_use]
pub fn occurrence(row: &CatalogItem) -> Occurrence {
    (row.uid.clone(), row.uri.clone())
}

/// The row of a song after the list changed, or the first row.
#[must_use]
pub fn row_of(rows: &[CatalogItem], song: Option<&Occurrence>) -> usize {
    let Some((uid, uri)) = song else {
        return 0;
    };
    let exact = |row: &CatalogItem| row.uid == *uid && row.uri == *uri;
    rows.iter()
        .position(exact)
        .or_else(|| rows.iter().position(|row| row.uri == *uri))
        .unwrap_or(0)
}

/// Puts the rows of a sorted list back in the order of the list itself.
pub fn restore_order(rows: &mut [CatalogItem], original: &[Occurrence]) {
    let places: HashMap<_, _> = original
        .iter()
        .enumerate()
        .map(|(place, song)| (song, place))
        .collect();
    rows.sort_by_cached_key(|row| places.get(&occurrence(row)).copied().unwrap_or(usize::MAX));
    for row in rows {
        row.bpm = None;
        row.about_bpm = false;
    }
}

#[allow(clippy::cast_possible_truncation, clippy::cast_sign_loss)] // 20 to 400 BPM.
fn shown_bpm(tempo: f64) -> u16 {
    tempo.round() as u16
}

/// Gives the song in row `place` another tempo wherever the list has it and
/// moves it where it belongs now. Returns its new row.
pub fn change_tempo(
    rows: &mut Vec<CatalogItem>,
    order: SongOrder,
    place: usize,
    tempo: f64,
) -> usize {
    let Some(uri) = rows.get(place).map(|row| row.uri.clone()) else {
        return place;
    };
    let mut places: Vec<_> = std::mem::take(rows).into_iter().enumerate().collect();
    for (_, row) in places.iter_mut().filter(|(_, row)| row.uri == uri) {
        row.bpm = Some(shown_bpm(tempo));
        row.about_bpm = false;
    }
    sort_songs(&mut places, order, |(_, row)| SongFacts {
        title: &row.name,
        artist: &row.subtitle,
        album: &row.album,
        added: None,
        tempo: row.bpm.map(f64::from),
        seconds: None,
    });
    let moved = places.iter().position(|(before, _)| *before == place);
    rows.extend(places.into_iter().map(|(_, row)| row));
    moved.unwrap_or(place)
}

#[allow(clippy::cast_precision_loss)] // Dates and lengths are far below 2^52.
fn sort_rows(rows: &mut Vec<CatalogItem>, order: SongOrder, tempos: &HashMap<String, SongTempo>) {
    for row in rows.iter_mut() {
        let tempo = tempos.get(&row.uri);
        row.bpm = tempo.map(|tempo| shown_bpm(tempo.bpm));
        row.about_bpm = tempo.is_some_and(|tempo| tempo.about);
    }
    sort_songs(rows, order, |row| SongFacts {
        title: &row.name,
        artist: &row.subtitle,
        album: &row.album,
        added: row.added.map(|added| added as f64),
        tempo: row.bpm.map(f64::from),
        seconds: row.duration_ms.map(|length| length as f64 / 1000.0),
    });
}

/// Every row of a playlist or Liked Songs. When songs come or go meanwhile,
/// the pages do not fit together and the list loads once more.
async fn whole_list(
    api: Arc<Api>,
    session: Session,
    list: CatalogRequest,
) -> Result<Collection, String> {
    let (collection, changed) = all_pages(&api, &session, &list).await?;
    if !changed {
        return Ok(collection);
    }
    log::info!("a list changed while it loaded, once more");
    match all_pages(&api, &session, &list).await? {
        (collection, false) => Ok(collection),
        _ => Err("the list keeps changing".into()),
    }
}

/// The pages after the first load a few at a time. `true` when the length of
/// the list changed between them.
async fn all_pages(
    api: &Arc<Api>,
    session: &Session,
    list: &CatalogRequest,
) -> Result<(Collection, bool), String> {
    let mut collection = page(api, session, list, 0)
        .await
        .map_err(|error| error.to_string())?;
    let (Some(step), Some(total)) = (collection.page.next_offset, collection.page.total) else {
        return Ok((collection, false));
    };
    let offsets: Vec<u64> = (step..total)
        .step_by(usize::try_from(step).unwrap_or(usize::MAX).max(1))
        .collect();
    let pages = at_once(offsets, AT_ONCE, |offset| {
        let (api, session, list) = (Arc::clone(api), session.clone(), list.clone());
        async move {
            let mut attempt = 1;
            loop {
                match page(&api, &session, &list, offset).await {
                    Ok(collection) => return Ok(collection.page),
                    Err(error) if attempt >= PAGE_ATTEMPTS => return Err(error.to_string()),
                    Err(_) => tokio::time::sleep(Duration::from_secs(1 << attempt)).await,
                }
                attempt += 1;
            }
        }
    })
    .await;
    let mut changed = false;
    for page in pages {
        let page = page?;
        changed |= page.total != Some(total);
        collection.page.items.extend(page.items);
    }
    collection.page.next_offset = None;
    Ok((collection, changed))
}

async fn page(
    api: &Api,
    session: &Session,
    list: &CatalogRequest,
    offset: u64,
) -> Result<Collection, ApiError> {
    match list {
        CatalogRequest::Playlist { uri, .. } => catalog::playlist(api, session, uri, offset).await,
        CatalogRequest::LikedSongs { .. } => Ok(Collection {
            page: catalog::liked_songs(api, session, offset).await?,
            ..Collection::default()
        }),
        _ => Err(ApiError::Shape("this list cannot be sorted".into())),
    }
}

/// The orders the user chose, by the context of the list.
type Orders = BTreeMap<String, SongOrder>;

fn read_orders(file: &Path) -> Orders {
    apricot_storage::read_json(file).unwrap_or_default()
}

/// The order the list `context` was last sorted in.
#[must_use]
pub fn list_order(context: &str) -> SongOrder {
    crate::settings::file("orders.json")
        .and_then(|file| read_orders(&file).remove(context))
        .unwrap_or_default()
}

/// Keeps the order of the list `context` for the next time it opens.
pub fn remember_list_order(context: &str, order: SongOrder) {
    if let Some(file) = crate::settings::file("orders.json") {
        keep_order(&file, context, order);
    }
}

/// Two lists may keep their order at the same time.
static ORDER_CHANGES: Mutex<()> = Mutex::new(());

fn keep_order(file: &Path, context: &str, order: SongOrder) {
    let _changes = ORDER_CHANGES.lock().unwrap_or_else(PoisonError::into_inner);
    let mut orders: Orders = match apricot_storage::read_json_to_change(file) {
        Ok(orders) => orders,
        Err(error) => {
            log::warn!("the order of a list was not saved: {error}");
            return;
        }
    };
    let before = if order == SongOrder::Original {
        orders.remove(context)
    } else {
        orders.insert(context.to_owned(), order)
    };
    if before.unwrap_or_default() == order {
        return;
    }
    if let Err(error) = apricot_storage::write_json_atomic(file, &orders) {
        log::warn!("the order of a list was not saved: {error}");
    }
}

/// How many songs are measured per minute, and the size of a preview: what a
/// long list costs the first time.
const MEASURED_PER_MINUTE: u64 = 1000;
const PREVIEWS_PER_GIGABYTE: u64 = 3000;
/// Fewer songs than this are measured without asking.
const ASKED_FROM: u64 = 2000;

/// What sorting by tempo costs when many songs are not measured yet.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct MeasuringCost {
    pub songs: u64,
    pub minutes: u64,
    pub gigabytes: u64,
}

impl SpotifyService {
    /// Whether to ask before a list of `songs` is sorted by tempo. The rows
    /// that are loaded tell how many of all are measured already; the others
    /// cannot all be when fewer songs were ever measured.
    #[must_use]
    pub fn measuring_cost(&self, songs: u64, rows: &[CatalogItem]) -> Option<MeasuringCost> {
        let loaded = rows.len() as u64;
        let unmeasured = self.unmeasured(rows.iter().map(|row| row.uri.as_str()));
        if loaded >= songs {
            return cost(unmeasured);
        }
        let likely = (songs * unmeasured).checked_div(loaded).unwrap_or(songs);
        cost(likely.max(songs.saturating_sub(self.measured_count())))
    }

    /// The same for songs that are all known.
    #[must_use]
    pub fn measuring_cost_of(&self, uris: &[String]) -> Option<MeasuringCost> {
        cost(self.unmeasured(uris.iter().map(String::as_str)))
    }
}

fn cost(songs: u64) -> Option<MeasuringCost> {
    (songs >= ASKED_FROM).then(|| MeasuringCost {
        songs,
        minutes: songs.div_ceil(MEASURED_PER_MINUTE),
        gigabytes: songs.div_ceil(PREVIEWS_PER_GIGABYTE),
    })
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CatalogPage;

    #[test]
    fn rows_sort_by_tempo_and_say_it() {
        let row = |uri: &str| CatalogItem {
            bpm: Some(1),
            ..catalog::parse_item(&serde_json::json!({ "uri": uri }))
        };
        let mut rows = vec![row("a"), row("b"), row("c")];
        let about = SongTempo {
            bpm: 174.4,
            about: true,
        };
        let sure = SongTempo::sure(99.6);
        let tempos = HashMap::from([("a".to_owned(), about), ("c".to_owned(), sure)]);
        sort_rows(&mut rows, SongOrder::SlowestFirst, &tempos);
        let shown: Vec<_> = rows.iter().map(|row| (row.uri.as_str(), row.bpm)).collect();
        assert_eq!(shown, [("c", Some(100)), ("a", Some(174)), ("b", None)]);
        assert_eq!(
            [0, 1, 2].map(|row| rows[row].about_bpm),
            [false, true, false]
        );
        // "Incorrect tempo" moves the song where it belongs, and it is sure.
        let mut corrected = rows.clone();
        let place = change_tempo(&mut corrected, SongOrder::SlowestFirst, 1, 87.0);
        assert_eq!((place, corrected[0].bpm), (0, Some(87)));
        assert!(!corrected[0].about_bpm);
        let place = change_tempo(&mut corrected, SongOrder::SlowestFirst, 2, 95.0);
        assert_eq!((place, corrected[place].uri.as_str()), (1, "b"));
        let list = SortedList {
            collection: Collection {
                page: CatalogPage {
                    items: rows,
                    ..CatalogPage::default()
                },
                ..Collection::default()
            },
            order: SongOrder::SlowestFirst,
            original: Vec::new(),
            complete: true,
        };
        assert_eq!(list.without_tempo(), 1);
        // The original order comes back without the songs removed since.
        let mut rows = list.collection.page.items;
        let selected = occurrence(&rows[1]);
        let original: Vec<_> = ["x", "a", "b", "c"]
            .map(|uri| (None, uri.to_owned()))
            .into();
        restore_order(&mut rows, &original);
        let shown: Vec<_> = rows.iter().map(|row| (row.uri.as_str(), row.bpm)).collect();
        assert_eq!(shown, [("a", None), ("b", None), ("c", None)]);
        assert_eq!(row_of(&rows, Some(&selected)), 0);
    }

    #[test]
    fn the_order_of_a_list_is_kept_until_it_is_original_again() {
        let folder = tempfile::tempdir().unwrap();
        let file = folder.path().join("spotify").join("orders.json");
        keep_order(&file, "a", SongOrder::Original);
        assert!(!file.exists());
        keep_order(&file, "a", SongOrder::FastestFirst);
        keep_order(&file, "b", SongOrder::Artist);
        keep_order(&file, "a", SongOrder::Original);
        assert_eq!(
            read_orders(&file),
            Orders::from([("b".to_owned(), SongOrder::Artist)])
        );
    }
}
