use std::time::{Duration, Instant};

use apricot_app::MainMenuItem;

use super::{TypeAhead, last_activated_index, preserved_index};

pub(crate) mod keyboard {
    use apricot_core::shortcut::ShortcutChord;

    use crate::{FocusKind, KeyRoute, Shell};

    pub(crate) fn shell() -> Shell {
        let directory = std::env::temp_dir().join(format!(
            "apricot-shell-test-{}-{}",
            std::process::id(),
            std::time::SystemTime::now()
                .duration_since(std::time::UNIX_EPOCH)
                .map_or(0, |time| time.as_nanos())
        ));
        let paths =
            apricot_storage::SettingsPaths::for_app_data(&directory, &directory.join("legacy"));
        let defaults = apricot_storage::SettingsDocument::with_platform_defaults(
            directory.join("Downloads").to_string_lossy().into_owned(),
            directory.join("cache").to_string_lossy().into_owned(),
            "beta",
        );
        let settings = apricot_app::SettingsController::load(paths, defaults);
        Shell::new(apricot_app::Application::new(
            settings,
            apricot_app::MainMenuAvailability::default(),
        ))
    }

    #[test]
    fn the_main_menu_runs_global_shortcuts_and_enter_only() {
        let shell = shell();
        let chord = |text: &str| ShortcutChord::parse(text).expect("chord");
        assert_eq!(
            shell.route_key(chord("Enter"), false, FocusKind::List),
            KeyRoute::Run("open_selected")
        );
        assert_eq!(
            shell.route_key(chord("Ctrl+Alt+Y"), false, FocusKind::List),
            KeyRoute::Run("open_search")
        );
        assert_eq!(
            shell.route_key(chord("Ctrl+Alt+Y"), true, FocusKind::List),
            KeyRoute::Consumed
        );
        assert_eq!(
            shell.route_key(chord("Escape"), false, FocusKind::List),
            KeyRoute::Unhandled
        );
        // Beta 4 (Windows `handle_shortcut_message`): actions that also act
        // on the player reach it from the main menu.
        assert_eq!(
            shell.route_key(chord("Ctrl+Shift+A"), false, FocusKind::List),
            KeyRoute::Run("download_audio")
        );
        // A list-only action is not a main menu action.
        assert_eq!(
            shell.route_key(chord("Shift+A"), false, FocusKind::List),
            KeyRoute::Unhandled
        );
    }
}

const ROWS: [&str; 9] = [
    "Search YouTube / SoundCloud",
    "Play file",
    "Favorites",
    "History",
    "Playlists",
    "Podcasts and RSS",
    "Bookmarks",
    "Settings",
    "Exit",
];

#[test]
fn the_same_letter_again_cycles_and_a_pause_starts_a_new_search() {
    let mut typing = TypeAhead::default();
    let start = Instant::now();
    let first = typing.type_character(&ROWS, Some(0), 'p', start);
    assert_eq!(first, Some(1));
    let second = typing.type_character(&ROWS, first, 'p', start + Duration::from_millis(200));
    assert_eq!(second, Some(4));
    let third = typing.type_character(&ROWS, second, 'P', start + Duration::from_millis(400));
    assert_eq!(third, Some(5));
    let wrapped = typing.type_character(&ROWS, third, 'p', start + Duration::from_millis(600));
    assert_eq!(wrapped, Some(1));

    // After a pause a letter starts a new search; no match keeps the row.
    assert_eq!(
        typing.type_character(&ROWS, wrapped, 'h', start + Duration::from_secs(2)),
        Some(3)
    );
    assert_eq!(
        typing.type_character(&ROWS, Some(3), 'z', start + Duration::from_secs(4)),
        None
    );
}

#[test]
fn different_letters_search_by_the_start_of_the_row() {
    let mut typing = TypeAhead::default();
    let start = Instant::now();
    assert_eq!(typing.type_character(&ROWS, Some(0), 'p', start), Some(1));
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'o', start + Duration::from_millis(150)),
        Some(5)
    );
    // "pl" from "Play file" stays on it, as the search includes the current row.
    let mut typing = TypeAhead::default();
    assert_eq!(typing.type_character(&ROWS, Some(0), 'p', start), Some(1));
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'l', start + Duration::from_millis(150)),
        Some(1)
    );
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'a', start + Duration::from_millis(300)),
        Some(1)
    );
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'y', start + Duration::from_millis(450)),
        Some(1)
    );
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'l', start + Duration::from_millis(600)),
        Some(4)
    );
}

#[test]
fn several_letters_find_a_country_and_a_space_continues_the_search() {
    let countries = [
        "Serbia",
        "Slovakia",
        "Slovenia",
        "South Africa",
        "Spain",
        "United Kingdom",
        "United States",
    ];
    let mut typing = TypeAhead::default();
    let start = Instant::now();
    let mut current = Some(0);
    for (step, letter) in "slove".chars().enumerate() {
        let now = start + Duration::from_millis(150 * step as u64);
        assert!(typing.takes(letter, now));
        current = typing
            .type_character(&countries, current, letter, now)
            .or(current);
    }
    assert_eq!(current, Some(2));
    assert!(!typing.one_letter());

    // "united s": the space belongs to the running search.
    let mut typing = TypeAhead::default();
    let mut current = Some(0);
    for (step, letter) in "united s".chars().enumerate() {
        let now = start + Duration::from_millis(100 * step as u64);
        assert!(typing.takes(letter, now), "{letter:?}");
        current = typing
            .type_character(&countries, current, letter, now)
            .or(current);
    }
    assert_eq!(current, Some(6));
}

#[test]
fn a_space_or_control_character_alone_is_not_a_search() {
    let mut typing = TypeAhead::default();
    let start = Instant::now();
    assert!(!typing.takes(' ', start));
    assert!(!typing.takes('\r', start));
    assert!(typing.takes('č', start));
    assert!(typing.takes('7', start));
    assert_eq!(typing.type_character(&ROWS, Some(0), 'p', start), Some(1));
    assert!(typing.one_letter());
    assert!(typing.searching(start + Duration::from_millis(900)));
    assert!(!typing.searching(start + Duration::from_millis(1_100)));
    assert!(!typing.takes(' ', start + Duration::from_millis(1_100)));
    assert_eq!(
        typing.type_character(&ROWS, Some(1), 'p', start + Duration::from_millis(200)),
        Some(4)
    );
    assert!(typing.one_letter());
}

#[test]
fn main_menu_returns_to_the_last_opened_row_or_keeps_the_label() {
    let items = vec![
        MainMenuItem {
            id: "search",
            label: "Search".to_owned(),
        },
        MainMenuItem {
            id: "history",
            label: "History".to_owned(),
        },
    ];
    assert_eq!(last_activated_index(&items, Some("history")), 1);
    assert_eq!(last_activated_index(&items, Some("gone")), 0);
    assert_eq!(last_activated_index(&items, None), 0);
    let labels = ["Current downloads (1)", "Search", "History"];
    assert_eq!(preserved_index(&labels, Some("History"), Some(1)), 2);
    assert_eq!(
        preserved_index(&labels, Some("Current downloads (2)"), Some(0)),
        0
    );
    assert_eq!(preserved_index(&labels, None, Some(9)), 2);
}

pub(crate) mod equalizer {
    use std::path::PathBuf;

    use apricot_app::PlayerScreenModel;
    use apricot_playback::MpvVideoMode;

    use crate::{
        ChoiceDialog, DetailsLabels, EqualizerButton, EqualizerView, ListScreen, PlayerFocus,
        ShellUi,
    };

    /// A main window that records announcements.
    #[derive(Default)]
    pub(crate) struct Ui {
        /// What the user picks in the next choice dialogs, the last first.
        pub(super) picks: Vec<&'static str>,
        pub(crate) announcements: Vec<String>,
        pub(crate) modal_open: bool,
        pub(super) bookmarks: Option<crate::BookmarkDialog>,
        /// What a text prompt returns; `None` cancels.
        pub(super) prompt_answer: Option<String>,
        /// The list's selected row.
        pub(crate) selected: Option<usize>,
        pub(crate) player_focus: Option<&'static str>,
        /// The list screens shown, last last.
        pub(super) screens: Vec<crate::ListScreen>,
        /// The RSS timer interval, `None` when stopped.
        pub(super) rss_timer: Option<f64>,
        /// The yes or no questions asked, and the answer given.
        pub(crate) questions: Vec<String>,
        pub(crate) answer_yes: bool,
        pub(crate) details_shown: usize,
        pub(crate) fullscreen: bool,
        pub(crate) focus_requests: Vec<String>,
        pub(super) progress: Option<crate::DownloadProgress>,
        pub(super) clipboard: Option<String>,
        pub(crate) row_updates: Vec<(usize, String)>,
        pub(crate) context_menus: Vec<Vec<apricot_app::context_menu::ContextMenuEntry>>,
        pub(crate) context_command: Option<apricot_app::context_menu::ContextCommand>,
        /// The conversion progress calls, in order.
        pub(crate) conversion_progress: Vec<String>,
        /// The titles of the player forms shown; each is cancelled.
        pub(crate) playback_forms: Vec<String>,
        /// How often each player form runs the player's tick while open.
        pub(crate) playback_form_ticks: usize,
    }

    impl ShellUi for Ui {
        fn playback_form(
            &mut self,
            form: &crate::FeatureForm,
            _preview: Option<&mut dyn FnMut(&crate::FormValues)>,
            tick: &mut dyn FnMut(&mut dyn ShellUi),
        ) -> Option<crate::FormValues> {
            self.playback_forms.push(form.title.clone());
            for _ in 0..self.playback_form_ticks {
                tick(self);
            }
            None
        }
        fn set_status(&mut self, message: &str, announce: bool) {
            if announce {
                self.announcements.push(message.to_owned());
            }
        }
        fn show_error(&mut self, _message: &str) {}
        fn show_list_screen(&mut self, screen: &ListScreen) {
            self.screens.push(screen.clone());
            self.selected = screen.selected;
        }
        fn show_player(&mut self, _model: &PlayerScreenModel, _focus: PlayerFocus) {}
        fn show_player_details(&mut self, _labels: &DetailsLabels, _text: &str) {
            self.details_shown += 1;
        }
        fn hide_player_details(&mut self) {}
        fn set_player_details_text(&mut self, _text: &str) {}
        fn focus_player_control(&mut self, id: &str) {
            self.focus_requests.push(id.to_owned());
        }
        fn set_window_fullscreen(&mut self, fullscreen: bool) {
            self.fullscreen = fullscreen;
        }
        fn choose(&mut self, dialog: &ChoiceDialog) -> Option<usize> {
            let wanted = self.picks.pop()?;
            dialog.choices.iter().position(|choice| choice == wanted)
        }
        fn screen_text(&self, _id: &str) -> String {
            String::new()
        }
        fn screen_choice(&self, _id: &str) -> Option<usize> {
            None
        }
        fn set_screen_choices(&mut self, _id: &str, _options: &[String], _selected: usize) {}
        fn focus_screen_control(&mut self, _id: &str) {}
        fn set_list_rows(&mut self, _rows: Vec<String>, _selected: usize) {}
        fn open_equalizer(&mut self) {}
        fn open_lyrics(&mut self, _dialog: crate::LyricsDialog) {}
        fn open_transcript(&mut self, _dialog: crate::TranscriptDialog) {}
        fn open_comments(&mut self, _dialog: crate::CommentsDialog) {}
        fn open_playback_queue(&mut self, _dialog: crate::QueueDialog) {}
        fn show_context_menu(
            &mut self,
            entries: &[apricot_app::context_menu::ContextMenuEntry],
        ) -> Option<apricot_app::context_menu::ContextCommand> {
            self.context_menus.push(entries.to_vec());
            self.context_command.take()
        }
        fn open_bookmarks(&mut self, dialog: crate::BookmarkDialog) {
            self.bookmarks = Some(dialog);
        }
        fn prompt_text(
            &mut self,
            _title: &str,
            _prompt: &str,
            _initial: &str,
            _ok: &str,
            _cancel: &str,
        ) -> Option<String> {
            self.prompt_answer.clone()
        }
        fn copy_text(&mut self, text: &str) -> bool {
            self.clipboard = Some(text.to_owned());
            true
        }
        fn set_window_title(&mut self, _title: &str) {}
        fn selected_row(&self) -> Option<usize> {
            self.selected
        }
        fn focused_player_control(&self) -> Option<&'static str> {
            self.player_focus
        }
        fn focus_primary_control(&mut self) {}
        fn video_mode(&self) -> MpvVideoMode {
            MpvVideoMode::AudioOnly
        }
        fn set_playback_polling(&mut self, _active: bool) {}
        fn schedule_key_repeat(&mut self, _delay_ms: u32) {}
        fn cancel_key_repeat(&mut self) {}
        fn play_default_reached_sound(&mut self) {}
        fn choose_media_file(
            &mut self,
            _title: &str,
            _: &str,
            _: crate::quick_preview::Preview,
        ) -> Result<Option<PathBuf>, String> {
            Ok(None)
        }
        fn choose_folder(&mut self, _title: &str) -> Option<PathBuf> {
            None
        }
        fn choose_open_file(&mut self, _title: &str, _extensions: &[&str]) -> Option<PathBuf> {
            None
        }
        fn choose_save_file(
            &mut self,
            _title: &str,
            _directory: Option<&std::path::Path>,
            _default_name: &str,
            _extensions: &[&str],
        ) -> Option<PathBuf> {
            None
        }
        fn choose_download_folder(
            &mut self,
            _title: &str,
            _initial: &std::path::Path,
        ) -> Option<PathBuf> {
            None
        }
        fn ask_yes_no(&mut self, message: &str, _yes: &str, _no: &str) -> bool {
            self.questions.push(message.to_owned());
            self.answer_yes
        }
        fn show_download_progress(&mut self, progress: &crate::DownloadProgress) {
            self.progress = Some(progress.clone());
        }
        fn update_download_progress(&mut self, percent: u32, message: &str) {
            if let Some(progress) = self.progress.as_mut() {
                progress.percent = percent;
                message.clone_into(&mut progress.message);
            }
        }
        fn close_download_progress(&mut self) {
            self.progress = None;
        }
        fn set_list_row(&mut self, index: usize, label: &str) {
            self.row_updates.push((index, label.to_owned()));
            if let Some(row) = self
                .screens
                .last_mut()
                .and_then(|screen| screen.rows.get_mut(index))
            {
                label.clone_into(row);
            }
        }
        fn app_is_active(&self) -> bool {
            true
        }
        fn modal_open(&self) -> bool {
            self.modal_open
        }
        fn open_converter(&mut self, _dialog: crate::ConverterDialog) {}
        fn open_settings(&mut self) {}
        fn audiovault_login(
            &mut self,
            _login: &crate::AudiovaultLogin,
        ) -> Option<(String, String)> {
            None
        }
        fn focus_list(&mut self) {}
        fn open_spotify_login(&mut self, _texts: &crate::SpotifyLoginTexts) {}
        fn spotify_login_update(&mut self, _update: &crate::SpotifyLoginUpdate) {}
        fn spotify_settings(
            &mut self,
            _texts: &crate::SpotifySettingsTexts,
            _current: apricot_spotify::settings::SpotifySettings,
        ) -> Option<apricot_spotify::settings::SpotifySettings> {
            None
        }
        fn open_spotify_dialog(&mut self, _dialog: crate::SpotifyListDialog) {}
        fn spotify_dialog_update(
            &mut self,
            _rows: Vec<crate::SpotifyDialogRow>,
            _selected: Option<usize>,
        ) {
        }
        fn settings_cookie_source(&mut self, _path: &str, _browser_index: usize) {}
        fn open_action_finder(&mut self, _model: apricot_app::ActionFinderModel) {}
        fn show_conversion_progress(&mut self, _title: &str, _message: &str, total: usize) {
            self.conversion_progress.push(format!("show {total}"));
        }
        fn update_conversion_progress(&mut self, converted: usize, _message: &str) {
            self.conversion_progress.push(format!("update {converted}"));
        }
        fn close_conversion_progress(&mut self) {
            self.conversion_progress.push("close".into());
        }
        fn set_subscription_timer(&mut self, _interval_seconds: Option<f64>) {}
        fn set_app_update_timer(&mut self, _interval_seconds: Option<f64>) {}
        fn choose_import_source(&mut self, _title: &str) -> Option<std::path::PathBuf> {
            None
        }
        fn schedule_startup_update_checks(&mut self, _ytdlp: Option<f64>, _app: Option<f64>) {}
        fn update_prompt(&mut self, _prompt: &crate::UpdatePrompt) -> bool {
            false
        }
        fn show_system_notification(&mut self, _title: &str, _message: &str) {}
        fn set_rss_timer(&mut self, interval_seconds: Option<f64>) {
            self.rss_timer = interval_seconds;
        }
        fn set_background_polling(&mut self, _active: bool) {}
        fn restore(&mut self) {}
        fn exit(&mut self) {}
    }

    /// The dialog controls as the shell left them.
    #[derive(Default)]
    struct View {
        presets: Vec<String>,
        preset: usize,
        range: usize,
        name: String,
        name_visible: bool,
        /// Per band: limit, position, label, value text, spoken.
        sliders: Vec<(i32, i32, String, String, bool)>,
        scheduled: Option<u32>,
        closed: bool,
        prompt_answer: Option<String>,
        message_answer: usize,
        messages: Vec<String>,
    }

    impl EqualizerView for View {
        fn set_presets(&mut self, labels: &[String], selected: usize) {
            self.presets = labels.to_vec();
            self.preset = selected;
        }
        fn selected_preset(&self) -> Option<usize> {
            Some(self.preset)
        }
        fn set_range(&mut self, index: usize) {
            self.range = index;
        }
        fn selected_range(&self) -> Option<usize> {
            Some(self.range)
        }
        fn set_name(&mut self, text: &str) {
            text.clone_into(&mut self.name);
        }
        fn name(&self) -> String {
            self.name.clone()
        }
        fn set_name_visible(&mut self, visible: bool) {
            self.name_visible = visible;
        }
        fn set_slider(
            &mut self,
            index: usize,
            limit: i32,
            tenths: i32,
            label: &str,
            value: &str,
            notify: bool,
        ) {
            if self.sliders.len() <= index {
                self.sliders.resize(index + 1, Default::default());
            }
            self.sliders[index] = (limit, tenths, label.to_owned(), value.to_owned(), notify);
        }
        fn schedule_apply(&mut self, delay_ms: u32) {
            self.scheduled = Some(delay_ms);
        }
        fn cancel_apply(&mut self) {
            self.scheduled = None;
        }
        fn close(&mut self) {
            self.closed = true;
        }
        fn message(&mut self, _title: &str, message: &str, _buttons: &[&str]) -> usize {
            self.messages.push(message.to_owned());
            self.message_answer
        }
        fn prompt_name(
            &mut self,
            _title: &str,
            _prompt: &str,
            _ok: &str,
            _cancel: &str,
        ) -> Option<String> {
            self.prompt_answer.clone()
        }
        fn choose(&mut self, _dialog: &ChoiceDialog) -> Option<usize> {
            None
        }
        fn choose_json_file(&mut self, _title: &str, _type_label: &str) -> Option<PathBuf> {
            None
        }
        fn save_json_file(
            &mut self,
            _title: &str,
            _file_name: &str,
            _type_label: &str,
        ) -> Option<PathBuf> {
            None
        }
    }

    #[test]
    fn a_slider_change_is_spoken_and_a_smaller_range_limits_it() {
        let mut shell = super::keyboard::shell();
        let mut view = View::default();
        shell.equalizer_begin(&mut view);
        shell.equalizer_slider_changed(&mut view, 2, 30);
        let (_, position, _, value, spoken) = &view.sliders[2];
        assert_eq!((*position, *spoken), (30, true));
        assert_eq!(value, &apricot_app::equalizer::slider_value_text(30));
        assert_eq!(view.scheduled, Some(apricot_app::equalizer::APPLY_DELAY_MS));
        shell.equalizer_slider_changed(&mut view, 0, 110);
        view.range = 0;
        shell.equalizer_range_changed(&mut view);
        assert_eq!(view.sliders[0].0, 60);
        assert_eq!(view.sliders[0].1, 60);
    }

    #[test]
    fn ok_keeps_the_range_and_cancel_restores_it() {
        let mut ui = Ui::default();
        let mut shell = super::keyboard::shell();
        let mut view = View::default();
        shell.equalizer_begin(&mut view);
        view.range = 3;
        shell.equalizer_range_changed(&mut view);
        shell.equalizer_button(&mut ui, &mut view, EqualizerButton::Ok);
        assert!(view.closed);
        shell.equalizer_finish(&mut ui);
        assert_eq!(shell.application.equalizer_settings().db_range(), 24);
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("equalizer_saved"))
        );

        let mut view = View::default();
        shell.equalizer_begin(&mut view);
        assert_eq!(view.range, 3, "the saved range is shown");
        view.range = 0;
        shell.equalizer_range_changed(&mut view);
        shell.equalizer_button(&mut ui, &mut view, EqualizerButton::Cancel);
        assert!(view.closed);
        shell.equalizer_finish(&mut ui);
        assert_eq!(shell.application.equalizer_settings().db_range(), 24);
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("equalizer_closed"))
        );
    }

    #[test]
    fn a_new_profile_is_selected_named_and_deleted_only_after_yes() {
        let mut ui = Ui::default();
        let mut shell = super::keyboard::shell();
        let mut view = View::default();
        shell.equalizer_begin(&mut view);
        view.prompt_answer = Some("Mine".to_owned());
        shell.equalizer_button(&mut ui, &mut view, EqualizerButton::AddProfile);
        assert_eq!(view.presets[view.preset], "Mine");
        assert_eq!(view.name, "Mine");
        assert!(view.name_visible);
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("equalizer_profile_saved"))
        );

        view.message_answer = 1;
        shell.equalizer_button(&mut ui, &mut view, EqualizerButton::DeleteProfile);
        assert_eq!(view.presets[view.preset], "Mine", "No keeps the profile");
        view.message_answer = 0;
        shell.equalizer_button(&mut ui, &mut view, EqualizerButton::DeleteProfile);
        assert!(!view.presets.contains(&"Mine".to_owned()));
        assert!(!view.name_visible);
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("equalizer_profile_deleted"))
        );
    }
}

mod player_tools {}

mod bookmarks {
    use super::equalizer::Ui;
    use crate::{BookmarkRequest, BookmarkResponse};

    #[test]
    fn rename_and_delete_refresh_the_list() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let bookmark = shell
            .application
            .add_bookmark(
                "Start",
                65.0,
                crate::local_file_item(std::path::Path::new("/tmp/a.mp3")),
                1.0,
            )
            .expect("saved")
            .expect("added");
        ui.prompt_answer = Some("Chorus".to_owned());
        let response =
            shell.bookmark_request(&mut ui, false, BookmarkRequest::Rename(bookmark.id.clone()));
        let BookmarkResponse::Refresh {
            entries,
            selected_id,
        } = response
        else {
            panic!("rename refreshes the list");
        };
        assert_eq!(selected_id.as_deref(), Some(bookmark.id.as_str()));
        assert!(
            entries[0].label.starts_with("1. 1:05 | Chorus"),
            "{entries:?}"
        );
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("bookmark_renamed").replace("{name}", "Chorus"))
        );

        let response = shell.bookmark_request(&mut ui, false, BookmarkRequest::Delete(bookmark.id));
        assert_eq!(
            response,
            BookmarkResponse::Refresh {
                entries: Vec::new(),
                selected_id: None
            }
        );
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("bookmark_deleted"))
        );
    }
}

mod library {
    use super::equalizer::Ui;
    use crate::ScreenControl;

    #[test]
    fn favorites_add_play_order_and_remove_with_delete() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.activate_action(&mut ui, "open_favorites");
        let screen = ui.screens.last().expect("favorites screen").clone();
        assert_eq!(screen.rows, [shell.text("favorites_empty")]);
        assert_eq!(screen.list_name, shell.text("favorites"));
        let ids: Vec<_> = screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::List => "list",
                ScreenControl::Button { id, .. } => id,
                _ => "field",
            })
            .collect();
        assert_eq!(ids, ["list", "open", "back", "collection_remove"]);

        let item = crate::local_file_item(std::path::Path::new("/tmp/Song.mp3"));
        shell.application.add_favorite(item).expect("added");
        shell.activate_action(&mut ui, "open_favorites");
        assert_eq!(ui.screens.last().expect("screen").rows, ["Song"]);
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "remove_selected");
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("favorite_removed"))
        );
        assert_eq!(
            ui.screens.last().expect("screen").rows,
            [shell.text("favorites_empty")]
        );
    }
}

mod playlists {
    use super::equalizer::Ui;
    use crate::{ListScreen, ScreenControl};

    fn ids(screen: &ListScreen) -> Vec<&'static str> {
        screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::List => "list",
                ScreenControl::Button { id, .. } => id,
                _ => "field",
            })
            .collect()
    }

    #[test]
    fn playlists_are_created_opened_and_emptied() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.activate_action(&mut ui, "open_playlists");
        let screen = ui.screens.last().expect("playlists").clone();
        assert_eq!(screen.rows, [shell.text("no_playlists")]);
        assert_eq!(
            ids(&screen),
            [
                "back",
                "playlist_create",
                "open",
                "playlist_download",
                "collection_remove",
                "list"
            ]
        );
        ui.prompt_answer = Some("Mix".to_owned());
        shell.activate_screen_button(&mut ui, "playlist_create");
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("playlist_created").replace("{title}", "Mix"))
        );
        let item = crate::local_file_item(std::path::Path::new("/tmp/Song.mp3"));
        shell
            .application
            .add_item_to_user_playlist(0, item, 1.0)
            .expect("added");
        shell.activate_action(&mut ui, "open_playlists");
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "open_selected");
        let screen = ui.screens.last().expect("items").clone();
        assert_eq!(screen.rows, ["Song"]);
        assert_eq!(
            ids(&screen),
            [
                "back",
                "open",
                "playlist_download",
                "collection_remove",
                "list"
            ]
        );
        shell.activate_action(&mut ui, "remove_selected");
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("removed_from_playlist"))
        );
        let screen = ui.screens.last().expect("empty items").clone();
        assert_eq!(screen.rows, [shell.text("playlist_empty")]);
        assert_eq!(ids(&screen), ["back", "list"]);
    }
}

mod podcasts {
    use super::equalizer::Ui;
    use crate::{ListScreen, ScreenControl};

    fn ids(screen: &ListScreen) -> Vec<&'static str> {
        screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::List => "list",
                ScreenControl::Button { id, .. } => id,
                _ => "field",
            })
            .collect()
    }

    fn episode(title: &str) -> apricot_core::MediaItem {
        let mut item = crate::local_file_item(std::path::Path::new(&format!("/tmp/{title}.mp3")));
        item.kind = apricot_core::MediaKind::PodcastEpisode;
        item
    }

    #[test]
    fn the_feed_list_has_the_windows_tab_order_and_says_it_is_empty() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.activate_action(&mut ui, "open_podcasts_rss");
        let screen = ui.screens.last().expect("feeds screen");
        assert_eq!(screen.list_name, shell.text("rss_feeds"));
        assert_eq!(screen.rows, [shell.text("rss_feeds_empty")]);
        assert_eq!(
            ids(screen),
            [
                "back",
                "rss_search",
                "rss_categories",
                "rss_add",
                "rss_refresh",
                "open",
                "collection_remove",
                "rss_filter",
                "rss_set_category",
                "rss_import",
                "rss_export",
                "list"
            ]
        );
        shell.activate_screen_button(&mut ui, "rss_refresh");
        assert_eq!(
            ui.announcements.last(),
            Some(&shell.text("rss_feeds_empty"))
        );
    }

    #[test]
    fn remove_feed_button_removes_only_the_selected_visible_feed() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let root = tempfile::tempdir().unwrap();
        let archive = apricot_storage::RssFeedFile::new(root.path().join("rss_feeds.json"));
        let legacy = apricot_storage::RssFeedFile::new(root.path().join("legacy/rss_feeds.json"));
        shell
            .application
            .configure_rss_feeds(archive.clone(), &legacy);
        for (title, category) in [("Alpha", "Music"), ("Beta", "News"), ("Gamma", "News")] {
            let mut feed = apricot_app::RssFeed::new(
                title,
                format!("https://example.com/{title}.xml"),
                "",
                vec![],
                1.0,
            );
            feed.category = category.to_owned();
            shell.application.add_rss_feed(feed).unwrap();
        }
        shell.activate_action(&mut ui, "open_podcasts_rss");
        shell.application.set_rss_category_filter("News");
        shell.refresh_rss_feeds(&mut ui, true, None);
        assert_eq!(shell.application.visible_rss_feed_indices(), [1, 2]);
        ui.selected = Some(0);
        shell.activate_screen_button(&mut ui, "collection_remove");
        let feeds = shell.application.rss_feeds();
        assert_eq!(feeds.len(), 2);
        assert_eq!(feeds[0].title, "Alpha");
        assert_eq!(feeds[1].title, "Gamma");
        assert_eq!(archive.load().unwrap(), feeds);
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.rows.len(), 1);
        assert!(screen.rows[0].starts_with("Gamma | "));
        assert_eq!(screen.selected, Some(0));
        assert!(screen.focus_list);
    }

    #[test]
    fn a_feed_opens_its_episodes_marks_them_played_and_goes_back() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let mut feed = apricot_app::RssFeed::new(
            "Show",
            "https://example.com/feed.xml",
            "",
            vec![episode("One"), episode("Two")],
            1.0,
        );
        feed.items_complete = Some(true);
        let _ = shell.application.add_rss_feed(feed).expect("added");
        shell.activate_action(&mut ui, "open_podcasts_rss");
        let row = ui.screens.last().expect("feeds").rows[0].clone();
        assert!(row.starts_with("Show | "), "{row}");
        ui.selected = Some(0);
        shell.activate_screen_button(&mut ui, "open");
        let screen = ui.screens.last().expect("episodes").clone();
        assert_eq!(screen.list_name, shell.text("rss_feed_items"));
        assert_eq!(
            ids(&screen),
            [
                "back",
                "rss_refresh",
                "open",
                "rss_download_episode",
                "rss_download_feed",
                "list"
            ]
        );
        assert!(screen.rows[1].starts_with("Two | "), "{:?}", screen.rows);
        ui.selected = Some(1);
        shell.activate_action(&mut ui, "toggle_podcast_played");
        let screen = ui.screens.last().expect("episodes");
        assert!(
            screen.rows[1].contains(&shell.text("played_marker")),
            "{:?}",
            screen.rows
        );
        assert_eq!(screen.selected, Some(1));
        shell.activate_screen_button(&mut ui, "back");
        let screen = ui.screens.last().expect("feeds");
        assert_eq!(screen.list_name, shell.text("rss_feeds"));
        assert!(screen.rows[0].contains("Show"));
    }
}

mod downloads {
    use super::equalizer::Ui;
    use crate::{ListScreen, ScreenControl};

    fn ids(screen: &ListScreen) -> Vec<&'static str> {
        screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::List => "list",
                ScreenControl::Button { id, .. } => id,
                _ => "field",
            })
            .collect()
    }

    fn remote(title: &str) -> apricot_core::MediaItem {
        let mut item =
            apricot_core::MediaItem::from_direct_link(&format!("https://example.com/{title}.mp3"))
                .expect("item");
        item.title = title.to_owned();
        item.kind = apricot_core::MediaKind::PodcastEpisode;
        item
    }

    #[test]
    fn the_download_screen_shows_the_queue_and_its_buttons() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.activate_action(&mut ui, "open_current_downloads");
        let screen = ui.screens.last().expect("downloads");
        assert_eq!(screen.list_name, shell.text("current_downloads"));
        assert_eq!(screen.rows, [shell.text("no_queued_downloads")]);
        assert_eq!(ids(screen), ["back", "list"]);

        let _ = shell
            .application
            .downloads_mut()
            .queue_item(remote("Episode"), apricot_app::DownloadChoice::Audio);
        shell.activate_action(&mut ui, "open_current_downloads");
        let screen = ui.screens.last().expect("downloads");
        assert_eq!(
            ids(screen),
            [
                "back",
                "open",
                "download_all_audio",
                "download_all_video",
                "list"
            ]
        );
        assert!(
            screen.rows[0].starts_with("Episode | "),
            "{:?}",
            screen.rows
        );
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "context_menu");
        shell.activate_screen_button(&mut ui, "download_remove_queued");
        assert!(
            ui.announcements
                .last()
                .is_some_and(|message| message.contains("Episode")),
            "{:?}",
            ui.announcements
        );
        assert_eq!(
            ui.screens.last().expect("downloads").rows,
            [shell.text("no_queued_downloads")]
        );
    }

    #[test]
    fn a_declined_confirmation_cancels_the_download() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell
            .application
            .set_boolean_setting(apricot_core::SettingId::ConfirmBeforeDownload, true)
            .expect("set");
        shell.start_download_item(
            &mut ui,
            &remote("Episode"),
            apricot_app::DownloadChoice::Audio,
            false,
        );
        assert_eq!(ui.questions.len(), 1);
        assert!(ui.questions[0].contains("Episode"));
        assert!(shell.application.downloads().active().is_empty());
    }
}

mod settings {
    use apricot_core::SettingId;
    use apricot_core::shortcut::ShortcutChord;

    use crate::{SettingsBinding, SettingsInput, ShortcutCapture};

    #[test]
    fn a_checkbox_applies_and_a_used_shortcut_is_refused() {
        let mut shell = super::keyboard::shell();
        let binding = SettingsBinding::Checkbox(SettingId::ConfirmBeforeDownload);
        shell
            .settings_apply(
                &binding,
                &SettingsInput::Checked(true),
                &std::collections::BTreeMap::default(),
            )
            .expect("applied");
        assert!(shell.application.settings().confirm_before_download);

        let chord = ShortcutChord::parse("Ctrl+Shift+J").expect("chord");
        let outcome =
            shell.settings_capture_shortcut("open_search", chord, &|_| "Action finder".to_owned());
        assert!(
            matches!(outcome, ShortcutCapture::Conflict { ref message, .. } if message.contains("Action finder")),
            "{outcome:?}"
        );
        let chord = ShortcutChord::parse("Ctrl+Alt+F12").expect("chord");
        let outcome = shell.settings_capture_shortcut("open_search", chord, &|id| id.to_owned());
        assert!(
            matches!(outcome, ShortcutCapture::Captured { ref shortcut, .. } if shortcut == "Ctrl+Alt+F12"),
            "{outcome:?}"
        );
    }
}

mod cookies {
    use crate::CookieCommandResult;

    #[test]
    fn an_imported_cookies_file_fills_the_field_and_says_the_login_was_found() {
        let mut shell = super::keyboard::shell();
        let folder = std::env::temp_dir().join(format!("apricot-cookies-{}", std::process::id()));
        std::fs::create_dir_all(&folder).expect("folder");
        let file = folder.join("cookies.txt");
        std::fs::write(
            &file,
            "# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t4102444800\tSAPISID\tabc\n.youtube.com\tTRUE\t/\tTRUE\t4102444800\tLOGIN_INFO\txyz\n",
        )
        .expect("written");
        let result = shell.settings_import_cookies_file(&file);
        let CookieCommandResult::Source {
            path,
            browser_index,
            announce,
            warning,
        } = result
        else {
            panic!("{result:?}");
        };
        assert_eq!(path, file.to_string_lossy());
        assert_eq!(browser_index, 0);
        assert_eq!(announce.len(), 2, "{announce:?}");
        assert!(warning.is_none());
        let _ = std::fs::remove_dir_all(&folder);
    }
}

mod audiovault {}

mod spotify_lists {
    use apricot_app::context_menu::{ContextCommand, ContextMenuContext, ContextMenuEntry};
    use apricot_spotify::{CatalogItem, ItemKind};

    use super::equalizer::Ui;
    use crate::ScreenControl;
    use crate::spotify_lists::Source;

    fn track(name: &str, uid: &str) -> CatalogItem {
        CatalogItem {
            kind: ItemKind::Track,
            uri: format!("spotify:track:{name:0>22}"),
            name: name.to_owned(),
            subtitle: "Artist".to_owned(),
            album: "Album".to_owned(),
            album_uri: "spotify:album:a".to_owned(),
            artist_uri: "spotify:artist:b".to_owned(),
            duration_ms: Some(180_000),
            playable: true,
            explicit: false,
            uid: Some(uid.to_owned()),
            saved: Some(false),
            count: None,
            editable: false,
            format: String::new(),
            added: None,
            bpm: None,
            about_bpm: false,
        }
    }

    fn commands(entries: &[ContextMenuEntry]) -> Vec<ContextCommand> {
        entries
            .iter()
            .flat_map(|entry| match entry {
                ContextMenuEntry::Command { command, .. }
                | ContextMenuEntry::Checked { command, .. } => vec![*command],
                ContextMenuEntry::Submenu { entries, .. } => commands(entries),
                ContextMenuEntry::Disabled { .. } => Vec::new(),
            })
            .collect()
    }

    #[test]
    #[allow(clippy::too_many_lines)] // One walk through the artist page.
    fn artist_page_parts_open_as_lists_and_stand_for_the_artist_in_menus() {
        use apricot_spotify::catalog::{ArtistSection, artist_section_uri};
        let artist = "spotify:artist:6UOk7DmvqlzWmo6gjhZvn6";
        let part = |section: ArtistSection, name: &str, count: Option<u64>| CatalogItem {
            kind: ItemKind::Section,
            uri: artist_section_uri(artist, section),
            name: name.to_owned(),
            subtitle: String::new(),
            album: "Da Tweekaz".to_owned(),
            album_uri: String::new(),
            artist_uri: artist.to_owned(),
            duration_ms: None,
            playable: false,
            explicit: false,
            uid: None,
            saved: None,
            count,
            editable: false,
            format: String::new(),
            added: None,
            bpm: None,
            about_bpm: false,
        };
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Artist(artist.into()),
            "Da Tweekaz, artist",
            vec![
                part(ArtistSection::Popular, "Popular", Some(10)),
                part(ArtistSection::Songs, "All songs", None),
                part(ArtistSection::Singles, "Singles and EPs", Some(157)),
            ],
            false,
        );
        assert_eq!(
            ui.screens.last().unwrap().rows,
            [
                "Popular, section, 10 items",
                "All songs, section",
                "Singles and EPs, section, 157 items"
            ]
        );
        ui.selected = Some(1);
        // The menu and shared actions act on the artist; Open opens the part.
        let catalog = shell.catalog();
        let titles = Vec::new();
        let context = ContextMenuContext {
            catalog: &catalog,
            settings: shell.application.settings(),
            user_playlist_titles: &titles,
            queued_download_count: 0,
        };
        let menu = commands(&shell.spotify_browse_context_entries(&ui, &context).unwrap());
        for command in [
            ContextCommand::SpotifyOpen,
            ContextCommand::SpotifyPlay,
            ContextCommand::SpotifyShufflePlay,
            ContextCommand::SpotifyRadio,
        ] {
            assert!(menu.contains(&command), "{command:?}");
        }
        assert_eq!(
            shell.spotify_selected_media(&ui).map(|item| item.id.0),
            Some(artist.to_owned())
        );
        shell.spotify_browse_test_activate(&mut ui);
        assert_eq!(
            shell.spotify_browse_test_source(),
            Some(Source::ArtistSection {
                artist: artist.into(),
                section: ArtistSection::Songs,
            })
        );
        assert_eq!(
            ui.screens.last().unwrap().list_name,
            "All songs, Da Tweekaz"
        );
        // A song of All songs continues with the list, not a Spotify context.
        shell.spotify_browse_back(&mut ui);
        assert_eq!(ui.screens.last().unwrap().selected, Some(1));
        shell.spotify_browse_test_open(
            &mut ui,
            Source::ArtistSection {
                artist: artist.into(),
                section: ArtistSection::Songs,
            },
            "All songs, Da Tweekaz",
            vec![track("song", "u1")],
            false,
        );
        ui.selected = Some(0);
        let song = shell.spotify_selected_media(&ui).unwrap();
        assert_eq!(
            song.metadata.get("spotify_artist_songs"),
            Some(&serde_json::Value::String(artist.into()))
        );
        assert!(!song.metadata.contains_key("spotify_context"));
        // Popular songs keep playing in the artist's context.
        shell.spotify_browse_back(&mut ui);
        shell.spotify_browse_test_open(
            &mut ui,
            Source::ArtistSection {
                artist: artist.into(),
                section: ArtistSection::Popular,
            },
            "Popular, Da Tweekaz",
            vec![track("song", "u1")],
            false,
        );
        ui.selected = Some(0);
        let song = shell.spotify_selected_media(&ui).unwrap();
        assert_eq!(
            song.metadata.get("spotify_context"),
            Some(&serde_json::Value::String(artist.into()))
        );
    }

    #[test]
    fn hub_pins_have_type_specific_menus_and_do_not_create_a_favourites_list() {
        use apricot_spotify::main_menu::{MenuPin, MenuTarget};
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_hub_pins(vec![
            MenuPin::new(
                "Playlist",
                MenuTarget::Playlist("spotify:playlist:p".into()),
            ),
            MenuPin::new("Category", MenuTarget::Category("spotify:page:c".into())),
        ]);
        for (index, plays) in [(0, true), (1, false)] {
            ui.selected = Some(index);
            let catalog = shell.catalog();
            let titles = Vec::new();
            let context = ContextMenuContext {
                catalog: &catalog,
                settings: shell.application.settings(),
                user_playlist_titles: &titles,
                queued_download_count: 0,
            };
            let menu = shell.spotify_browse_context_entries(&ui, &context).unwrap();
            let menu = commands(&menu);
            assert!(menu.contains(&ContextCommand::SpotifyOpen));
            assert!(menu.contains(&ContextCommand::SpotifyToggleMenuPin));
            assert_eq!(menu.contains(&ContextCommand::SpotifyPlay), plays);
        }
    }

    #[test]
    fn artist_follow_confirmation_preserves_song_marks_and_announces_following() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Search {
                query: "song".into(),
                kind: apricot_spotify::SearchKind::Tracks,
            },
            "Search",
            vec![track("song", "u1")],
            false,
        );
        shell.activate_action(&mut ui, "spotify_mark_all");
        for saved in [true, false] {
            shell.spotify_browse_test_artist_edit(&mut ui, saved);
            assert!(ui.screens.last().unwrap().rows[0].ends_with(", marked"));
            assert_eq!(
                ui.announcements.last(),
                Some(&shell.text(if saved {
                    "spotify_followed_done"
                } else {
                    "spotify_unfollowed_done"
                }))
            );
        }
    }

    #[test]
    fn profile_publication_read_uses_only_the_current_playlist_and_known_state() {
        use apricot_spotify::{
            CatalogResult,
            main_menu::{MenuPin, MenuTarget},
        };
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_hub_pins(vec![
            MenuPin::new(
                "First",
                MenuTarget::Playlist("spotify:playlist:first".into()),
            ),
            MenuPin::new(
                "Second",
                MenuTarget::Playlist("spotify:playlist:second".into()),
            ),
        ]);
        ui.selected = Some(0);
        let stamp = shell.spotify_browse_test_profile_read(&ui);
        ui.selected = Some(1);
        shell.spotify_browse_loaded(
            &mut ui,
            stamp,
            Ok(CatalogResult::PlaylistProfileState {
                uri: "spotify:playlist:first".into(),
                published: Some(true),
            }),
        );
        let catalog = shell.catalog();
        let context = ContextMenuContext {
            catalog: &catalog,
            settings: shell.application.settings(),
            user_playlist_titles: &[],
            queued_download_count: 0,
        };
        assert!(
            !commands(&shell.spotify_browse_context_entries(&ui, &context).unwrap())
                .contains(&ContextCommand::SpotifyToggleProfilePublication)
        );
        let stamp = shell.spotify_browse_test_profile_read(&ui);
        shell.spotify_browse_loaded(
            &mut ui,
            stamp,
            Ok(CatalogResult::PlaylistProfileState {
                uri: "spotify:playlist:second".into(),
                published: Some(false),
            }),
        );
        let catalog = shell.catalog();
        let context = ContextMenuContext {
            catalog: &catalog,
            settings: shell.application.settings(),
            user_playlist_titles: &[],
            queued_download_count: 0,
        };
        assert!(
            commands(&shell.spotify_browse_context_entries(&ui, &context).unwrap())
                .contains(&ContextCommand::SpotifyToggleProfilePublication)
        );
    }

    #[test]
    #[allow(clippy::too_many_lines)] // One walk through a list sorted by tempo.
    fn a_wrong_tempo_is_offered_only_in_a_tempo_order_and_moves_the_song() {
        use apricot_core::SongOrder;
        use apricot_spotify::{CatalogPage, CatalogResult, Collection, SortedList};
        let mut shell = super::keyboard::shell();
        // The chosen tempo is kept in a folder of this test.
        let folder = tempfile::tempdir().unwrap();
        shell.spotify_test_service(folder.path());
        let mut ui = Ui::default();
        let playlist = format!("spotify:playlist:{}", std::process::id());
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Playlist(playlist),
            "Mix",
            vec![track("a", "u1"), track("b", "u2"), track("c", "u3")],
            true,
        );
        let menu = |shell: &crate::Shell, ui: &Ui| {
            let catalog = shell.catalog();
            let context = ContextMenuContext {
                catalog: &catalog,
                settings: shell.application.settings(),
                user_playlist_titles: &[],
                queued_download_count: 0,
            };
            commands(&shell.spotify_browse_context_entries(ui, &context).unwrap())
        };
        let has = |commands: &[ContextCommand]| {
            [
                ContextCommand::SpotifySort(SongOrder::FastestFirst),
                ContextCommand::SpotifyMoveDown,
                ContextCommand::SpotifyWrongTempo,
            ]
            .map(|command| commands.contains(&command))
        };
        ui.selected = Some(0);
        assert_eq!(has(&menu(&shell, &ui)), [true, true, false]);
        let stamp = shell.spotify_browse_test_sorting();
        let row = |name: &str, uid: &str, bpm| CatalogItem {
            bpm,
            ..track(name, uid)
        };
        let items = vec![
            row("b", "u2", Some(100)),
            row("c", "u3", Some(174)),
            row("a", "u1", None),
        ];
        let sorted = SortedList {
            collection: Collection {
                page: CatalogPage {
                    items,
                    ..CatalogPage::default()
                },
                can_edit_items: true,
                ..Collection::default()
            },
            order: SongOrder::SlowestFirst,
            original: ["u1", "u2", "u3"]
                .into_iter()
                .zip(["a", "b", "c"])
                .map(|(uid, name)| (Some(uid.to_owned()), track(name, uid).uri))
                .collect(),
            complete: true,
            kept: true,
        };
        let answer = |list: &SortedList| Ok(CatalogResult::Sorted(list.clone()));
        shell.spotify_browse_loaded(&mut ui, stamp, answer(&sorted));
        // What changed since the list was kept comes later: here nothing did.
        let (screens, said) = (ui.screens.len(), ui.announcements.len());
        let mut current = sorted.clone();
        current.kept = false;
        shell.spotify_browse_loaded(&mut ui, stamp, answer(&current));
        assert_eq!((ui.screens.len(), ui.announcements.len()), (screens, said));
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.list_name, "Mix, Tempo, slowest first");
        assert_eq!(screen.rows[1], "c, Artist, 3:00, 174 BPM");
        assert_eq!(has(&menu(&shell, &ui)), [true, false, true]);
        assert!(ui.announcements.last().unwrap().ends_with(": 1"));
        // Half of 174 comes before 100, and the selection follows the song.
        ui.selected = Some(1);
        shell.spotify_browse_command(&mut ui, ContextCommand::SpotifyWrongTempo);
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.selected, Some(0));
        assert_eq!(screen.rows[0], "c, Artist, 3:00, 87 BPM");
        assert_eq!(
            ui.announcements.last().unwrap(),
            "New tempo: 87 BPM, position 1 of 3"
        );
        // Nothing is known of a song without a tempo.
        ui.selected = Some(2);
        shell.spotify_browse_command(&mut ui, ContextCommand::SpotifyWrongTempo);
        assert_eq!(ui.announcements.last().unwrap(), "BPM not available.");
        // Another order shows at once, from its first song.
        ui.selected = Some(2);
        shell.spotify_browse_command(
            &mut ui,
            ContextCommand::SpotifySort(SongOrder::FastestFirst),
        );
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.list_name, "Mix, Tempo, fastest first");
        assert_eq!(screen.selected, Some(0));
        assert_eq!(screen.rows[0], "b, Artist, 3:00, 100 BPM");
        assert!(ui.announcements.last().unwrap().contains("fastest first"));
        ui.selected = Some(1);
        shell.spotify_browse_command(&mut ui, ContextCommand::SpotifySort(SongOrder::Original));
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.list_name, "Mix");
        assert_eq!(screen.selected, Some(0));
        assert_eq!(
            screen.rows,
            ["a, Artist, 3:00", "b, Artist, 3:00", "c, Artist, 3:00"]
        );
        ui.selected = Some(0);
        assert_eq!(has(&menu(&shell, &ui)), [true, true, false]);
    }

    #[test]
    fn a_list_that_opens_sorted_can_change_its_order_while_it_loads() {
        use apricot_core::SongOrder;
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::LikedSongs,
            "Liked songs",
            Vec::new(),
            false,
        );
        ui.selected = Some(0);
        let folder = tempfile::tempdir().unwrap();
        shell.spotify_test_service(folder.path());
        let menu = |shell: &crate::Shell, ui: &Ui| {
            let catalog = shell.catalog();
            let context = ContextMenuContext {
                catalog: &catalog,
                settings: shell.application.settings(),
                user_playlist_titles: &[],
                queued_download_count: 0,
            };
            shell
                .spotify_browse_context_entries(ui, &context)
                .map(|entries| commands(&entries))
        };
        assert_eq!(menu(&shell, &ui), None);
        shell.spotify_browse_test_order(SongOrder::SlowestFirst);
        let orders = SongOrder::ALL.map(ContextCommand::SpotifySort).to_vec();
        assert_eq!(menu(&shell, &ui), Some(orders));
        // When it cannot be sorted, it opens in its own order.
        let stamp = shell.spotify_browse_test_sorting();
        shell.spotify_browse_loaded(
            &mut ui,
            stamp,
            Err(apricot_spotify::SpotifyError::Service("offline".into())),
        );
        assert_eq!(menu(&shell, &ui), None);
    }

    #[test]
    fn offline_pinned_playlist_does_not_reuse_stored_edit_permissions() {
        use apricot_spotify::main_menu::{MenuPin, MenuTarget};
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_hub_pins(vec![MenuPin::new(
            "Playlist",
            MenuTarget::Playlist("spotify:playlist:p".into()),
        )]);
        shell.spotify.hub_pin_items[0].editable = true;
        ui.selected = Some(0);
        assert!(!shell.spotify_prepare_context_menu(&mut ui));
        assert!(!shell.spotify.hub_pin_items[0].editable);
    }

    #[test]
    fn artist_target_uses_the_focused_player_or_selected_artist_not_a_background_row() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let mut row = track("song", "u1");
        row.artist_uri = "spotify:artist:row".into();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Search {
                query: "song".into(),
                kind: apricot_spotify::SearchKind::Tracks,
            },
            "Search",
            vec![row],
            false,
        );
        assert_eq!(
            shell.spotify_browse_test_artist(&ui).as_deref(),
            Some("spotify:artist:row")
        );
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:playing".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: "spotify:artist:playing".into(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        shell.application.start_player_item(playing);
        ui.player_focus = Some("play_pause");
        assert_eq!(
            shell.spotify_browse_test_artist(&ui).as_deref(),
            Some("spotify:artist:playing")
        );
        ui.player_focus = None;
        let mut artist = track("artist", "u2");
        artist.kind = apricot_spotify::ItemKind::Artist;
        artist.uri = "spotify:artist:search".into();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Search {
                query: "artist".into(),
                kind: apricot_spotify::SearchKind::Artists,
            },
            "Artists",
            vec![artist],
            false,
        );
        assert_eq!(
            shell.spotify_browse_test_artist(&ui).as_deref(),
            Some("spotify:artist:search")
        );
    }

    #[test]
    fn focused_background_player_opens_its_context_menu_above_every_list() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell
            .application
            .start_player_item(crate::local_file_item(std::path::Path::new(
                "/tmp/playing.mp3",
            )));
        ui.player_focus = Some("video_host");
        for view in [
            crate::View::MainMenu,
            crate::View::SpotifyBrowse,
            crate::View::DownloadQueue,
            crate::View::SpotifyAccounts,
        ] {
            shell.view = view;
            ui.context_menus.clear();
            shell.activate_action(&mut ui, "context_menu");
            let menu = ui
                .context_menus
                .last()
                .expect("focused player must offer a context menu");
            let menu_commands = commands(menu);
            assert!(menu_commands.contains(&ContextCommand::ClosePlayer));
            assert!(menu_commands.contains(&ContextCommand::PlayerAction("player_equalizer")));
            assert!(!menu_commands.contains(&ContextCommand::SpotifyRemoveAccount));
        }
    }

    #[test]
    fn the_player_keeps_a_measured_tempo_for_sorting_only_when_asked() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let uri = "spotify:track:4u7EnebtmKWzUH433cf5Qv";
        let song = apricot_spotify::SpotifyTrack {
            uri: uri.into(),
            title: "Song".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 180_000,
        }
        .media_item();
        let file = |name: &str| crate::local_file_item(std::path::Path::new(name));
        shell.application.start_player_item(song.clone());
        shell.view = crate::View::Player;
        let command = ContextCommand::UseMeasuredTempo;
        let offered = |shell: &mut crate::Shell, ui: &mut Ui| {
            shell.activate_action(ui, "context_menu");
            let menu = ui.context_menus.last().unwrap();
            menu.iter()
                .map(ContextMenuEntry::label)
                .find(|label| label.contains("BPM"))
                .map(str::to_owned)
        };
        assert_eq!(offered(&mut shell, &mut ui), None);
        shell.application.remember_bpm(90.4);
        let folder = shell.application.app_data_folder();
        let kept = apricot_storage::TempoCorrectionFile::new(&folder);
        assert!(kept.load().is_empty());
        ui.context_command = Some(command);
        assert_eq!(
            offered(&mut shell, &mut ui).as_deref(),
            Some("Use 90 BPM for sorting")
        );
        assert_eq!(
            ui.announcements.last().unwrap(),
            "Tempo for sorting: 90 BPM"
        );
        // The Spotify lists look for the URI of the song.
        let tempos = kept.load();
        assert_eq!(tempos.keys().collect::<Vec<_>>(), [uri]);
        assert!((tempos[uri] - 90.4).abs() < 0.01);
        // The tempo of one song is not offered for the next.
        shell.application.start_player_item(file("/tmp/next.mp3"));
        assert_eq!(offered(&mut shell, &mut ui), None);
        shell.application.start_player_item(song);
        assert!(offered(&mut shell, &mut ui).is_some());
        let _ = std::fs::remove_dir_all(&folder);
    }

    #[test]
    fn spotify_player_menu_has_track_actions_without_youtube_actions() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        shell.application.start_player_item(playing);
        ui.player_focus = Some("play_pause");
        for view in [
            crate::View::Player,
            crate::View::MainMenu,
            crate::View::SpotifyBrowse,
        ] {
            shell.view = view;
            ui.context_menus.clear();
            shell.activate_action(&mut ui, "context_menu");
            let entries = ui.context_menus.last().unwrap();
            let menu = commands(entries);
            for command in [
                ContextCommand::SpotifyAddToQueue,
                ContextCommand::SpotifyAddToPlaylist,
                ContextCommand::SpotifyToggleSaved,
                ContextCommand::SpotifyRadio,
                ContextCommand::ClosePlayer,
            ] {
                assert!(menu.contains(&command), "missing {command:?} in {view:?}");
            }
            assert!(!menu.contains(&ContextCommand::DownloadAudio));
            assert!(!menu.contains(&ContextCommand::SubscribeChannel));
        }
    }

    #[test]
    fn spotify_player_context_commands_run_without_a_selected_spotify_row() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        shell.application.start_player_item(playing);
        for view in [crate::View::Player, crate::View::MainMenu] {
            shell.view = view;
            ui.player_focus = Some("play_pause");
            ui.context_command = Some(ContextCommand::SpotifyCopyLink);
            shell.activate_action(&mut ui, "context_menu");
            assert_eq!(
                ui.clipboard.as_deref(),
                Some("https://open.spotify.com/track/4u7EnebtmKWzUH433cf5Qv")
            );
            ui.context_command = Some(ContextCommand::SpotifyAddToQueue);
            shell.activate_action(&mut ui, "context_menu");
            assert_eq!(
                ui.announcements.last().unwrap(),
                &shell.text("spotify_queue_inactive")
            );
        }
    }

    #[test]
    fn late_liked_lookup_announces_once_and_never_names_a_replaced_track() {
        use apricot_spotify::{CatalogResult, SpotifyError};
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        for (answer, suffix) in [
            (Ok(CatalogResult::SavedStates(vec![true])), ", liked"),
            (Ok(CatalogResult::SavedStates(vec![false])), "Artist"),
            (Err(SpotifyError::NoCredentials), "Artist"),
        ] {
            shell.application.start_player_item(playing.clone());
            let stamp = shell.spotify_test_waiting_announcement(&playing);
            ui.announcements.clear();
            shell.spotify_browse_loaded(&mut ui, stamp, answer);
            assert_eq!(ui.announcements.len(), 1);
            assert!(
                ui.announcements[0].ends_with(suffix),
                "{:?}",
                ui.announcements
            );
            shell.spotify_browse_loaded(&mut ui, stamp, Ok(CatalogResult::SavedStates(vec![true])));
            assert_eq!(ui.announcements.len(), 1);
        }
        let stamp = shell.spotify_test_waiting_announcement(&playing);
        shell
            .application
            .start_player_item(crate::local_file_item(std::path::Path::new(
                "/tmp/other.mp3",
            )));
        ui.announcements.clear();
        shell.spotify_browse_loaded(&mut ui, stamp, Ok(CatalogResult::SavedStates(vec![true])));
        assert!(ui.announcements.is_empty());
    }

    #[test]
    fn focused_background_player_owns_like_radio_and_active_item() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let row = track("one", "u1");
        let row_uri = row.uri.clone();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Album("spotify:album:a".into()),
            "Album",
            vec![row],
            false,
        );
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        shell.application.start_player_item(playing.clone());
        ui.player_focus = Some("play_pause");
        assert_eq!(shell.active_media_item(&ui).unwrap().id, playing.id);
        assert_eq!(
            shell.spotify_saved_target(&ui).as_deref(),
            Some(playing.id.0.as_str())
        );
        assert_eq!(
            shell.spotify_radio_target(&ui),
            Some((playing.id.0.clone(), playing.title))
        );
        ui.player_focus = None;
        assert_eq!(shell.active_media_item(&ui).unwrap().id.0, row_uri);
        assert_eq!(shell.spotify_saved_target(&ui), Some(row_uri.clone()));
        assert_eq!(shell.spotify_radio_target(&ui).unwrap().0, row_uri);
        // Spotify actions in a focused local-file player must not mutate
        // the unrelated Spotify row left behind it.
        let local = crate::local_file_item(std::path::Path::new("/tmp/playing.mp3"));
        shell.application.start_player_item(local.clone());
        ui.player_focus = Some("video_host");
        assert_eq!(shell.active_media_item(&ui).unwrap().id, local.id);
        assert_eq!(shell.spotify_saved_target(&ui), None);
        assert_eq!(shell.spotify_radio_target(&ui), None);
    }

    #[test]
    fn focused_background_player_hides_the_playing_mix_track() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let row = track("one", "u1");
        let row_uri = row.uri.clone();
        let mix = "spotify:playlist:37i9dQZF1E35EbChDCKjU7";
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Playlist(mix.into()),
            "Mix",
            vec![row],
            false,
        );
        shell.spotify_browse_test_personalised();
        let mut playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        playing
            .metadata
            .insert("spotify_context".into(), mix.into());
        shell.application.start_player_item(playing.clone());
        ui.player_focus = Some("video_host");
        assert_eq!(
            shell.spotify_hide_target(&ui),
            Some((playing.id.0, mix.into()))
        );
        ui.player_focus = None;
        assert_eq!(shell.spotify_hide_target(&ui), Some((row_uri, mix.into())));
    }

    #[test]
    fn the_search_screen_has_the_query_type_and_results_like_youtube() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.browse_open_search_screen(&mut ui);
        let screen = ui.screens.last().unwrap();
        let ids: Vec<&str> = screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::Button { id, .. }
                | ScreenControl::TextField { id, .. }
                | ScreenControl::Choice { id, .. } => *id,
                ScreenControl::List => "list",
            })
            .collect();
        assert_eq!(
            ids,
            [
                "back",
                "spotify_search_query",
                "spotify_search_type",
                "spotify_search_run",
                "open",
                "list"
            ]
        );
        assert!(!screen.focus_list);
        assert_eq!(screen.rows, ["No search results."]);
    }

    #[test]
    fn shift_a_marks_one_song_and_ctrl_a_marks_the_whole_list() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Album("spotify:album:a".into()),
            "Album",
            vec![track("one", "u1"), track("two", "u2"), track("three", "u3")],
            false,
        );
        ui.selected = Some(1);
        shell.activate_action(&mut ui, "queue_audio");
        assert_eq!(
            ui.announcements.last().unwrap(),
            "Marked for a Spotify playlist, 1 marked."
        );
        let rows = &ui.screens.last().unwrap().rows;
        assert!(rows[1].ends_with(", marked"));
        assert!(!rows[0].ends_with(", marked"));
        // Nothing went into the download queue.
        assert!(shell.application.downloads().queued().is_empty());
        shell.activate_action(&mut ui, "spotify_mark_all");
        assert_eq!(
            ui.announcements.last().unwrap(),
            "All 3 songs marked for a Spotify playlist."
        );
        assert!(
            ui.screens
                .last()
                .unwrap()
                .rows
                .iter()
                .all(|row| row.ends_with(", marked"))
        );
        shell.activate_action(&mut ui, "queue_audio");
        assert_eq!(ui.announcements.last().unwrap(), "Unmarked, 2 marked.");
    }

    #[test]
    fn select_all_in_large_liked_songs_keeps_only_loaded_rows_and_can_exclude_one() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::LikedSongs,
            "13500 liked songs",
            vec![track("one", "u1"), track("two", "u2")],
            false,
        );
        shell.spotify_browse_test_next_page(50);
        shell.activate_action(&mut ui, "spotify_mark_all");
        assert_eq!(ui.screens.last().unwrap().rows.len(), 2);
        assert_eq!(
            ui.announcements.last().unwrap(),
            "All songs selected. Remaining songs will be read when you add or save them."
        );
        assert!(
            shell.spotify_service_ref().is_none(),
            "Ctrl+A must not start network collection"
        );
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "queue_audio");
        let rows = &ui.screens.last().unwrap().rows;
        assert!(!rows[0].ends_with(", marked"));
        assert!(rows[1].ends_with(", marked"));
    }

    #[test]
    fn the_playlist_shortcut_adds_the_song_the_user_is_on() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        let unavailable = shell.text("spotify_add_to_playlist_unavailable");
        shell.activate_action(&mut ui, "spotify_add_to_playlist");
        assert_eq!(ui.announcements.last(), Some(&unavailable));

        // The playing song, on a screen without media rows and in the player.
        let playing = apricot_spotify::SpotifyTrack {
            uri: "spotify:track:4u7EnebtmKWzUH433cf5Qv".into(),
            title: "Playing".into(),
            artists: "Artist".into(),
            artist_uri: String::new(),
            album: String::new(),
            duration_ms: 1000,
        }
        .media_item();
        let playing_uri = Some(playing.id.0.clone());
        shell.application.start_player_item(playing);
        for view in [crate::View::MainMenu, crate::View::Player] {
            shell.view = view;
            assert_eq!(shell.spotify_playlist_target(&ui), playing_uri);
        }

        // The selected row of a Spotify list, the playing song when the
        // player below it has focus.
        let mut album = track("three", "u3");
        album.kind = apricot_spotify::ItemKind::Album;
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Playlist("spotify:playlist:p".into()),
            "Playlist",
            vec![track("one", "u1"), track("two", "u2"), album],
            false,
        );
        ui.selected = Some(1);
        assert_eq!(
            shell.spotify_playlist_target(&ui),
            Some(track("two", "u2").uri)
        );
        ui.player_focus = Some("play_pause");
        assert_eq!(shell.spotify_playlist_target(&ui), playing_uri);
        ui.player_focus = None;

        // An album is not added, and the playing song does not stand in.
        ui.selected = Some(2);
        assert_eq!(shell.spotify_playlist_target(&ui), None);
        shell.activate_action(&mut ui, "spotify_add_to_playlist");
        assert_eq!(ui.announcements.last(), Some(&unavailable));

        let catalog = shell.catalog();
        let context = ContextMenuContext {
            catalog: &catalog,
            settings: shell.application.settings(),
            user_playlist_titles: &[],
            queued_download_count: 0,
        };
        ui.selected = Some(0);
        let menu = shell.spotify_browse_context_entries(&ui, &context).unwrap();
        assert!(menu.iter().any(|entry| matches!(entry,
            ContextMenuEntry::Command { label, command: ContextCommand::SpotifyAddToPlaylist }
                if label.contains("Shift+A"))));
    }

    #[test]
    fn liked_menu_uses_all_marked_songs_instead_of_the_focused_song() {
        for (saved, expected) in [
            (vec![true, false], "Save to Liked Songs"),
            (vec![true, true], "Remove from Liked Songs"),
            (vec![false, false], "Save to Liked Songs"),
        ] {
            let mut shell = super::keyboard::shell();
            let mut ui = Ui::default();
            let mut tracks = vec![track("one", "u1"), track("two", "u2")];
            for (item, saved) in tracks.iter_mut().zip(saved) {
                item.saved = Some(saved);
            }
            shell.spotify_browse_test_open(
                &mut ui,
                Source::Playlist("spotify:playlist:p".into()),
                "Playlist",
                tracks,
                false,
            );
            shell.activate_action(&mut ui, "spotify_mark_all");
            let catalog = shell.catalog();
            let titles = Vec::new();
            let context = ContextMenuContext {
                catalog: &catalog,
                settings: shell.application.settings(),
                user_playlist_titles: &titles,
                queued_download_count: 0,
            };
            let menu = shell.spotify_browse_context_entries(&ui, &context).unwrap();
            let label = menu
                .iter()
                .find_map(|entry| match entry {
                    ContextMenuEntry::Command {
                        label,
                        command: ContextCommand::SpotifyToggleSaved,
                    } => Some(label),
                    _ => None,
                })
                .unwrap();
            assert!(label.starts_with(expected), "{label}");
        }
    }

    #[test]
    fn back_returns_to_the_same_row_of_the_previous_list() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Album("spotify:album:a".into()),
            "Album",
            vec![track("one", "u1"), track("two", "u2"), track("three", "u3")],
            false,
        );
        ui.selected = Some(2);
        shell.list_selection_changed(&mut ui);
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Album("spotify:album:c".into()),
            "Other",
            vec![track("four", "u4")],
            false,
        );
        shell.spotify_browse_back(&mut ui);
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.list_name, "Album");
        assert_eq!(screen.selected, Some(2));
        assert!(screen.focus_list);
    }

    #[test]
    fn an_editable_playlist_offers_remove_and_only_possible_moves() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Playlist("spotify:playlist:p".into()),
            "Mine",
            vec![track("one", "u1"), track("two", "u2")],
            true,
        );
        ui.selected = Some(0);
        let catalog = shell.catalog();
        let titles = Vec::new();
        let context = ContextMenuContext {
            catalog: &catalog,
            settings: shell.application.settings(),
            user_playlist_titles: &titles,
            queued_download_count: 0,
        };
        let entries = commands(&shell.spotify_browse_context_entries(&ui, &context).unwrap());
        assert!(entries.contains(&ContextCommand::SpotifyRemoveFromPlaylist));
        assert!(entries.contains(&ContextCommand::SpotifyMoveDown));
        assert!(!entries.contains(&ContextCommand::SpotifyMoveUp));
    }

    #[test]
    fn a_playlist_track_plays_in_its_playlist_by_occurrence() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.spotify_browse_test_open(
            &mut ui,
            Source::Playlist("spotify:playlist:p".into()),
            "Mine",
            vec![track("one", "u1"), track("two", "u2")],
            true,
        );
        ui.selected = Some(1);
        let media = shell.active_media_item(&ui).unwrap();
        assert_eq!(media.id.0, format!("spotify:track:{:0>22}", "two"));
        assert_eq!(
            media
                .metadata
                .get("spotify_context")
                .and_then(|v| v.as_str()),
            Some("spotify:playlist:p")
        );
        assert_eq!(
            media.metadata.get("spotify_uid").and_then(|v| v.as_str()),
            Some("u2")
        );
    }
}

mod subscriptions {
    use super::equalizer::Ui;
    use crate::{ScreenControl, View};

    fn channel(title: &str) -> apricot_core::MediaItem {
        let url = format!("https://www.youtube.com/@{title}");
        apricot_core::MediaItem {
            id: apricot_core::MediaId(url.clone()),
            source: apricot_core::MediaSource::Youtube,
            kind: apricot_core::MediaKind::Channel,
            title: title.to_owned(),
            url: Some(url.parse().unwrap()),
            stream_url: None,
            external_audio_url: None,
            local_path: None,
            channel: title.to_owned(),
            duration_seconds: None,
            metadata: std::collections::BTreeMap::new(),
        }
    }

    fn button_ids(screen: &crate::ListScreen) -> Vec<&str> {
        screen
            .controls
            .iter()
            .map(|control| match control {
                ScreenControl::Button { id, .. } => *id,
                ScreenControl::List => "list",
                _ => "other",
            })
            .collect()
    }

    #[test]
    fn subscriptions_follow_the_windows_tab_order_and_keep_the_channel() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell.activate_action(&mut ui, "open_subscriptions");
        assert_eq!(shell.view(), View::Subscriptions);
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.rows.len(), 1);
        assert_eq!(
            button_ids(screen),
            [
                "back",
                "subscription_check",
                "open",
                "subscription_new",
                "collection_remove",
                "subscription_filter",
                "subscription_set_category",
                "spotify_subscriptions",
                "list"
            ]
        );
        for title in ["Beta", "Alpha"] {
            shell
                .application
                .subscribe_to_item(&channel(title), 1.0)
                .unwrap();
        }
        shell.refresh_subscriptions(&mut ui, false, None);
        let rows = ui.screens.last().unwrap().rows.clone();
        assert_eq!(rows.len(), 2);
        ui.selected = Some(1);
        let selected_title = rows[1].split(" | ").next().unwrap().to_owned();
        shell.refresh_subscriptions(&mut ui, false, None);
        let screen = ui.screens.last().unwrap();
        assert!(screen.rows[screen.selected.unwrap()].starts_with(&selected_title));
        assert!(!screen.focus_list);
    }

    #[test]
    fn subscriptions_start_at_the_top_from_the_main_menu() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        for title in [
            "#tag",
            "4 channel",
            "Alpha",
            "Beta",
            "Gamma",
            "Delta",
            "Omega",
        ] {
            shell
                .application
                .subscribe_to_item(&channel(title), 1.0)
                .unwrap();
        }
        shell.show_main_menu(&mut ui);
        // The main menu row of Subscriptions is not a subscription.
        ui.selected = Some(5);
        shell.activate_action(&mut ui, "open_subscriptions");
        let screen = ui.screens.last().unwrap();
        assert_eq!(screen.selected, Some(0));
        assert!(screen.rows[0].starts_with("#tag"));
    }

    #[test]
    fn delete_removes_the_selected_subscription() {
        let mut shell = super::keyboard::shell();
        let mut ui = Ui::default();
        shell
            .application
            .subscribe_to_item(&channel("Alpha"), 1.0)
            .unwrap();
        shell.activate_action(&mut ui, "open_subscriptions");
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "remove_selected");
        assert!(shell.application.subscriptions().is_empty());
        assert!(ui.announcements.last().unwrap().contains("Alpha"));
    }
}

mod missing_actions {
    use super::{equalizer::Ui, keyboard::shell};
    use crate::View;

    #[test]
    fn metadata_column_shortcuts_cycle_and_reverse_the_selected_row() {
        let mut shell = shell();
        let mut ui = Ui::default();
        let item = crate::local_file_item(std::path::Path::new("/tmp/example.mp3"));
        let work = shell
            .application
            .begin_youtube_search("x", apricot_media::YoutubeSearchKind::Video)
            .unwrap();
        shell
            .application
            .apply_search_results(work.generation, vec![item], None);
        shell.view = View::Results;
        ui.selected = Some(0);
        shell.activate_action(&mut ui, "result_column_next");
        assert!(ui.announcements.last().unwrap().contains("example"));
        let first = ui.announcements.last().unwrap().clone();
        shell.activate_action(&mut ui, "result_column_next");
        assert_ne!(ui.announcements.last().unwrap(), &first);
        shell.activate_action(&mut ui, "result_column_previous");
        assert_eq!(ui.announcements.last().unwrap(), &first);
    }

    #[test]
    fn diagnostic_menu_copies_a_redacted_report_without_navigating() {
        let mut shell = shell();
        let mut ui = Ui::default();
        shell.show_main_menu(&mut ui);
        let index = shell
            .application
            .main_menu_model()
            .items
            .iter()
            .position(|i| i.id == "diagnostic_report")
            .unwrap();
        shell.activate_main_menu_row(&mut ui, index);
        // The worker runs `yt-dlp --version`; its first start on a CI runner
        // can take several seconds.
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(30);
        while ui.clipboard.is_none() && std::time::Instant::now() < deadline {
            shell.poll_diagnostic_report(&mut ui);
            std::thread::sleep(std::time::Duration::from_millis(5));
        }
        let report = ui.clipboard.as_deref().expect("copied report");
        assert!(report.contains("yt-dlp"));
        assert!(report.contains(env!("CARGO_PKG_VERSION")));
        assert_eq!(shell.view(), View::MainMenu);
    }

    #[test]
    fn resume_restores_the_saved_folder_sequence_through_the_main_menu() {
        use apricot_storage::LastPlayerSessionFile;
        let directory = tempfile::tempdir().unwrap();
        let current = LastPlayerSessionFile::new(directory.path().join("last_player_session.json"));
        let legacy = LastPlayerSessionFile::new(directory.path().join("legacy.json"));
        let mut original = shell();
        original.application.configure_last_player_session(
            LastPlayerSessionFile::new(directory.path().join("last_player_session.json")),
            &legacy,
        );
        let files: Vec<_> = (0..3)
            .map(|i| crate::local_file_item(&directory.path().join(format!("track{i}.wav"))))
            .collect();
        original
            .application
            .load_local_folder(directory.path().to_path_buf(), files);
        let item = original
            .application
            .prepare_local_folder_playback(1, false)
            .unwrap();
        original.application.start_player_item(item.clone());
        drop(original);
        let mut restored = shell();
        restored
            .application
            .configure_last_player_session(current, &legacy);
        let mut ui = Ui::default();
        restored.show_main_menu(&mut ui);
        let index = restored
            .application
            .main_menu_model()
            .items
            .iter()
            .position(|i| i.id == "resume_last_session")
            .unwrap();
        restored.activate_main_menu_row(&mut ui, index);
        assert_eq!(
            restored
                .application
                .player_session()
                .current_item()
                .unwrap()
                .id,
            item.id
        );
        let apricot_app::PlayerNavigationOutcome::Item { item: next, .. } =
            restored.application.request_relative_player_item(1)
        else {
            panic!("restored next item");
        };
        assert!(next.title.contains("track2"));
    }
}
