//! Compatible and atomic user-data storage.

pub mod bookmark_file;
pub mod data_manifest;
pub mod json_file;
pub mod last_player_session_file;
pub mod legacy_media;
pub mod media_list_file;
pub mod notification_file;
pub mod playback_position_file;
pub mod playback_queue_file;
pub mod rss_feed_file;
pub mod settings;
pub mod settings_file;
pub mod subscription_file;
pub mod tempo_correction_file;
pub mod user_playlist_file;

pub use bookmark_file::{Bookmark, BookmarkFile, BookmarkFileError, bookmark_media_key};
pub use data_manifest::{DATA_ENTRIES, DataClass, DataEntry, DataShape, RecoveryPolicy};
pub use json_file::{
    JsonFileError, read_json, read_json_to_change, write_bytes_atomic, write_json_atomic,
};
pub use last_player_session_file::{
    LastPlayerSession, LastPlayerSessionFile, LastPlayerSessionFileError,
};
pub use legacy_media::{media_item_from_python_value, media_item_to_python_value};
pub use media_list_file::{MediaListFile, MediaListFileError};
pub use notification_file::{AppNotification, NotificationFile, NotificationFileError};
pub use playback_position_file::{PlaybackPositionFile, PlaybackPositionFileError};
pub use playback_queue_file::{PlaybackQueueFile, PlaybackQueueFileError};
pub use rss_feed_file::{MAX_RSS_LIBRARY_BYTES, RssFeed, RssFeedFile, RssFeedFileError};
pub use settings::{SettingsDocument, SettingsLoadError};
pub use settings_file::{
    SettingsLoadOutcome, SettingsPaths, SettingsSaveError, SettingsSource, load_settings,
    save_loaded_settings,
};
pub use subscription_file::{Subscription, SubscriptionFile, SubscriptionFileError};
pub use tempo_correction_file::{TempoCorrectionFile, TempoCorrections};
pub use user_playlist_file::{UserPlaylist, UserPlaylistFile, UserPlaylistFileError};
