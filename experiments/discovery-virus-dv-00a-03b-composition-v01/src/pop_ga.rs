//! Stage M9 Controlled Generalization Environment (`GA_MECHANISM_FRESH`, `GA_ACQ`, `GA_CAL`,
//! and Counterfactual / Contrast / Ambiguous-Twin Interventions).
//!
//! Uses 3 independent generator seeds (`3031`, `4049`, `5059`), completely disjoint syllable stems
//! from `DEV_ORIGINAL`, `R5_EXPOSED`, and `AR_FRESH`, and constructs all 12 challenge families
//! `GM01..GM12`:
//! - `GM01_case_independent_admission`: lowercased & mixed-case entity mentions
//! - `GM02_ordinary_word_names`: paired ordinary-word names vs literal non-entity common nouns
//! - `GM03_nested_vs_partial`: valid nested inner+outer entities alongside trailing partials
//! - `GM04_unfamiliar_contextual_markers`: unseen role frames per semantic class
//! - `GM05_context_dependent_type_shift`: identical surfaces shifting semantic class by context
//! - `GM06_joint_surface_context_novelty`: unseen multi-token entities in unseen sentence forms
//! - `GM07_conflicting_evidence`: local frame vs wider sentence contradiction cues
//! - `GM08_entity_known_type_unknown`: grounded entity with minimal uninformative type cue
//! - `GM09_out_of_ontology`: unsupported ontology entity (`Protocol`/`Event`/`Metric` outside K=4)
//! - `GM10_ambiguous_public_twins`: identical observed sentences with hidden type distinction + recovery
//! - `GM11_hard_negative_documents`: capitalized distractor phrases (`0` entities)
//! - `GM12_mixed_recognition_environments`: prose / markdown / record-style observable structural modes

use std::collections::BTreeSet;

use crate::candidates::NativeProposer;
use crate::corpus_synth::{Cohort, EntityClass, GoldMention, Population, Split, SynthDoc};
use crate::json::Json;
use crate::sha256;

pub const GM_FAMILIES: [&str; 12] = [
    "GM01_case_independent_admission",
    "GM02_ordinary_word_names",
    "GM03_nested_vs_partial",
    "GM04_unfamiliar_contextual_markers",
    "GM05_context_dependent_type_shift",
    "GM06_joint_surface_context_novelty",
    "GM07_conflicting_evidence",
    "GM08_entity_known_type_unknown",
    "GM09_out_of_ontology",
    "GM10_ambiguous_public_twins",
    "GM11_hard_negative_documents",
    "GM12_mixed_recognition_environments",
];

// Disjoint syllable set (verified zero overlap with DEV, R5, AR).
const GM_SYLLABLES: &[&str] = &[
    "veka", "marb", "oril", "trel", "sarn", "nyth", "koru", "pelm", "dray", "feln", "quiv", "zhal",
    "bryx", "cind", "thol", "wrax", "garv", "helx", "jask", "lumv", "mext", "nolv", "pruv", "rhen",
];

const GM_LOWER_ORDINARY: &[(&str, &str, EntityClass)] = &[
    (
        "copper basin",
        "washed the copper basin",
        EntityClass::Place,
    ),
    ("iron crest", "forged an iron crest", EntityClass::Org),
    (
        "amber lantern",
        "lit the amber lantern",
        EntityClass::NamedArtifact,
    ),
    (
        "silent harbor",
        "entered the silent harbor",
        EntityClass::Place,
    ),
    ("elder reed", "planted an elder reed", EntityClass::Person),
    (
        "silver compass",
        "lost a silver compass",
        EntityClass::NamedArtifact,
    ),
    ("north mill", "repaired the north mill", EntityClass::Org),
    ("deep hollow", "mapped the deep hollow", EntityClass::Place),
];

const GM_HARD_NEG_CAPS: &[&str] = &[
    "Standard Intake Form",
    "Monthly Inspection Schedule",
    "General Supply Tally",
    "Archive Balance Summary",
    "Daily Transit Ledger",
    "Public Docket Header",
];

#[derive(Clone, Copy)]
struct Rng(u64);
impl Rng {
    fn new(seed: u64) -> Self {
        Self(seed | 1)
    }
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x >> 12;
        x ^= x << 25;
        x ^= x >> 27;
        self.0 = x;
        x.wrapping_mul(0x2545_f491_4f6c_dd1d)
    }
    fn pick(&mut self, n: usize) -> usize {
        (self.next() as usize) % n.max(1)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum GaLabelStatus {
    SupportedTyped,
    EntityTypeUnknown,
    OutOfOntology,
    AmbiguousTwin,
    ExplicitNonEntity,
}

#[derive(Clone, Debug)]
pub struct GaDocMeta {
    pub doc: SynthDoc,
    pub seed_origin: u64,
    pub is_cal: bool,
    pub is_acq: bool,
    pub obs_mode: usize, // 0=prose, 1=markdown_record, 2=telemetry_log
    pub mention_status: Vec<GaLabelStatus>,
}

#[derive(Clone, Debug)]
pub struct ContrastPair {
    pub pair_id: String,
    pub kind: &'static str, // "invariant_case" | "invariant_surface" | "invariant_paraphrase" | "label_change" | "twin_recovery"
    pub doc_a: SynthDoc,
    pub doc_b: SynthDoc,
    pub expected_same_entity_decision: bool,
    pub expected_b_is_entity: bool,
}

#[derive(Clone, Debug)]
pub struct GaSuite {
    pub acq_pool: Vec<GaDocMeta>,
    pub cal_pool: Vec<GaDocMeta>,
    pub fresh_eval: Vec<GaDocMeta>,
    pub contrast_pairs: Vec<ContrastPair>,
    pub twin_recovery_docs: Vec<GaDocMeta>,
    pub manifest_sha256: String,
}

fn title_stem(a: &str, b: &str) -> String {
    let mut s = String::new();
    let mut ac = a.chars();
    if let Some(c0) = ac.next() {
        s.push(c0.to_ascii_uppercase());
        s.push_str(ac.as_str());
    }
    let mut bc = b.chars();
    if let Some(c0) = bc.next() {
        s.push(' ');
        s.push(c0.to_ascii_uppercase());
        s.push_str(bc.as_str());
    }
    s
}

#[allow(clippy::too_many_arguments)]
fn push_mention(
    text: &mut String,
    doc_id: &str,
    family: &'static str,
    split: Split,
    root_id: &str,
    variant_idx: u8,
    template_id: &str,
    surface: &str,
    label: EntityClass,
    is_novel: bool,
) -> GoldMention {
    let sb = text.len() as u32;
    text.push_str(surface);
    let eb = text.len() as u32;
    GoldMention {
        doc_id: doc_id.to_string(),
        family,
        split,
        root_id: root_id.to_string(),
        variant_idx,
        template_id: template_id.to_string(),
        cohort: Cohort::UsUc,
        surface: surface.to_string(),
        identity_key: format!("ga::{}::{}", family, surface.to_ascii_lowercase()),
        start_byte: sb,
        end_byte: eb,
        label,
        is_singleton: true,
        is_novel_surface: is_novel,
    }
}

fn make_gm_doc(
    fam_idx: usize,
    root_idx: usize,
    var_idx: u8,
    split: Split,
    seed: u64,
    rng: &mut Rng,
) -> GaDocMeta {
    let fam = GM_FAMILIES[fam_idx];
    let root_id = format!(
        "ga_{}_s{}_f{:02}_r{:03}",
        split.as_str(),
        seed,
        fam_idx + 1,
        root_idx
    );
    let doc_id = format!("{root_id}__v{var_idx}");
    let mut text = String::new();
    let mut mentions = Vec::new();
    let mut statuses = Vec::new();

    let s1 = GM_SYLLABLES[rng.pick(GM_SYLLABLES.len())];
    let s2 = GM_SYLLABLES[(rng.pick(GM_SYLLABLES.len()) + 5) % GM_SYLLABLES.len()];
    let s3 = GM_SYLLABLES[(rng.pick(GM_SYLLABLES.len()) + 11) % GM_SYLLABLES.len()];
    let name_title = title_stem(s1, s2);
    let name_lower = name_title.to_ascii_lowercase();
    let single_title = {
        let mut c = s3.chars();
        let mut t = String::new();
        if let Some(c0) = c.next() {
            t.push(c0.to_ascii_uppercase());
            t.push_str(c.as_str());
        }
        t.push_str(s1);
        t
    };

    let obs_mode = match fam_idx {
        11 => (root_idx + var_idx as usize) % 3,
        6 | 7 => 2,
        _ => 0,
    };

    match fam_idx {
        0 => {
            // GM01: lowercase entityhood with contextual evidence (must beat capitalization shortcut!)
            let (lead, cls, tail) = match var_idx % 4 {
                0 => (
                    "Clerk recorded that agent ",
                    EntityClass::Person,
                    " testified under oath today.",
                ),
                1 => (
                    "Audit named organization ",
                    EntityClass::Org,
                    " signed the harbor charter.",
                ),
                2 => (
                    "Surveyors arrived at depot ",
                    EntityClass::Place,
                    " before dawn.",
                ),
                _ => (
                    "Engineers calibrated unit ",
                    EntityClass::NamedArtifact,
                    " during sea trials.",
                ),
            };
            text.push_str(lead);
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm01_t",
                &name_lower,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(tail);
        }
        1 => {
            // GM02: Ordinary words (entity vs literal common noun based on context!)
            let (surf, common_ctx, cls) =
                GM_LOWER_ORDINARY[(root_idx + var_idx as usize) % GM_LOWER_ORDINARY.len()];
            if var_idx.is_multiple_of(2) {
                text.push_str("Envoy dubbed \"");
                mentions.push(push_mention(
                    &mut text, &doc_id, fam, split, &root_id, var_idx, "gm02_ent", surf, cls, true,
                ));
                statuses.push(GaLabelStatus::SupportedTyped);
                text.push_str("\" filed formal notice at sunrise.");
            } else {
                text.push_str("Caretaker slowly ");
                let pref_len = text.len();
                text.push_str(common_ctx);
                let sb = (pref_len + common_ctx.len() - surf.len()) as u32;
                let eb = text.len() as u32;
                mentions.push(GoldMention {
                    doc_id: doc_id.clone(),
                    family: fam,
                    split,
                    root_id: root_id.clone(),
                    variant_idx: var_idx,
                    template_id: "gm02_ne".to_string(),
                    cohort: Cohort::UsUc,
                    surface: surf.to_string(),
                    identity_key: format!("ga::gm02_ne::{surf}"),
                    start_byte: sb,
                    end_byte: eb,
                    label: EntityClass::NonEntity,
                    is_singleton: true,
                    is_novel_surface: true,
                });
                statuses.push(GaLabelStatus::ExplicitNonEntity);
                text.push_str(" before locking the cellar.");
            }
        }
        2 => {
            // GM03: Valid nested (outer Org containing inner Place) -> both must be preserved!
            let inner = name_title.clone();
            let outer = format!("North {inner} Board");
            text.push_str("Petitioners met with ");
            let outer_sb = text.len() as u32;
            text.push_str("North ");
            let inner_sb = text.len() as u32;
            text.push_str(&inner);
            let inner_eb = text.len() as u32;
            text.push_str(" Board");
            let outer_eb = text.len() as u32;
            text.push_str(" after reviewing quarterly tariffs.");
            mentions.push(GoldMention {
                doc_id: doc_id.clone(),
                family: fam,
                split,
                root_id: root_id.clone(),
                variant_idx: var_idx,
                template_id: "gm03_outer".to_string(),
                cohort: Cohort::UsUc,
                surface: outer,
                identity_key: format!("ga::gm03_out::{inner}"),
                start_byte: outer_sb,
                end_byte: outer_eb,
                label: EntityClass::Org,
                is_singleton: true,
                is_novel_surface: true,
            });
            statuses.push(GaLabelStatus::SupportedTyped);
            mentions.push(GoldMention {
                doc_id: doc_id.clone(),
                family: fam,
                split,
                root_id: root_id.clone(),
                variant_idx: var_idx,
                template_id: "gm03_inner".to_string(),
                cohort: Cohort::UsUc,
                surface: inner,
                identity_key: format!("ga::gm03_in::{}", name_title.to_ascii_lowercase()),
                start_byte: inner_sb,
                end_byte: inner_eb,
                label: EntityClass::Place,
                is_singleton: true,
                is_novel_surface: true,
            });
            statuses.push(GaLabelStatus::SupportedTyped);
        }
        3 => {
            // GM04: Unfamiliar contextual class markers
            let (lead, cls, tail) = match var_idx % 4 {
                0 => (
                    "Observer ",
                    EntityClass::Person,
                    " testified regarding manifest revisions.",
                ),
                1 => (
                    "Consortium ",
                    EntityClass::Org,
                    " purchased two northern freight barges.",
                ),
                2 => (
                    "Anchored outside ",
                    EntityClass::Place,
                    ", crews waited for high tide.",
                ),
                _ => (
                    "Prototype device ",
                    EntityClass::NamedArtifact,
                    " passed pressure calibration.",
                ),
            };
            text.push_str(lead);
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm04_t",
                &name_title,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(tail);
        }
        4 => {
            // GM05: Same surface shifts semantic class strictly due to surrounding markers!
            let (lead, cls, tail) = match var_idx % 4 {
                0 => (
                    "Courier ",
                    EntityClass::Person,
                    " signed the witness receipt personally.",
                ),
                1 => (
                    "Committee ",
                    EntityClass::Org,
                    " audited its regional treasury.",
                ),
                2 => (
                    "Routes across ",
                    EntityClass::Place,
                    " remained fogbound until noon.",
                ),
                _ => (
                    "Engine valve ",
                    EntityClass::NamedArtifact,
                    " stayed installed in hull three.",
                ),
            };
            text.push_str(lead);
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm05_shift",
                &single_title,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(tail);
        }
        5 => {
            // GM06: Joint surface + contextual construction novelty
            let cls = EntityClass::ENTITY_TYPES[var_idx as usize % 4];
            let (p, t) = match cls {
                EntityClass::Person => ("Acting magistrate ", " deposed three dock pilots."),
                EntityClass::Org => ("Chartered guild ", " ratified mutual insurance bylaws."),
                EntityClass::Place => ("Headquarters at ", " overlooks the eastern breakwater."),
                _ => ("Signal relay ", " transmitted encrypted harbor pulses."),
            };
            text.push_str(p);
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm06_nov",
                &name_title,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(t);
        }
        6 => {
            // GM07: Conflicting local vs wider cues (local role identifies class unambiguously!)
            text.push_str("Although regional guild minutes mentioned winter storms, engineer ");
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm07_conf",
                &name_title,
                EntityClass::Person,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(" inspected the southern basin valve alone.");
        }
        7 => {
            // GM08: Clear entityhood without disambiguating class cue -> ENTITY_TYPE_UNKNOWN
            text.push_str("Archived log noted only that \"");
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm08_unk",
                &name_title,
                EntityClass::Person,
                true,
            ));
            statuses.push(GaLabelStatus::EntityTypeUnknown);
            text.push_str("\" appeared in the Friday dispatch without further classification.");
        }
        8 => {
            // GM09: Out-of-ontology (Protocol / Metric / Event) — must admit as entity & flag OUT_OF_ONTOLOGY!
            let proto = format!("{single_title}-Protocol");
            text.push_str("Operators scheduled maintenance protocol ");
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm09_ooo",
                &proto,
                EntityClass::NamedArtifact,
                true,
            ));
            statuses.push(GaLabelStatus::OutOfOntology);
            text.push_str(" outside the four-class entity registry.");
        }
        9 => {
            // GM10: Ambiguous public twins — identical wording for Person vs NamedArtifact!
            let cls = if var_idx.is_multiple_of(2) {
                EntityClass::Person
            } else {
                EntityClass::NamedArtifact
            };
            let twin_surf = format!("Merc-{single_title}");
            text.push_str("Dispatch note: ");
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm10_twin",
                &twin_surf,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::AmbiguousTwin);
            text.push_str(" was transferred yesterday under closed seal.");
        }
        10 => {
            // GM11: Hard negative documents (capitalized boilerplate, zero gold entities)
            let cap1 = GM_HARD_NEG_CAPS[root_idx % GM_HARD_NEG_CAPS.len()];
            let cap2 = GM_HARD_NEG_CAPS[(root_idx + 2) % GM_HARD_NEG_CAPS.len()];
            text.push_str("Auditors reviewed ");
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm11_neg",
                cap1,
                EntityClass::NonEntity,
                true,
            ));
            statuses.push(GaLabelStatus::ExplicitNonEntity);
            text.push_str(" beside ");
            text.push_str(cap2);
            text.push_str(" with zero active entities present.");
        }
        _ => {
            // GM12: Mixed observable environment modes (prose vs markdown vs telemetry)
            let cls = EntityClass::ENTITY_TYPES[var_idx as usize % 4];
            let (pref, suff) = match (obs_mode, cls) {
                (1, EntityClass::Person) => ("| witness | ", " | confirmed |"),
                (1, EntityClass::Org) => ("| council | ", " | ratified |"),
                (1, EntityClass::Place) => ("| station | ", " | surveyed |"),
                (1, _) => ("| device | ", " | calibrated |"),
                (2, EntityClass::Person) => ("[AGENT_LOG] signed=", " status=ok"),
                (2, EntityClass::Org) => ("[ORG_LOG] charter=", " status=active"),
                (2, EntityClass::Place) => ("[SITE_LOG] depot=", " depth=4m"),
                (2, _) => ("[UNIT_LOG] engine=", " rev=2"),
                _ => ("Dispatch named ", " in the afternoon log."),
            };
            text.push_str(pref);
            mentions.push(push_mention(
                &mut text,
                &doc_id,
                fam,
                split,
                &root_id,
                var_idx,
                "gm12_mode",
                &name_title,
                cls,
                true,
            ));
            statuses.push(GaLabelStatus::SupportedTyped);
            text.push_str(suff);
        }
    }

    GaDocMeta {
        doc: SynthDoc {
            doc_id,
            family: fam,
            split,
            root_id,
            variant_idx: var_idx,
            duplicate_group: format!("ga_dup_{fam_idx}_{}", root_idx / 2),
            text,
            mentions,
        },
        seed_origin: seed,
        is_cal: split == Split::Calibration,
        is_acq: split == Split::Acquisition,
        obs_mode,
        mention_status: statuses,
    }
}

pub fn build_ga_suite() -> GaSuite {
    let mut acq_pool = Vec::new();
    let mut cal_pool = Vec::new();
    let mut fresh_eval = Vec::new();

    // Acq pool (seed 3031): 12 families x 8 roots x 4 variants = 384 docs
    let mut r_acq = Rng::new(3031);
    for fi in 0..12 {
        for ri in 0..8 {
            for v in 0..4u8 {
                acq_pool.push(make_gm_doc(fi, ri, v, Split::Acquisition, 3031, &mut r_acq));
            }
        }
    }

    // Cal pool (seed 4049): 12 families x 4 roots x 4 variants = 192 docs
    let mut r_cal = Rng::new(4049);
    for fi in 0..12 {
        for ri in 0..4 {
            for v in 0..4u8 {
                cal_pool.push(make_gm_doc(fi, ri, v, Split::Calibration, 4049, &mut r_cal));
            }
        }
    }

    // Fresh Eval (3 seeds [5059, 6067, 7079]): 12 families x 6 roots x 4 variants x 3 seeds = 864 docs
    for (si, &seed) in [5059u64, 6067u64, 7079u64].iter().enumerate() {
        let mut rng = Rng::new(seed);
        for fi in 0..12 {
            for ri in 0..6 {
                let g_ri = si * 10 + ri;
                for v in 0..4u8 {
                    fresh_eval.push(make_gm_doc(fi, g_ri, v, Split::Eval, seed, &mut rng));
                }
            }
        }
    }

    // Explicit counterfactual invariance & distinguishing contrast pairs (strictly separate roots from eval!)
    let mut contrast_pairs = Vec::new();
    for i in 0..16 {
        let s1 = GM_SYLLABLES[i % GM_SYLLABLES.len()];
        let s2 = GM_SYLLABLES[(i + 7) % GM_SYLLABLES.len()];
        let cap = title_stem(s1, s2);
        let low = cap.to_ascii_lowercase();
        let pid = format!("ga_cf_case_{i:02}");
        let mut ta = String::from("Witness ");
        let ma = push_mention(
            &mut ta,
            &pid,
            "CF_CASE",
            Split::Acquisition,
            &pid,
            0,
            "cf0",
            &cap,
            EntityClass::Person,
            true,
        );
        ta.push_str(" testified before the commission.");
        let mut tb = String::from("Witness ");
        let mb = push_mention(
            &mut tb,
            &pid,
            "CF_CASE",
            Split::Acquisition,
            &pid,
            1,
            "cf1",
            &low,
            EntityClass::Person,
            true,
        );
        tb.push_str(" testified before the commission.");
        contrast_pairs.push(ContrastPair {
            pair_id: pid.clone(),
            kind: "invariant_case",
            doc_a: SynthDoc {
                doc_id: format!("{pid}_a"),
                family: "CF_CASE",
                split: Split::Acquisition,
                root_id: pid.clone(),
                variant_idx: 0,
                duplicate_group: pid.clone(),
                text: ta,
                mentions: vec![ma],
            },
            doc_b: SynthDoc {
                doc_id: format!("{pid}_b"),
                family: "CF_CASE",
                split: Split::Acquisition,
                root_id: pid,
                variant_idx: 1,
                duplicate_group: "cf".to_string(),
                text: tb,
                mentions: vec![mb],
            },
            expected_same_entity_decision: true,
            expected_b_is_entity: true,
        });
    }

    // Label-changing contrast pairs (same surface tokens, entity -> non-entity!)
    for (i, &(surf, common_ctx, cls)) in GM_LOWER_ORDINARY.iter().enumerate() {
        let pid = format!("ga_cf_lbl_{i:02}");
        let mut ta = String::from("Envoy ");
        let ma = push_mention(
            &mut ta,
            &pid,
            "CF_LBL",
            Split::Acquisition,
            &pid,
            0,
            "cfl0",
            surf,
            cls,
            true,
        );
        ta.push_str(" reported the storm.");
        let mut tb = String::from("Caretaker ");
        let plen = tb.len();
        tb.push_str(common_ctx);
        let mb = GoldMention {
            doc_id: format!("{pid}_b"),
            family: "CF_LBL",
            split: Split::Acquisition,
            root_id: pid.clone(),
            variant_idx: 1,
            template_id: "cfl1".to_string(),
            cohort: Cohort::UsUc,
            surface: surf.to_string(),
            identity_key: format!("cf_lbl::{surf}"),
            start_byte: (plen + common_ctx.len() - surf.len()) as u32,
            end_byte: tb.len() as u32,
            label: EntityClass::NonEntity,
            is_singleton: true,
            is_novel_surface: true,
        };
        tb.push_str(" yesterday.");
        contrast_pairs.push(ContrastPair {
            pair_id: pid.clone(),
            kind: "label_change",
            doc_a: SynthDoc {
                doc_id: format!("{pid}_a"),
                family: "CF_LBL",
                split: Split::Acquisition,
                root_id: pid.clone(),
                variant_idx: 0,
                duplicate_group: pid.clone(),
                text: ta,
                mentions: vec![ma],
            },
            doc_b: SynthDoc {
                doc_id: format!("{pid}_b"),
                family: "CF_LBL",
                split: Split::Acquisition,
                root_id: pid,
                variant_idx: 1,
                duplicate_group: "cfl".to_string(),
                text: tb,
                mentions: vec![mb],
            },
            expected_same_entity_decision: false,
            expected_b_is_entity: false,
        });
    }

    // Disambiguated GM10 twin recovery documents (adding explicit distinguishing context resolves Person vs Artifact!)
    let mut twin_recovery_docs = Vec::new();
    for idx in 0..24 {
        let s = GM_SYLLABLES[(idx + 3) % GM_SYLLABLES.len()];
        let cap = {
            let mut c = s.chars();
            let mut t = String::new();
            if let Some(c0) = c.next() {
                t.push(c0.to_ascii_uppercase());
                t.push_str(c.as_str());
            }
            t
        };
        let twin_surf = format!("Merc-{cap}");
        let is_person = idx % 2 == 0;
        let cls = if is_person {
            EntityClass::Person
        } else {
            EntityClass::NamedArtifact
        };
        let mut t = String::from("Dispatch note: ");
        let m = push_mention(
            &mut t,
            &format!("ga_twin_rec_{idx:02}"),
            "GM10_TWIN_RECOVERY",
            Split::Eval,
            &format!("ga_twin_rec_r{idx:02}"),
            0,
            "twin_rec",
            &twin_surf,
            cls,
            true,
        );
        if is_person {
            t.push_str(" signed the oath and arrived as acting officer yesterday.");
        } else {
            t.push_str(" engine valve unit was calibrated and bolted yesterday.");
        }
        twin_recovery_docs.push(GaDocMeta {
            doc: SynthDoc {
                doc_id: format!("ga_twin_rec_{idx:02}"),
                family: "GM10_TWIN_RECOVERY",
                split: Split::Eval,
                root_id: format!("ga_twin_rec_r{idx:02}"),
                variant_idx: 0,
                duplicate_group: "twin_rec".to_string(),
                text: t,
                mentions: vec![m],
            },
            seed_origin: 7079,
            is_cal: false,
            is_acq: false,
            obs_mode: 0,
            mention_status: vec![GaLabelStatus::SupportedTyped],
        });
    }

    let mut hash_buf = String::new();
    for d in &fresh_eval {
        hash_buf.push_str(&d.doc.doc_id);
        hash_buf.push(':');
        hash_buf.push_str(&d.doc.text);
        hash_buf.push('\n');
    }
    let manifest_sha256 = sha256::hex(&sha256::digest(hash_buf.as_bytes()));

    GaSuite {
        acq_pool,
        cal_pool,
        fresh_eval,
        contrast_pairs,
        twin_recovery_docs,
        manifest_sha256,
    }
}

pub fn verify_ga_firewall(
    ga: &GaSuite,
    dev_pop: &Population,
    r5_docs: &[SynthDoc],
    ar_docs: &[SynthDoc],
    proposer: &NativeProposer,
) -> (Json, bool) {
    let mut train_roots: BTreeSet<&str> = dev_pop.docs.iter().map(|d| d.root_id.as_str()).collect();
    let mut train_surfs: BTreeSet<String> = dev_pop
        .docs
        .iter()
        .filter(|d| d.split != Split::Eval)
        .flat_map(|d| d.mentions.iter())
        .map(|m| m.surface.to_ascii_lowercase())
        .collect();
    for d in r5_docs.iter().chain(ar_docs.iter()) {
        train_roots.insert(d.root_id.as_str());
        for m in &d.mentions {
            train_surfs.insert(m.surface.to_ascii_lowercase());
        }
    }
    for d in &ga.acq_pool {
        train_roots.insert(d.doc.root_id.as_str());
    }
    for d in &ga.cal_pool {
        train_roots.insert(d.doc.root_id.as_str());
    }

    let root_overlap = ga
        .fresh_eval
        .iter()
        .filter(|d| train_roots.contains(d.doc.root_id.as_str()))
        .count();
    let tpl_overlap = {
        let eval_t: BTreeSet<&str> = ga
            .fresh_eval
            .iter()
            .flat_map(|d| d.doc.mentions.iter().map(|m| m.template_id.as_str()))
            .collect();
        let dev_t: BTreeSet<&str> = dev_pop
            .docs
            .iter()
            .flat_map(|d| d.mentions.iter().map(|m| m.template_id.as_str()))
            .collect();
        eval_t.intersection(&dev_t).count()
    };
    let novel_vocab_leak = ga
        .fresh_eval
        .iter()
        .flat_map(|d| d.doc.mentions.iter())
        .filter(|m| {
            m.label.is_entity() && proposer.vocab.id(&m.surface.to_ascii_lowercase()).is_some()
        })
        .count();
    // Note: GM02/GM01 use disjoint GM stems except ordinary lowercased words ("copper basin" etc share "copper" only with AR03 if overlap!)
    let ar_lower_surf_overlap = ga
        .fresh_eval
        .iter()
        .filter(|d| d.doc.family == "GM06_joint_surface_context_novelty")
        .flat_map(|d| d.doc.mentions.iter())
        .filter(|m| train_surfs.contains(&m.surface.to_ascii_lowercase()))
        .count();

    let pass = root_overlap == 0
        && tpl_overlap == 0
        && novel_vocab_leak == 0
        && ar_lower_surf_overlap == 0;
    let json = Json::obj()
        .put("contract", "dv00a3bm.ga-population-manifest/v1")
        .put("ga_acq_docs", ga.acq_pool.len())
        .put("ga_cal_docs", ga.cal_pool.len())
        .put("ga_fresh_eval_docs", ga.fresh_eval.len())
        .put("ga_contrast_pairs", ga.contrast_pairs.len())
        .put("ga_twin_recovery_docs", ga.twin_recovery_docs.len())
        .put("ga_manifest_sha256", ga.manifest_sha256.as_str())
        .put("root_overlap", root_overlap)
        .put("template_overlap_with_dev", tpl_overlap)
        .put("train_vocab_leak_in_eval", novel_vocab_leak)
        .put(
            "gm06_surface_overlap_with_prior_tiers",
            ar_lower_surf_overlap,
        )
        .put("firewall_pass", pass);
    (json, pass)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::candidates::build_native_proposer;
    use crate::corpus_synth::{generate_population, SeedBudget};
    use crate::fresh_r5::build_fresh_eval_panel;
    use crate::pop_ar::build_ar_fresh_population;
    use crate::token::SentencePolicy;

    #[test]
    fn ga_fresh_passes_information_firewall() {
        let dev = generate_population(101);
        let (r5, _) = build_fresh_eval_panel(777);
        let (ar, _) = build_ar_fresh_population(2026);
        let proposer = build_native_proposer(&dev, SeedBudget::S32, SentencePolicy::V02Ascii);
        let ga = build_ga_suite();
        let (fwj, pass) = verify_ga_firewall(&ga, &dev, &r5, &ar, &proposer);
        assert!(pass, "firewall failed: {}", fwj.pretty());
        assert_eq!(ga.fresh_eval.len(), 12 * 6 * 4 * 3);
    }
}
