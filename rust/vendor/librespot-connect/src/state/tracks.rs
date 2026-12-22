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
    use crate::state::context::StateContext;

    fn state() -> ConnectState {
        state_with(3)
    }

    fn songs(name: &str, provider: &str, count: usize) -> Vec<ProvidedTrack> {
        (0..count)
            .map(|index| ProvidedTrack {
                uri: format!("spotify:track:{name}{index}"),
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
        // One among the ten known songs, one further back.
        for uri in ["spotify:track:item25", "spotify:track:item5"] {
            state.unavailable_uri.push(uri.to_owned());
        }
        state
            .prev_tracks_mut()
            .retain(|track| track.uid != "item25");
        let expected = items((0..30).rev().filter(|index| ![5, 25].contains(index)));
        assert_eq!(back_to_start(&mut state), expected);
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
            if old_track.is_context()
                || old_track.is_autoplay()
                || old_track.provider == "smart_shuffle"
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
            if old_track.is_context()
                || old_track.is_autoplay()
                || old_track.provider == "smart_shuffle"
            {
                // todo: O(n)
                self.next_tracks_mut().insert(0, old_track);
            }
        }

        // handle possible delimiter
        if matches!(self.prev_tracks().last(), Some(prev) if prev.uid.starts_with(IDENTIFIER_DELIMITER))
        {
            let delimiter = self
                .prev_tracks_mut()
                .pop()
                .expect("item that was prechecked");

            // todo: O(n)
            self.next_tracks_mut().insert(0, delimiter)
        }

        while self.next_tracks().len() > SPOTIFY_MAX_NEXT_TRACKS_SIZE {
            if let Some(dropped) = self.next_tracks_mut().pop() {
                self.fill_up_again_from(&dropped)?;
            }
        }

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
            Some(index) => self.update_current_index(|i| i.track = index as u32),
            None => self.player_mut().index.clear(),
        }

        self.set_track(new_track);
        self.fill_up_prev_tracks();
        self.update_restrictions();

        Ok(Some(self.current_track(|t| t)))
    }

    /// ApricotPlayer patch: where a song of the context or of the
    /// recommendations is in its list. A list that was loaded again may give
    /// its songs other UIDs; there the song and its index decide.
    fn position_in_context(&self, track: &ProvidedTrack) -> Option<(ContextType, usize)> {
        let ty = if track.is_autoplay() {
            ContextType::Autoplay
        } else if track.is_context() && !track.uid.starts_with(IDENTIFIER_DELIMITER) {
            ContextType::Default
        } else {
            return None;
        };
        let ctx = self.get_context(ty).ok()?;
        Self::find_index_in_context(ctx, |t| t.uid == track.uid && t.uri == track.uri)
            .or_else(|_| {
                Self::find_index_in_context(ctx, |t| {
                    t.uri == track.uri && t.get_context_index() == track.get_context_index()
                })
            })
            .ok()
            .map(|index| (ty, index))
    }

    fn cannot_play(&self, track: &ProvidedTrack) -> bool {
        track.is_unavailable() || self.unavailable_uri.contains(&track.uri)
    }

    /// ApricotPlayer patch: fills the previous tracks up to their limit with
    /// the songs before the oldest known one, so Previous can reach the first
    /// song of the list. Upstream stops after the ten songs it keeps.
    fn fill_up_prev_tracks(&mut self) {
        let missing = SPOTIFY_MAX_PREV_TRACKS_SIZE.saturating_sub(self.prev_tracks().len());
        let oldest = self
            .prev_tracks()
            .iter()
            .chain(self.player().track.as_ref())
            .find_map(|track| self.position_in_context(track));
        let Some((mut ty, mut index)) = oldest else {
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
                {
                    earlier.push(track.clone());
                }
            } else if ty == ContextType::Autoplay {
                // before the recommendations come the songs of the list
                ty = ContextType::Default;
                index = self.get_context(ty).map_or(0, |ctx| ctx.tracks.len());
                let known = earlier.is_empty()
                    && matches!(self.prev_tracks().first(), Some(first) if first.uid.starts_with(IDENTIFIER_DELIMITER));
                if !known {
                    earlier.push(Self::new_delimiter(0));
                }
            } else {
                break;
            }
        }

        earlier.reverse();
        self.prev_tracks_mut().splice(0..0, earlier);
    }

    /// ApricotPlayer patch: a track was dropped from the end of the full list
    /// of next tracks; the next fill up starts with it again. Upstream went
    /// on behind it, so songs were left out after going back and forward.
    fn fill_up_again_from(&mut self, dropped: &ProvidedTrack) -> Result<(), Error> {
        let (ty, index) = if dropped.uid.starts_with(IDENTIFIER_DELIMITER) {
            // it stood behind the last song of the list
            let ctx = self.get_context(ContextType::Default)?;
            (ContextType::Default, ctx.tracks.len())
        } else if let Some(position) = self.position_in_context(dropped) {
            position
        } else {
            return Ok(());
        };

        if ty == ContextType::Default && self.autoplay_context.is_some() {
            self.update_context_index(ContextType::Autoplay, 0)?;
        }
        self.fill_up_context = ty;
        self.update_context_index(ty, index)?;
        Ok(())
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

        while next_tracks.len() > SPOTIFY_MAX_NEXT_TRACKS_SIZE {
            next_tracks.pop();
        }

        if rev_update {
            self.update_queue_revision();
        }
        self.update_restrictions();
    }
}
