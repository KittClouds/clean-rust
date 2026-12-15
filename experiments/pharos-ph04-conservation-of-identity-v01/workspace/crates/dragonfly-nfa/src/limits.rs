//! Frozen DN-00 limits. Compile limits and scan limits are separate.

/// Capture identifiers per rule: `0..8`.
pub const CAPTURE_SLOTS: u8 = 8;

/// Token class identifiers: `0..64`.
pub const CLASS_IDS: u8 = 64;

/// Limits applied when compiling rules.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct CompileLimits {
    /// Maximum rules per program.
    pub max_rules: usize,
    /// Maximum packed instructions per program.
    pub max_instructions: usize,
    /// Maximum tokens one match of one rule may consume.
    pub max_match_tokens: u32,
    /// Maximum count of a single `Repeat` or `Gap`.
    pub max_repetition: u32,
    /// Maximum pattern nesting depth.
    pub max_depth: u32,
}

impl Default for CompileLimits {
    fn default() -> Self {
        Self {
            max_rules: 256,
            max_instructions: 16_384,
            max_match_tokens: 64,
            max_repetition: 64,
            max_depth: 64,
        }
    }
}

/// Limits applied to each scan. Exhausting one yields an explicit incomplete status.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct ScanLimits {
    /// Maximum prepared input tokens.
    pub max_input_tokens: usize,
    /// Maximum active configurations at one position.
    pub max_active: usize,
    /// Maximum instruction dispatches in one scan.
    pub max_work: u64,
    /// Maximum materialized matches in one scan.
    pub max_matches: usize,
}

impl Default for ScanLimits {
    fn default() -> Self {
        Self {
            max_input_tokens: 1_000_000,
            max_active: 65_536,
            max_work: 2_000_000_000,
            max_matches: 1_000_000,
        }
    }
}
