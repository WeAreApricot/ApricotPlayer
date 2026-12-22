//! The orders the songs inside a playlist can be shown and played in.

use serde::{Deserialize, Serialize};
use std::cmp::Ordering;

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum SongOrder {
    SlowestFirst,
    FastestFirst,
    TitleAscending,
    TitleDescending,
    Artist,
    Album,
    NewestFirst,
    OldestFirst,
    ShortestFirst,
    LongestFirst,
    /// As the playlist itself has them; also an order only a newer version
    /// knows.
    #[default]
    #[serde(other)]
    Original,
}

impl SongOrder {
    /// The choices in the order they are offered.
    pub const ALL: [Self; 11] = [
        Self::Original,
        Self::SlowestFirst,
        Self::FastestFirst,
        Self::TitleAscending,
        Self::TitleDescending,
        Self::Artist,
        Self::Album,
        Self::NewestFirst,
        Self::OldestFirst,
        Self::ShortestFirst,
        Self::LongestFirst,
    ];

    #[must_use]
    pub const fn text_key(self) -> &'static str {
        match self {
            Self::Original => "song_order_original",
            Self::SlowestFirst => "song_order_slowest",
            Self::FastestFirst => "song_order_fastest",
            Self::TitleAscending => "song_order_title_az",
            Self::TitleDescending => "song_order_title_za",
            Self::Artist => "song_order_artist",
            Self::Album => "song_order_album",
            Self::NewestFirst => "song_order_newest",
            Self::OldestFirst => "song_order_oldest",
            Self::ShortestFirst => "song_order_shortest",
            Self::LongestFirst => "song_order_longest",
        }
    }

    #[must_use]
    pub const fn by_tempo(self) -> bool {
        matches!(self, Self::SlowestFirst | Self::FastestFirst)
    }

    #[must_use]
    pub const fn by_date(self) -> bool {
        matches!(self, Self::NewestFirst | Self::OldestFirst)
    }
}

/// What a song is sorted by. Only what the order needs has to be known.
#[derive(Clone, Copy, Debug, Default)]
pub struct SongFacts<'a> {
    pub title: &'a str,
    pub artist: &'a str,
    pub album: &'a str,
    /// When it was added (Unix seconds).
    pub added: Option<f64>,
    pub tempo: Option<f64>,
    pub seconds: Option<f64>,
}

/// Puts `songs` in `order`. Equal songs keep their places, and songs without
/// the fact in question come last in both directions.
pub fn sort_songs<T>(songs: &mut Vec<T>, order: SongOrder, facts: impl Fn(&T) -> SongFacts<'_>) {
    let number = |song: &T| {
        let facts = facts(song);
        match order {
            SongOrder::SlowestFirst | SongOrder::FastestFirst => facts.tempo,
            SongOrder::NewestFirst | SongOrder::OldestFirst => facts.added,
            _ => facts.seconds,
        }
        .filter(|number| number.is_finite())
    };
    let words = |song: &T| {
        let facts = facts(song);
        let words = match order {
            SongOrder::Artist => sorted_as(facts.artist),
            SongOrder::Album => sorted_as(facts.album),
            _ => sorted_as(facts.title),
        };
        (!words.is_empty()).then_some(words)
    };
    match order {
        SongOrder::Original => {}
        SongOrder::TitleAscending | SongOrder::Artist | SongOrder::Album => {
            sort_known(songs, words, Ord::cmp);
        }
        SongOrder::TitleDescending => sort_known(songs, words, |a, b| b.cmp(a)),
        SongOrder::SlowestFirst | SongOrder::OldestFirst | SongOrder::ShortestFirst => {
            sort_known(songs, number, f64::total_cmp);
        }
        SongOrder::FastestFirst | SongOrder::NewestFirst | SongOrder::LongestFirst => {
            sort_known(songs, number, |a, b| b.total_cmp(a));
        }
    }
}

fn sort_known<T, K>(
    songs: &mut Vec<T>,
    key: impl Fn(&T) -> Option<K>,
    compare: impl Fn(&K, &K) -> Ordering,
) {
    let mut keyed: Vec<_> = songs.drain(..).map(|song| (key(&song), song)).collect();
    keyed.sort_by(|(a, _), (b, _)| match (a, b) {
        (Some(a), Some(b)) => compare(a, b),
        (a, b) => b.is_some().cmp(&a.is_some()),
    });
    songs.extend(keyed.into_iter().map(|(_, song)| song));
}

/// Case, accents and marks before the first word do not count: "Čas" stands
/// with C, and "(I Can't Get No)" with I.
fn sorted_as(text: &str) -> String {
    text.trim_start_matches(|c: char| !c.is_alphanumeric())
        .chars()
        .flat_map(char::to_lowercase)
        .map(without_accent)
        .collect()
}

const fn without_accent(letter: char) -> char {
    match letter {
        'à'..='å' | 'ā' | 'ă' | 'ą' => 'a',
        'ç' | 'ć' | 'ĉ' | 'ċ' | 'č' => 'c',
        'ď' | 'đ' => 'd',
        'è'..='ë' | 'ē' | 'ĕ' | 'ė' | 'ę' | 'ě' => 'e',
        'ĝ' | 'ğ' | 'ġ' | 'ģ' => 'g',
        'ì'..='ï' | 'ī' | 'į' | 'ı' => 'i',
        'ķ' => 'k',
        'ĺ' | 'ļ' | 'ľ' | 'ł' => 'l',
        'ñ' | 'ń' | 'ņ' | 'ň' => 'n',
        'ò'..='ö' | 'ø' | 'ō' | 'ő' => 'o',
        'ŕ' | 'ř' => 'r',
        'ś' | 'ş' | 'š' | 'ș' => 's',
        'ţ' | 'ť' | 'ț' => 't',
        'ù'..='ü' | 'ū' | 'ů' | 'ű' | 'ų' => 'u',
        'ý' | 'ÿ' => 'y',
        'ź' | 'ż' | 'ž' => 'z',
        other => other,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn songs_without_a_tempo_stay_at_the_end_in_both_directions() {
        let songs = [
            ("a", Some(174.0)),
            ("b", None),
            ("c", Some(90.0)),
            ("d", Some(174.0)),
        ];
        let sorted = |order| {
            let mut songs = songs.to_vec();
            sort_songs(&mut songs, order, |song| SongFacts {
                tempo: song.1,
                ..SongFacts::default()
            });
            songs.iter().map(|song| song.0).collect::<String>()
        };
        assert_eq!(sorted(SongOrder::SlowestFirst), "cadb");
        assert_eq!(sorted(SongOrder::FastestFirst), "adcb");
        assert_eq!(sorted(SongOrder::Original), "abcd");
    }

    #[test]
    fn titles_sort_without_case_accents_and_leading_marks() {
        let mut titles = vec!["Zora", "", "čas", "(Baby) One", "Cesta", "abba"];
        sort_songs(&mut titles, SongOrder::TitleAscending, |title| SongFacts {
            title,
            ..SongFacts::default()
        });
        assert_eq!(titles, ["abba", "(Baby) One", "čas", "Cesta", "Zora", ""]);
    }

    #[test]
    fn an_unknown_saved_order_does_not_block_the_file() {
        let read = |text| serde_json::from_str::<SongOrder>(text).unwrap();
        assert_eq!(read("\"fastest_first\""), SongOrder::FastestFirst);
        assert_eq!(read("\"by_mood\""), SongOrder::Original);
    }
}
