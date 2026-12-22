//! Commands and results shared by the interfaces and the `yt-dlp` engine.

use apricot_core::MediaItem;
use serde::{Deserialize, Serialize};

pub const MAX_YOUTUBE_METADATA_ITEMS: usize = 10;

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeSearchKind {
    All,
    Video,
    Playlist,
    Channel,
    Film,
    /// Python's `SoundCloud` provider with the Track type (`scsearch`).
    SoundcloudTrack,
    /// Python's `SoundCloud` provider with the Playlist type.
    SoundcloudPlaylist,
    /// Python's `SoundCloud` provider with the User type.
    SoundcloudUser,
}

impl YoutubeSearchKind {
    pub const fn is_soundcloud(self) -> bool {
        matches!(
            self,
            Self::SoundcloudTrack | Self::SoundcloudPlaylist | Self::SoundcloudUser
        )
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeStreamPreference {
    Automatic,
    PreferAudio,
    PreferVideo,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeCapability {
    Search,
    PlaylistCollections,
    ChannelCollections,
    Metadata,
    Resolve,
    Cookies,
    Proxy,
    LiveStreams,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeCollectionKind {
    PlaylistVideos,
    ChannelVideos,
    /// Python `channel_uploads`: the videos tab with the channel's Shorts
    /// mixed in, as opened from the interface.
    ChannelUploads,
    ChannelPlaylists,
    ChannelStreams,
    ChannelPopular,
    /// Python `open_soundcloud_artist_tracks`: the artist's `/tracks` page.
    SoundcloudArtistTracks,
    /// A list of the signed-in `YouTube` account (My `YouTube`, 2.2.0).
    Account(YoutubeAccountFeed),
}

/// The lists of a signed-in `YouTube` account, read by yt-dlp with the cookies
/// (My `YouTube`, 2.2.0).
#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeAccountFeed {
    Home,
    Subscriptions,
    Channels,
    Playlists,
    WatchLater,
    Liked,
    History,
}

impl YoutubeAccountFeed {
    /// My `YouTube`'s order.
    pub const ALL: [Self; 7] = [
        Self::Home,
        Self::Subscriptions,
        Self::Channels,
        Self::Playlists,
        Self::WatchLater,
        Self::Liked,
        Self::History,
    ];

    /// What yt-dlp reads for the list.
    #[must_use]
    pub const fn ytdlp_target(self) -> &'static str {
        match self {
            Self::Home => ":ytrec",
            Self::Subscriptions => ":ytsubs",
            Self::Channels => "https://www.youtube.com/feed/channels",
            Self::Playlists => "https://www.youtube.com/feed/playlists",
            Self::WatchLater => ":ytwatchlater",
            Self::Liked => ":ytfav",
            Self::History => ":ythis",
        }
    }

    /// The list's page on youtube.com.
    #[must_use]
    pub const fn web_url(self) -> &'static str {
        match self {
            Self::Home => "https://www.youtube.com/",
            Self::Subscriptions => "https://www.youtube.com/feed/subscriptions",
            Self::Channels => "https://www.youtube.com/feed/channels",
            Self::Playlists => "https://www.youtube.com/feed/playlists",
            Self::WatchLater => "https://www.youtube.com/playlist?list=WL",
            Self::Liked => "https://www.youtube.com/playlist?list=LL",
            Self::History => "https://www.youtube.com/feed/history",
        }
    }

    /// The translation key of the list's name.
    #[must_use]
    pub const fn text_key(self) -> &'static str {
        match self {
            Self::Home => "my_youtube_home",
            Self::Subscriptions => "my_youtube_subscriptions",
            Self::Channels => "my_youtube_channels",
            Self::Playlists => "my_youtube_playlists",
            Self::WatchLater => "my_youtube_watch_later",
            Self::Liked => "my_youtube_liked",
            Self::History => "my_youtube_history",
        }
    }
}

#[derive(Clone, Debug, Default, Deserialize, Eq, PartialEq, Serialize)]
pub struct YoutubeSessionConfig {
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cookies_header: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cookies_file: Option<String>,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub proxy_url: Option<String>,
    /// Python `cookie_user_agent`, sent only together with the cookies file.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub cookie_user_agent: Option<String>,
    /// Python `cookies_file_has_youtube_login`: `YouTube` playback retries use
    /// the cookies file only when it holds login cookies.
    #[serde(default, skip_serializing_if = "std::ops::Not::not")]
    pub cookies_have_youtube_login: bool,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(tag = "type", rename_all = "snake_case")]
pub enum YoutubeCommand {
    Hello,
    Configure {
        config: YoutubeSessionConfig,
    },
    Search {
        query: String,
        kind: YoutubeSearchKind,
        limit: u32,
        safe_search: bool,
    },
    Collection {
        url: String,
        kind: YoutubeCollectionKind,
        limit: u32,
    },
    CollectionAll {
        url: String,
        kind: YoutubeCollectionKind,
    },
    Metadata {
        urls: Vec<String>,
    },
    Resolve {
        url: String,
        preference: YoutubeStreamPreference,
    },
    Shutdown,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum YoutubeResponsePayload {
    Hello {
        helper_version: String,
        backend_revision: String,
        capabilities: Vec<YoutubeCapability>,
    },
    Configured,
    SearchResults {
        items: Vec<MediaItem>,
        continuation: Option<String>,
    },
    Hydrated {
        items: Vec<MediaItem>,
    },
    Resolved {
        item: Box<MediaItem>,
        formats: Vec<YoutubeFormat>,
    },
    ShuttingDown,
}

#[derive(Clone, Debug, Deserialize, PartialEq, Serialize)]
pub struct YoutubeFormat {
    pub itag: u64,
    pub url: String,
    pub mime_type: String,
    pub bitrate: u64,
    pub width: Option<u64>,
    pub height: Option<u64>,
    pub fps: Option<u64>,
    pub tracks: YoutubeFormatTracks,
    pub is_live: bool,
    pub transport: YoutubeFormatTransport,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
pub struct YoutubeFormatTracks {
    pub video: bool,
    pub audio: bool,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeFormatTransport {
    Direct,
    Hls,
    Dash,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct YoutubePlaybackSelection {
    pub primary_index: usize,
    pub external_audio_index: Option<usize>,
}

/// Selects the same broad playback shapes as the Python player: seek-friendly
/// HLS with separate audio when available, progressive A/V as the next choice,
/// and an audio-only fallback. The component's ordering remains the tie-breaker.
pub fn select_youtube_playback_formats(
    formats: &[YoutubeFormat],
    preference: YoutubeStreamPreference,
) -> Option<YoutubePlaybackSelection> {
    let audio_only = |format: &YoutubeFormat| format.tracks.audio && !format.tracks.video;
    let video_only = |format: &YoutubeFormat| format.tracks.video && !format.tracks.audio;
    let combined = |format: &YoutubeFormat| format.tracks.video && format.tracks.audio;
    let hls_audio = formats
        .iter()
        .position(|format| audio_only(format) && format.transport == YoutubeFormatTransport::Hls);

    if preference == YoutubeStreamPreference::PreferAudio {
        let primary_index = hls_audio
            .or_else(|| formats.iter().position(audio_only))
            .or_else(|| formats.iter().position(|format| format.tracks.audio))?;
        return Some(YoutubePlaybackSelection {
            primary_index,
            external_audio_index: None,
        });
    }

    let height_limit = if preference == YoutubeStreamPreference::PreferVideo {
        720
    } else {
        360
    };
    if let (Some(primary_index), Some(external_audio_index)) = (
        formats.iter().position(|format| {
            video_only(format)
                && format.transport == YoutubeFormatTransport::Hls
                && format.height.is_some_and(|height| height <= height_limit)
        }),
        hls_audio,
    ) {
        return Some(YoutubePlaybackSelection {
            primary_index,
            external_audio_index: Some(external_audio_index),
        });
    }

    for itag in if preference == YoutubeStreamPreference::PreferVideo {
        [22, 18]
    } else {
        [18, 22]
    } {
        if let Some(primary_index) = formats
            .iter()
            .position(|format| format.itag == itag && combined(format))
        {
            return Some(YoutubePlaybackSelection {
                primary_index,
                external_audio_index: None,
            });
        }
    }

    if let Some(primary_index) = formats.iter().position(|format| {
        combined(format)
            && (preference != YoutubeStreamPreference::PreferVideo
                || format.height.is_none_or(|height| height <= height_limit))
    }) {
        return Some(YoutubePlaybackSelection {
            primary_index,
            external_audio_index: None,
        });
    }

    if let Some(primary_index) = formats.iter().position(video_only) {
        let external_audio_index = hls_audio.or_else(|| formats.iter().position(audio_only));
        return Some(YoutubePlaybackSelection {
            primary_index,
            external_audio_index,
        });
    }

    formats
        .iter()
        .position(|format| format.tracks.audio)
        .map(|primary_index| YoutubePlaybackSelection {
            primary_index,
            external_audio_index: None,
        })
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum YoutubeErrorCode {
    InvalidRequest,
    ProtocolMismatch,
    NotConfigured,
    Unavailable,
    Restricted,
    RateLimited,
    Internal,
}

#[cfg(test)]
mod tests {
    use super::{
        YoutubeFormat, YoutubeFormatTracks, YoutubeFormatTransport, YoutubeSessionConfig,
        YoutubeStreamPreference, select_youtube_playback_formats,
    };

    #[test]
    fn absent_secrets_are_not_written() {
        let json =
            serde_json::to_string(&YoutubeSessionConfig::default()).expect("serialize config");
        assert!(!json.contains("cookies_header"));
        assert!(!json.contains("cookies_file"));
        assert!(!json.contains("proxy_url"));
    }

    fn format(
        itag: u64,
        video: bool,
        audio: bool,
        height: Option<u64>,
        transport: YoutubeFormatTransport,
    ) -> YoutubeFormat {
        YoutubeFormat {
            itag,
            url: format!("https://media.test/{itag}"),
            mime_type: String::new(),
            bitrate: itag,
            width: None,
            height,
            fps: None,
            tracks: YoutubeFormatTracks { video, audio },
            is_live: false,
            transport,
        }
    }

    #[test]
    fn automatic_playback_prefers_seekable_low_video_with_separate_audio() {
        let formats = vec![
            format(137, true, false, Some(1080), YoutubeFormatTransport::Dash),
            format(95, true, false, Some(720), YoutubeFormatTransport::Hls),
            format(93, true, false, Some(360), YoutubeFormatTransport::Hls),
            format(234, false, true, None, YoutubeFormatTransport::Hls),
            format(18, true, true, Some(360), YoutubeFormatTransport::Direct),
        ];
        assert_eq!(
            select_youtube_playback_formats(&formats, YoutubeStreamPreference::Automatic),
            Some(super::YoutubePlaybackSelection {
                primary_index: 2,
                external_audio_index: Some(3),
            })
        );
    }

    #[test]
    fn playback_preferences_choose_video_or_audio_shapes() {
        let formats = vec![
            format(95, true, false, Some(720), YoutubeFormatTransport::Hls),
            format(234, false, true, None, YoutubeFormatTransport::Hls),
            format(18, true, true, Some(360), YoutubeFormatTransport::Direct),
        ];
        assert_eq!(
            select_youtube_playback_formats(&formats, YoutubeStreamPreference::PreferVideo),
            Some(super::YoutubePlaybackSelection {
                primary_index: 0,
                external_audio_index: Some(1),
            })
        );
        assert_eq!(
            select_youtube_playback_formats(&formats, YoutubeStreamPreference::PreferAudio),
            Some(super::YoutubePlaybackSelection {
                primary_index: 1,
                external_audio_index: None,
            })
        );
    }
}
