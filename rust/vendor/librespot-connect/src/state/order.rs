//! ApricotPlayer patch: lists play in the order they are shown in.
//!
//! Spotify resolves some lists in another order than its own applications
//! show: playlists it mixes itself (`harmonize`), and Liked Songs that were
//! added in the same second, such as a whole album.
use crate::{
    core::Error,
    protocol::{context::Context, playlist4_external::SelectedListContent},
    state::{
        ConnectState,
        context::ContextType,
        metadata::Metadata,
        provider::IsProvider,
        tracks::IDENTIFIER_DELIMITER,
    },
};
use std::collections::HashMap;

/// A song of a list as it is shown.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct ShownTrack {
    /// The Spotify URI of the song.
    pub uri: String,
    /// Its occurrence in the list, empty when that is not known.
    pub uid: String,
}

/// The places of `tracks` (URI and UID) in the order of `shown`. Songs that
/// are not shown keep their order: before all shown ones when they come
/// first now, such as a song liked meanwhile, otherwise after them.
fn places<'a>(
    tracks: impl Iterator<Item = (&'a str, &'a str)>,
    shown: &[ShownTrack],
) -> Vec<usize> {
    let mut known: HashMap<&str, Vec<(usize, &str)>> = HashMap::new();
    let mut count = 0;
    for (place, (uri, uid)) in tracks.enumerate() {
        known.entry(uri).or_default().push((place, uid));
        count += 1;
    }

    let mut order = Vec::with_capacity(count);
    let mut listed = vec![false; count];
    for track in shown {
        let Some(same) = known.get_mut(track.uri.as_str()).filter(|s| !s.is_empty()) else {
            continue;
        };
        let exact = same.iter().position(|(_, uid)| *uid == track.uid);
        let (place, _) = same.remove(exact.unwrap_or_default());
        listed[place] = true;
        order.push(place);
    }

    let first = listed.iter().position(|listed| *listed).unwrap_or(count);
    let mut all: Vec<usize> = (0..first).collect();
    all.append(&mut order);
    all.extend((first..count).filter(|place| !listed[*place]));
    all
}

fn is_ordered(places: &[usize]) -> bool {
    places.iter().enumerate().all(|(at, place)| at == *place)
}

/// Spotify mixes this playlist: it plays in another order than it is shown.
pub(crate) fn is_mixed(context: &Context) -> bool {
    context
        .metadata
        .get("harmonize")
        .is_some_and(|value| value == "true")
}

/// The songs of a playlist in their own order.
pub(crate) fn playlist_order(playlist: &SelectedListContent) -> Vec<ShownTrack> {
    playlist
        .contents
        .items
        .iter()
        .map(|item| ShownTrack {
            uri: item.uri().to_owned(),
            uid: item
                .attributes
                .item_id()
                .iter()
                .map(|byte| format!("{byte:02x}"))
                .collect(),
        })
        .collect()
}

/// Puts the songs of a context that came as one page in the order of `shown`.
pub(crate) fn order_context(context: &mut Context, shown: &[ShownTrack]) {
    let [page] = context.pages.as_mut_slice() else {
        return;
    };
    let order = places(page.tracks.iter().map(|t| (t.uri(), t.uid())), shown);
    page.tracks = order
        .into_iter()
        .map(|place| page.tracks[place].clone())
        .collect();
}

impl ConnectState {
    /// Remembers how the playing list is shown, until another one loads.
    pub fn set_shown_order(&mut self, shown: Vec<ShownTrack>) {
        self.shown_order = shown;
    }

    /// Puts the songs of the list in the order it is shown in; `false` when
    /// they are already, or while they are shuffled.
    pub fn apply_shown_order(&mut self) -> bool {
        let shown = std::mem::take(&mut self.shown_order);
        let ordered = self.order_default_context(&shown);
        self.shown_order = shown;
        ordered
    }

    fn order_default_context(&mut self, shown: &[ShownTrack]) -> bool {
        let Some(ctx) = self.context.as_mut() else {
            return false;
        };
        if shown.is_empty() || ctx.tracks.is_shuffled() {
            return false;
        }
        let order = places(
            ctx.tracks
                .iter()
                .map(|track| (track.uri.as_str(), track.uid.as_str())),
            shown,
        );
        if is_ordered(&order) {
            return false;
        }
        let tracks: Vec<_> = order
            .into_iter()
            .enumerate()
            .map(|(index, place)| {
                let mut track = ctx.tracks[place].clone();
                track.set_context_index(index);
                track
            })
            .collect();
        ctx.tracks = tracks.into();
        true
    }

    /// More of the playing list is shown: what comes next follows it. A
    /// queue the user arranged, and a song from outside the list, stay as
    /// they are; the order then counts from the next song that is chosen.
    pub fn follow_shown_order(&mut self, shown: Vec<ShownTrack>) -> Result<bool, Error> {
        self.set_shown_order(shown);
        if self.shuffling_context()
            || !matches!(self.active_context, ContextType::Default)
            || !self.plays_on_in_list_order()
            || !self.apply_shown_order()
        {
            return Ok(false);
        }
        let place = self.current_track(|track| self.position_in_context(track));
        let Some((_, index)) = place else {
            return Ok(false);
        };
        self.reset_playback_to_position(Some(index))?;
        Ok(true)
    }

    /// The upcoming songs of the list are the ones after the current one.
    fn plays_on_in_list_order(&self) -> bool {
        let current = self.current_track(|track| self.position_in_context(track));
        let (Some((ContextType::Default, index)), Ok(ctx)) =
            (current, self.get_context(ContextType::Default))
        else {
            return false;
        };
        let mut next = self
            .next_tracks()
            .iter()
            .filter(|track| !track.is_queue())
            .take_while(|track| !track.uid.starts_with(IDENTIFIER_DELIMITER))
            .peekable();
        for track in ctx.tracks.iter().skip(index + 1) {
            if next.next_if(|next| next.uid == track.uid).is_none() && !self.cannot_play(track) {
                break;
            }
        }
        next.peek().is_none()
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::protocol::{context_page::ContextPage, context_track::ContextTrack};

    fn shown(rows: &[(&str, &str)]) -> Vec<ShownTrack> {
        rows.iter()
            .map(|(uri, uid)| ShownTrack {
                uri: (*uri).to_owned(),
                uid: (*uid).to_owned(),
            })
            .collect()
    }

    #[test]
    fn songs_follow_the_shown_rows_and_the_others_keep_their_place() {
        let tracks = ["new", "c", "a", "late", "b", "later"];
        let order = places(
            tracks.iter().map(|uri| (*uri, "")),
            &shown(&[("a", ""), ("gone", ""), ("b", ""), ("c", "")]),
        );
        let order: Vec<_> = order.into_iter().map(|place| tracks[place]).collect();
        assert_eq!(order, ["new", "a", "b", "c", "late", "later"]);
    }

    #[test]
    fn a_song_that_is_there_twice_is_told_apart_by_its_occurrence() {
        let tracks = [("a", "1"), ("b", "2"), ("a", "3")];
        let rows = shown(&[("a", "3"), ("a", "1"), ("b", "2")]);
        assert_eq!(places(tracks.into_iter(), &rows), [2, 0, 1]);
        // Liked Songs and personal mixes have other occurrences here.
        let rows = shown(&[("b", "x"), ("a", "y"), ("a", "z")]);
        assert_eq!(places(tracks.into_iter(), &rows), [1, 0, 2]);
        assert!(is_ordered(&places(tracks.into_iter(), &[])));
    }

    #[test]
    fn a_mixed_playlist_gets_back_its_own_order() {
        let track = |uri: &str, uid: &str| ContextTrack {
            uri: Some(uri.to_owned()),
            uid: Some(uid.to_owned()),
            ..Default::default()
        };
        let mut context = Context {
            pages: vec![ContextPage {
                tracks: vec![track("a", "9906"), track("c", "f50c"), track("b", "1aee")],
                ..Default::default()
            }],
            ..Default::default()
        };
        assert!(!is_mixed(&context));
        context
            .metadata
            .insert("harmonize".to_owned(), "true".to_owned());
        assert!(is_mixed(&context));

        let mut playlist = SelectedListContent::new();
        for (uri, id) in [("a", [0x99, 0x06]), ("b", [0x1a, 0xee]), ("c", [0xf5, 0x0c])] {
            let mut item = crate::protocol::playlist4_external::Item::new();
            item.set_uri(uri.to_owned());
            item.attributes
                .mut_or_insert_default()
                .set_item_id(id.to_vec());
            playlist.contents.mut_or_insert_default().items.push(item);
        }
        let order = playlist_order(&playlist);
        assert_eq!(order[1], shown(&[("b", "1aee")])[0]);
        order_context(&mut context, &order);
        let uris: Vec<_> = context.pages[0].tracks.iter().map(|t| t.uri()).collect();
        assert_eq!(uris, ["a", "b", "c"]);
    }
}
