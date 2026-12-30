//! What the shared files take from apricot-platform, for iPhone.

/// Secrets of one call. Swift keeps them in the Keychain and lends them for
/// the length of a request; the saved state only holds their names.
pub mod audiovault_credentials {
    use std::{cell::RefCell, collections::BTreeMap};
    use zeroize::Zeroizing;

    pub type Secrets = BTreeMap<String, Zeroizing<String>>;
    thread_local! {
        static SECRETS: RefCell<Secrets> = const { RefCell::new(BTreeMap::new()) };
    }
    pub fn lend(secrets: Secrets) {
        SECRETS.set(secrets);
    }
    pub fn take() -> Secrets {
        SECRETS.take()
    }
    /// # Errors
    /// Fails for data that is not text.
    pub fn protect_data(data: &[u8], _: &[u8], _: &str) -> Result<String, String> {
        // The engine also protects the token, which iPhone does not give it.
        if data.is_empty() {
            return Ok(String::new());
        }
        let text = std::str::from_utf8(data).map_err(|error| error.to_string())?;
        let name = format!("{:032x}", rand::random::<u128>());
        SECRETS.with_borrow_mut(|all| all.insert(name.clone(), Zeroizing::new(text.to_owned())));
        Ok(name)
    }
    #[must_use]
    pub fn unprotect_data(value: &str, _: &[u8]) -> Option<Vec<u8>> {
        if value.is_empty() {
            return Some(Vec::new());
        }
        SECRETS.with_borrow(|all| all.get(value).map(|text| text.as_bytes().to_vec()))
    }
    pub fn forget_protected(value: &str) {
        SECRETS.with_borrow_mut(|all| all.remove(value));
    }
}
pub mod shell {
    /// # Errors
    /// Always: the app opens the sign-in itself.
    pub fn open_sign_in(_: &str) -> Result<(), String> {
        Err("sign-in belongs to the app".to_owned())
    }
}
/// The phone never syncs stations, see `SUPPORTED` in `sync.rs`, so only the
/// shape of these files is checked.
pub mod radio {
    pub type RadioLibrary = serde_json::Map<String, serde_json::Value>;
}
pub mod iptv {
    pub type IptvSource = serde_json::Map<String, serde_json::Value>;
}
