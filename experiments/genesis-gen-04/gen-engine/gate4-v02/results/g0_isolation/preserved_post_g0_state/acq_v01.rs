//! GEN-ACQ v01 — GEN Engineering Flight 01 ("NAKED ASCENT") acquisition descendant.
//!
//! This module holds the configuration surface and the pure, allocation-free lexical
//! helpers for four Stage-1 acquisition operators. The operators are wired into
//! `direct_runtime` strictly behind `Some(AcqV01Config)`; the six frozen ARMORFORGE
//! profiles never construct one and therefore execute the historical code path.
//!
//! Operators (Scientist 2 specification as amended by the Scientist 1 technical amendment):
//!
//! * `M07.1a` information-weighted query-group coverage, with an explicit
//!   out-of-vocabulary (OOV) denominator policy (`MaxOov`, `CappedOov`, `VisibleOnly`).
//! * `M07.1b` bounded Tier-2 backfill with an *existential* rarity condition and an explicit
//!   `(tier, score, doc)` rank key. Backfill is provenance, not evidence of answerability.
//! * `M04.2b` symmetric deterministic inflection channel (changed *and* unchanged eligible
//!   tokens share one correspondence space). Historical `M04.2` is preserved unchanged.
//! * `M04.1b` contiguous compound-span identity detected on raw source spans before
//!   tokenization, replacing the constituent fragment groups so no concept is credited twice.

use crate::profile::FrozenProfile;

/// Denominator policy for an information-weighted coverage group that has no observable posting.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum OovPolicy {
    /// Scientist 2: an OOV group carries `ln(1 + 2N)`, the maximum attainable IDF mass.
    MaxOov,
    /// An OOV group carries `min(ln(1 + 2N), mean visible group weight of this query)`.
    CappedOov,
    /// OOV groups leave the admission denominator; unmet demand is reported separately.
    VisibleOnly,
}

impl OovPolicy {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::MaxOov => "max_oov",
            Self::CappedOov => "capped_oov_visible_mean",
            Self::VisibleOnly => "visible_only",
        }
    }
}

/// `M07.1b` bounded backfill.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Tier2Config {
    /// Existential rarity threshold: at least one matched group's winning expansion must have
    /// `df / N <= theta_df`.
    pub theta_df: f32,
    /// `K_target = min(pool_cap, max(menu_depth, k_target_min))`.
    pub k_target_min: usize,
    /// GEN-ACQ v02 quality gate: a Tier-2 candidate also needs visible-IDF coverage at least
    /// this large (computed over visible groups regardless of the admission policy).
    /// `None` reproduces v01.
    pub min_visible_coverage: Option<f32>,
    /// GEN-ACQ v02 bound: Tier-2 admits at most `max(0, min(cap, K_target) - K1)` documents and
    /// triggers only when `K1 < min(cap, K_target)`. `None` reproduces v01 (`K_target - K1`).
    pub slot_cap: Option<usize>,
}

/// Winner policy when a literal and an inflection key both hit one group in one document.
#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum StemWinnerPolicy {
    /// Preserve `OP-02` max-impact pooling. A discounted inflection posting can still win when
    /// its impact exceeds the literal impact; telemetry counts every such reversal.
    MaxImpact,
    /// A literal hit for a group is never replaced by an inflection hit.
    LiteralFirst,
}

impl StemWinnerPolicy {
    pub const fn as_str(self) -> &'static str {
        match self {
            Self::MaxImpact => "max_impact",
            Self::LiteralFirst => "literal_first",
        }
    }
}

/// `M04.2b` symmetric inflection channel.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct StemConfig {
    pub quality: f32,
    pub policy: StemWinnerPolicy,
}

/// `M04.1b` contiguous compound-span identity.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CompoundConfig {
    /// Exact raw surface form, separators preserved (`checkpoint-seal-v3`).
    pub surface_quality: f32,
    /// Separator-normalized identity (`checkpoint-seal-v3` == `checkpoint_seal_v3`).
    pub identity_quality: f32,
    /// Total quality available to scattered fragment overlap; it is divided across the
    /// span's segments so all fragments together never exceed this value.
    pub fragment_quality: f32,
    /// Post-hoc revision r1 (`GEN-ACQ-v01.1`, not part of the locked v01 composite): keep the
    /// frozen M04.1 boundary-preserving alias (which also bridges CamelCase notation) inside the
    /// compound concept group.
    pub retain_m041_alias: bool,
    /// Post-hoc revision r1: credit each distinct fragment literal once per concept group.
    pub dedupe_fragments: bool,
    /// `false` (GEN-ACQ v02 whole-identifier transport): no scattered fragment credit at all;
    /// the concept group matches only whole-identifier keys (surface, identity, M04.1 alias).
    pub fragment_credit: bool,
}

/// Configuration of one GEN-ACQ engineering arm. Every operator is independently optional so
/// isolated, cumulative and factorial ablations are expressible without code changes.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AcqV01Config {
    pub label: &'static str,
    /// Frozen parent profile. Only `Gen` and `GenMeta` are accepted.
    pub base: FrozenProfile,
    /// Control arm only: overrides the frozen `c_floor` (0.20).
    pub coverage_floor_override: Option<f32>,
    /// Control arm only: overrides the frozen coverage exponent `p` (2.0).
    pub coverage_exponent_override: Option<f32>,
    pub idf_coverage: Option<OovPolicy>,
    pub tier2: Option<Tier2Config>,
    pub stem: Option<StemConfig>,
    pub compound: Option<CompoundConfig>,
}

pub const TIER2_DEFAULT: Tier2Config = Tier2Config {
    theta_df: 0.25,
    k_target_min: 24,
    min_visible_coverage: None,
    slot_cap: None,
};

/// GEN-ACQ v02 bounded quality-gated backfill (owner-authorized policy, frozen pre-evaluation).
pub const TIER2_V02: Tier2Config = Tier2Config {
    min_visible_coverage: Some(0.08),
    slot_cap: Some(10),
    ..TIER2_DEFAULT
};

/// G0 Tier-2 budget investigation, arm A: identical to `TIER2_V02` with the Tier-2 total pool cap
/// at 0, so the backfill trigger never fires.
pub const TIER2_V02_T2OFF: Tier2Config = Tier2Config {
    slot_cap: Some(0),
    ..TIER2_V02
};

/// G0 Tier-2 budget investigation, arm C: identical to `TIER2_V02` with the Tier-2 total pool cap
/// at the delivery budget (24 = K_target).
pub const TIER2_V02_T2K24: Tier2Config = Tier2Config {
    slot_cap: Some(24),
    ..TIER2_V02
};
pub const STEM_DEFAULT: StemConfig = StemConfig {
    quality: 0.80,
    policy: StemWinnerPolicy::MaxImpact,
};
pub const COMPOUND_DEFAULT: CompoundConfig = CompoundConfig {
    surface_quality: 1.00,
    identity_quality: 0.95,
    fragment_quality: 0.85,
    retain_m041_alias: false,
    dedupe_fragments: false,
    fragment_credit: true,
};

/// `M04.1b-r1`: the two defect corrections identified by the Gate-3 regression diagnosis.
/// Quality values are unchanged from the registered specification.
pub const COMPOUND_R1: CompoundConfig = CompoundConfig {
    retain_m041_alias: true,
    dedupe_fragments: true,
    ..COMPOUND_DEFAULT
};

/// GEN-ACQ v02 whole-identifier transport: exact surface (1.00), separator-normalized identity
/// (0.95) and the frozen M04.1 boundary-preserving alias (CamelCase bridge, 0.85); no fragment
/// credit, so sibling identifiers sharing segments never earn credit for the concept group.
pub const COMPOUND_V02: CompoundConfig = CompoundConfig {
    retain_m041_alias: true,
    dedupe_fragments: true,
    fragment_credit: false,
    ..COMPOUND_DEFAULT
};

impl AcqV01Config {
    /// The parent itself expressed through the descendant surface (no operator enabled).
    pub const fn parent(base: FrozenProfile, label: &'static str) -> Self {
        Self {
            label,
            base,
            coverage_floor_override: None,
            coverage_exponent_override: None,
            idf_coverage: None,
            tier2: None,
            stem: None,
            compound: None,
        }
    }

    /// `GEN-ACQ v01`: GEN + M07.1a(MaxOov) + M07.1b + M04.2b(MaxImpact) + M04.1b, at the
    /// registered specification defaults. Frozen before any Gate-2 measurement.
    pub const fn gen_acq_v01() -> Self {
        Self {
            label: "GEN-ACQ-v01",
            base: FrozenProfile::Gen,
            coverage_floor_override: None,
            coverage_exponent_override: None,
            idf_coverage: Some(OovPolicy::MaxOov),
            tier2: Some(TIER2_DEFAULT),
            stem: Some(STEM_DEFAULT),
            compound: Some(COMPOUND_DEFAULT),
        }
    }

    /// `GEN-ACQ v01 + META`: the same operators over the frozen GEN+META parent.
    pub const fn gen_acq_v01_meta() -> Self {
        let mut cfg = Self::gen_acq_v01();
        cfg.label = "GEN-ACQ-v01+META";
        cfg.base = FrozenProfile::GenMeta;
        cfg
    }

    /// `GEN-ACQ-v01.1` — POST-HOC exploratory candidate defined after the v01 Gate-3 failure.
    /// Identical to v01 except `M04.1b-r1`. It does not replace or rescue the v01 verdict and
    /// requires fresh, unexposed validation before any claim.
    pub const fn gen_acq_v01_1_posthoc() -> Self {
        let mut cfg = Self::gen_acq_v01();
        cfg.label = "GEN-ACQ-v01.1-posthoc";
        cfg.compound = Some(COMPOUND_R1);
        cfg
    }

    /// `GEN-ACQ v02` (OWNER:GO, bounded corrective flight): GEN + VisibleOnly coverage +
    /// bounded quality-gated backfill + M04.2b (unchanged from v01) + whole-identifier
    /// transport. Frozen in `results/GEN_ACQ_V02_ARM_LOCK_V01.json` before evaluation.
    pub const fn gen_acq_v02() -> Self {
        Self {
            label: "GEN-ACQ-v02",
            base: FrozenProfile::Gen,
            coverage_floor_override: None,
            coverage_exponent_override: None,
            idf_coverage: Some(OovPolicy::VisibleOnly),
            tier2: Some(TIER2_V02),
            stem: Some(STEM_DEFAULT),
            compound: Some(COMPOUND_V02),
        }
    }

    pub const fn gen_acq_v02_meta() -> Self {
        let mut cfg = Self::gen_acq_v02();
        cfg.label = "GEN-ACQ-v02+META";
        cfg.base = FrozenProfile::GenMeta;
        cfg
    }

    /// G0 Tier-2 budget investigation, arm A (Tier-2 off). Differs from `gen_acq_v02` only in the
    /// label and the Tier-2 total pool cap (0).
    pub const fn gen_acq_v02_t2off() -> Self {
        let mut cfg = Self::gen_acq_v02();
        cfg.label = "GEN-ACQ-v02-T2off";
        cfg.tier2 = Some(TIER2_V02_T2OFF);
        cfg
    }

    /// G0 Tier-2 budget investigation, arm C (Tier-2 cap 24). Differs from `gen_acq_v02` only in the
    /// label and the Tier-2 total pool cap (24).
    pub const fn gen_acq_v02_t2k24() -> Self {
        let mut cfg = Self::gen_acq_v02();
        cfg.label = "GEN-ACQ-v02-T2K24";
        cfg.tier2 = Some(TIER2_V02_T2K24);
        cfg
    }

    pub fn validate(&self) -> Result<(), &'static str> {
        if !matches!(self.base, FrozenProfile::Gen | FrozenProfile::GenMeta) {
            return Err("GEN-ACQ descends only from GEN or GEN+META");
        }
        if let Some(t) = self.tier2 {
            if !(0.0..=1.0).contains(&t.theta_df) {
                return Err("theta_df must lie in [0, 1]");
            }
        }
        Ok(())
    }

    pub const fn any_operator(&self) -> bool {
        self.idf_coverage.is_some()
            || self.tier2.is_some()
            || self.stem.is_some()
            || self.compound.is_some()
    }
}

// ---------------------------------------------------------------------------------------------
// Token scanning aligned with `tokenize_qps_exact`
// ---------------------------------------------------------------------------------------------

/// Byte span of one token produced by the frozen QPS tokenizer, with its source-span
/// protection status for the inflection channel.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct TokSpan {
    pub start: usize,
    pub end: usize,
    /// True when the raw source span must never be inflected: it contains `_`, a digit or a
    /// non-ASCII character, carries an internal uppercase letter (CamelCase / acronym), or is
    /// joined to a neighbouring alphanumeric run by `-`.
    pub protected: bool,
    pub segment: u32,
}

#[inline]
fn is_tok_char(c: char) -> bool {
    c.is_alphanumeric() || c == '_'
}

/// Scans `text` with exactly the token boundaries of `tokenize_qps_exact` and calls `f` for each
/// token in order (the call index is the token's QPS position). Allocation-free.
pub fn scan_token_spans(text: &str, mut f: impl FnMut(TokSpan)) {
    let bytes = text.as_bytes();
    let mut start: Option<usize> = None;
    let mut has_internal_upper = false;
    let mut has_unsafe = false;
    let mut first_char = true;
    let mut segment = 0_u32;
    let mut pending_segment = 0_u32;
    let finish = |s: usize, e: usize, internal_upper: bool, unsafe_chars: bool, seg: u32| {
        let before_joined = s >= 2 && bytes[s - 1] == b'-' && is_ascii_alnum(bytes[s - 2]);
        let after_joined = e + 1 < bytes.len() && bytes[e] == b'-' && is_ascii_alnum(bytes[e + 1]);
        TokSpan {
            start: s,
            end: e,
            protected: internal_upper || unsafe_chars || before_joined || after_joined,
            segment: seg,
        }
    };
    for (i, ch) in text.char_indices() {
        if is_tok_char(ch) {
            if start.is_none() {
                start = Some(i);
                has_internal_upper = false;
                has_unsafe = false;
                first_char = true;
                segment = pending_segment;
            }
            if !ch.is_ascii() || ch == '_' || ch.is_ascii_digit() {
                has_unsafe = true;
            }
            if !first_char && ch.is_uppercase() {
                has_internal_upper = true;
            }
            first_char = false;
            continue;
        }
        if let Some(s) = start.take() {
            f(finish(s, i, has_internal_upper, has_unsafe, segment));
        }
        if matches!(ch, '.' | '!' | '?' | '\n' | '\r') {
            pending_segment = pending_segment.saturating_add(1);
        }
    }
    if let Some(s) = start {
        f(finish(
            s,
            text.len(),
            has_internal_upper,
            has_unsafe,
            segment,
        ));
    }
}

#[inline]
fn is_ascii_alnum(b: u8) -> bool {
    b.is_ascii_alphanumeric()
}

// ---------------------------------------------------------------------------------------------
// M04.2b deterministic inflection key
// ---------------------------------------------------------------------------------------------

pub const STEM_BUF: usize = 64;

#[inline]
fn ends(w: &[u8], n: usize, suffix: &[u8]) -> bool {
    n >= suffix.len() && &w[n - suffix.len()..n] == suffix
}

#[inline]
fn is_vowel(b: u8) -> bool {
    matches!(b, b'a' | b'e' | b'i' | b'o' | b'u')
}

/// Minimal deterministic English inflection key for an already-lowercased QPS token.
///
/// Returns `None` for ineligible tokens (shorter than four bytes, longer than the stack buffer,
/// or containing anything other than ASCII lowercase letters). For an eligible token it always
/// returns a key — including when the key equals the token — so unchanged and inflected forms
/// meet in one correspondence space (`request` and `requests` both map to `request`).
///
/// Rules: `-ies`/`-ied` -> `-y`; `-sses` -> `-ss`; `-shes`/`-ches`/`-xes`/`-zes` drop `-es`;
/// plural/third-person `-s` (not `-ss`, `-us`, `-is`); `-ing`/`-ed` when at least four bytes
/// remain, undoubling a final consonant other than `l`, `s`, `z`; finally a trailing silent `e`
/// is removed from keys of five or more bytes so `create`, `creates`, `created` and `creating`
/// share one key. No derivational suffixes are touched.
pub fn stem_ascii_inflection<'b>(token: &str, buf: &'b mut [u8; STEM_BUF]) -> Option<&'b str> {
    let w = token.as_bytes();
    let len = w.len();
    if !(4..=STEM_BUF).contains(&len) || !w.iter().all(|b| b.is_ascii_lowercase()) {
        return None;
    }
    buf[..len].copy_from_slice(w);
    let mut n = len;
    let mut verb_rules = true;
    if ends(buf, n, b"ies") && n >= 5 {
        n -= 2;
        buf[n - 1] = b'y';
        verb_rules = false;
    } else if ends(buf, n, b"sses") {
        n -= 2;
        verb_rules = false;
    } else if n >= 5
        && (ends(buf, n, b"shes")
            || ends(buf, n, b"ches")
            || ends(buf, n, b"xes")
            || ends(buf, n, b"zes"))
    {
        n -= 2;
        verb_rules = false;
    } else if ends(buf, n, b"s")
        && !ends(buf, n, b"ss")
        && !ends(buf, n, b"us")
        && !ends(buf, n, b"is")
    {
        n -= 1;
        verb_rules = false;
    }
    if verb_rules {
        if ends(buf, n, b"ied") && n >= 5 {
            n -= 2;
            buf[n - 1] = b'y';
        } else if ends(buf, n, b"ing") && n >= 7 {
            n -= 3;
            undouble(buf, &mut n);
        } else if ends(buf, n, b"ed") && n >= 6 && !ends(buf, n, b"eed") {
            n -= 2;
            undouble(buf, &mut n);
        }
    }
    if n >= 5 && buf[n - 1] == b'e' && buf[n - 2] != b'e' {
        n -= 1;
    }
    std::str::from_utf8(&buf[..n]).ok()
}

#[inline]
fn undouble(buf: &[u8; STEM_BUF], n: &mut usize) {
    if *n >= 4 {
        let a = buf[*n - 1];
        if a == buf[*n - 2] && !is_vowel(a) && !matches!(a, b'l' | b's' | b'z') {
            *n -= 1;
        }
    }
}

// ---------------------------------------------------------------------------------------------
// M04.1b contiguous compound spans on raw source text
// ---------------------------------------------------------------------------------------------

pub const MAX_COMPOUND_SEGMENTS: usize = 6;
pub const MAX_COMPOUND_BYTES: usize = 64;
/// `cs:` / `cx:` prefix plus the longest admissible span.
pub const COMPOUND_KEY_BUF: usize = MAX_COMPOUND_BYTES + 3;

/// A contiguous identifier run such as `checkpoint-seal-v3`, `checkpoint_seal_v3`, `L14_conv`.
#[derive(Clone, Copy, Debug, Default, Eq, PartialEq)]
pub struct CompoundSpan {
    /// Byte range of the trimmed span in the source text.
    pub start: usize,
    pub end: usize,
    pub segments: usize,
}

/// Detects `[A-Za-z0-9]+([_-][A-Za-z0-9]+)+` runs (2..=6 segments, <= 64 bytes) bounded by
/// non-alphanumeric characters, excluding purely numeric runs such as dates and ranges.
/// Allocation-free; calls `f` for each span in source order.
pub fn scan_compound_spans(text: &str, mut f: impl FnMut(CompoundSpan)) {
    let b = text.as_bytes();
    let n = b.len();
    let is_run = |c: u8| c.is_ascii_alphanumeric() || c == b'_' || c == b'-';
    let mut i = 0;
    while i < n {
        if !is_run(b[i]) {
            i += 1;
            continue;
        }
        let run_start = i;
        while i < n && is_run(b[i]) {
            i += 1;
        }
        let run_end = i;
        // Reject runs glued to non-ASCII alphanumerics: the QPS tokenizer would merge them.
        let glued_before = text[..run_start]
            .chars()
            .next_back()
            .is_some_and(|c| c.is_alphanumeric());
        let glued_after = text[run_end..]
            .chars()
            .next()
            .is_some_and(|c| c.is_alphanumeric());
        if glued_before || glued_after {
            continue;
        }
        let mut s = run_start;
        let mut e = run_end;
        while s < e && matches!(b[s], b'_' | b'-') {
            s += 1;
        }
        while e > s && matches!(b[e - 1], b'_' | b'-') {
            e -= 1;
        }
        if e <= s || e - s > MAX_COMPOUND_BYTES {
            continue;
        }
        let mut segments = 1_usize;
        let mut ok = true;
        let mut all_numeric = true;
        let mut seg_len = 0_usize;
        for &c in &b[s..e] {
            if c == b'_' || c == b'-' {
                if seg_len == 0 {
                    ok = false;
                    break;
                }
                segments += 1;
                seg_len = 0;
            } else {
                seg_len += 1;
                if !c.is_ascii_digit() {
                    all_numeric = false;
                }
            }
        }
        if !ok || seg_len == 0 || !(2..=MAX_COMPOUND_SEGMENTS).contains(&segments) || all_numeric {
            continue;
        }
        f(CompoundSpan {
            start: s,
            end: e,
            segments,
        });
    }
}

/// Writes the separator-preserving surface key `cs:<lowercased span>`.
pub fn compound_surface_key<'b>(
    span: &str,
    buf: &'b mut [u8; COMPOUND_KEY_BUF],
) -> Option<&'b str> {
    let sb = span.as_bytes();
    if sb.len() > MAX_COMPOUND_BYTES {
        return None;
    }
    buf[..3].copy_from_slice(b"cs:");
    for (i, &c) in sb.iter().enumerate() {
        buf[3 + i] = c.to_ascii_lowercase();
    }
    std::str::from_utf8(&buf[..3 + sb.len()]).ok()
}

/// Writes the separator-normalized identity key `cx:<seg0>|<seg1>|...`. Segment boundaries are
/// preserved, so `a_bc` and `ab_c` never share a key.
pub fn compound_identity_key<'b>(
    span: &str,
    buf: &'b mut [u8; COMPOUND_KEY_BUF],
) -> Option<&'b str> {
    let sb = span.as_bytes();
    if sb.len() > MAX_COMPOUND_BYTES {
        return None;
    }
    buf[..3].copy_from_slice(b"cx:");
    for (i, &c) in sb.iter().enumerate() {
        buf[3 + i] = if c == b'_' || c == b'-' {
            b'|'
        } else {
            c.to_ascii_lowercase()
        };
    }
    std::str::from_utf8(&buf[..3 + sb.len()]).ok()
}

/// Calls `f` with each lowercased fragment (segment) of a compound span, using `buf` as scratch.
pub fn for_each_compound_segment(span: &str, mut f: impl FnMut(&str)) {
    let mut buf = [0_u8; MAX_COMPOUND_BYTES];
    for seg in span.split(['_', '-']) {
        if seg.is_empty() || seg.len() > MAX_COMPOUND_BYTES {
            continue;
        }
        for (i, c) in seg.bytes().enumerate() {
            buf[i] = c.to_ascii_lowercase();
        }
        if let Ok(s) = std::str::from_utf8(&buf[..seg.len()]) {
            f(s);
        }
    }
}

/// Information-weight IDF used by `M07.1a`, identical in form to the frozen BM25 IDF.
#[inline]
pub fn idf(n_docs: f32, df: f32) -> f32 {
    (1.0 + (n_docs - df + 0.5) / (df + 0.5)).ln()
}

/// `ln(1 + 2N)`: the OOV weight registered by the Scientist 2 specification.
#[inline]
pub fn idf_oov_max(n_docs: f32) -> f32 {
    (1.0 + 2.0 * n_docs).ln()
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::pack_eval::tokenize_qps_exact;

    fn stem(t: &str) -> Option<String> {
        let mut buf = [0_u8; STEM_BUF];
        stem_ascii_inflection(t, &mut buf).map(str::to_owned)
    }

    #[test]
    fn inflection_key_is_symmetric_for_changed_and_unchanged_forms() {
        for (a, b) in [
            ("request", "requests"),
            ("skip", "skips"),
            ("skip", "skipped"),
            ("skip", "skipping"),
            ("candidate", "candidates"),
            ("weight", "weights"),
            ("create", "created"),
            ("create", "creating"),
            ("creates", "created"),
            ("query", "queries"),
            ("apply", "applied"),
            ("index", "indexes"),
            ("batch", "batches"),
            ("class", "classes"),
            ("cache", "cached"),
            ("store", "storing"),
            ("embed", "embedded"),
            ("install", "installed"),
        ] {
            assert_eq!(stem(a), stem(b), "{a} vs {b}");
            assert!(stem(a).is_some(), "{a} must be eligible");
        }
    }

    #[test]
    fn inflection_key_keeps_distinct_technical_nouns_apart() {
        for (a, b) in [
            ("index", "indicate"),
            ("general", "generates"),
            ("status", "state"),
            ("process", "proceed"),
            ("string", "strong"),
        ] {
            assert_ne!(stem(a), stem(b), "{a} vs {b}");
        }
        assert_eq!(stem("status").as_deref(), Some("status"));
        assert_eq!(stem("analysis").as_deref(), Some("analysis"));
        assert_eq!(stem("string").as_deref(), Some("string"));
        assert_eq!(stem("seed").as_deref(), Some("seed"));
    }

    #[test]
    fn inflection_key_rejects_short_numeric_and_identifier_tokens() {
        for t in [
            "the",
            "was",
            "v3",
            "l14_conv",
            "checkpoint_seal_v3",
            "v2_01",
            "top1",
            "café",
        ] {
            assert_eq!(stem(t), None, "{t}");
        }
    }

    #[test]
    fn token_scan_matches_frozen_tokenizer_and_protects_source_identifiers() {
        let text =
            "FastDocGuardIndex requests checkpoint-seal-v3 L14_conv, Requests. v2 SHA-256 the café";
        let mut spans = Vec::new();
        scan_token_spans(text, |s| spans.push(s));
        let toks = tokenize_qps_exact(text);
        assert_eq!(spans.len(), toks.len());
        for (s, t) in spans.iter().zip(&toks) {
            assert_eq!(text[s.start..s.end].to_lowercase(), t.token);
            assert_eq!(s.segment, t.segment);
        }
        let protected: Vec<(&str, bool)> = spans
            .iter()
            .map(|s| (&text[s.start..s.end], s.protected))
            .collect();
        let expect = [
            ("FastDocGuardIndex", true),
            ("requests", false),
            ("checkpoint", true),
            ("seal", true),
            ("v3", true),
            ("L14_conv", true),
            ("Requests", false),
            ("v2", true),
            ("SHA", true),
            ("256", true),
            ("the", false),
            ("café", true),
        ];
        assert_eq!(protected, expect);
    }

    fn compounds(text: &str) -> Vec<&str> {
        let mut out = Vec::new();
        scan_compound_spans(text, |c| out.push(&text[c.start..c.end]));
        out
    }

    #[test]
    fn compound_spans_are_detected_before_tokenization() {
        assert_eq!(
            compounds("crash in checkpoint-seal-v3 and checkpoint_seal_v3 (FF-LFM3-09), V2-01."),
            vec![
                "checkpoint-seal-v3",
                "checkpoint_seal_v3",
                "FF-LFM3-09",
                "V2-01"
            ]
        );
        assert_eq!(compounds("--coverage-floor 0.20"), vec!["coverage-floor"]);
        assert!(compounds("on 2026-11-29 for 1-2 runs").is_empty());
        assert!(compounds("plain words only").is_empty());
        assert!(compounds("a--b").is_empty());
        assert!(
            compounds("a-b-c-d-e-f-g").is_empty(),
            "seven segments exceed the bound"
        );
        assert!(
            compounds("naïve-mode").is_empty(),
            "glued to a non-ASCII alphanumeric"
        );
    }

    #[test]
    fn compound_identity_crosses_separators_but_preserves_segment_boundaries() {
        let mut a = [0_u8; COMPOUND_KEY_BUF];
        let mut b = [0_u8; COMPOUND_KEY_BUF];
        assert_eq!(
            compound_identity_key("checkpoint-seal-v3", &mut a),
            compound_identity_key("Checkpoint_Seal_V3", &mut b)
        );
        assert_ne!(
            compound_identity_key("a_bc", &mut a),
            compound_identity_key("ab_c", &mut b)
        );
        assert_ne!(
            compound_surface_key("checkpoint-seal-v3", &mut a),
            compound_surface_key("checkpoint_seal_v3", &mut b)
        );
        assert_eq!(
            compound_surface_key("Checkpoint-Seal-V3", &mut a),
            Some("cs:checkpoint-seal-v3")
        );
        let mut segs = Vec::new();
        for_each_compound_segment("FF-LFM3_09", |s| segs.push(s.to_owned()));
        assert_eq!(segs, vec!["ff", "lfm3", "09"]);
    }

    #[test]
    fn registered_composite_validates_and_parent_has_no_operator() {
        assert!(AcqV01Config::gen_acq_v01().validate().is_ok());
        assert!(AcqV01Config::gen_acq_v01_meta().validate().is_ok());
        assert!(!AcqV01Config::parent(FrozenProfile::Gen, "GEN").any_operator());
        let mut bad = AcqV01Config::gen_acq_v01();
        bad.base = FrozenProfile::Qps;
        assert!(bad.validate().is_err());
    }
}
