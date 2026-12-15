# Hotspot 03 — Generation loading, integrity hashing, and hot swap

## Evidence

Before serving a generation, `open_generation` verifies every registered file. `digest_entry` currently does `fs::read(path)` and computes both hashes over the whole allocated buffer. Binary loading uses `memmap2`, but `read_versioned_bin` calls `bincode::deserialize` into an owned `T` and then drops the mapping. When binary artifacts exist, embedding/quantized indexes, QPS, and WILD-02 are loaded on separate scoped threads. For a new CURRENT pointer, the previous engine remains in service while `load_engine` constructs a new `LoadedGeneration`; after construction, the pointer is atomically replaced.

Relevant code: `generation.rs:292-302, 598-...`; `binary_persist.rs:73-113`; `service.rs:395-438, 461-510`.

## Current shape

```rust
fn digest_entry(path: &Path) -> Result<ArtifactDigestEntry> {
    let bytes = fs::read(path)?; // file-sized temporary allocation
    let blake3 = blake3::hash(&bytes);
    let sha256 = sha256_hex(&bytes);
    // ...
}
```

```rust
let mmap = unsafe { Mmap::map(&file)? };
let payload = &mmap[HEADER_LEN..];
verify_hash(payload)?;
let decoded: T = bincode::deserialize(payload)?; // owned decoded graph
drop(mmap);
```

## Lower-memory direction

Hash through one reusable bounded buffer. Retain both integrity algorithms and compare them with existing manifest values:

```rust
fn digest_entry(path: &Path) -> Result<ArtifactDigestEntry> {
    let mut file = File::open(path)?;
    let mut buf = [0u8; 64 * 1024];
    let mut sha = Sha256::new();
    let mut b3 = blake3::Hasher::new();
    let mut bytes = 0u64;
    loop {
        let n = file.read(&mut buf)?;
        if n == 0 { break; }
        sha.update(&buf[..n]);
        b3.update(&buf[..n]);
        bytes += n as u64;
    }
    // finalize both digests and return the same receipt fields
}
```

For the load path, benchmark a concurrency limit or lazy load for optional channels. A true mmap-backed runtime representation could reduce owned copies, but requires validated borrowing/offset-based types and a format migration; it is not a drop-in change. Measure peak private bytes while opening the new generation with live queries continuing on the old one.
