//! Platform-neutral main-menu projection.

use std::{
    collections::{BTreeMap, HashSet},
    fmt::Write as _,
    io::Read as _,
    sync::{Arc, OnceLock},
};

use apricot_core::{
    TranslationCatalog,
    action::action_by_id,
    locale::{LANGUAGES, Texts},
    menu::CUSTOMIZABLE_MAIN_MENU,
};

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct MainMenuItem {
    pub id: &'static str,
    pub label: String,
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub enum MenuVisibility {
    #[default]
    Hidden,
    Visible,
}

impl MenuVisibility {
    const fn is_visible(self) -> bool {
        matches!(self, Self::Visible)
    }
}

#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct MainMenuAvailability {
    pub download_count: usize,
    pub playback_queue_count: usize,
    pub resume: MenuVisibility,
    pub trending: MenuVisibility,
    pub history: MenuVisibility,
    pub podcasts: MenuVisibility,
}

#[derive(Clone, Debug, Eq, PartialEq)]
pub struct MainMenuModel {
    pub accessible_name: String,
    pub items: Vec<MainMenuItem>,
}

impl MainMenuModel {
    pub fn build(
        catalog: &TranslationCatalog,
        availability: MainMenuAvailability,
        hidden_ids: &[String],
        show_shortcuts: bool,
        shortcuts: &BTreeMap<String, String>,
    ) -> Self {
        let hidden: HashSet<&str> = hidden_ids.iter().map(String::as_str).collect();
        let mut items = Vec::new();
        for definition in CUSTOMIZABLE_MAIN_MENU {
            if hidden.contains(definition.action_id)
                || !is_available(definition.action_id, availability)
            {
                continue;
            }
            let mut label = menu_label(catalog, definition.action_id, definition.label_key);
            match definition.action_id {
                "current_downloads" => {
                    write!(label, " ({})", availability.download_count)
                        .expect("writing to a String cannot fail");
                }
                "playback_queue" => {
                    write!(label, " ({})", availability.playback_queue_count)
                        .expect("writing to a String cannot fail");
                }
                _ => {}
            }
            if show_shortcuts
                && let Some(shortcut_action) = shortcut_action_id(definition.action_id)
                && let Some(action) = action_by_id(shortcut_action)
            {
                label.push('\t');
                label.push_str(&apricot_core::shortcut::display_shortcut(
                    shortcuts
                        .get(shortcut_action)
                        .map_or(action.default_shortcut(), String::as_str),
                ));
            }
            items.push(MainMenuItem {
                id: definition.action_id,
                label,
            });
        }

        let mut settings_label = catalog.text("settings").to_owned();
        if show_shortcuts && let Some(action) = action_by_id("open_settings") {
            settings_label.push('\t');
            settings_label.push_str(&apricot_core::shortcut::display_shortcut(
                shortcuts
                    .get("open_settings")
                    .map_or(action.default_shortcut(), String::as_str),
            ));
        }
        items.push(MainMenuItem {
            id: "settings",
            label: settings_label,
        });
        items.push(MainMenuItem {
            id: "exit",
            label: catalog.text("exit").to_owned(),
        });

        Self {
            accessible_name: catalog.text("main_menu").to_owned(),
            items,
        }
    }
}

/// Returns the English catalog embedded at compile time.
///
/// # Panics
///
/// Panics only when the repository's compile-time English locale stops being a
/// valid string map, which is also rejected by the locale qualification tests.
pub fn english_catalog() -> TranslationCatalog {
    embedded_catalog("en")
}

/// Returns a compile-time catalog for any shipped language, with English as
/// the fallback for missing keys. Unknown language codes select English.
///
/// # Panics
///
/// Panics only when a repository locale stops being a valid string map. The
/// locale qualification tests reject that condition before packaging.
pub fn embedded_catalog(requested_code: &str) -> TranslationCatalog {
    // Parse each immutable embedded catalog on first use, not at every UI
    // projection. Unused languages do not add startup work.
    static CATALOGS: [OnceLock<TranslationCatalog>; LANGUAGES.len()] =
        [const { OnceLock::new() }; LANGUAGES.len()];
    let index = LANGUAGES
        .iter()
        .position(|language| language.code == requested_code)
        .unwrap_or(0);
    CATALOGS[index]
        .get_or_init(|| build_embedded_catalog(LANGUAGES[index].code))
        .clone()
}

fn build_embedded_catalog(selected_code: &'static str) -> TranslationCatalog {
    static ENGLISH: OnceLock<Arc<Texts>> = OnceLock::new();
    let english = ENGLISH.get_or_init(|| embedded_texts("en")).clone();
    let selected = if selected_code == "en" {
        english.clone()
    } else {
        embedded_texts(selected_code)
    };
    TranslationCatalog::new(selected_code, english, selected)
}

/// The final texts of one language. `build.rs` combined and compressed them,
/// so a start unpacks two languages instead of parsing the JSON of all 27.
/// They stay in memory for the whole run.
fn embedded_texts(code: &str) -> Arc<Texts> {
    let mut unpacked = String::new();
    flate2::read::DeflateDecoder::new(packed_locale(code))
        .read_to_string(&mut unpacked)
        .expect("embedded locale must remain valid");
    let mut parts = String::leak(unpacked).split('\0');
    let mut texts = Texts::new();
    while let (Some(key), Some(text)) = (parts.next(), parts.next()) {
        texts.insert(key, text);
    }
    Arc::new(texts)
}

include!(concat!(env!("OUT_DIR"), "/packed_locales.rs"));

#[cfg(test)]
#[path = "../locale_source.rs"]
mod locale_source;

fn is_available(id: &str, availability: MainMenuAvailability) -> bool {
    match id {
        "current_downloads" => availability.download_count > 0,
        "playback_queue" => availability.playback_queue_count > 0,
        "resume_last_session" => availability.resume.is_visible(),
        "trending" => availability.trending.is_visible(),
        "history" => availability.history.is_visible(),
        "rss_feeds" => availability.podcasts.is_visible(),
        _ => true,
    }
}

fn menu_label(catalog: &TranslationCatalog, id: &str, label_key: &str) -> String {
    if id == "search" {
        format!(
            "{} / {}",
            catalog.text("search_youtube"),
            catalog.text("soundcloud")
        )
    } else {
        catalog.text(label_key).to_owned()
    }
}

fn shortcut_action_id(menu_id: &str) -> Option<&'static str> {
    match menu_id {
        "current_downloads" => Some("open_current_downloads"),
        "playback_queue" => Some("open_playback_queue"),
        "search" => Some("open_search"),
        "audiovault" => Some("open_audiovault"),
        "spotify" => Some("open_spotify"),
        "my_youtube" => Some("open_my_youtube"),
        "radio" => Some("open_radio"),
        "iptv" => Some("open_iptv"),
        "recording" => Some("open_recording"),
        "sleep_timer" => Some("open_sleep_timer"),
        "play_folder" => Some("open_play_from_folder"),
        "play_file" => Some("open_play_file"),
        "direct_link" => Some("open_direct_link"),
        "favorites" => Some("open_favorites"),
        "bookmarks" => Some("open_bookmarks"),
        "playlists" => Some("open_playlists"),
        "subscriptions" => Some("open_subscriptions"),
        "notification_center" => Some("new_subscription_videos"),
        "listening" => Some("open_listening"),
        "history" => Some("open_history"),
        "rss_feeds" => Some("open_podcasts_rss"),
        "drive_sync" => Some("open_drive_sync"),
        "diagnostic_report" => Some("copy_diagnostic_report"),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use std::collections::BTreeMap;

    use apricot_core::locale::LANGUAGES;

    use super::{
        MainMenuAvailability, MainMenuModel, MenuVisibility, embedded_catalog, english_catalog,
    };

    #[test]
    fn texts_saved_with_the_wrong_encoding_are_read_correctly() {
        assert_eq!(embedded_catalog("sl").text("general_section"), "Splošno");
        assert_eq!(
            embedded_catalog("tr").text("download_all_selected"),
            "Seçilen tüm öğeleri indir"
        );
        assert_eq!(embedded_catalog("sr").text("main_menu"), "Главни мени");
        for correct in ["Slovenščina", "Änderungen", "Čas še ni", "Привет", "Ünlü"] {
            assert_eq!(
                super::locale_source::repair_mojibake(correct),
                None,
                "{correct}"
            );
        }
        // No shipped text still holds a UTF-8 letter seen through
        // Windows-1250: a lead byte with its continuation bytes.
        let byte = |c: char| {
            let mut buffer = [0_u8; 4];
            let (bytes, _, unmappable) =
                encoding_rs::WINDOWS_1250.encode(c.encode_utf8(&mut buffer));
            (!unmappable && bytes.len() == 1).then(|| bytes[0])
        };
        for language in LANGUAGES {
            let locale = super::locale_source::python_locale(language.code);
            let broken: Vec<_> = locale
                .iter()
                .filter(|(_, text)| {
                    let chars: Vec<char> = text.chars().collect();
                    let continuation = |c: char| matches!(byte(c), Some(0x80..=0xBF));
                    let two = chars.windows(2).any(|pair| {
                        matches!(byte(pair[0]), Some(0xC2..=0xDF)) && continuation(pair[1])
                    });
                    let three = chars.windows(3).any(|triple| {
                        matches!(byte(triple[0]), Some(0xE0..=0xEF))
                            && continuation(triple[1])
                            && continuation(triple[2])
                    });
                    two || three
                })
                .map(|(key, text)| format!("{key}: {text}"))
                .collect();
            assert!(broken.is_empty(), "{}: {broken:#?}", language.code);
        }
    }

    #[test]
    fn customization_never_hides_settings_or_exit() {
        let availability = MainMenuAvailability {
            history: MenuVisibility::Visible,
            podcasts: MenuVisibility::Visible,
            ..Default::default()
        };
        let hidden = vec![
            "search".to_owned(),
            "settings".to_owned(),
            "exit".to_owned(),
        ];
        let model = MainMenuModel::build(
            &english_catalog(),
            availability,
            &hidden,
            false,
            &BTreeMap::new(),
        );
        assert!(model.items.iter().all(|item| item.id != "search"));
        assert!(model.items.iter().any(|item| item.id == "settings"));
        assert!(model.items.iter().any(|item| item.id == "exit"));
        assert!(model.items.iter().all(|item| !item.label.contains('\t')));
    }

    #[test]
    fn hiding_spotify_keeps_its_global_shortcut_available() {
        let model = MainMenuModel::build(
            &english_catalog(),
            MainMenuAvailability::default(),
            &["spotify".to_owned()],
            true,
            &BTreeMap::new(),
        );
        assert!(
            super::CUSTOMIZABLE_MAIN_MENU
                .iter()
                .any(|item| item.action_id == "spotify")
        );
        assert!(model.items.iter().all(|item| item.id != "spotify"));
        let action = apricot_core::shortcut::action_for_shortcut(
            &BTreeMap::new(),
            apricot_core::shortcut::ShortcutChord::parse("Ctrl+Alt+C").unwrap(),
            apricot_core::shortcut::ShortcutContext::new(
                apricot_core::action::ActionScope::List,
                false,
            ),
        )
        .unwrap();
        assert_eq!(action.id.as_str(), "open_spotify");
    }

    #[test]
    fn dynamic_entries_show_counts_only_when_available() {
        let availability = MainMenuAvailability {
            download_count: 3,
            playback_queue_count: 2,
            resume: MenuVisibility::Visible,
            trending: MenuVisibility::Visible,
            history: MenuVisibility::Visible,
            podcasts: MenuVisibility::Visible,
        };
        let model = MainMenuModel::build(
            &english_catalog(),
            availability,
            &[],
            true,
            &BTreeMap::new(),
        );
        assert_eq!(model.items.len(), 29);
        assert!(model.items[0].label.starts_with("Current downloads (3)"));
        assert!(model.items[1].label.starts_with("Playback queue (2)"));
    }

    #[test]
    fn menu_labels_use_the_user_shortcut_map() {
        let shortcuts = [("open_search".to_owned(), "Ctrl+F8".to_owned())].into();
        let model = MainMenuModel::build(
            &english_catalog(),
            MainMenuAvailability {
                history: MenuVisibility::Visible,
                podcasts: MenuVisibility::Visible,
                ..Default::default()
            },
            &[],
            true,
            &shortcuts,
        );
        assert!(
            model.items[0]
                .label
                .ends_with(&apricot_core::shortcut::display_shortcut("Ctrl+F8"))
        );
    }

    /// The suffix of the platform texts that apply to this build.
    const CURRENT_PLATFORM: &str = if cfg!(target_os = "macos") {
        "macos"
    } else {
        "windows"
    };

    #[test]
    fn every_shipped_locale_is_embedded() {
        let strings = super::locale_source::rust_only_strings();
        for language in LANGUAGES {
            let combined =
                super::locale_source::combined_locale(language.code, &strings, CURRENT_PLATFORM);
            assert!(
                super::embedded_texts(language.code)
                    .iter()
                    .map(|(key, text)| (*key, *text))
                    .eq(combined
                        .iter()
                        .map(|(key, text)| (key.as_str(), text.as_str()))),
                "{}",
                language.code
            );
            let catalog = embedded_catalog(language.code);
            assert_eq!(catalog.selected_code(), language.code);
            assert!(catalog.english_key_count() > 500);
            assert!(catalog.selected_key_count() > 0);
        }
        assert_eq!(embedded_catalog("unknown").selected_code(), "en");
    }

    #[test]
    fn rust_only_strings_cover_every_language_without_replacing_python_texts() {
        let python_english = super::locale_source::python_locale("en");
        let strings = super::locale_source::rust_only_strings();
        for (key, translations) in &strings {
            let key = key.clone();
            let platform = key.split_once('@');
            if let Some((base, _)) = platform {
                // A platform's wording of a Python text, never a new key.
                assert!(python_english.contains_key(base), "{key} has no base text");
            } else {
                assert!(
                    !python_english.contains_key(&key),
                    "{key} must not replace a Python text"
                );
            }
            let placeholders = |text: &str| {
                text.split('{')
                    .skip(1)
                    .filter_map(|part| part.split_once('}').map(|(name, _)| name.to_owned()))
                    .collect::<Vec<_>>()
            };
            let fix = platform.is_some_and(|(_, name)| name == "fix");
            let base_english;
            let english = if fix {
                // A fix keeps the placeholders of the Python text.
                base_english =
                    python_english[platform.map(|(base, _)| base).unwrap_or_default()].clone();
                &base_english
            } else {
                translations.get("en").expect("English text")
            };
            for language in LANGUAGES {
                let Some(text) = translations.get(language.code) else {
                    assert!(fix, "{key} lacks {}", language.code);
                    continue;
                };
                assert_eq!(
                    placeholders(text),
                    placeholders(english),
                    "{key}/{}",
                    language.code
                );
                match platform {
                    None => assert_eq!(embedded_catalog(language.code).text(&key), text),
                    // This platform's own wording of a text wins over a fix.
                    Some((base, "fix"))
                        if strings
                            .get(&format!("{base}@{}", CURRENT_PLATFORM))
                            .is_some_and(|platform| platform.contains_key(language.code)) => {}
                    Some((base, name)) if name == CURRENT_PLATFORM || name == "fix" => {
                        assert_eq!(embedded_catalog(language.code).text(base), text);
                    }
                    Some(_) => {}
                }
            }
        }
    }
}
