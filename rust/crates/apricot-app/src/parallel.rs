//! Independent requests on a few threads at once.

use std::sync::{
    Mutex,
    atomic::{AtomicUsize, Ordering},
};

/// Runs `work` for every item on up to `workers` threads (at most 16) and
/// returns the results in the order of the items.
pub fn map_in_order<T: Sync, R: Send>(
    items: &[T],
    workers: usize,
    work: impl Fn(&T) -> R + Sync,
) -> Vec<R> {
    let next = AtomicUsize::new(0);
    let results = Mutex::new(Vec::with_capacity(items.len()));
    std::thread::scope(|scope| {
        for _ in 0..workers.clamp(1, 16).min(items.len()) {
            scope.spawn(|| {
                while let Some((index, item)) = {
                    let index = next.fetch_add(1, Ordering::Relaxed);
                    items.get(index).map(|item| (index, item))
                } {
                    let result = work(item);
                    if let Ok(mut results) = results.lock() {
                        results.push((index, result));
                    }
                }
            });
        }
    });
    let mut results = results.into_inner().unwrap_or_default();
    results.sort_by_key(|(index, _)| *index);
    results.into_iter().map(|(_, result)| result).collect()
}

#[cfg(test)]
mod tests {
    use super::map_in_order;
    use std::time::Duration;

    #[test]
    fn slow_items_keep_their_place() {
        let items = [40, 1, 20, 0, 10];
        let results = map_in_order(&items, 3, |delay| {
            std::thread::sleep(Duration::from_millis(*delay));
            *delay
        });
        assert_eq!(results, items);
        assert!(map_in_order(&[] as &[u8], 3, |item| *item).is_empty());
    }
}
