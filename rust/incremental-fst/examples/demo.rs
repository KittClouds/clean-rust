//! End-to-end demonstration of the incremental FST set and map.
//!
//! Run with:
//!
//! ```text
//! cargo run --release --example demo
//! ```
//!
//! It builds a set and a map through the public API, keeps a `BTreeSet`/`BTreeMap`
//! model alongside, folds the mutation buffers in, writes the persisted FST bytes to a
//! temporary file, re-opens them through mmap, and checks every stage against the model.

use std::collections::{BTreeMap, BTreeSet};
use std::time::Instant;

use incremental_fst::{FstChangeType, FstConfigOptions, IncrementalFstMap, IncrementalFstSet};

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let temp_path =
        std::env::temp_dir().join(format!("incremental-fst-demo-{}.fst", std::process::id()));
    set_demo(&temp_path)?;
    map_demo()?;
    std::fs::remove_file(&temp_path).ok();
    Ok(())
}

fn set_demo(path: &std::path::Path) -> Result<(), Box<dyn std::error::Error>> {
    const KEYS: u32 = 50_000;

    let options = FstConfigOptions::new()
        .with_rebuild_adds_count(4_096)
        .with_rebuild_dels_ratio(0.25);
    let set = IncrementalFstSet::new(Some(options))?;
    let mut model = BTreeSet::new();

    let started = Instant::now();
    let mut rebuilds = 0;
    let mut buffered = 0;
    for i in 0..KEYS {
        let key = format!("user:{i:06}").into_bytes();
        match set.insert(key.clone())?.change_type {
            FstChangeType::FstRebuilt => rebuilds += 1,
            FstChangeType::BuffersModified => buffered += 1,
            _ => {}
        }
        model.insert(key);
    }
    let elapsed = started.elapsed();

    println!(
        "set: inserted {KEYS} keys in {:?} ({rebuilds} rebuilds, {buffered} buffered writes)",
        elapsed
    );

    // Remove every third key; deletes become tombstones until the ratio threshold fires.
    let mut removed = 0;
    for i in (0..KEYS).step_by(3) {
        let key = format!("user:{i:06}").into_bytes();
        set.remove(&key)?;
        model.remove(&key);
        removed += 1;
    }
    println!(
        "set: removed {removed} keys, live={}, persisted={}B, pending buffer entries={}",
        set.len()?,
        set.persisted_fst_as_bytes().len(),
        set.buffers_snapshot().buffer().len_raw()
    );

    assert_eq!(
        set.stream()?.collect::<Vec<_>>(),
        model.iter().cloned().collect::<Vec<_>>()
    );

    // Fold everything in, write the FST, and map it back from the file.
    set.force_rebuild()?;
    std::fs::write(path, set.persisted_fst_as_bytes())?;
    // SAFETY: nothing modifies `path` while `reloaded` is alive in this demo.
    let reloaded = unsafe { IncrementalFstSet::from_persisted_mmap(path, None) }?;
    assert_eq!(reloaded.len()?, model.len());
    assert_eq!(
        reloaded.stream()?.collect::<Vec<_>>(),
        model.iter().cloned().collect::<Vec<_>>()
    );
    println!(
        "set: force_rebuild + mmap reload verified ({} keys, {} rebuilds total)",
        model.len(),
        set.get_metrics()?.num_rebuilds
    );

    Ok(())
}

fn map_demo() -> Result<(), Box<dyn std::error::Error>> {
    const KEYS: u32 = 20_000;

    let options = FstConfigOptions::new()
        .with_rebuild_adds_count(1_024)
        .with_rebuild_dels_ratio(0.5);
    let map = IncrementalFstMap::new(Some(options))?;
    let mut model = BTreeMap::new();

    let started = Instant::now();
    for i in 0..KEYS {
        let key = format!("doc:{i:05}").into_bytes();
        let value = u64::from(i) * 10;
        map.insert(key.clone(), value)?;
        model.insert(key, value);
    }
    // Overwrite and delete a slice of the entries.
    for i in (0..KEYS).step_by(5) {
        let key = format!("doc:{i:05}").into_bytes();
        if i % 10 == 0 {
            map.remove(&key)?;
            model.remove(&key);
        } else {
            map.insert(key.clone(), u64::from(i) * 10 + 1)?;
            model.insert(key, u64::from(i) * 10 + 1);
        }
    }
    let elapsed = started.elapsed();

    let streamed: Vec<(Vec<u8>, u64)> = map.stream()?.collect();
    let expected: Vec<(Vec<u8>, u64)> = model.iter().map(|(k, v)| (k.clone(), *v)).collect();
    assert_eq!(streamed, expected);

    map.force_rebuild()?;
    let restored = IncrementalFstMap::from_data(Some(map.persisted_fst_as_bytes()), None)?;
    assert_eq!(restored.get(b"doc:00001")?, Some(10));
    assert_eq!(restored.get(b"doc:00000")?, None);
    println!(
        "map: {} live entries in {:?} ({} rebuilds), rebuild + reload verified",
        model.len(),
        elapsed,
        map.get_metrics()?.num_rebuilds
    );

    Ok(())
}
