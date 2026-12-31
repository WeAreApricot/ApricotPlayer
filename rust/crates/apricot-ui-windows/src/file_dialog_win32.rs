//! Native Windows media file picker.

#![allow(unsafe_code, unsafe_op_in_unsafe_fn)]

use std::{
    ffi::OsString,
    mem::size_of,
    os::windows::ffi::OsStringExt,
    path::{Path, PathBuf},
};

use windows::{
    Win32::UI::Controls::Dialogs::{
        CommDlgExtendedError, GetOpenFileNameW, GetSaveFileNameW, OFN_EXPLORER, OFN_FILEMUSTEXIST,
        OFN_NOCHANGEDIR, OFN_OVERWRITEPROMPT, OFN_PATHMUSTEXIST, OPENFILENAMEW,
    },
    core::{PCWSTR, PWSTR},
};

use windows::Win32::Foundation::HWND;

const FILE_BUFFER_UNITS: usize = 32_768;
const MEDIA_PATTERNS: &str = "*.3g2;*.3ga;*.3gp;*.aac;*.ac3;*.aif;*.aifc;*.aiff;*.alac;*.amr;*.ape;*.asf;*.au;*.avi;*.caf;*.divx;*.dts;*.flac;*.flv;*.m2ts;*.m2v;*.m4a;*.m4v;*.mka;*.mkv;*.mov;*.mp2;*.mp2v;*.mp3;*.mp4;*.mpe;*.mpeg;*.mpg;*.mpv;*.mts;*.mxf;*.oga;*.ogg;*.ogm;*.ogv;*.ogx;*.opus;*.ra;*.rm;*.rmvb;*.snd;*.ts;*.vob;*.wav;*.weba;*.webm;*.wma;*.wmv";

/// Shows the native picker and returns the selected media path.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn choose_media_file(
    owner: HWND,
    title: &str,
    label: &str,
    preview: apricot_shell::quick_preview::Preview,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: All pointers refer to mutable/local UTF-16 buffers that outlive
    // the synchronous dialog call. The result is copied before they are dropped.
    unsafe {
        // Keep the legacy picker available on systems without the Shell dialog.
        match preview_dialog(owner, title, label, preview) {
            Some(result) => result,
            None => choose_media_file_win32(owner, title),
        }
    }
}

use windows::{
    Win32::{
        Foundation::ERROR_CANCELLED,
        System::Com::{CLSCTX_INPROC_SERVER, CoCreateInstance, CoTaskMemFree},
        UI::{
            Shell::{
                Common::COMDLG_FILTERSPEC, FOS_FILEMUSTEXIST, FOS_FORCEFILESYSTEM, FOS_NOCHANGEDIR,
                FileOpenDialog, IFileDialogCustomize, IFileOpenDialog, IShellItem,
                SIGDN_FILESYSPATH,
            },
            WindowsAndMessaging::{KillTimer, SetTimer},
        },
    },
    core::{HRESULT, Interface},
};

const PREVIEW_ID: u32 = 2001;
struct Picker {
    dialog: IFileOpenDialog,
    custom: IFileDialogCustomize,
    preview: apricot_shell::quick_preview::Preview,
    timer: usize,
}

thread_local! {
    static PICKER: std::cell::RefCell<Option<Picker>> = const { std::cell::RefCell::new(None) };
}

unsafe fn file_path(item: &IShellItem) -> Option<PathBuf> {
    let path = item.GetDisplayName(SIGDN_FILESYSPATH).ok()?;
    let result = PathBuf::from(OsString::from_wide(path.as_wide()));
    CoTaskMemFree(Some(path.0.cast()));
    Some(result)
}

unsafe extern "system" fn poll_picker(_: HWND, _: u32, timer: usize, _: u32) {
    PICKER.with(|slot| {
        // A Shell extension may pump messages while obtaining the current selection.
        let Ok(mut guard) = slot.try_borrow_mut() else {
            return;
        };
        let Some(picker) = guard.as_mut().filter(|p| p.timer == timer) else {
            return;
        };
        let path = picker
            .custom
            .GetCheckButtonState(PREVIEW_ID)
            .ok()
            .filter(|value| value.as_bool())
            .and_then(|_| picker.dialog.GetCurrentSelection().ok())
            .and_then(|item| file_path(&item));
        picker.preview.select_file(path);
    });
}

unsafe fn preview_dialog(
    owner: HWND,
    title: &str,
    label: &str,
    preview: apricot_shell::quick_preview::Preview,
) -> Option<Result<Option<PathBuf>, String>> {
    let _com = crate::folder_dialog_win32::ComApartment::initialize()?;
    let dialog: IFileOpenDialog =
        CoCreateInstance(&FileOpenDialog, None, CLSCTX_INPROC_SERVER).ok()?;
    let custom: IFileDialogCustomize = dialog.cast().ok()?;
    dialog
        .SetOptions(
            dialog.GetOptions().ok()? | FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST | FOS_NOCHANGEDIR,
        )
        .ok()?;
    let title = wide(title);
    let label = wide(label);
    let patterns = wide(MEDIA_PATTERNS);
    dialog.SetTitle(PCWSTR(title.as_ptr())).ok()?;
    dialog
        .SetFileTypes(&[
            COMDLG_FILTERSPEC {
                pszName: windows::core::w!("Media files"),
                pszSpec: PCWSTR(patterns.as_ptr()),
            },
            COMDLG_FILTERSPEC {
                pszName: windows::core::w!("All files"),
                pszSpec: windows::core::w!("*.*"),
            },
        ])
        .ok()?;
    custom
        .AddCheckButton(PREVIEW_ID, PCWSTR(label.as_ptr()), false)
        .ok()?;
    if PICKER.with(|slot| slot.borrow().is_some()) {
        return None;
    }
    let timer = SetTimer(None, 0, 90, Some(poll_picker));
    if timer == 0 {
        return None;
    }
    PICKER.with(|slot| {
        slot.replace(Some(Picker {
            dialog: dialog.clone(),
            custom,
            preview,
            timer,
        }))
    });
    let result = dialog.Show(Some(owner));
    let _ = KillTimer(None, timer);
    PICKER.with(std::cell::RefCell::take);
    Some(match result {
        Ok(()) => dialog
            .GetResult()
            .ok()
            .and_then(|item| file_path(&item))
            .map(Some)
            .ok_or_else(|| "The selected file is unavailable".to_string()),
        Err(error) if error.code() == HRESULT::from_win32(ERROR_CANCELLED.0) => Ok(None),
        Err(error) => Err(error.to_string()),
    })
}

/// Shows the native OPML import picker.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn choose_opml_file(
    owner: HWND,
    title: &str,
    type_label: &str,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &format!("{type_label} (*.opml)\0*.opml\0All files (*.*)\0*.*\0\0"),
            "",
            None,
            "",
            false,
        )
    }
}

/// Python `choose_cookies_file` picker.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn choose_cookies_file(owner: HWND, title: &str) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            "cookies.txt (*.txt)\0*.txt\0All files (*.*)\0*.*\0\0",
            "",
            None,
            "",
            false,
        )
    }
}

/// Shows the native OPML export picker with overwrite confirmation.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn save_opml_file(
    owner: HWND,
    title: &str,
    type_label: &str,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &format!("{type_label} (*.opml)\0*.opml\0All files (*.*)\0*.*\0\0"),
            "apricot_feeds.opml",
            None,
            "opml",
            true,
        )
    }
}

/// Shows a native Save As dialog for one media download.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn save_download_file(
    owner: HWND,
    title: &str,
    initial_directory: &Path,
    default_file: &str,
    extension: &str,
    type_label: &str,
    all_files_label: &str,
) -> Result<Option<PathBuf>, String> {
    let extension = extension.trim().trim_start_matches('.');
    if extension.is_empty() || !extension.bytes().all(|byte| byte.is_ascii_alphanumeric()) {
        return Err("download extension is invalid".to_owned());
    }
    let filter =
        format!("{type_label} (*.{extension})\0*.{extension}\0{all_files_label} (*.*)\0*.*\0\0");
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &filter,
            default_file,
            Some(initial_directory),
            extension,
            true,
        )
    }
}

/// Python `import_equalizer_profile_dialog` file picker.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn choose_json_file(
    owner: HWND,
    title: &str,
    type_label: &str,
    all_files_label: &str,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &json_filter(type_label, all_files_label),
            "",
            None,
            "json",
            false,
        )
    }
}

/// Python `export_equalizer_profile_dialog` file picker.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn save_json_file(
    owner: HWND,
    title: &str,
    default_file: &str,
    type_label: &str,
    all_files_label: &str,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &json_filter(type_label, all_files_label),
            default_file,
            None,
            "json",
            true,
        )
    }
}

/// An open picker with Python wildcard filters given as (label, patterns).
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn choose_file_with_filters(
    owner: HWND,
    title: &str,
    filters: &[(String, String)],
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe { choose_file_win32(owner, title, &filter_text(filters), "", None, "", false) }
}

/// A Save As picker with overwrite confirmation and Python wildcard filters.
///
/// # Errors
///
/// Returns a diagnostic string if the Windows common dialog reports a failure.
pub fn save_file_with_filters(
    owner: HWND,
    title: &str,
    filters: &[(String, String)],
    initial_directory: &Path,
    default_file: &str,
    default_extension: &str,
) -> Result<Option<PathBuf>, String> {
    // SAFETY: The synchronous dialog only borrows the owned UTF-16 buffers.
    unsafe {
        choose_file_win32(
            owner,
            title,
            &filter_text(filters),
            default_file,
            Some(initial_directory),
            default_extension,
            true,
        )
    }
}

fn filter_text(filters: &[(String, String)]) -> String {
    let mut text = filters
        .iter()
        .fold(String::new(), |mut text, (label, patterns)| {
            use std::fmt::Write as _;
            let _ = write!(text, "{label}\0{patterns}\0");
            text
        });
    text.push('\0');
    text
}

fn json_filter(type_label: &str, all_files_label: &str) -> String {
    format!("{type_label} (*.json)\0*.json\0{all_files_label} (*.*)\0*.*\0\0")
}

unsafe fn choose_media_file_win32(owner: HWND, title: &str) -> Result<Option<PathBuf>, String> {
    let mut file = vec![0_u16; FILE_BUFFER_UNITS];
    let title = wide(title);
    let filter = media_filter();
    let mut dialog = OPENFILENAMEW {
        lStructSize: u32::try_from(size_of::<OPENFILENAMEW>())
            .expect("OPENFILENAMEW size fits in u32"),
        hwndOwner: owner,
        lpstrFilter: PCWSTR(filter.as_ptr()),
        lpstrFile: PWSTR(file.as_mut_ptr()),
        nMaxFile: u32::try_from(file.len()).expect("file buffer size fits in u32"),
        lpstrTitle: PCWSTR(title.as_ptr()),
        Flags: OFN_EXPLORER | OFN_FILEMUSTEXIST | OFN_PATHMUSTEXIST | OFN_NOCHANGEDIR,
        ..Default::default()
    };
    if GetOpenFileNameW(&raw mut dialog).as_bool() {
        let length = file
            .iter()
            .position(|unit| *unit == 0)
            .unwrap_or(file.len());
        return Ok(Some(PathBuf::from(OsString::from_wide(&file[..length]))));
    }
    let error = CommDlgExtendedError();
    if error.0 == 0 {
        Ok(None)
    } else {
        Err(format!("Windows file dialog failed with code {}", error.0))
    }
}

unsafe fn choose_file_win32(
    owner: HWND,
    title: &str,
    filter: &str,
    default_file: &str,
    initial_directory: Option<&Path>,
    default_extension: &str,
    save: bool,
) -> Result<Option<PathBuf>, String> {
    let mut file = vec![0_u16; FILE_BUFFER_UNITS];
    let default = default_file.encode_utf16().collect::<Vec<_>>();
    file[..default.len()].copy_from_slice(&default);
    let title = wide(title);
    let filter = filter.encode_utf16().collect::<Vec<_>>();
    let initial_directory = initial_directory.map(|path| wide(&path.to_string_lossy()));
    let extension = wide(default_extension);
    let flags = OFN_EXPLORER
        | OFN_PATHMUSTEXIST
        | OFN_NOCHANGEDIR
        | if save {
            OFN_OVERWRITEPROMPT
        } else {
            OFN_FILEMUSTEXIST
        };
    let mut dialog = OPENFILENAMEW {
        lStructSize: u32::try_from(size_of::<OPENFILENAMEW>())
            .expect("OPENFILENAMEW size fits in u32"),
        hwndOwner: owner,
        lpstrFilter: PCWSTR(filter.as_ptr()),
        lpstrInitialDir: initial_directory
            .as_ref()
            .map_or(PCWSTR::null(), |value| PCWSTR(value.as_ptr())),
        lpstrFile: PWSTR(file.as_mut_ptr()),
        nMaxFile: u32::try_from(file.len()).expect("file buffer size fits in u32"),
        lpstrTitle: PCWSTR(title.as_ptr()),
        lpstrDefExt: PCWSTR(extension.as_ptr()),
        Flags: flags,
        ..Default::default()
    };
    let accepted = if save {
        GetSaveFileNameW(&raw mut dialog)
    } else {
        GetOpenFileNameW(&raw mut dialog)
    };
    if accepted.as_bool() {
        let length = file
            .iter()
            .position(|unit| *unit == 0)
            .unwrap_or(file.len());
        return Ok(Some(PathBuf::from(OsString::from_wide(&file[..length]))));
    }
    let error = CommDlgExtendedError();
    if error.0 == 0 {
        Ok(None)
    } else {
        Err(format!("Windows file dialog failed with code {}", error.0))
    }
}

fn media_filter() -> Vec<u16> {
    format!("Media files ({MEDIA_PATTERNS})\0{MEDIA_PATTERNS}\0All files (*.*)\0*.*\0\0")
        .encode_utf16()
        .collect()
}

fn wide(value: &str) -> Vec<u16> {
    value.encode_utf16().chain(std::iter::once(0)).collect()
}

#[cfg(test)]
mod tests {
    use std::path::Path;

    use windows::Win32::Foundation::HWND;

    use super::{media_filter, save_download_file};

    #[test]
    fn media_filter_is_double_null_terminated_and_includes_audio_and_video() {
        let filter = media_filter();
        assert_eq!(filter.last(), Some(&0));
        assert_eq!(filter.get(filter.len() - 2), Some(&0));
        let text = String::from_utf16_lossy(&filter);
        assert!(text.contains("*.mp3"));
        assert!(text.contains("*.mkv"));
        assert!(text.contains("*.*"));
    }

    #[test]
    fn download_extension_must_be_a_plain_file_suffix() {
        let result = save_download_file(
            HWND::default(),
            "Save",
            Path::new(r"C:\Downloads"),
            "track.mp3",
            "../mp3",
            "MP3",
            "All files",
        );
        assert_eq!(result, Err("download extension is invalid".to_owned()));
    }
}
