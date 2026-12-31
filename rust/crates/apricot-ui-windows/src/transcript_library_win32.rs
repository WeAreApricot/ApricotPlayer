//! Native prompts for the shared transcript library.
use super::{
    HWND, PathBuf, ask_yes_no, resume_deferred_window_work, set_status, show_error_message,
    start_media_item_at, state, state_mut,
};
use apricot_shell::transcript_library::{Dialogs, Environment};

struct Native(HWND);

impl Dialogs for Native {
    fn choose(&mut self, d: &apricot_shell::ChoiceDialog) -> Option<usize> {
        crate::playlist_dialog_win32::choose_with_initial(
            self.0, &d.title, &d.prompt, &d.choices, d.initial, &d.ok, &d.cancel,
        )
        .ok()
        .flatten()
    }
    fn form(&mut self, f: &apricot_shell::FeatureForm) -> Option<apricot_shell::FormValues> {
        crate::feature_form_win32::show(self.0, f)
    }
    fn folder(&mut self, t: &str) -> Option<PathBuf> {
        crate::folder_dialog_win32::choose_media_folder(self.0, t)
    }
    fn file(&mut self, t: &str) -> Option<PathBuf> {
        let patterns = apricot_platform::MEDIA_EXTENSIONS
            .iter()
            .map(|ext| format!("*.{ext}"))
            .collect::<Vec<_>>()
            .join(";");
        crate::file_dialog_win32::choose_file_with_filters(self.0, t, &[(t.to_owned(), patterns)])
            .ok()
            .flatten()
    }
    fn confirm(&mut self, m: &str) -> bool {
        unsafe { ask_yes_no(self.0, m) }
    }
    fn status(&mut self, t: &str) {
        unsafe {
            if let Some(s) = state(self.0) {
                set_status(s, t, true);
            }
        }
    }
    fn error(&mut self, t: &str) {
        unsafe {
            show_error_message(self.0, t);
        }
    }
}

pub(super) unsafe fn show_transcript_library(window: HWND) {
    let Some(s) = state_mut(window) else {
        return;
    };
    let Some(mut library) = s.transcript_library.take() else {
        return;
    };
    let modal = std::mem::replace(&mut s.modal_open, true);
    let env = Environment::new(&s.application);
    let result = library.open(env, &mut Native(window));
    let Some(s) = state_mut(window) else {
        return;
    };
    s.transcript_library = Some(library);
    s.modal_open = modal;
    if let Some((item, seconds)) = result {
        start_media_item_at(window, item, seconds);
    }
    if !modal {
        resume_deferred_window_work(window);
    }
}

pub(super) unsafe fn tick(window: HWND) {
    let Some(s) = state_mut(window) else {
        return;
    };
    if s.modal_open || s.settings_open {
        return;
    }
    if let Some(library) = s.transcript_library.as_mut()
        && library.running()
        && let Some(message) = library.poll(&apricot_app::embedded_catalog(
            &s.application.settings().language,
        ))
    {
        set_status(s, &message, true);
    }
}
