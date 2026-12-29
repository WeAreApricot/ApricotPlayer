//! A check of the menus of modal windows for `tests/modal_menus.rs`: the
//! real windows open and a timer answers them. The process never becomes the
//! active application, so it takes no focus and VoiceOver stays quiet.
//!
//! `AppKit` drops the action of a menu item without a word while a modal window
//! is open, unless the item's target answers `worksWhenModal`. So every
//! command of these menus did nothing before 2.3 Beta 13.
#![allow(unsafe_code)]

use apricot_core::MediaItem;
use apricot_shell::sources::{
    SourceBrowser, SourceSelection, SourcesController, SourcesEnvironment, SourcesUi,
};
use apricot_shell::{FeatureForm, FormValues};
use objc2::rc::Retained;
use objc2::{ClassType, MainThreadMarker, sel};
use objc2_app_kit::{
    NSAccessibility, NSApplication, NSApplicationActivationPolicy, NSButton, NSTextField, NSView,
    NSWindow,
};
use objc2_foundation::{NSString, NSTimer};
use std::cell::{Cell, RefCell};
use std::collections::VecDeque;
use std::path::{Path, PathBuf};
use std::rc::Rc;
use std::time::Duration;

/// The answer to the next modal window.
enum Answer {
    /// The menu item of a source list.
    Menu(String),
    /// Text fields by their accessible name, then a button of a form or a
    /// question.
    Alert(Vec<(String, String)>, String),
    /// Back.
    Close,
}

struct Ui {
    mtm: MainThreadMarker,
    rows: Vec<Vec<String>>,
}

impl SourcesUi for Ui {
    fn browse(&mut self, browser: &SourceBrowser) -> Option<SourceSelection> {
        self.rows.push(browser.rows.clone());
        crate::sources_browser::show(self.mtm, browser)
    }
    fn form(&mut self, form: &FeatureForm) -> Option<FormValues> {
        crate::feature_form::show(self.mtm, form)
    }
    fn status(&mut self, _message: &str, _announce: bool) {}
    fn error(&mut self, message: &str) {
        panic!("{message}");
    }
    fn play(&mut self, _item: MediaItem) {}
    fn choose_file(&mut self, _title: &str) -> Option<PathBuf> {
        None
    }
    fn choose_folder(&mut self, _title: &str) -> Option<PathBuf> {
        None
    }
    fn copy(&mut self, _text: &str) -> bool {
        false
    }
    fn cue(&mut self, _started: bool) {}
    fn ask_yes_no(&mut self, message: &str) -> bool {
        crate::window::ask_yes_no(self.mtm, message, "Yes", "No")
    }
}

fn views<T: objc2::DowncastTarget>(view: &NSView, found: &mut Vec<Retained<T>>) {
    for child in view.subviews() {
        views(&child, found);
        if let Ok(child) = child.downcast::<T>() {
            found.push(child);
        }
    }
}

fn answer(app: &NSApplication, window: &NSWindow, answer: Answer) {
    match answer {
        Answer::Menu(label) => assert!(
            crate::sources_browser::choose_in(window, &label),
            "{label}: another window is open"
        ),
        Answer::Alert(texts, button) => {
            let content = window.contentView().expect("content");
            let mut fields = Vec::<Retained<NSTextField>>::new();
            views(&content, &mut fields);
            for (name, text) in texts {
                fields
                    .iter()
                    .find(|field| {
                        field.isEditable()
                            && field
                                .accessibilityLabel()
                                .is_some_and(|label| label.to_string() == name)
                    })
                    .unwrap_or_else(|| panic!("no field {name}"))
                    .setStringValue(&NSString::from_str(&text));
            }
            let mut buttons = Vec::<Retained<NSButton>>::new();
            views(&content, &mut buttons);
            let button = buttons
                .iter()
                .find(|found| found.title().to_string() == button)
                .unwrap_or_else(|| panic!("no button {button}"));
            // SAFETY: a button of the open alert on the main thread.
            unsafe { button.performClick(None) };
        }
        Answer::Close => app.stopModalWithCode(objc2_app_kit::NSModalResponseCancel),
    }
}

/// Every modal window with a menu of its own runs the commands of the menu.
///
/// # Panics
///
/// Panics when the target of a menu does not work while a window is modal.
pub fn menu_targets() {
    for class in [
        crate::sources_browser::Dialog::class(),
        crate::bookmarks::BookmarksDialog::class(),
        crate::comments::CommentsWindow::class(),
        crate::queue::QueueWindow::class(),
    ] {
        assert!(
            class.instance_method(sel!(worksWhenModal)).is_some(),
            "{class}"
        );
    }
}

/// Adds, refreshes and removes an IPTV source with the menu of the list, as
/// a user does, and checks what is saved in `folder`.
///
/// # Panics
///
/// Panics when a command of the menu does nothing.
pub fn iptv_sources(folder: &Path) {
    let mtm = MainThreadMarker::new().expect("the main thread");
    let app = NSApplication::sharedApplication(mtm);
    app.setActivationPolicy(NSApplicationActivationPolicy::Prohibited);

    let playlist = folder.join("list.m3u");
    std::fs::write(
        &playlist,
        "#EXTM3U\n#EXTINF:-1,One\nhttps://example.test/one\n",
    )
    .expect("a playlist");
    let saved = folder.join("iptv-sources.json");
    std::fs::write(
        &saved,
        r#"[{"id":"old","name":"Old","kind":"Playlist","address":"https://example.test/old.m3u"}]"#,
    )
    .expect("a saved source");
    let environment = SourcesEnvironment {
        directory: folder.to_owned(),
        download_directory: folder.to_owned(),
        ffmpeg: None,
        proxy: String::new(),
        shortcuts: std::collections::BTreeMap::new(),
        language: "en".into(),
    };
    let catalog = environment.catalog();
    let text = |key: &str| catalog.text(key).to_owned();
    let answers = Rc::new(RefCell::new(VecDeque::from([
        Answer::Menu(text("iptv_add_source")),
        Answer::Alert(
            vec![
                (text("iptv_source_name"), "New".to_owned()),
                (
                    text("iptv_source_address"),
                    playlist.to_string_lossy().into_owned(),
                ),
            ],
            text("save"),
        ),
        Answer::Menu(text("iptv_refresh")),
        Answer::Menu(text("iptv_remove_source")),
        Answer::Alert(Vec::new(), "Yes".to_owned()),
        Answer::Close,
    ])));

    let step = Rc::new(Cell::new(0));
    let timer = {
        let (answers, step, app) = (Rc::clone(&answers), Rc::clone(&step), app.clone());
        let answered = Cell::new(0);
        let tick = block2::RcBlock::new(move |_: std::ptr::NonNull<NSTimer>| {
            let Some(window) = app.modalWindow() else {
                return;
            };
            window.setAlphaValue(0.0);
            // One answer for each window.
            if answered.replace(window.windowNumber()) == window.windowNumber() {
                return;
            }
            let next = answers.borrow_mut().pop_front().expect("one more window");
            step.set(step.get() + 1);
            println!("window {}", step.get());
            answer(&app, &window, next);
        });
        // SAFETY: the timer runs and ends on the main thread.
        unsafe { NSTimer::timerWithTimeInterval_repeats_block(0.05, true, &tick) }
    };
    crate::window::run_in_modal_loops(&timer);
    std::thread::spawn(|| {
        std::thread::sleep(Duration::from_secs(10));
        eprintln!("FAILED: the last window got its answer and did nothing");
        std::process::exit(1);
    });

    let mut ui = Ui {
        mtm,
        rows: Vec::new(),
    };
    let mut controller = SourcesController::default();
    controller.action(&mut ui, &environment, "open_iptv");
    while controller.poll(&mut ui, &environment) {
        std::thread::sleep(Duration::from_millis(5));
    }
    timer.invalidate();
    assert!(answers.borrow().is_empty());
    assert_eq!(
        ui.rows,
        [
            vec!["Old"],
            vec!["Old", "New"],
            vec!["Old", "New"],
            vec!["Old"]
        ]
    );
    let saved = std::fs::read_to_string(&saved).expect("the saved sources");
    assert!(saved.contains("\"Old\"") && !saved.contains("\"New\""));
}
