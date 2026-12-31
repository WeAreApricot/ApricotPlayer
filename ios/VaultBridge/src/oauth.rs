//! Sign-in belongs to Swift on iPhone. The engine only finds these names.
use std::sync::atomic::AtomicBool;
use zeroize::Zeroizing;

#[derive(thiserror::Error, Debug, PartialEq, Eq)]
pub enum Error {
    #[error("sign-in belongs to the app")]
    Unavailable,
}
pub struct Login(String);
pub struct Tokens {
    pub access: Zeroizing<String>,
    pub refresh: Zeroizing<String>,
}
impl Login {
    /// # Errors
    /// Always: the app signs in before it starts a job.
    pub fn start() -> Result<Self, Error> {
        Err(Error::Unavailable)
    }
    pub fn url(&self) -> &String {
        &self.0
    }
    /// # Errors
    /// Always, see [`Login::start`].
    pub fn finish(self, _: &AtomicBool, _: &str) -> Result<Tokens, Error> {
        Err(Error::Unavailable)
    }
}
/// The state on iPhone holds no token, so there is nothing to refresh.
///
/// # Errors
/// Never.
pub fn refresh(_: &str) -> Result<Tokens, Error> {
    Ok(Tokens {
        access: Zeroizing::default(),
        refresh: Zeroizing::default(),
    })
}
