//! Playlists and Liked Songs that were sorted before, kept on this computer
//! so they open at once (2.3 beta 12). What changed on Spotify meanwhile is
//! read afterwards, and only the pages with new songs.

use std::{
    collections::{BTreeSet, HashMap},
    hash::{Hash, Hasher},
    path::{Path, PathBuf},
    sync::Arc,
    time::{SystemTime, UNIX_EPOCH},
};

use apricot_core::SongOrder;
use apricot_platform::SongTempo;
use librespot_core::{SpotifyUri, session::Session};
use librespot_protocol::playlist4_external::SelectedListContent;
use protobuf::Message;
use serde::{Deserialize, Serialize};

use crate::{
    CatalogItem, CatalogRequest, Collection,
    api::Api,
    catalog::PAGE,
    library_songs::{AT_ONCE, at_once, limited},
    sorted_lists::{occurrence, page},
};

/// Another version of the file, or of how tempos are measured, reads the
/// lists again.
const VERSION: u32 = 1;
/// After this time the whole list loads again: songs become unavailable and
/// get other names without a change of the list.
const FRESH_SECONDS: u64 = 7 * 24 * 60 * 60;
/// The lists of an account that are kept, about 0.5 MB for 1,000 songs.
const MOST_LISTS: usize = 20;

/// The tempo each song is sorted by and whether Spotify only names it, or
/// `None` when it has none. A song that is not here was not measured yet.
pub(crate) type KeptTempos = HashMap<String, Option<(f64, bool)>>;

/// A list with its songs in their own order.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
pub(crate) struct KeptList {
    version: u32,
    /// Unix seconds.
    read: u64,
    /// One mark for each place in the list, by the song and when it came.
    /// They tell what changed with a single request.
    marks: Vec<u64>,
    pub(crate) collection: Collection,
    pub(crate) tempos: KeptTempos,
}

impl KeptList {
    pub(crate) fn new(current: CurrentRows, tempos: KeptTempos) -> Self {
        Self {
            version: VERSION,
            read: current.read,
            marks: current.marks,
            collection: current.collection,
            tempos,
        }
    }

    fn rows(&self) -> &[CatalogItem] {
        &self.collection.page.items
    }

    /// Whether the list can show in `order` before Spotify answers. A few
    /// new songs may still wait for their tempo.
    pub(crate) fn can_show(&self, order: SongOrder) -> bool {
        let measured = |row: &&CatalogItem| self.tempos.contains_key(&row.uri);
        !order.by_tempo() || {
            let measured = self.rows().iter().filter(measured).count();
            measured * 10 >= self.rows().len() * 9
        }
    }

    pub(crate) fn is_fresh(&self) -> bool {
        now().saturating_sub(self.read) < FRESH_SECONDS
    }
}

/// The tempos of a kept list as sorting uses them.
pub(crate) fn known(tempos: &KeptTempos) -> HashMap<String, SongTempo> {
    tempos
        .iter()
        .filter_map(|(uri, tempo)| {
            let (bpm, about) = (*tempo)?;
            Some((uri.clone(), SongTempo { bpm, about }))
        })
        .collect()
}

fn now() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map_or(0, |time| time.as_secs())
}

/// The file of `list` in the folder of an account.
pub(crate) fn file(account: &Path, list: &CatalogRequest) -> Option<PathBuf> {
    let name = match list {
        CatalogRequest::LikedSongs { .. } => "liked",
        CatalogRequest::Playlist { uri, .. } => uri
            .strip_prefix("spotify:playlist:")
            .filter(|id| !id.is_empty() && id.bytes().all(|byte| byte.is_ascii_alphanumeric()))?,
        _ => return None,
    };
    Some(account.join("lists").join(format!("{name}.json")))
}

/// A missing or unreadable file only means that the list loads as a whole.
pub(crate) fn read(file: &Path) -> Option<KeptList> {
    apricot_storage::read_json::<KeptList>(file)
        .ok()
        .filter(|kept| kept.version == VERSION)
}

pub(crate) fn write(file: &Path, kept: &KeptList) {
    let written = serde_json::to_vec(kept)
        .map_err(|error| error.to_string())
        .and_then(|bytes| {
            apricot_storage::write_bytes_atomic(file, &bytes).map_err(|error| error.to_string())
        });
    if let Err(error) = written {
        log::warn!("a sorted list was not kept: {error}");
    }
    if let Some(folder) = file.parent() {
        remove_oldest(folder);
    }
}

fn remove_oldest(folder: &Path) {
    let Ok(entries) = std::fs::read_dir(folder) else {
        return;
    };
    let mut files: Vec<_> = entries
        .flatten()
        .filter(|entry| entry.path().extension().is_some_and(|kind| kind == "json"))
        .filter_map(|entry| Some((entry.metadata().ok()?.modified().ok()?, entry.path())))
        .collect();
    files.sort();
    let excess = files.len().saturating_sub(MOST_LISTS);
    for (_, file) in files.into_iter().take(excess) {
        let _ = std::fs::remove_file(file);
    }
}

/// The rows of a list as Spotify has them now, in its own order.
pub(crate) struct CurrentRows {
    pub(crate) collection: Collection,
    marks: Vec<u64>,
    read: u64,
}

impl CurrentRows {
    /// A list that was loaded as a whole. `places` were read before it, so a
    /// change in between is found the next time.
    pub(crate) fn whole(collection: Collection, places: Option<Vec<Place>>) -> Self {
        let marks = places
            .filter(|places| same_places(&collection.page.items, places))
            .map(|places| places.iter().map(|place| place.mark).collect())
            .unwrap_or_default();
        Self {
            collection,
            marks,
            read: now(),
        }
    }
}

/// One place of a list, from the request that names all of them.
#[derive(Clone, Debug, PartialEq, Eq)]
pub(crate) struct Place {
    uri: String,
    mark: u64,
}

impl Place {
    fn new(uri: &str, id: &[u8], added: &str) -> Self {
        let mut hasher = std::hash::DefaultHasher::new();
        (uri, id, added).hash(&mut hasher);
        Self {
            uri: uri.to_owned(),
            mark: hasher.finish(),
        }
    }
}

/// Whether the rows and the places are the same songs in the same order.
/// Spotify names a few songs by the URI of another market.
fn same_places(rows: &[CatalogItem], places: &[Place]) -> bool {
    let pairs = rows.iter().zip(places);
    let other = pairs.filter(|(row, place)| row.uri != place.uri).count();
    rows.len() == places.len() && other * 20 <= rows.len()
}

/// Every place of a playlist or Liked Songs with one request.
pub(crate) async fn places(session: &Session, list: &CatalogRequest) -> Option<Vec<Place>> {
    let read = async {
        match list {
            CatalogRequest::LikedSongs { .. } => {
                let uri = format!("spotify:user:{}:collection", session.username());
                let context = session.spclient().get_context(&uri).await?;
                let tracks = context.pages.iter().flat_map(|page| &page.tracks);
                let places = tracks.map(|track| {
                    let added = track.metadata.get("added_at").map_or("", String::as_str);
                    Place::new(track.uri(), &[], added)
                });
                Ok::<_, librespot_core::Error>(Some(places.collect()))
            }
            CatalogRequest::Playlist { uri, .. } => {
                let SpotifyUri::Playlist { id, .. } = SpotifyUri::from_uri(uri)? else {
                    return Ok(None);
                };
                let answer = session.spclient().get_playlist(&id).await?;
                let playlist = SelectedListContent::parse_from_bytes(&answer)?;
                let items = &playlist.contents.items;
                let all = !playlist.contents.truncated()
                    && usize::try_from(playlist.length()).is_ok_and(|length| length <= items.len());
                let places = items.iter().map(|item| {
                    let attributes = &item.attributes;
                    let added = attributes.timestamp().to_string();
                    Place::new(item.uri(), attributes.item_id(), &added)
                });
                Ok(all.then(|| places.collect()))
            }
            _ => Ok(None),
        }
    };
    match limited(read).await {
        Ok(places) => places,
        Err(error) => {
            log::warn!("the places of a list did not load: {error}");
            None
        }
    }
}

/// Where each row of a list comes from after a change.
#[derive(Debug, PartialEq, Eq)]
struct Changes {
    /// The kept row for each place, `None` for a new song.
    rows: Vec<Option<usize>>,
    /// The pages that have the new songs, without the first one.
    pages: BTreeSet<u64>,
}

fn changes(kept: &[u64], places: &[Place]) -> Changes {
    // The same song may be in a playlist more than once.
    let mut known: HashMap<u64, Vec<usize>> = HashMap::new();
    for (row, mark) in kept.iter().enumerate().rev() {
        known.entry(*mark).or_default().push(row);
    }
    let rows: Vec<_> = places
        .iter()
        .map(|place| known.get_mut(&place.mark).and_then(Vec::pop))
        .collect();
    let pages = (0..)
        .zip(&rows)
        .filter(|(_, row)| row.is_none())
        .map(|(place, _): (u64, _)| place / PAGE)
        .filter(|page| *page > 0)
        .collect();
    Changes { rows, pages }
}

/// The kept list with what changed on Spotify since. `None` when it has to
/// load as a whole.
pub(crate) async fn updated(
    api: &Arc<Api>,
    session: &Session,
    list: &CatalogRequest,
    kept: &KeptList,
    places: &[Place],
) -> Option<CurrentRows> {
    if kept.marks.len() != kept.rows().len() || !kept.is_fresh() {
        return None;
    }
    let changes = changes(&kept.marks, places);
    // Loading most of the pages one by one is no faster than all of them.
    if changes.pages.len() as u64 * PAGE * 2 > places.len() as u64 {
        return None;
    }
    // The first page also has the name, the rights and the length.
    let first = page(api, session, list, 0).await.ok()?;
    let numbers: Vec<_> = changes.pages.iter().copied().collect();
    let answers = at_once(numbers, AT_ONCE, |number| {
        let (api, session, list) = (Arc::clone(api), session.clone(), list.clone());
        async move {
            let answer = page(&api, &session, &list, number * PAGE).await;
            answer
                .map(|answer| (number, answer.page.items))
                .map_err(|error| error.to_string())
        }
    })
    .await;
    let mut pages = HashMap::new();
    for answer in answers {
        let (number, rows) = answer.ok()?;
        pages.insert(number, rows);
    }
    let collection = merged(kept.rows(), &changes, places, first, &pages)?;
    log::info!(
        "a kept list of {} songs is current, {} pages loaded",
        collection.page.items.len(),
        pages.len() + 1
    );
    Some(CurrentRows {
        collection,
        marks: places.iter().map(|place| place.mark).collect(),
        read: kept.read,
    })
}

/// Puts the list together, unless its parts do not fit: then it changed in
/// between.
fn merged(
    kept: &[CatalogItem],
    changes: &Changes,
    places: &[Place],
    mut first: Collection,
    pages: &HashMap<u64, Vec<CatalogItem>>,
) -> Option<Collection> {
    let mut rows = Vec::with_capacity(places.len());
    for (number, (place, row)) in (0_u64..).zip(places.iter().zip(&changes.rows)) {
        rows.push(if let Some(row) = row {
            kept.get(*row)?.clone()
        } else {
            let page = match number / PAGE {
                0 => &first.page.items,
                page => pages.get(&page)?,
            };
            let row = page.get(usize::try_from(number % PAGE).ok()?)?;
            (row.uri == place.uri).then(|| row.clone())?
        });
    }
    let start = first.page.items.iter().map(occurrence);
    let fits = first.page.total == Some(rows.len() as u64)
        && first.page.items.len() <= rows.len()
        && start.eq(rows.iter().take(first.page.items.len()).map(occurrence));
    if !fits {
        return None;
    }
    first.page.items = rows;
    first.page.next_offset = None;
    Some(first)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::CatalogPage;

    fn place(uri: &str, added: &str) -> Place {
        Place::new(uri, &[], added)
    }

    fn row(uri: &str, name: &str) -> CatalogItem {
        CatalogItem {
            name: name.to_owned(),
            ..crate::catalog::parse_item(&serde_json::json!({ "uri": uri }))
        }
    }

    fn first_page(rows: Vec<CatalogItem>, total: u64) -> Collection {
        Collection {
            page: CatalogPage {
                items: rows,
                total: Some(total),
                next_offset: Some(PAGE),
            },
            ..Collection::default()
        }
    }

    /// 120 songs; then one is gone, one is new at the start and one at the
    /// end.
    #[test]
    fn a_changed_list_loads_only_the_pages_with_new_songs() {
        let before: Vec<_> = (0..120).map(|n| place(&format!("s{n}"), "1")).collect();
        let kept: Vec<_> = (0..120).map(|n| row(&format!("s{n}"), "kept")).collect();
        let marks: Vec<_> = before.iter().map(|place| place.mark).collect();

        let same = changes(&marks, &before);
        assert!(same.pages.is_empty() && same.rows.iter().all(Option::is_some));

        let mut now = before.clone();
        now.remove(60);
        now.insert(0, place("new", "2"));
        now.push(place("s3", "2"));
        let changed = changes(&marks, &now);
        assert_eq!(changed.pages, BTreeSet::from([2]));
        assert_eq!(changed.rows[..2], [None, Some(0)]);

        let page = |from: usize, to: usize| -> Vec<_> {
            now[from..to].iter().map(|p| row(&p.uri, "read")).collect()
        };
        let pages = HashMap::from([(2, page(100, 121))]);
        let list = merged(&kept, &changed, &now, first_page(page(0, 50), 121), &pages).unwrap();
        let uris: Vec<_> = list.page.items.iter().map(|row| &row.uri).collect();
        assert_eq!(uris, now.iter().map(|place| &place.uri).collect::<Vec<_>>());
        assert_eq!(list.page.items[0].name, "read");
        assert_eq!(list.page.items[1].name, "kept");
        assert_eq!(list.page.items[120].name, "read");
        assert_eq!(list.page.next_offset, None);

        // Another length or start means that it changed once more.
        assert!(merged(&kept, &changed, &now, first_page(page(0, 50), 122), &pages).is_none());
        assert!(merged(&kept, &changed, &now, first_page(page(1, 51), 121), &pages).is_none());
    }

    #[test]
    fn a_list_shows_at_once_only_in_an_order_it_knows() {
        let folder = tempfile::tempdir().unwrap();
        let request = CatalogRequest::Playlist {
            uri: "spotify:playlist:a1".into(),
            offset: 0,
        };
        let file = file(folder.path(), &request).unwrap();
        assert!(read(&file).is_none());
        let rows = vec![row("a", "A"), row("b", "B")];
        let current = CurrentRows::whole(
            first_page(rows, 2),
            Some(vec![place("a", "1"), place("b", "1")]),
        );
        let mut kept = KeptList::new(current, HashMap::new());
        assert_eq!(kept.marks.len(), 2);
        assert!(kept.can_show(SongOrder::Artist) && !kept.can_show(SongOrder::FastestFirst));
        kept.tempos = HashMap::from([
            ("a".to_owned(), Some((174.25, true))),
            ("b".to_owned(), None),
        ]);
        write(&file, &kept);
        let kept = read(&file).unwrap();
        assert!(kept.can_show(SongOrder::FastestFirst) && kept.is_fresh());
        assert_eq!(known(&kept.tempos).len(), 1);
        std::fs::write(&file, b"broken").unwrap();
        assert!(read(&file).is_none());
        let outside = CatalogRequest::Playlist {
            uri: "spotify:playlist:../x".into(),
            offset: 0,
        };
        assert_eq!(super::file(folder.path(), &outside), None);
    }
}
