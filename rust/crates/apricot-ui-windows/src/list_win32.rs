//! Filling the native list boxes.

#![allow(unsafe_code, unsafe_op_in_unsafe_fn)]

use windows::Win32::{
    Foundation::{HWND, LPARAM, WPARAM},
    Graphics::Gdi::InvalidateRect,
    UI::WindowsAndMessaging::{LB_ADDSTRING, LB_INITSTORAGE, SendMessageW, WM_SETREDRAW},
};

/// Text space reserved per row, so a long list is not copied while it grows.
const RESERVED_ROW_BYTES: usize = 120;

/// Adds the rows and draws the list once at the end. A visible list box
/// otherwise draws itself again after every row, which takes most of the time
/// a list needs to open. Screen readers get the same events either way; the
/// caller selects a row afterwards, when the list draws again.
pub(crate) unsafe fn add_rows<T: AsRef<str>>(list: HWND, rows: impl IntoIterator<Item = T>) {
    let rows = rows.into_iter();
    let expected = rows.size_hint().0;
    SendMessageW(list, WM_SETREDRAW, Some(WPARAM(0)), None);
    if expected > 0 {
        let bytes = isize::try_from(expected.saturating_mul(RESERVED_ROW_BYTES)).unwrap_or(0);
        SendMessageW(
            list,
            LB_INITSTORAGE,
            Some(WPARAM(expected)),
            Some(LPARAM(bytes)),
        );
    }
    let mut text = Vec::new();
    for row in rows {
        text.clear();
        text.extend(row.as_ref().encode_utf16());
        text.push(0);
        SendMessageW(
            list,
            LB_ADDSTRING,
            None,
            Some(LPARAM(text.as_ptr() as isize)),
        );
    }
    SendMessageW(list, WM_SETREDRAW, Some(WPARAM(1)), None);
    let _ = InvalidateRect(Some(list), None, true);
}
