//! Google Drive as the engine sees it on iPhone. Swift owns the network: it
//! downloads before the job and uploads after it. In between, this repository
//! answers from what was downloaded and keeps what has to be uploaded, so a
//! job never waits for the network and an interrupted one changes nothing.
use crate::Error;
use serde::{Deserialize, Serialize};
use std::{cell::RefCell, fs, path::PathBuf};
use zeroize::Zeroizing;

#[derive(Deserialize, Clone)]
pub struct File {
    pub id: String,
    pub name: String,
    pub created_time: String,
    pub size: Option<String>,
}
pub struct Revision {
    pub id: String,
    pub etag: String,
    pub bytes: Vec<u8>,
    pub superseded: Vec<String>,
}
/// The same calls as in apricot-sync's `drive.rs`. The engine and its tests
/// stop compiling when they differ.
pub trait Repository {
    /// # Errors
    /// Fails when the downloaded file cannot be read.
    fn read(&self) -> Result<Option<Revision>, Error>;
    /// # Errors
    /// Fails when the file for the upload cannot be written.
    fn publish(&self, revision: Option<&Revision>, data: Vec<u8>) -> Result<String, Error>;
    /// # Errors
    /// Never on iPhone.
    fn backups(&self) -> Result<Vec<File>, Error>;
    /// # Errors
    /// Fails when the file for the upload cannot be written.
    fn save_copy(&self, name: &str, data: Vec<u8>) -> Result<(), Error>;
    /// # Errors
    /// Always on iPhone: it does not restore backups from Google Drive.
    fn read_copy(&self, id: &str) -> Result<Vec<u8>, Error>;
    /// # Errors
    /// Never on iPhone.
    fn trash_copy(&self, id: &str) -> Result<(), Error>;
    /// # Errors
    /// Always on iPhone: it does not delete the synced data.
    fn reset(&self) -> Result<(), Error>;
}

/// The state file as Swift downloaded it.
#[derive(Deserialize)]
pub struct Remote {
    pub id: String,
    pub superseded: Vec<String>,
    pub file: PathBuf,
}
#[derive(Serialize)]
pub struct Copy {
    pub name: String,
    pub file: PathBuf,
}
/// One job's traffic. Files travel through `outbox`.
#[derive(Default)]
pub struct Exchange {
    pub remote: Option<Remote>,
    pub backups: Vec<File>,
    pub outbox: PathBuf,
    pub published: Option<PathBuf>,
    pub copies: Vec<Copy>,
    pub trash: Vec<String>,
}
thread_local! {
    static EXCHANGE: RefCell<Exchange> = RefCell::default();
}
pub fn begin(exchange: Exchange) {
    EXCHANGE.set(exchange);
}
pub fn end() -> Exchange {
    EXCHANGE.take()
}

/// The id of a state file that does not exist yet. Swift replaces it.
pub const NEW: &str = "new";

pub struct Drive;
impl Drive {
    /// # Errors
    /// Never.
    pub fn new(_: Zeroizing<String>) -> Result<Self, Error> {
        Ok(Self)
    }
}
impl Repository for Drive {
    fn read(&self) -> Result<Option<Revision>, Error> {
        EXCHANGE.with_borrow(|all| {
            let Some(remote) = &all.remote else {
                return Ok(None);
            };
            Ok(Some(Revision {
                id: remote.id.clone(),
                etag: String::new(),
                bytes: fs::read(&remote.file)?,
                superseded: remote.superseded.clone(),
            }))
        })
    }
    fn publish(&self, revision: Option<&Revision>, data: Vec<u8>) -> Result<String, Error> {
        EXCHANGE.with_borrow_mut(|all| {
            let file = all.outbox.join("state.bin");
            fs::write(&file, data)?;
            all.published = Some(file);
            Ok(revision.map_or_else(|| NEW.to_owned(), |old| old.id.clone()))
        })
    }
    fn backups(&self) -> Result<Vec<File>, Error> {
        Ok(EXCHANGE.with_borrow(|all| all.backups.clone()))
    }
    fn save_copy(&self, name: &str, data: Vec<u8>) -> Result<(), Error> {
        EXCHANGE.with_borrow_mut(|all| {
            let number = all.copies.len();
            let file = all.outbox.join(format!("copy-{number}.bin"));
            let size = Some(data.len().to_string());
            fs::write(&file, data)?;
            all.copies.push(Copy {
                name: name.to_owned(),
                file,
            });
            // The engine keeps the newest copies, so it has to see this one.
            all.backups.push(File {
                id: format!("{NEW}-{number}"),
                name: name.to_owned(),
                created_time: chrono::Utc::now().to_rfc3339(),
                size,
            });
            Ok(())
        })
    }
    fn read_copy(&self, _: &str) -> Result<Vec<u8>, Error> {
        Err(Error::Forbidden)
    }
    fn trash_copy(&self, id: &str) -> Result<(), Error> {
        EXCHANGE.with_borrow_mut(|all| all.trash.push(id.to_owned()));
        Ok(())
    }
    fn reset(&self) -> Result<(), Error> {
        Err(Error::Forbidden)
    }
}
