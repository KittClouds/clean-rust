//! WILD-02 schemas, evaluation-only adversarial metadata, and gold graph edge truth labels.
//!
//! Re-exports the `phoenix.qps.residual-workload/v1` and `phoenix.qps.residual-witnesses/v1`
//! types directly from `phoenix-wild-01` while adding WILD-02 track, regime, and gold edge audit types.

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

pub use phoenix_wild_01::schema::{
    validate_contract, Facts, Foil, FoilKind, Hints, Judgment, Kind, Locator, Occurrence, Outcome,
    Passage, Query, Shape, SplitName, TemporalProvenance, Validity, Witness, Witnesses, Workload,
    BYTE_BUDGET, COMPARISON_DEPTH, INTERNAL_POOL_CAP, ITEM_BUDGET, PRIMARY_DEPTH, SHORTLIST_CAP,
};

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Track {
    Ordinary,
    Adversarial,
}

impl Track {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Ordinary => "ordinary",
            Self::Adversarial => "adversarial",
        }
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize)]
pub enum Wild02Regime {
    // Ordinary track (control baseline)
    Ord1Current,
    Ord2Historical,
    Ord3Transition,
    Ord4Synthesis,
    Ord5RoleFoil,
    Ord6Conflict,
    Ord7Negative,
    Ord8Insufficient,
    // Adversarial track (false-witness & deceptive graph challenges)
    Adv1CrossNamespaceChimera,
    Adv2CodeFreeAliasAndParaphrase,
    Adv3BitemporalRetroactiveAndGap,
    Adv4QuotedRefutationAndCyclic,
    Adv5JointlyInconsistentPreconditions,
    Adv6CounterevidenceRevocationTrap,
}

impl Wild02Regime {
    pub const ALL: [Wild02Regime; 14] = [
        Self::Ord1Current,
        Self::Ord2Historical,
        Self::Ord3Transition,
        Self::Ord4Synthesis,
        Self::Ord5RoleFoil,
        Self::Ord6Conflict,
        Self::Ord7Negative,
        Self::Ord8Insufficient,
        Self::Adv1CrossNamespaceChimera,
        Self::Adv2CodeFreeAliasAndParaphrase,
        Self::Adv3BitemporalRetroactiveAndGap,
        Self::Adv4QuotedRefutationAndCyclic,
        Self::Adv5JointlyInconsistentPreconditions,
        Self::Adv6CounterevidenceRevocationTrap,
    ];

    pub fn track(self) -> Track {
        match self {
            Self::Ord1Current
            | Self::Ord2Historical
            | Self::Ord3Transition
            | Self::Ord4Synthesis
            | Self::Ord5RoleFoil
            | Self::Ord6Conflict
            | Self::Ord7Negative
            | Self::Ord8Insufficient => Track::Ordinary,
            _ => Track::Adversarial,
        }
    }

    pub fn code(self) -> &'static str {
        match self {
            Self::Ord1Current => "Ord1_Current",
            Self::Ord2Historical => "Ord2_Historical",
            Self::Ord3Transition => "Ord3_Transition",
            Self::Ord4Synthesis => "Ord4_Synthesis",
            Self::Ord5RoleFoil => "Ord5_RoleFoil",
            Self::Ord6Conflict => "Ord6_Conflict",
            Self::Ord7Negative => "Ord7_Negative",
            Self::Ord8Insufficient => "Ord8_Insufficient",
            Self::Adv1CrossNamespaceChimera => "Adv1_CrossNamespace_Chimera",
            Self::Adv2CodeFreeAliasAndParaphrase => "Adv2_CodeFree_Alias_Paraphrase",
            Self::Adv3BitemporalRetroactiveAndGap => "Adv3_Bitemporal_Retroactive_Gap",
            Self::Adv4QuotedRefutationAndCyclic => "Adv4_Quoted_Refutation_Cyclic",
            Self::Adv5JointlyInconsistentPreconditions => "Adv5_Jointly_Inconsistent_Preconditions",
            Self::Adv6CounterevidenceRevocationTrap => "Adv6_Counterevidence_Revocation_Trap",
        }
    }
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, Hash, Ord, PartialEq, PartialOrd, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum GoldEdgeLabel {
    ValidSupportEdge,
    SpuriousNamespaceCollision,
    SpuriousTemporalCoincidence,
    SpuriousCyclicOrUnratified,
    SpuriousIncompatiblePrecondition,
    SpuriousQuotedOrContextRef,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct GoldEdgeRecord {
    pub from_id: u64,
    pub to_id: u64,
    pub label: GoldEdgeLabel,
    pub reason: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Wild02QueryMeta {
    pub query_id: String,
    pub track: Track,
    pub regime: Wild02Regime,
    pub subcase: String,
    pub template_id: String,
    pub subject_entity: String,
    pub object_entity: String,
    pub org_namespace: String,
    pub expected_valid_edges: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
pub struct Wild02Split {
    pub split: SplitName,
    pub seed: u64,
    pub workload: Workload,
    pub witnesses: Witnesses,
    pub query_meta: BTreeMap<String, Wild02QueryMeta>,
    pub gold_edges: Vec<GoldEdgeRecord>,
    pub entity_vocab: BTreeSet<String>,
    pub template_vocab: BTreeSet<String>,
    pub source_vocab: BTreeSet<String>,
    pub family_vocab: BTreeSet<String>,
}
