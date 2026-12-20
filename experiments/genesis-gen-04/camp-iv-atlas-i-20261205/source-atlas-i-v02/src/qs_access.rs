//! Diagnostic-only counters for the numerical access path.
//! The module is compiled in all profiles, but mutable counters exist only when explicitly enabled.

#[cfg(feature = "qs_access_counters")]
mod enabled {
    use std::sync::atomic::{AtomicU64, Ordering};

    const WIDTHS: usize = 33;
    static POSTING_VISITS: AtomicU64 = AtomicU64::new(0);
    static DECODER_INITS: [AtomicU64; WIDTHS] = [const { AtomicU64::new(0) }; WIDTHS];
    static INIT_POSTINGS: [AtomicU64; WIDTHS] = [const { AtomicU64::new(0) }; WIDTHS];
    static DECODED_VALUES: [AtomicU64; WIDTHS] = [const { AtomicU64::new(0) }; WIDTHS];
    static LOCAL_CODE_READS: [AtomicU64; WIDTHS] = [const { AtomicU64::new(0) }; WIDTHS];
    static PALETTE_ID_READS: AtomicU64 = AtomicU64::new(0);
    static DIRECT_PALETTE_READS: AtomicU64 = AtomicU64::new(0);
    static GLOBAL_DICTIONARY_READS: AtomicU64 = AtomicU64::new(0);

    fn add(counter: &AtomicU64, value: u64) {
        counter.fetch_add(value, Ordering::Relaxed);
    }

    pub fn reset() {
        POSTING_VISITS.store(0, Ordering::Relaxed);
        PALETTE_ID_READS.store(0, Ordering::Relaxed);
        DIRECT_PALETTE_READS.store(0, Ordering::Relaxed);
        GLOBAL_DICTIONARY_READS.store(0, Ordering::Relaxed);
        for width in 0..WIDTHS {
            DECODER_INITS[width].store(0, Ordering::Relaxed);
            INIT_POSTINGS[width].store(0, Ordering::Relaxed);
            DECODED_VALUES[width].store(0, Ordering::Relaxed);
            LOCAL_CODE_READS[width].store(0, Ordering::Relaxed);
        }
    }

    #[inline]
    pub fn posting_visit() {
        add(&POSTING_VISITS, 1);
    }

    #[inline]
    pub fn decoder_init(width: u8, posting_count: usize) {
        let index = usize::from(width).min(WIDTHS - 1);
        add(&DECODER_INITS[index], 1);
        add(&INIT_POSTINGS[index], posting_count as u64);
    }

    #[inline]
    pub fn decode(width: u8, reads_code: bool) {
        let index = usize::from(width).min(WIDTHS - 1);
        add(&DECODED_VALUES[index], 1);
        if reads_code {
            add(&LOCAL_CODE_READS[index], 1);
        }
    }

    #[inline]
    pub fn palette_id_read() {
        add(&PALETTE_ID_READS, 1);
    }

    #[inline]
    pub fn direct_palette_read() {
        add(&DIRECT_PALETTE_READS, 1);
    }

    #[inline]
    pub fn global_dictionary_read() {
        add(&GLOBAL_DICTIONARY_READS, 1);
    }

    pub fn snapshot() -> serde_json::Value {
        use serde_json::json;
        let load = |values: &[AtomicU64; WIDTHS]| -> Vec<u64> {
            values.iter().map(|value| value.load(Ordering::Relaxed)).collect()
        };
        json!({
            "posting_visits": POSTING_VISITS.load(Ordering::Relaxed),
            "decoder_inits_by_local_width": load(&DECODER_INITS),
            "decoder_list_postings_by_local_width": load(&INIT_POSTINGS),
            "decoded_values_by_local_width": load(&DECODED_VALUES),
            "local_code_reads_by_local_width": load(&LOCAL_CODE_READS),
            "hierarchical_palette_id_reads": PALETTE_ID_READS.load(Ordering::Relaxed),
            "direct_palette_reads": DIRECT_PALETTE_READS.load(Ordering::Relaxed),
            "global_dictionary_reads": GLOBAL_DICTIONARY_READS.load(Ordering::Relaxed),
        })
    }
}

#[cfg(feature = "qs_access_counters")]
pub use enabled::{
    decoder_init, decode, direct_palette_read, global_dictionary_read, palette_id_read,
    posting_visit, reset, snapshot,
};

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn posting_visit() {}

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn decoder_init(_: u8, _: usize) {}

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn decode(_: u8, _: bool) {}

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn palette_id_read() {}

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn direct_palette_read() {}

#[cfg(not(feature = "qs_access_counters"))]
#[inline]
pub fn global_dictionary_read() {}
