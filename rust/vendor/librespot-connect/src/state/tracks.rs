use crate::{
    core::{Error, SpotifyUri},
    protocol::player::ProvidedTrack,
    state::{
        ConnectState, SPOTIFY_MAX_NEXT_TRACKS_SIZE, SPOTIFY_MAX_PREV_TRACKS_SIZE, StateError,
        context::ContextType,
        metadata::Metadata,
        provider::{IsProvider, Provider},
    },
};
use protobuf::MessageField;
use rand::Rng;

#[cfg(test)]
mod regression_tests {
    use super::*;
    use crate::protocol::{connect::Device, connect::PutStateRequest, player::PlayerState};
    use crate::state::{ShownTrack, context::StateContext};

    fn state() -> ConnectState {
        state_with(3)
    }

    fn song_uri(name: &str, index: usize) -> String {
        format!("spotify:track:{:0>22}", format!("{name}{index}"))
    }

    fn songs(name: &str, provider: &str, count: usize) -> Vec<ProvidedTrack> {
        (0..count)
            .map(|index| ProvidedTrack {
                uri: song_uri(name, index),
                uid: format!("{name}{index}"),
                provider: provider.to_owned(),
                ..Default::default()
            })
            .collect()
    }

    /// A playlist of `count` songs `item0`, `item1`, ...
    fn state_with(count: usize) -> ConnectState {
        let mut tracks = songs("item", "context", count);
        for (index, track) in tracks.iter_mut().enumerate() {
            track.set_context_index(index);
        }
        ConnectState {
            request: PutStateRequest {
                device: MessageField::some(Device {
                    player_state: MessageField::some(PlayerState::default()),
                    ..Default::default()
                }),
                ..Default::default()
            },
            context: Some(StateContext {
                tracks: tracks.into(),
                metadata: Default::default(),
                restrictions: None,
                index: Default::default(),
            }),
            ..Default::default()
        }
    }

    #[test]
    fn next_then_previous_restores_first_playlist_occurrence() {
        let mut state = state();
        state.set_current_track(0).unwrap();
        state.reset_playback_to_position(Some(0)).unwrap();
        assert!(state.next_track().unwrap().is_some());
        assert_eq!(state.player().track.uid, "item1");
        assert!(state.prev_track().unwrap().is_some());
        assert_eq!(state.player().track.uid, "item0");
        assert_eq!(state.player().next_tracks[0].uid, "item1");
    }

    fn uid(state: &ConnectState) -> String {
        state.player().track.uid.clone()
    }

    /// The songs that Previous plays until it stays on the first one.
    fn back_to_start(state: &mut ConnectState) -> Vec<String> {
        let mut played = Vec::new();
        while state.prev_track().unwrap().is_some() {
            played.push(uid(state));
            assert!(state.prev_tracks().len() <= SPOTIFY_MAX_PREV_TRACKS_SIZE);
            assert!(state.next_tracks().len() <= SPOTIFY_MAX_NEXT_TRACKS_SIZE);
            assert!(played.len() < 1000, "Previous must reach the start");
        }
        played
    }

    fn items(range: impl Iterator<Item = usize>) -> Vec<String> {
        range.map(|index| format!("item{index}")).collect()
    }

    #[test]
    fn previous_from_the_middle_of_a_playlist_reaches_its_first_song() {
        let mut state = state_with(200);
        state.reset_playback_to_position(Some(120)).unwrap();
        assert_eq!(back_to_start(&mut state), items((0..120).rev()));
        assert_eq!(state.player().index.track, 0);

        // Forward again: no song may be left out on the way.
        let mut played = Vec::new();
        while state.next_track().unwrap().is_some() {
            played.push(uid(&state));
        }
        assert_eq!(played, items(1..200));
    }

    /// The rows of a list that shows these songs of `state_with`.
    fn rows(indices: &[usize]) -> Vec<ShownTrack> {
        indices
            .iter()
            .map(|index| ShownTrack {
                uri: song_uri("item", *index),
                uid: String::new(),
            })
            .collect()
    }

    /// What a load does with the shown rows, starting at the song `index`.
    fn start_shown(state: &mut ConnectState, shown: &[usize], index: usize) {
        state.set_shown_order(rows(shown));
        assert!(state.apply_shown_order());
        let ctx = state.get_context(ContextType::Default).unwrap();
        let uri = song_uri("item", index);
        let place = ConnectState::find_index_in_context(ctx, |t| t.uri == uri).unwrap();
        state.reset_playback_to_position(Some(place)).unwrap();
    }

    #[test]
    fn a_list_plays_in_the_order_it_is_shown_in() {
        // Spotify gives 0..30; the user sees these rows and starts song 2.
        let shown = [0, 11, 15, 25, 19, 4, 2, 10, 23, 16];
        let mut state = state_with(30);
        start_shown(&mut state, &shown, 2);
        assert_eq!(state.player().index.track, 6);
        assert_eq!(
            back_to_start(&mut state),
            items([4, 19, 25, 15, 11, 0].into_iter())
        );
        let mut played = vec![uid(&state)];
        while state.next_track().unwrap().is_some() {
            assert_eq!(state.player().index.track as usize, played.len());
            played.push(uid(&state));
        }
        // The rows that were not loaded yet follow in Spotify's order.
        let others = (0..30).filter(|index| !shown.contains(index));
        assert_eq!(played, items(shown.into_iter().chain(others)));
    }

    #[test]
    fn more_shown_rows_change_what_comes_next_but_not_the_song() {
        let mut state = state_with(12);
        start_shown(&mut state, &[3, 1, 2], 1);
        state.add_to_queue(songs("free", "context", 1).remove(0), true);
        let shown = rows(&[3, 1, 2, 9, 0, 7]);
        assert!(state.follow_shown_order(shown.clone()).unwrap());
        assert!(!state.follow_shown_order(shown).unwrap(), "nothing new");
        assert_eq!(uid(&state), "item1");
        let next: Vec<_> = state.next_tracks().iter().map(|t| t.uid.clone()).collect();
        let mut expected = items([2, 9, 0, 7, 4, 5, 6, 8, 10, 11].into_iter());
        expected.insert(0, "q0".to_owned());
        assert_eq!(next, expected);
        assert_eq!(back_to_start(&mut state), ["item3"]);
    }

    #[test]
    fn more_shown_rows_leave_a_queue_arranged_by_the_user_alone() {
        let mut state = state_with(12);
        start_shown(&mut state, &[3, 1, 2], 1);
        let mut next = state.next_tracks().clone();
        next.swap(0, 4);
        state.replace_next_tracks(next.clone());
        assert!(!state.follow_shown_order(rows(&[3, 1, 2, 9])).unwrap());
        assert_eq!(state.next_tracks(), &next);
    }

    #[test]
    fn rows_shown_during_shuffle_count_when_it_ends() {
        let mut state = state_with(12);
        start_shown(&mut state, &[3, 1, 2], 1);
        state.handle_shuffle(true).unwrap();
        assert!(!state.follow_shown_order(rows(&[3, 1, 2, 9, 0])).unwrap());
        assert!(state.shuffling_context());
        state.handle_shuffle(false).unwrap();
        assert_eq!(uid(&state), "item1");
        let mut played = Vec::new();
        while state.next_track().unwrap().is_some() {
            played.push(uid(&state));
        }
        assert_eq!(
            played,
            items([2, 9, 0, 4, 5, 6, 7, 8, 10, 11].into_iter())
        );
    }

    #[test]
    fn previous_from_a_selected_song_that_cannot_play_does_not_bring_it_back() {
        let mut state = state_with(10);
        state.reset_playback_to_position(Some(5)).unwrap();
        state
            .mark_unavailable(&SpotifyUri::from_uri(&song_uri("item", 5)).unwrap())
            .unwrap();
        state.prev_track().unwrap();
        assert_eq!(uid(&state), "item4");
        state.next_track().unwrap();
        assert_eq!(uid(&state), "item6");
    }

    #[test]
    fn previous_goes_back_through_the_shuffled_order() {
        let mut state = state_with(60);
        state.reset_playback_to_position(Some(30)).unwrap();
        state.handle_shuffle(true).unwrap();
        assert!(state.prev_tracks().is_empty());
        let mut played = vec![uid(&state)];
        for _ in 0..40 {
            state.next_track().unwrap();
            played.push(uid(&state));
        }
        played.pop();
        played.reverse();
        assert_eq!(back_to_start(&mut state), played);
    }

    #[test]
    fn previous_leaves_out_songs_that_cannot_play() {
        let mut state = state_with(40);
        state.reset_playback_to_position(Some(30)).unwrap();
        // Spotify says it only when the song loads, and plays the next one.
        for bad in [25, 5] {
            while uid(&state) != format!("item{bad}") {
                assert!(state.prev_track().unwrap().is_some());
            }
            let uri = SpotifyUri::from_uri(&song_uri("item", bad)).unwrap();
            state.mark_unavailable(&uri).unwrap();
            state.next_track().unwrap();
            assert_eq!(uid(&state), format!("item{}", bad + 1));
            state.prev_track().unwrap();
            assert_eq!(uid(&state), format!("item{}", bad - 1));
        }
        assert_eq!(back_to_start(&mut state), items((0..4).rev()));
    }

    #[test]
    fn previous_from_recommendations_returns_through_the_whole_playlist() {
        let mut state = state_with(20);
        state.autoplay_context = Some(StateContext {
            tracks: songs("auto", "autoplay", 30).into(),
            metadata: Default::default(),
            restrictions: None,
            index: Default::default(),
        });
        state.reset_playback_to_position(Some(0)).unwrap();
        let mut played = vec![uid(&state)];
        for _ in 0..44 {
            state.next_track().unwrap();
            played.push(uid(&state));
        }
        assert_eq!(played.last().unwrap(), "auto24");
        let forward = played.clone();
        played.pop();
        played.reverse();
        assert_eq!(back_to_start(&mut state), played);

        let mut again = vec![uid(&state)];
        for _ in 0..44 {
            state.next_track().unwrap();
            again.push(uid(&state));
        }
        assert_eq!(again, forward);
    }

    #[test]
    fn forward_after_previous_with_repeat_leaves_nothing_out() {
        let mut state = state_with(50);
        state.set_repeat_context(true);
        state.reset_playback_to_position(Some(45)).unwrap();
        assert_eq!(back_to_start(&mut state), items((0..45).rev()));
        let mut played = Vec::new();
        for _ in 0..149 {
            state.next_track().unwrap();
            played.push(uid(&state));
        }
        assert_eq!(played, items((1..150).map(|index| index % 50)));
    }

    #[test]
    fn a_reordered_playlist_does_not_repeat_songs_on_the_way_back() {
        use crate::protocol::{
            context::Context, context_page::ContextPage, context_track::ContextTrack,
        };
        let mut state = state_with(3);
        state.player_mut().context_uri = "spotify:playlist:p".to_owned();
        state.reset_playback_to_position(Some(2)).unwrap();
        let track = |index: usize| ContextTrack {
            uri: Some(song_uri("item", index)),
            uid: Some(format!("item{index}")),
            ..Default::default()
        };
        let changed = Context {
            uri: Some("spotify:playlist:p".to_owned()),
            pages: vec![ContextPage {
                tracks: vec![track(1), track(0), track(2)],
                ..Default::default()
            }],
            ..Default::default()
        };
        state.update_context(changed, ContextType::Default).unwrap();
        // Song 1 is now the first one.
        assert_eq!(back_to_start(&mut state), ["item1"]);
    }

    #[test]
    fn a_repeated_song_without_an_index_is_not_taken_for_its_first_occurrence() {
        let mut state = state_with(1);
        let mut tracks = songs("auto", "autoplay", 4);
        tracks[2].uri = tracks[0].uri.clone();
        state.autoplay_context = Some(StateContext {
            tracks: tracks.clone().into(),
            metadata: Default::default(),
            restrictions: None,
            index: Default::default(),
        });
        for track in &mut tracks {
            track.uid = format!("new{}", track.uid);
        }
        let found: Vec<_> = tracks
            .iter()
            .map(|track| state.position_in_context(track).map(|(_, index)| index))
            .collect();
        assert_eq!(found, [None, Some(1), None, Some(3)]);
    }

    #[test]
    fn a_reordered_queue_neither_repeats_nor_loses_songs_after_previous() {
        // The first upcoming song moved to the end, and one of the last ones
        // a little forward.
        let moves = [(0, 79), (79, 77)];
        for (from, to) in moves {
            let mut state = state_with(200);
            state.reset_playback_to_position(Some(10)).unwrap();
            let mut next = state.next_tracks().clone();
            let moved = next.remove(from);
            next.insert(to, moved);
            state.replace_next_tracks(next);
            for _ in 0..5 {
                state.prev_track().unwrap();
            }
            let mut played = Vec::new();
            while state.next_track().unwrap().is_some() {
                played.push(uid(&state));
            }
            played.sort_by_key(|uid| uid["item".len()..].parse::<usize>().unwrap());
            assert_eq!(played, items(6..200), "moved from {from} to {to}");
        }
    }

    #[test]
    fn a_far_song_chosen_to_play_next_stays_next_after_previous() {
        let mut state = state_with(200);
        state.reset_playback_to_position(Some(10)).unwrap();
        let mut next = state.next_tracks().clone();
        let chosen = next.pop().unwrap();
        next.insert(0, chosen);
        state.replace_next_tracks(next);
        state.prev_track().unwrap();
        let mut played = Vec::new();
        while state.next_track().unwrap().is_some() {
            played.push(uid(&state));
        }
        assert_eq!(played[..3], ["item10", "item90", "item11"]);
        assert!(items(10..200).iter().all(|uid| played.contains(uid)));
    }

    #[test]
    fn previous_keeps_a_queued_song_at_the_end_of_a_full_queue() {
        let mut state = state_with(200);
        state.reset_playback_to_position(Some(10)).unwrap();
        let mut next = state.next_tracks().clone();
        next.pop();
        let mut queued = songs("free", "queue", 1);
        next.append(&mut queued);
        state.replace_next_tracks(next);
        state.prev_track().unwrap();
        assert!(state.next_tracks().iter().any(|track| track.uid == "free0"));
    }

    #[test]
    fn a_song_added_to_a_full_queue_leaves_nothing_out() {
        let mut state = state_with(200);
        state.reset_playback_to_position(Some(0)).unwrap();
        state.add_to_queue(songs("free", "context", 1).remove(0), true);
        state.next_track().unwrap();
        assert!(state.current_track(|track| track.is_queue()));
        let mut played = Vec::new();
        while state.next_track().unwrap().is_some() {
            played.push(uid(&state));
        }
        assert_eq!(played, items(1..200));
    }

    #[test]
    fn previous_stops_at_the_song_shuffle_started_with_when_it_is_there_twice() {
        for _ in 0..20 {
            let mut state = state_with(20);
            let mut tracks = songs("item", "context", 20);
            tracks[10].uri = tracks[0].uri.clone();
            state.context.as_mut().unwrap().tracks = tracks.into();
            state.reset_playback_to_position(Some(10)).unwrap();
            state.handle_shuffle(true).unwrap();
            assert!(state.prev_track().unwrap().is_none());
            for steps in [1, 2, 10] {
                for _ in 0..steps {
                    state.next_track().unwrap();
                }
                assert_eq!(back_to_start(&mut state).len(), steps);
            }
            let mut played = Vec::new();
            while state.next_track().unwrap().is_some() {
                played.push(uid(&state));
            }
            assert_eq!(played.len(), 18, "neither occurrence plays again");
            // At the end of the list its last song is the previous one.
            played.reverse();
            let mut back = back_to_start(&mut state);
            assert!(["item0", "item10"].contains(&back.pop().unwrap().as_str()));
            assert_eq!(back, played);

            // Also from the second song: nothing comes before the start.
            state.next_track().unwrap();
            assert_eq!(back_to_start(&mut state).len(), 1);
        }
    }

    #[test]
    fn previous_without_an_earlier_song_leaves_no_delimiter_behind() {
        let mut state = state_with(1);
        state.unavailable_uri.push(song_uri("item", 0));
        state.autoplay_context = Some(StateContext {
            tracks: songs("auto", "autoplay", 3).into(),
            metadata: Default::default(),
            restrictions: None,
            index: Default::default(),
        });
        state.set_track(songs("auto", "autoplay", 1).remove(0));
        assert!(state.prev_track().unwrap().is_none());
        assert!(state.prev_tracks().is_empty());
        assert_eq!(uid(&state), "auto0");
    }

    #[test]
    fn previous_to_a_recommendation_names_no_place_in_the_list() {
        let mut state = state_with(3);
        let mut auto = songs("auto", "autoplay", 5);
        for (index, track) in auto.iter_mut().enumerate() {
            // as in a further page of recommendations
            track.set_context_index(index);
        }
        state.autoplay_context = Some(StateContext {
            tracks: auto.into(),
            metadata: Default::default(),
            restrictions: None,
            index: Default::default(),
        });
        state.reset_playback_to_position(Some(2)).unwrap();
        for _ in 0..4 {
            state.next_track().unwrap();
        }
        state.prev_track().unwrap();
        assert_eq!(uid(&state), "auto2");
        assert!(state.player().index.is_none());
    }

    #[test]
    fn previous_keeps_smart_shuffle_recommendations_in_playback_history() {
        let mut state = state();
        state.set_current_track(0).unwrap();
        state.reset_playback_to_position(Some(0)).unwrap();
        state.player_mut().next_tracks.insert(
            0,
            ProvidedTrack {
                uri: "spotify:track:recommendation".to_owned(),
                uid: "smart1".to_owned(),
                provider: "smart_shuffle".to_owned(),
                ..Default::default()
            },
        );
        state.next_track().unwrap();
        assert_eq!(state.player().track.uid, "smart1");
        state.next_track().unwrap();
        assert_eq!(state.player().track.uid, "item1");
        state.prev_track().unwrap();
        assert_eq!(
            state.player().track.uid,
            "smart1",
            "Previous must return to the track actually played before this one"
        );
        state.prev_track().unwrap();
        assert_eq!(state.player().track.uid, "item0");
        assert_eq!(
            state.player().next_tracks[0].uid,
            "smart1",
            "Next must retain the recommendation after going back"
        );
    }
}

// identifier used as part of the uid
pub const IDENTIFIER_DELIMITER: &str = "delimiter";

/// ApricotPlayer: how many received recommendations are named as recent.
const MAX_RECENT_RECOMMENDATIONS: usize = 200;

impl<'ct> ConnectState {
    fn new_delimiter(iteration: i64) -> ProvidedTrack {
        let mut delimiter = ProvidedTrack {
            uri: format!("spotify:{IDENTIFIER_DELIMITER}"),
            uid: format!("{IDENTIFIER_DELIMITER}{iteration}"),
            provider: Provider::Context.to_string(),
            ..Default::default()
        };
        delimiter.set_hidden(true);
        delimiter.set_iteration(iteration);

        delimiter
    }

    fn push_prev(&mut self, prev: ProvidedTrack) {
        let prev_tracks = self.prev_tracks_mut();
        // add prev track, while preserving a length of 10
        if prev_tracks.len() >= SPOTIFY_MAX_PREV_TRACKS_SIZE {
            // todo: O(n), but technically only maximal O(SPOTIFY_MAX_PREV_TRACKS_SIZE) aka O(10)
            let _ = prev_tracks.remove(0);
        }
        prev_tracks.push(prev)
    }

    fn get_next_track(&mut self) -> Option<ProvidedTrack> {
        if self.next_tracks().is_empty() {
            None
        } else {
            // todo: O(n), but technically only maximal O(SPOTIFY_MAX_NEXT_TRACKS_SIZE) aka O(80)
            Some(self.next_tracks_mut().remove(0))
        }
    }

    /// bottom => top, aka the last track of the list is the prev track
    fn prev_tracks_mut(&mut self) -> &mut Vec<ProvidedTrack> {
        &mut self.player_mut().prev_tracks
    }

    /// bottom => top, aka the last track of the list is the prev track
    pub(super) fn prev_tracks(&self) -> &Vec<ProvidedTrack> {
        &self.player().prev_tracks
    }

    /// top => bottom, aka the first track of the list is the next track
    fn next_tracks_mut(&mut self) -> &mut Vec<ProvidedTrack> {
        &mut self.player_mut().next_tracks
    }

    /// top => bottom, aka the first track of the list is the next track
    pub(super) fn next_tracks(&self) -> &Vec<ProvidedTrack> {
        &self.player().next_tracks
    }

    pub fn set_current_track_random(&mut self) -> Result<(), Error> {
        let max_tracks = self.get_context(self.active_context)?.tracks.len();
        let rng_track = rand::rng().random_range(0..max_tracks);
        self.set_current_track(rng_track)
    }

    pub fn set_current_track(&mut self, index: usize) -> Result<(), Error> {
        let context = self.get_context(self.active_context)?;

        let new_track = context
            .tracks
            .get(index)
            .ok_or(StateError::CanNotFindTrackInContext(
                Some(index),
                context.tracks.len(),
            ))?;

        debug!(
            "set track to: {} at {} of {} tracks",
            new_track.uri,
            index,
            context.tracks.len()
        );

        self.set_track(new_track.clone());

        self.update_current_index(|i| i.track = index as u32);

        Ok(())
    }

    /// Move to the next track
    ///
    /// Updates the current track to the next track. Adds the old track
    /// to prev tracks and fills up the next tracks from the current context
    pub fn next_track(&mut self) -> Result<Option<u32>, Error> {
        // when we skip in repeat track, we don't repeat the current track anymore
        if self.repeat_track() {
            self.set_repeat_track(false);
        }

        let old_track = self.player_mut().track.take();

        if let Some(old_track) = old_track {
            // only add songs from our context to our previous tracks
            // and not one that could not play, or Previous would return to it
            if (old_track.is_context()
                || old_track.is_autoplay()
                || old_track.provider == "smart_shuffle")
                && !self.cannot_play(&old_track)
            {
                self.push_prev(old_track)
            }
        }

        let new_track = loop {
            match self.get_next_track() {
                Some(next) if next.uid.starts_with(IDENTIFIER_DELIMITER) => {
                    self.push_prev(next);
                    continue;
                }
                Some(next) if next.is_unavailable() => continue,
                other => break other,
            };
        };

        let new_track = match new_track {
            None => return Ok(None),
            Some(t) => t,
        };

        self.fill_up_next_tracks()?;

        let update_index = if new_track.is_queue() {
            None
        } else if new_track.is_autoplay() {
            self.set_active_context(ContextType::Autoplay);
            None
        } else {
            match new_track.get_context_index() {
                Some(new_index) => Some(new_index as u32),
                None => {
                    error!("the given context track had no set context_index");
                    None
                }
            }
        };

        if let Some(update_index) = update_index {
            self.update_current_index(|i| i.track = update_index)
        } else {
            self.player_mut().index.clear()
        }

        self.set_track(new_track);
        self.update_restrictions();

        Ok(Some(self.player().index.track))
    }

    /// Move to the prev track
    ///
    /// Updates the current track to the prev track. Adds the old track
    /// to next tracks (when from the context) and fills up the prev tracks from the
    /// current context
    pub fn prev_track(&mut self) -> Result<Option<&MessageField<ProvidedTrack>>, Error> {
        let mut known = std::mem::take(self.prev_tracks_mut());
        known.retain(|track| !self.cannot_play(track));
        *self.prev_tracks_mut() = known;
        self.fill_up_prev_tracks();
        // Do not remove the current occurrence or insert a duplicate when
        // there is no previous song (a trailing repeat delimiter is not one).
        if !self
            .prev_tracks()
            .iter()
            .any(|track| !track.uid.starts_with(IDENTIFIER_DELIMITER))
        {
            return Ok(None);
        }
        let old_track = self.player_mut().track.take();

        if let Some(old_track) = old_track {
            if (old_track.is_context()
                || old_track.is_autoplay()
                || old_track.provider == "smart_shuffle")
                && !self.cannot_play(&old_track)
            {
                // todo: O(n)
                self.next_tracks_mut().insert(0, old_track);
            }
        }

        // handle possible delimiter
        while matches!(self.prev_tracks().last(), Some(prev) if prev.uid.starts_with(IDENTIFIER_DELIMITER))
        {
            let delimiter = self
                .prev_tracks_mut()
                .pop()
                .expect("item that was prechecked");

            // todo: O(n)
            self.next_tracks_mut().insert(0, delimiter)
        }

        self.shorten_next_tracks();

        let new_track = match self.prev_tracks_mut().pop() {
            None => return Ok(None),
            Some(t) => t,
        };

        if matches!(self.active_context, ContextType::Autoplay if new_track.is_context()) {
            // transition back to default context
            self.set_active_context(ContextType::Default);
        }

        self.fill_up_next_tracks()?;

        // the same as for the next track: with shuffle or left out songs the
        // previous one is not at the index before this one
        match new_track.get_context_index() {
            Some(index) if new_track.is_context() => {
                self.update_current_index(|i| i.track = index as u32)
            }
            _ => self.player_mut().index.clear(),
        }

        self.set_track(new_track);
        self.fill_up_prev_tracks();
        self.update_restrictions();

        Ok(Some(self.current_track(|t| t)))
    }

    /// ApricotPlayer patch: where a song of the context or of the
    /// recommendations is in its list. A list that was loaded again may give
    /// its songs other UIDs; there the song decides, and its index when the
    /// song is in the list more than once.
    pub(super) fn position_in_context(&self, track: &ProvidedTrack) -> Option<(ContextType, usize)> {
        let ty = if track.is_autoplay() {
            ContextType::Autoplay
        } else if track.is_context() && !track.uid.starts_with(IDENTIFIER_DELIMITER) {
            ContextType::Default
        } else {
            return None;
        };
        let ctx = self.get_context(ty).ok()?;
        let mut same = Vec::new();
        for (index, t) in ctx.tracks.iter().enumerate() {
            if t.uri == track.uri {
                if t.uid == track.uid {
                    return Some((ty, index));
                }
                same.push((index, t.get_context_index()));
            }
        }
        match same.as_slice() {
            [(index, _)] => Some((ty, *index)),
            _ => {
                let known = track.get_context_index()?;
                same.iter()
                    .find(|(_, index)| *index == Some(known))
                    .map(|(index, _)| (ty, *index))
            }
        }
    }

    /// ApricotPlayer patch: the playing list was changed. Previous tracks
    /// that no longer come before the ones after them are forgotten;
    /// otherwise Previous would play some of them again.
    pub(super) fn forget_reordered_prev_tracks(&mut self) {
        let mut later = self
            .player()
            .track
            .as_ref()
            .and_then(|track| self.position_in_context(track));
        let mut first = 0;
        for (place, track) in self.prev_tracks().iter().enumerate().rev() {
            if track.uid.starts_with(IDENTIFIER_DELIMITER) {
                later = None;
            } else if let Some((ty, index)) = self.position_in_context(track) {
                if later.is_some_and(|(later_ty, after)| later_ty == ty && index >= after) {
                    first = place + 1;
                    break;
                }
                later = Some((ty, index));
            }
        }
        self.prev_tracks_mut().drain(..first);
    }

    /// Shuffle of the list started with this song.
    fn starts_shuffle(&self, track: &ProvidedTrack) -> bool {
        self.shuffling_context()
            && !track.is_autoplay()
            && self
                .get_context(ContextType::Default)
                .is_ok_and(|ctx| ctx.get_initial_track() == Some(&track.uri))
    }

    pub(super) fn cannot_play(&self, track: &ProvidedTrack) -> bool {
        track.is_unavailable() || self.unavailable_uri.contains(&track.uri)
    }

    /// ApricotPlayer patch: fills the previous tracks up to their limit with
    /// the songs before the oldest known one, so Previous can reach the first
    /// song of the list. Upstream stops after the ten songs it keeps.
    fn fill_up_prev_tracks(&mut self) {
        // The song shuffle started with is its first one. When the list has
        // it twice, the current one may stand elsewhere in the order.
        if self
            .prev_tracks()
            .first()
            .or(self.player().track.as_ref())
            .is_some_and(|track| self.starts_shuffle(track))
        {
            return;
        }

        let missing = SPOTIFY_MAX_PREV_TRACKS_SIZE.saturating_sub(self.prev_tracks().len());
        let oldest = self
            .prev_tracks()
            .iter()
            .chain(self.player().track.as_ref())
            .enumerate()
            .find_map(|(place, track)| Some((place, self.position_in_context(track)?)));
        let Some((place, (mut ty, mut index))) = oldest else {
            return;
        };

        // nearest song first
        let mut earlier = Vec::new();
        while earlier.len() < missing {
            let Ok(ctx) = self.get_context(ty) else {
                break;
            };
            if let Some(before) = index.checked_sub(1) {
                index = before;
                if let Some(track) = ctx.tracks.get(index)
                    && !self.cannot_play(track)
                    // shuffle played it at the start already
                    && (index == 0 || ty == ContextType::Autoplay || !self.starts_shuffle(track))
                {
                    earlier.push(track.clone());
                }
            } else if ty == ContextType::Autoplay
                && let Ok(list) = self.get_context(ContextType::Default)
                && list.tracks.iter().any(|track| !self.cannot_play(track))
            {
                // before the recommendations come the songs of the list
                ty = ContextType::Default;
                index = list.tracks.len();
                let known = self.prev_tracks()[..place]
                    .iter()
                    .any(|track| track.uid.starts_with(IDENTIFIER_DELIMITER));
                if !known || !earlier.is_empty() {
                    earlier.push(Self::new_delimiter(0));
                }
            } else {
                break;
            }
        }

        earlier.reverse();
        self.prev_tracks_mut().splice(0..0, earlier);
    }

    /// ApricotPlayer patch: brings the next tracks back to their limit. The
    /// song furthest in the list goes and the next fill up starts with it
    /// again; upstream dropped the last track and went on behind it, so songs
    /// were left out after going back and forward. In a queue reordered by
    /// hand the last track may not be the furthest one; only the second half
    /// is searched, because a far song moved to the start was chosen to play
    /// soon.
    fn shorten_next_tracks(&mut self) {
        while self.next_tracks().len() > SPOTIFY_MAX_NEXT_TRACKS_SIZE {
            let next_tracks = self.next_tracks();
            // Behind a delimiter the list starts over, or recommendations start.
            let start = next_tracks
                .iter()
                .rposition(|track| track.uid.starts_with(IDENTIFIER_DELIMITER))
                .map_or(0, |delimiter| delimiter + 1)
                .max(SPOTIFY_MAX_NEXT_TRACKS_SIZE / 2);
            let furthest = next_tracks
                .iter()
                .enumerate()
                .skip(start)
                .filter_map(|(place, track)| Some((place, self.position_in_context(track)?)))
                .max_by_key(|(_, (ty, index))| (*ty == ContextType::Autoplay, *index));

            let (ty, index) = if let Some((place, position)) = furthest {
                self.next_tracks_mut().remove(place);
                position
            } else {
                let dropped = self.next_tracks_mut().pop();
                if dropped.is_none_or(|track| !track.uid.starts_with(IDENTIFIER_DELIMITER)) {
                    continue;
                }
                // the delimiter stood behind the last song of the list
                let Ok(ctx) = self.get_context(ContextType::Default) else {
                    continue;
                };
                (ContextType::Default, ctx.tracks.len())
            };

            if ty == ContextType::Default
                && let Some(autoplay) = self.autoplay_context.as_mut()
            {
                autoplay.index.track = 0;
            }
            self.fill_up_context = ty;
            if let Ok(ctx) = self.get_context_mut(ty) {
                ctx.index.track = index as u32;
            }
        }
    }

    pub fn current_track<F: Fn(&'ct MessageField<ProvidedTrack>) -> R, R>(
        &'ct self,
        access: F,
    ) -> R {
        access(&self.player().track)
    }

    pub fn set_track(&mut self, track: ProvidedTrack) {
        self.player_mut().track = MessageField::some(track)
    }

    pub fn set_next_tracks(&mut self, mut tracks: Vec<ProvidedTrack>) {
        // mobile only sends a set_queue command instead of an add_to_queue command
        // in addition to handling the mobile add_to_queue handling, this should also handle
        // a mass queue addition
        tracks
            .iter_mut()
            .filter(|t| t.is_from_queue())
            .for_each(|t| {
                t.set_provider(Provider::Queue);
                // technically we could preserve the queue-uid here,
                // but it seems to work without that, so we just override it
                t.uid = format!("q{}", self.queue_count);
                self.queue_count += 1;
            });

        // when you drag 'n drop the current track in the queue view into the "Next from: ..."
        // section, it is only send as an empty item with just the provider and metadata, so we have
        // to provide set the uri from the current track manually
        tracks
            .iter_mut()
            .filter(|t| t.uri.is_empty())
            .for_each(|t| t.uri = self.current_track(|ct| ct.uri.clone()));

        self.player_mut().next_tracks = tracks;
    }

    /// ApricotPlayer patch: replaces the next tracks with an edited copy of
    /// themselves. Unlike `set_next_tracks` (a remote `set_queue`) the queued
    /// tracks keep their UIDs, so a local view still names the same
    /// occurrences after an edit.
    pub fn replace_next_tracks(&mut self, tracks: Vec<ProvidedTrack>) {
        self.player_mut().next_tracks = tracks;
    }

    pub fn set_prev_tracks(&mut self, tracks: Vec<ProvidedTrack>) {
        self.player_mut().prev_tracks = tracks;
    }

    pub fn clear_prev_track(&mut self) {
        self.prev_tracks_mut().clear()
    }

    pub fn clear_next_tracks(&mut self) {
        // respect queued track and don't throw them out of our next played tracks
        let first_non_queued_track = self
            .next_tracks()
            .iter()
            .enumerate()
            .find(|(_, track)| !track.is_queue());

        if let Some((non_queued_track, _)) = first_non_queued_track {
            while self.next_tracks().len() > non_queued_track
                && self.next_tracks_mut().pop().is_some()
            {}
        }
    }

    pub fn fill_up_next_tracks(&mut self) -> Result<(), Error> {
        let ctx = self.get_context(self.fill_up_context)?;
        let mut new_index = ctx.index.track as usize;
        let mut iteration = ctx.index.page;

        while self.next_tracks().len() < SPOTIFY_MAX_NEXT_TRACKS_SIZE {
            let ctx = self.get_context(self.fill_up_context)?;
            let track = match ctx.tracks.get(new_index) {
                None if self.repeat_context() => {
                    let delimiter = Self::new_delimiter(iteration.into());
                    iteration += 1;
                    new_index = 0;
                    delimiter
                }
                None if !matches!(self.fill_up_context, ContextType::Autoplay)
                    && self.autoplay_context.is_some()
                    && !self.repeat_context() =>
                {
                    self.update_context_index(self.fill_up_context, new_index)?;

                    // transition to autoplay as fill up context
                    self.fill_up_context = ContextType::Autoplay;
                    new_index = self.get_context(ContextType::Autoplay)?.index.track as usize;

                    // add delimiter to only display the current context
                    Self::new_delimiter(iteration.into())
                }
                None if self.autoplay_context.is_some() => {
                    match self
                        .get_context(ContextType::Autoplay)?
                        .tracks
                        .get(new_index)
                    {
                        None => break,
                        Some(ct) => {
                            new_index += 1;
                            ct.clone()
                        }
                    }
                }
                None => break,
                Some(ct) if self.cannot_play(ct) || self.is_skip_track(ct, Some(iteration)) => {
                    debug!(
                        "skipped track {} during fillup as it's unavailable or should be skipped",
                        ct.uri
                    );
                    new_index += 1;
                    continue;
                }
                Some(ct) => {
                    new_index += 1;
                    ct.clone()
                }
            };

            self.next_tracks_mut().push(track);
        }

        debug!(
            "finished filling up next_tracks ({})",
            self.next_tracks().len()
        );

        self.update_context_index(self.fill_up_context, new_index)?;

        // the web-player needs a revision update, otherwise the queue isn't updated in the ui
        self.update_queue_revision();

        Ok(())
    }

    pub fn preview_next_track(&mut self) -> Option<SpotifyUri> {
        let next = if self.repeat_track() {
            self.current_track(|t| &t.uri)
        } else {
            &self.next_tracks().first()?.uri
        };

        SpotifyUri::from_uri(next).ok()
    }

    pub fn has_next_tracks(&self, min: Option<usize>) -> bool {
        if let Some(min) = min {
            self.next_tracks().len() >= min
        } else {
            !self.next_tracks().is_empty()
        }
    }

    pub fn has_playable_next_track(&self) -> bool {
        self.next_tracks()
            .iter()
            .any(|track| !track.uid.starts_with(IDENTIFIER_DELIMITER) && !track.is_unavailable())
    }

    pub fn recent_track_uris(&self) -> Vec<String> {
        let mut prev = self
            .prev_tracks()
            .iter()
            .map(|t| t.uri.clone())
            .collect::<Vec<_>>();

        prev.push(self.current_track(|t| t.uri.clone()));
        // ApricotPlayer patch: the recommendations already received count
        // as recent too, so a further page brings new ones rather than
        // repeating them (the last ten songs alone gave 33 repeats of 50).
        if let Ok(autoplay) = self.get_context(ContextType::Autoplay) {
            let skip = autoplay
                .tracks
                .len()
                .saturating_sub(MAX_RECENT_RECOMMENDATIONS);
            for track in autoplay.tracks.iter().skip(skip) {
                if !prev.contains(&track.uri) {
                    prev.push(track.uri.clone());
                }
            }
        }
        prev
    }

    pub fn mark_unavailable(&mut self, id: &SpotifyUri) -> Result<(), Error> {
        let uri = id.to_uri()?;

        debug!("marking {uri} as unavailable");

        let next_tracks = self.next_tracks_mut();
        while let Some(pos) = next_tracks.iter().position(|t| t.uri == uri) {
            let _ = next_tracks.remove(pos);
        }

        for next_track in next_tracks {
            Self::mark_as_unavailable_for_match(next_track, &uri)
        }

        let prev_tracks = self.prev_tracks_mut();
        while let Some(pos) = prev_tracks.iter().position(|t| t.uri == uri) {
            let _ = prev_tracks.remove(pos);
        }

        for prev_track in prev_tracks {
            Self::mark_as_unavailable_for_match(prev_track, &uri)
        }

        self.unavailable_uri.push(uri);
        self.fill_up_next_tracks()?;
        self.update_queue_revision();

        Ok(())
    }

    pub fn add_to_queue(&mut self, mut track: ProvidedTrack, rev_update: bool) {
        track.uid = format!("q{}", self.queue_count);
        self.queue_count += 1;

        track.set_provider(Provider::Queue);
        if !track.is_from_queue() {
            track.set_from_queue(true);
        }

        let next_tracks = self.next_tracks_mut();
        if let Some(next_not_queued_track) = next_tracks.iter().position(|t| !t.is_queue()) {
            next_tracks.insert(next_not_queued_track, track);
        } else {
            next_tracks.push(track)
        }

        self.shorten_next_tracks();

        if rev_update {
            self.update_queue_revision();
        }
        self.update_restrictions();
    }
}
