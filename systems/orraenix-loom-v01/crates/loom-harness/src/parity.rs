use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct EdgeRecord {
    pub from: String,
    pub kind: String,
    pub to: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct RankedSymbol {
    pub repository: String,
    pub symbol: String,
    pub revision_id: String,
    pub generation_id: String,
    pub score: f64,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct SliceDigest {
    pub id: String,
    pub revision_id: String,
    pub bytes: usize,
    pub sha256: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct TaskAnswerKey {
    pub task_id: String,
    pub generation_pin: String,
    pub symbols: Vec<RankedSymbol>,
    pub slices: Vec<SliceDigest>,
    pub edges: Vec<EdgeRecord>,
    pub denied_refs: Vec<String>,
    pub generation_skew_detected: bool,
    pub synthetic_disposable_during_soak: bool,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub enum ParityMismatch {
    GenerationMismatch { expected: String, actual: String },
    SymbolOrRepoMismatch { index: usize, expected: String, actual: String },
    ScoreBitMismatch { symbol: String, expected_bits: u64, actual_bits: u64 },
    TieOrderMismatch { expected: Vec<String>, actual: Vec<String> },
    SliceSha256OrBytesMismatch { id: String, expected: String, actual: String },
    EdgeMismatch { expected: Vec<EdgeRecord>, actual: Vec<EdgeRecord> },
    DeniedRefMismatch { expected: Vec<String>, actual: Vec<String> },
    SkewFlagMismatch { expected: bool, actual: bool },
}

pub fn sha256_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    loom_contracts::hex_lower(&h.finalize())
}

pub fn check_parity(expected: &TaskAnswerKey, actual: &TaskAnswerKey) -> Result<(), Vec<ParityMismatch>> {
    let mut errors = Vec::new();
    if expected.generation_pin != actual.generation_pin {
        errors.push(ParityMismatch::GenerationMismatch {
            expected: expected.generation_pin.clone(),
            actual: actual.generation_pin.clone(),
        });
    }
    if expected.symbols.len() != actual.symbols.len() {
        errors.push(ParityMismatch::TieOrderMismatch {
            expected: expected.symbols.iter().map(|s| s.symbol.clone()).collect(),
            actual: actual.symbols.iter().map(|s| s.symbol.clone()).collect(),
        });
    } else {
        // First verify same set & tie order vs score bits.
        for (i, (e, a)) in expected.symbols.iter().zip(actual.symbols.iter()).enumerate() {
            if e.repository != a.repository || e.symbol != a.symbol || e.revision_id != a.revision_id || e.generation_id != a.generation_id {
                // Check if this is purely a tie reorder on equal score bits.
                if e.score.to_bits() == a.score.to_bits() && actual.symbols.iter().any(|x| x.symbol == e.symbol) {
                    errors.push(ParityMismatch::TieOrderMismatch {
                        expected: expected.symbols.iter().map(|s| s.symbol.clone()).collect(),
                        actual: actual.symbols.iter().map(|s| s.symbol.clone()).collect(),
                    });
                    break;
                }
                errors.push(ParityMismatch::SymbolOrRepoMismatch {
                    index: i,
                    expected: format!("{}::{}@{}#{}", e.repository, e.symbol, e.revision_id, e.generation_id),
                    actual: format!("{}::{}@{}#{}", a.repository, a.symbol, a.revision_id, a.generation_id),
                });
            }
            if e.score.to_bits() != a.score.to_bits() {
                errors.push(ParityMismatch::ScoreBitMismatch {
                    symbol: e.symbol.clone(),
                    expected_bits: e.score.to_bits(),
                    actual_bits: a.score.to_bits(),
                });
            }
        }
    }

    if expected.slices.len() != actual.slices.len() {
        errors.push(ParityMismatch::SliceSha256OrBytesMismatch {
            id: "count".into(),
            expected: expected.slices.len().to_string(),
            actual: actual.slices.len().to_string(),
        });
    } else {
        for (e, a) in expected.slices.iter().zip(actual.slices.iter()) {
            if e != a {
                errors.push(ParityMismatch::SliceSha256OrBytesMismatch {
                    id: e.id.clone(),
                    expected: format!("{}:{}:{}", e.revision_id, e.bytes, e.sha256),
                    actual: format!("{}:{}:{}", a.revision_id, a.bytes, a.sha256),
                });
            }
        }
    }

    if expected.edges != actual.edges {
        errors.push(ParityMismatch::EdgeMismatch {
            expected: expected.edges.clone(),
            actual: actual.edges.clone(),
        });
    }
    if expected.denied_refs != actual.denied_refs {
        errors.push(ParityMismatch::DeniedRefMismatch {
            expected: expected.denied_refs.clone(),
            actual: actual.denied_refs.clone(),
        });
    }
    if expected.generation_skew_detected != actual.generation_skew_detected {
        errors.push(ParityMismatch::SkewFlagMismatch {
            expected: expected.generation_skew_detected,
            actual: actual.generation_skew_detected,
        });
    }

    if errors.is_empty() {
        Ok(())
    } else {
        Err(errors)
    }
}

/// Inject each of the 6 required corruption seeds and prove every one fails parity.
pub fn verify_six_corruption_seeds(clean: &TaskAnswerKey) -> Vec<(&'static str, Vec<ParityMismatch>)> {
    let mut results = Vec::new();

    // 1. wrong_symbol_in_right_repo
    let mut s1 = clean.clone();
    s1.symbols[0].symbol = "WrongSymbolInSameRepo::bad".to_string();
    results.push(("wrong_symbol_in_right_repo", check_parity(clean, &s1).unwrap_err()));

    // 2. wrong_generation
    let mut s2 = clean.clone();
    s2.generation_pin = format!("{}-stale", clean.generation_pin);
    results.push(("wrong_generation", check_parity(clean, &s2).unwrap_err()));

    // 3. changed_byte
    let mut s3 = clean.clone();
    let mut ch: Vec<char> = s3.slices[0].sha256.chars().collect();
    ch[0] = if ch[0] == 'a' { 'b' } else { 'a' };
    s3.slices[0].sha256 = ch.into_iter().collect();
    results.push(("changed_byte", check_parity(clean, &s3).unwrap_err()));

    // 4. reversed_edge
    let mut s4 = clean.clone();
    if let Some(edge) = s4.edges.first_mut() {
        std::mem::swap(&mut edge.from, &mut edge.to);
    }
    results.push(("reversed_edge", check_parity(clean, &s4).unwrap_err()));

    // 5. altered_score_bit
    let mut s5 = clean.clone();
    let bits = s5.symbols[0].score.to_bits() ^ 1;
    s5.symbols[0].score = f64::from_bits(bits);
    results.push(("altered_score_bit", check_parity(clean, &s5).unwrap_err()));

    // 6. reordered_tie
    let mut s6 = clean.clone();
    let tie_len = s6.symbols.len();
    if tie_len >= 2 {
        s6.symbols.swap(tie_len - 2, tie_len - 1);
    }
    results.push(("reordered_tie", check_parity(clean, &s6).unwrap_err()));

    results
}
