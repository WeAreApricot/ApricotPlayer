//! Saved data that is read while the window opens.

use std::{
    ops::{Deref, DerefMut},
    sync::{Mutex, OnceLock, PoisonError},
    thread::{self, JoinHandle},
};

/// A value another thread loads. The first use waits until it is complete,
/// so no reader ever sees a partly loaded list and no save can replace a
/// file that was not read yet.
#[derive(Debug)]
pub struct BackgroundLoad<T> {
    value: OnceLock<T>,
    loader: Mutex<Option<JoinHandle<T>>>,
}

impl<T: Send + 'static> BackgroundLoad<T> {
    pub fn start(load: impl FnOnce() -> T + Send + 'static) -> Self {
        Self {
            value: OnceLock::new(),
            loader: Mutex::new(Some(thread::spawn(load))),
        }
    }
}

impl<T> From<T> for BackgroundLoad<T> {
    fn from(value: T) -> Self {
        Self {
            value: OnceLock::from(value),
            loader: Mutex::new(None),
        }
    }
}

impl<T: Default> Default for BackgroundLoad<T> {
    fn default() -> Self {
        T::default().into()
    }
}

impl<T> Deref for BackgroundLoad<T> {
    type Target = T;

    fn deref(&self) -> &T {
        self.value.get_or_init(|| {
            let loader = self
                .loader
                .lock()
                .unwrap_or_else(PoisonError::into_inner)
                .take()
                .expect("a value without a loader is already set");
            loader
                .join()
                .unwrap_or_else(|panic| std::panic::resume_unwind(panic))
        })
    }
}

impl<T> DerefMut for BackgroundLoad<T> {
    fn deref_mut(&mut self) -> &mut T {
        let _: &T = self;
        self.value.get_mut().expect("loaded above")
    }
}

#[cfg(test)]
mod tests {
    use super::BackgroundLoad;

    #[test]
    fn the_first_use_waits_for_the_whole_value() {
        let slow = || {
            std::thread::sleep(std::time::Duration::from_millis(50));
            vec![1, 2, 3]
        };
        assert_eq!(*BackgroundLoad::start(slow), [1, 2, 3]);
        let mut changed = BackgroundLoad::start(slow);
        changed.push(4);
        assert_eq!(*changed, [1, 2, 3, 4]);
    }
}
