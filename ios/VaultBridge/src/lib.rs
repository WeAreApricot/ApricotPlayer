//! Opens password-protected `.apricot` backups and runs Google Drive sync on
//! iPhone. The cryptography, the merge rules and the sync engine are the
//! desktop's own files, compiled from their place in the repository. This
//! crate only carries bytes over the C interface in `include/apricot_vault.h`
//! and stands in for what the desktop files expect from their platform.
use std::{ptr, slice};
use zeroize::{Zeroize, Zeroizing};

#[path = "../../../rust/crates/apricot-sync/src/engine.rs"]
pub mod engine;
#[path = "../../../rust/crates/apricot-sync/src/merge.rs"]
pub mod merge;
#[path = "../../../rust/crates/apricot-sync/src/policy.rs"]
pub mod policy;
#[path = "../../../rust/crates/apricot-sync/src/profile.rs"]
pub mod profile;
#[path = "../../../rust/crates/apricot-sync/src/vault.rs"]
pub mod vault;

pub mod drive;
mod error;
pub mod oauth;
pub mod platform;
mod sync;

pub use error::Error;
// The desktop files name these through the crate `apricot_platform`.
extern crate self as apricot_platform;
pub use platform::{audiovault_credentials, iptv, radio, shell};

/// The object name of backups, as in `engine.rs` of apricot-sync.
const BACKUP: &str = "backup";

#[repr(i32)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Status {
    Ok = 0,
    /// Neither the password nor the recovery key opens the header.
    Locked = 1,
    /// The header or the data is not a valid backup.
    Damaged = 2,
}

/// Follows `decode_backup` in `engine.rs`: the secret is a recovery key or
/// else a password. Once it opened the header, a failure is damaged data.
fn open(header: &[u8], data: &[u8], secret: &str) -> Result<Zeroizing<Vec<u8>>, Status> {
    let header: vault::Header = serde_json::from_slice(header).map_err(|_| Status::Damaged)?;
    let vault = header
        .recover(secret)
        .or_else(|_| header.unlock(secret))
        .map_err(|error| match error {
            vault::Error::Format => Status::Damaged,
            vault::Error::Locked | vault::Error::Empty => Status::Locked,
        })?;
    vault.decrypt(BACKUP, data).map_err(|_| Status::Damaged)
}

/// # Safety
/// `bytes` must be null or point to `count` readable bytes that stay
/// unchanged for `'a`.
unsafe fn view<'a>(bytes: *const u8, count: usize) -> &'a [u8] {
    if bytes.is_null() {
        &[]
    } else {
        // SAFETY: promised by the caller.
        unsafe { slice::from_raw_parts(bytes, count) }
    }
}

/// Decrypts one backup. On success the caller owns `plain` and returns it to
/// `apricot_vault_free`. Otherwise `plain` is null.
///
/// # Safety
/// Each input must be null or point to as many readable bytes as its count
/// says. `plain` and `plain_count` must be valid for writing.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn apricot_vault_open(
    header: *const u8,
    header_count: usize,
    data: *const u8,
    data_count: usize,
    secret: *const u8,
    secret_count: usize,
    plain: *mut *mut u8,
    plain_count: *mut usize,
) -> i32 {
    // SAFETY: promised by the caller.
    let (header, data, secret) = unsafe {
        plain.write(ptr::null_mut());
        plain_count.write(0);
        (
            view(header, header_count),
            view(data, data_count),
            view(secret, secret_count),
        )
    };
    let Ok(secret) = str::from_utf8(secret) else {
        return Status::Locked as i32;
    };
    match open(header, data, secret) {
        Ok(bytes) => {
            // An exact copy: shrinking the vector could leave its old
            // allocation behind without erasing it.
            let owned: Box<[u8]> = Box::from(bytes.as_slice());
            // SAFETY: promised by the caller.
            unsafe {
                plain_count.write(owned.len());
                plain.write(Box::into_raw(owned).cast());
            }
            Status::Ok as i32
        }
        Err(status) => status as i32,
    }
}

/// Runs one sync request, see `sync.rs`. The answer is JSON that the caller
/// owns and returns to `apricot_vault_free`, because it can hold secrets.
///
/// # Safety
/// `request` must be null or point to `request_count` readable bytes.
/// `answer` and `answer_count` must be valid for writing.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn apricot_sync(
    request: *const u8,
    request_count: usize,
    answer: *mut *mut u8,
    answer_count: *mut usize,
) {
    // SAFETY: promised by the caller.
    let request = unsafe { view(request, request_count) };
    let owned = sync::answer(request).into_boxed_slice();
    // SAFETY: promised by the caller.
    unsafe {
        answer_count.write(owned.len());
        answer.write(Box::into_raw(owned).cast());
    }
}

/// Erases and frees the result of `apricot_vault_open` or `apricot_sync`.
///
/// # Safety
/// `plain` must be null or come from one of them with the same count, and
/// must not be used afterwards.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn apricot_vault_free(plain: *mut u8, count: usize) {
    if !plain.is_null() {
        // SAFETY: promised by the caller.
        let mut owned = unsafe { Box::from_raw(ptr::slice_from_raw_parts_mut(plain, count)) };
        owned.zeroize();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const PASSWORD: &str = "synthetic test passphrase č";
    const PLAIN: &[u8] = br#"{"data":{},"devices":{},"revoked":[]}"#;

    fn call(header: &[u8], data: &[u8], secret: &[u8]) -> (i32, Option<Vec<u8>>) {
        let (mut plain, mut count) = (ptr::null_mut(), 0);
        // SAFETY: the slices and both results outlive the call, and the
        // result is copied before it is freed once.
        unsafe {
            let status = apricot_vault_open(
                header.as_ptr(),
                header.len(),
                data.as_ptr(),
                data.len(),
                secret.as_ptr(),
                secret.len(),
                &raw mut plain,
                &raw mut count,
            );
            let copy = (!plain.is_null()).then(|| slice::from_raw_parts(plain, count).to_vec());
            apricot_vault_free(plain, count);
            (status, copy)
        }
    }

    #[test]
    fn desktop_backup_opens_with_either_secret_only() {
        let (vault, code) = vault::Vault::create(PASSWORD).unwrap();
        let header = serde_json::to_vec(vault.header()).unwrap();
        let data = vault.encrypt(BACKUP, PLAIN).unwrap();
        let spaced = format!(" {}\n", code.as_str());
        for secret in [PASSWORD, code.as_str(), &spaced] {
            assert_eq!(
                call(&header, &data, secret.as_bytes()),
                (0, Some(PLAIN.to_vec()))
            );
        }
        for secret in [&b""[..], b"wrong", b"\xff"] {
            assert_eq!(call(&header, &data, secret), (Status::Locked as i32, None));
        }

        let damaged = (Status::Damaged as i32, None);
        let mut changed = data.clone();
        changed[30] ^= 1;
        let foreign = vault.encrypt("sync", PLAIN).unwrap();
        for bytes in [&changed[..], &data[..12], &foreign, b""] {
            assert_eq!(call(&header, bytes, code.as_bytes()), damaged);
        }
        assert_eq!(call(b"{}", &data, code.as_bytes()), damaged);
    }
}
