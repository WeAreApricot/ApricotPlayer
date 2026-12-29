//! The menus of the modal windows on the Mac, in real AppKit windows.

fn main() {
    #[cfg(all(target_os = "macos", debug_assertions))]
    {
        apricot_ui_macos::modal_check::menu_targets();
        let folder = tempfile::tempdir().expect("a temporary folder");
        apricot_ui_macos::modal_check::iptv_sources(folder.path());
        println!("IPTV sources were added, refreshed and removed from the menu");
    }
}
