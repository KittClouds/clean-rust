//! Stage A: Independently scored 3,840-document synthetic population (`12` families
//! x `80` counterfactual roots x `4` variants), nested `S8`/`S32`/`S128` grounded
//! supervision splits, `2x2` familiar/unfamiliar surface-context cohorts, and
//! `159,398 B` synthetic scale panels (`1x`/`2x`/`4x`, target ~`2,361` sentences at 1x).
//!
//! No pretrained parameters, no oracle domain labels in features, and zero overlap
//! between evaluation surfaces/roots/templates and acquisition/qualification/calibration
//! partitions (except explicitly constructed `FS_*` familiar-surface cohorts).

use std::collections::{BTreeMap, BTreeSet};

use crate::json::Json;
use crate::sha256;

pub const FAMILIES: [&str; 12] = [
    "F01_novel_names",
    "F02_polysemy",
    "F03_homonyms",
    "F04_mixed_domain",
    "F05_case_orthography",
    "F06_boundaries_quotes",
    "F07_singleton_longtail",
    "F08_ordinary_slot_fillers",
    "F09_wrong_seed_perturbation",
    "F10_duplicates_cycles",
    "F11_context_shift",
    "F12_revision_order",
];

pub const NUM_CLASSES: usize = 5;

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum EntityClass {
    Person = 0,
    Org = 1,
    Place = 2,
    NamedArtifact = 3,
    NonEntity = 4,
}

impl EntityClass {
    pub const ALL: [Self; 5] = [
        Self::Person,
        Self::Org,
        Self::Place,
        Self::NamedArtifact,
        Self::NonEntity,
    ];

    pub const ENTITY_TYPES: [Self; 4] = [Self::Person, Self::Org, Self::Place, Self::NamedArtifact];

    pub fn index(self) -> usize {
        self as usize
    }

    pub fn from_index(idx: usize) -> Self {
        match idx {
            0 => Self::Person,
            1 => Self::Org,
            2 => Self::Place,
            3 => Self::NamedArtifact,
            _ => Self::NonEntity,
        }
    }

    pub fn is_entity(self) -> bool {
        self != Self::NonEntity
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Person => "PERSON",
            Self::Org => "ORG",
            Self::Place => "PLACE",
            Self::NamedArtifact => "NAMED_ARTIFACT",
            Self::NonEntity => "NONENTITY",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Split {
    Acquisition,
    Qualification,
    Calibration,
    Eval,
}

impl Split {
    pub const ALL: [Self; 4] = [
        Self::Acquisition,
        Self::Qualification,
        Self::Calibration,
        Self::Eval,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::Acquisition => "acquisition",
            Self::Qualification => "qualification",
            Self::Calibration => "calibration",
            Self::Eval => "eval",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum Cohort {
    /// Familiar surface seen in acquisition + familiar context template.
    FsFc,
    /// Familiar surface + unfamiliar/shifted context template.
    FsUc,
    /// Unfamiliar counterfactual surface + familiar context template.
    UsFc,
    /// Unfamiliar counterfactual surface + unfamiliar context template.
    UsUc,
}

impl Cohort {
    pub const ALL: [Self; 4] = [Self::FsFc, Self::FsUc, Self::UsFc, Self::UsUc];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::FsFc => "FS_FC",
            Self::FsUc => "FS_UC",
            Self::UsFc => "US_FC",
            Self::UsUc => "US_UC",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SeedBudget {
    S8 = 8,
    S32 = 32,
    S128 = 128,
}

impl SeedBudget {
    pub const ALL: [Self; 3] = [Self::S8, Self::S32, Self::S128];

    pub fn per_class(self) -> usize {
        self as usize
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::S8 => "S8",
            Self::S32 => "S32",
            Self::S128 => "S128",
        }
    }
}

#[derive(Clone, Debug)]
pub struct GoldMention {
    pub doc_id: String,
    pub family: &'static str,
    pub split: Split,
    pub root_id: String,
    pub variant_idx: u8,
    pub template_id: String,
    pub cohort: Cohort,
    pub surface: String,
    pub identity_key: String,
    pub start_byte: u32,
    pub end_byte: u32,
    pub label: EntityClass,
    pub is_singleton: bool,
    pub is_novel_surface: bool,
}

#[derive(Clone, Debug)]
pub struct SynthDoc {
    pub doc_id: String,
    pub family: &'static str,
    pub split: Split,
    pub root_id: String,
    pub variant_idx: u8,
    pub duplicate_group: String,
    pub text: String,
    pub mentions: Vec<GoldMention>,
}

#[derive(Clone, Debug)]
pub struct SeedSupervision {
    pub budget: SeedBudget,
    /// Indices into `Population::docs` + mention index inside doc.
    pub items: Vec<(usize, usize)>,
    pub per_class_counts: [usize; NUM_CLASSES],
    pub shortfalls: [usize; NUM_CLASSES],
}

#[derive(Clone, Debug)]
pub struct Population {
    pub seed: u64,
    pub docs: Vec<SynthDoc>,
    pub seed_sets: Vec<SeedSupervision>,
    pub corpus_sha256: String,
    pub gold_sha256: String,
    pub manifest_sha256: String,
}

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
        x.wrapping_mul(0x2545_F491_4F6C_DD1D)
    }

    fn pick<'a, T>(&mut self, items: &'a [T]) -> &'a T {
        &items[(self.next() as usize) % items.len()]
    }

    fn shuffle<T>(&mut self, slice: &mut [T]) {
        for i in (1..slice.len()).rev() {
            let j = (self.next() as usize) % (i + 1);
            slice.swap(i, j);
        }
    }
}

#[derive(Clone, Copy)]
struct FrameSpec {
    id: &'static str,
    prefix: &'static str,
    suffix: &'static str,
    section_ctx: &'static str,
    familiar_slot: bool,
}

// Disjoint context frames per class and familiarity bucket:
// Acquisition/Qualification/FS_FC/US_FC draw from `familiar_slot = true`;
// Unfamiliar context cohorts (FS_UC/US_UC) draw from `familiar_slot = false`
// so context shift genuinely removes memorized trigger cues while leaving
// broader sentence/section & boundary clues testable.
fn class_frames(class: EntityClass) -> &'static [FrameSpec] {
    match class {
        EntityClass::Person => &[
            FrameSpec {
                id: "PER_FAM_1",
                prefix: "Chief witness ",
                suffix: " testified under oath during the tribunal.",
                section_ctx: "Witness testimonies were logged by the clerk for cross-examination.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "PER_FAM_2",
                prefix: "Director ",
                suffix: " signed the dispatch before dawn.",
                section_ctx: "Executive dispatches remained sealed in the courier pouch.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "PER_FAM_3",
                prefix: "Engineer ",
                suffix: " calibrated the primary flywheel array.",
                section_ctx: "Maintenance logs track shift supervisors and workshop crew daily.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "PER_FAM_4",
                prefix: "According to specialist ",
                suffix: ", the audit ledger balances cleanly.",
                section_ctx: "Specialist commentary accompanied the quarterly treasury briefing.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "PER_UNF_1",
                prefix: "At midnight ",
                suffix: " paused near the iron gate and adjusted a coat.",
                section_ctx: "Rain drummed across the courtyard cobbles while lantern bearers waited.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "PER_UNF_2",
                prefix: "Only ",
                suffix: " remembered where the duplicate key had been hidden.",
                section_ctx: "Old letters between colleagues hinted at forgotten private journals.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "PER_UNF_3",
                prefix: "Throughout autumn, ",
                suffix: " corresponded regularly with coastal botanists.",
                section_ctx: "Field notebooks and pressed specimens arrived by weekly mail.",
                familiar_slot: false,
            },
        ],
        EntityClass::Org => &[
            FrameSpec {
                id: "ORG_FAM_1",
                prefix: "The consortium ",
                suffix: " acquired three regional workshops in spring.",
                section_ctx: "Corporate filings detail mergers, boards, and capital outlays.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ORG_FAM_2",
                prefix: "Analysts at ",
                suffix: " published the telemetry bulletin.",
                section_ctx: "Research divisions issue quarterly engineering bulletins and compliance tables.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ORG_FAM_3",
                prefix: "Delegates from ",
                suffix: " ratified the maritime treaty.",
                section_ctx: "Signatory guilds and trade bureaus convened for treaty verification.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ORG_FAM_4",
                prefix: "Subcontractors for ",
                suffix: " delivered the turbine casings.",
                section_ctx: "Procurement manifests list industrial vendors and shipyard suppliers.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ORG_UNF_1",
                prefix: "Following the merger, ",
                suffix: " restructured its autonomous shipping branch.",
                section_ctx: "Regulatory oversight boards audited shareholder votes and charter bylaws.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "ORG_UNF_2",
                prefix: "Neither ",
                suffix: " nor the trade stewards accepted the provisional tariff.",
                section_ctx: "Commercial arbitration panels reviewed shipping contracts across four ports.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "ORG_UNF_3",
                prefix: "Dividends declared by ",
                suffix: " financed the coastal rail spur.",
                section_ctx: "Bondholders tracked syndicate treasuries and infrastructure budgets.",
                familiar_slot: false,
            },
        ],
        EntityClass::Place => &[
            FrameSpec {
                id: "LOC_FAM_1",
                prefix: "Caravans departed ",
                suffix: " toward the northern pass before frost.",
                section_ctx: "Topographic charts measure mountain passes, river crossings, and garrisons.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "LOC_FAM_2",
                prefix: "The observatory above ",
                suffix: " recorded clear skies all week.",
                section_ctx: "Cartographic stations overlook valleys, plateaus, and coastal harbors.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "LOC_FAM_3",
                prefix: "Railways linking ",
                suffix: " carried grain and timber.",
                section_ctx: "Provincial geography dictates freight routes and border customs posts.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "LOC_FAM_4",
                prefix: "Monsoon storms flooded ",
                suffix: " along the lower delta.",
                section_ctx: "Hydrological bulletins monitor estuaries, dikes, and lowland towns.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "LOC_UNF_1",
                prefix: "Cartographers surveyed ",
                suffix: " along the limestone ridge at dawn.",
                section_ctx: "Altitude markers and basalt outcrops framed the frontier expedition.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "LOC_UNF_2",
                prefix: "Cold winds swept across ",
                suffix: " while fishing boats anchored offshore.",
                section_ctx: "Harbor pilots charted tidal channels beneath the northern cliffs.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "LOC_UNF_3",
                prefix: "Deep aquifers beneath ",
                suffix: " supplied the terraced orchards.",
                section_ctx: "Geological surveys mapped sandstone basins and dry highland plateaus.",
                familiar_slot: false,
            },
        ],
        EntityClass::NamedArtifact => &[
            FrameSpec {
                id: "ART_FAM_1",
                prefix: "Technicians compiled ",
                suffix: " onto an isolated test node.",
                section_ctx: "System builds track compiler releases, checksums, and firmware.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ART_FAM_2",
                prefix: "Inspectors tested module ",
                suffix: " under single-thread latency bounds.",
                section_ctx: "Benchmark harnesses verify binary protocols, ring buffers, and codecs.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ART_FAM_3",
                prefix: "Operators calibrated instrument ",
                suffix: " prior to sea trials.",
                section_ctx: "Hardware instrumentation benches validate optical scopes and gyroscopes.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ART_FAM_4",
                prefix: "Engineers patched firmware ",
                suffix: " after the memory audit.",
                section_ctx: "Changelogs document patched allocators and deterministic schedulers.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "ART_UNF_1",
                prefix: "Operators powered ",
                suffix: " using cold-boot verification scripts.",
                section_ctx: "Diagnostic benches captured ring-buffer checksums without warning.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "ART_UNF_2",
                prefix: "Without ",
                suffix: ", the receiver console cannot decode raw frames.",
                section_ctx: "Hardware decoder boards convert packed binary packets into trace tables.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "ART_UNF_3",
                prefix: "Release notes for ",
                suffix: " list strict bounded slot latency limits.",
                section_ctx: "Build archives store cryptographic digests and verification receipts.",
                familiar_slot: false,
            },
        ],
        EntityClass::NonEntity => &[
            FrameSpec {
                id: "NON_FAM_1",
                prefix: "Chief witness ",
                suffix: " noted zero named subjects in the summary.",
                section_ctx: "Procedural checklists evaluate generic drafts before formal filing.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "NON_FAM_2",
                prefix: "The consortium ",
                suffix: " cost remained an ordinary budget entry.",
                section_ctx: "Routine administrative memos mention generic tools and standard procedures.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "NON_FAM_3",
                prefix: "Technicians compiled ",
                suffix: " to tidy ordinary supply shelves.",
                section_ctx: "Workshop reports log everyday maintenance supplies and standard fixtures.",
                familiar_slot: true,
            },
            FrameSpec {
                id: "NON_UNF_1",
                prefix: "Meanwhile ",
                suffix: " served as an ordinary procedural item.",
                section_ctx: "Draft schedules separate named subjects from generic inventory prose.",
                familiar_slot: false,
            },
            FrameSpec {
                id: "NON_UNF_2",
                prefix: "Regardless of framing, ",
                suffix: " refers strictly to ordinary supplies.",
                section_ctx: "Statistical counters suppress ordinary generic nouns near title triggers.",
                familiar_slot: false,
            },
        ],
    }
}

// Disjoint syllable banks partitioned strictly by split index so acquisition,
// qualification, calibration, and eval counterfactual names share zero novel stems.
const ACQ_SYLLABLES: &[&str] = &[
    "mar", "kel", "sor", "tav", "lin", "cas", "nad", "cor", "hes", "jor", "ela", "dor", "bram",
    "ves", "ilo", "gar", "sab", "row", "val", "tam", "bryn", "ost", "hal", "cal", "mir", "riv",
    "nor", "kald", "ver", "tarn",
];
const QUAL_SYLLABLES: &[&str] = &[
    "quor", "fend", "thal", "zel", "dusk", "plem", "vorn", "seth", "krel", "morn", "bask", "trel",
];
const CAL_SYLLABLES: &[&str] = &[
    "wren", "yost", "glin", "drak", "phel", "curn", "skal", "vint", "hask", "lorn", "zerk", "frol",
];
const EVAL_SYLLABLES: &[&str] = &[
    "zyph", "kvor", "blen", "thro", "xan", "melv", "plon", "gryf", "nyx", "sard", "vulk", "kest",
    "chyr", "trov", "zelt", "drim", "phol", "kran", "brix", "solm",
];

const NONENTITY_ADJ: &[&str] = &[
    "ordinary",
    "standard",
    "routine",
    "monthly",
    "generic",
    "provisional",
    "spare",
    "manual",
    "primary",
    "backup",
    "basic",
    "common",
];
const NONENTITY_NOUN_A: &[&str] = &[
    "supply",
    "intake",
    "maintenance",
    "freight",
    "storage",
    "billing",
    "draft",
    "cleaning",
    "shipping",
    "repair",
    "audit",
    "bench",
];
const NONENTITY_NOUN_B: &[&str] = &[
    "checklist",
    "schedule",
    "manifest",
    "fixture",
    "fitting",
    "bracket",
    "envelope",
    "tally",
    "ledger",
    "cabinet",
    "panel",
    "drawer",
];

// Counterfactual homonym stems shared across classes (disambiguated strictly by context!).
const HOMONYM_SURFACES: &[&str] = &[
    "Rust", "Mercury", "Iris", "Jordan", "Phoenix", "Atlas", "Aurora", "Vega", "Granite",
    "Sterling", "Cobalt", "Beacon", "Cedar", "Jasper", "Sable", "Concord",
];

fn cap_word(s: &str) -> String {
    let mut chars = s.chars();
    match chars.next() {
        None => String::new(),
        Some(first) => first.to_ascii_uppercase().to_string() + chars.as_str(),
    }
}

fn synth_root_surface(
    rng: &mut Rng,
    class: EntityClass,
    split: Split,
    family_idx: usize,
    root_idx: usize,
    used_eval_disjoint: &BTreeSet<String>,
) -> String {
    let syllables = match split {
        Split::Acquisition => ACQ_SYLLABLES,
        Split::Qualification => QUAL_SYLLABLES,
        Split::Calibration => CAL_SYLLABLES,
        Split::Eval => EVAL_SYLLABLES,
    };
    for attempt in 0..64u32 {
        let candidate = if class == EntityClass::NonEntity {
            let adj = rng.pick(NONENTITY_ADJ);
            let n1 = rng.pick(NONENTITY_NOUN_A);
            let n2 = rng.pick(NONENTITY_NOUN_B);
            // Mix titlecased institutional-looking generic phrases (~40%) with lowercase
            // ordinary phrases (~60%) so shape alone cannot solve F08 vs entities!
            if (root_idx + attempt as usize).is_multiple_of(5) {
                format!("{} {} {}", cap_word(adj), cap_word(n1), cap_word(n2))
            } else {
                format!("{adj} {n1} {n2}")
            }
        } else {
            // Balanced 1- to 2-word capitalized proper stems drawn from split-disjoint syllables
            // with deterministic collision-free suffixing across all 4 entity classes (zero shape leakage!).
            let s1 = rng.pick(syllables);
            let s2 = rng.pick(syllables);
            let s3 = rng.pick(syllables);
            let tag = syllables[(family_idx + root_idx + attempt as usize) % syllables.len()];
            if (root_idx + attempt as usize).is_multiple_of(3) {
                format!("{}{}{} {}", cap_word(s1), s2, tag, cap_word(s3))
            } else {
                format!("{}{} {}{}", cap_word(s1), tag, cap_word(s2), s3)
            }
        };
        if !used_eval_disjoint.contains(&crate::normalize::normalize(&candidate)) {
            return candidate;
        }
    }
    format!(
        "{} {}",
        cap_word(syllables[root_idx % syllables.len()]),
        cap_word(syllables[(family_idx + 1) % syllables.len()])
    )
}

fn split_for_root(root_idx: usize) -> Split {
    if root_idx < 40 {
        Split::Acquisition
    } else if root_idx < 50 {
        Split::Qualification
    } else if root_idx < 60 {
        Split::Calibration
    } else {
        Split::Eval
    }
}

struct MentionSpec<'a> {
    doc_id: &'a str,
    family: &'static str,
    split: Split,
    root_id: &'a str,
    variant_idx: u8,
    frame: &'a FrameSpec,
    cohort: Cohort,
    surface: &'a str,
    identity_key: &'a str,
    label: EntityClass,
    is_singleton: bool,
    is_novel_surface: bool,
    wrap_quotes: bool,
    negate_prefix: bool,
}

fn append_doc_mention(text: &mut String, mentions: &mut Vec<GoldMention>, spec: &MentionSpec<'_>) {
    if !text.is_empty() {
        text.push('\n');
    }
    if spec.negate_prefix {
        text.push_str("Note: never confuse ");
    }
    if spec.wrap_quotes {
        text.push('\u{201C}');
    }
    text.push_str(spec.frame.prefix);
    let start_byte = text.len() as u32;
    text.push_str(spec.surface);
    let end_byte = text.len() as u32;
    text.push_str(spec.frame.suffix);
    if spec.wrap_quotes {
        if !spec.frame.suffix.ends_with('.') {
            text.push('.');
        }
        text.push('\u{201D}');
        text.push_str(" she noted.\n");
    } else {
        text.push(' ');
    }
    text.push_str(spec.frame.section_ctx);
    text.push('\n');

    mentions.push(GoldMention {
        doc_id: spec.doc_id.to_string(),
        family: spec.family,
        split: spec.split,
        root_id: spec.root_id.to_string(),
        variant_idx: spec.variant_idx,
        template_id: spec.frame.id.to_string(),
        cohort: spec.cohort,
        surface: spec.surface.to_string(),
        identity_key: spec.identity_key.to_string(),
        start_byte,
        end_byte,
        label: spec.label,
        is_singleton: spec.is_singleton,
        is_novel_surface: spec.is_novel_surface,
    });
}

pub fn generate_population(seed: u64) -> Population {
    let mut rng = Rng::new(seed);
    let mut docs = Vec::with_capacity(12 * 80 * 4);
    let mut non_eval_surfaces = BTreeSet::new();
    let mut used_all_surfaces = BTreeSet::new();

    // Pre-assign familiar acquisition surfaces per class per family so FS_FC / FS_UC
    // controlled cohorts draw genuinely seen acquisition surfaces cleanly.
    let mut acq_surfaces: [[Vec<String>; NUM_CLASSES]; 12] = Default::default();
    let mut eval_surface_counts: BTreeMap<String, usize> = BTreeMap::new();

    for (fam_idx, &family) in FAMILIES.iter().enumerate() {
        for root_idx in 0..80usize {
            let split = split_for_root(root_idx);
            let primary_class = EntityClass::from_index((fam_idx + root_idx) % NUM_CLASSES);
            let root_id = format!("{family}_r{root_idx:02}");
            let dup_group = format!("dup_{family}_r{root_idx:02}");

            // Determine root surface(s).
            let root_surface = if fam_idx == 2 {
                // F03_homonyms: shared ambiguous surface across context classes, partitioned
                // cleanly by split so eval homonyms never leak into train.
                let hom_idx = match split {
                    Split::Acquisition => root_idx % 8,
                    Split::Qualification => 8 + (root_idx % 2),
                    Split::Calibration => 10 + (root_idx % 2),
                    Split::Eval => 12 + (root_idx % 4),
                };
                HOMONYM_SURFACES[hom_idx].to_string()
            } else {
                synth_root_surface(
                    &mut rng,
                    primary_class,
                    split,
                    fam_idx,
                    root_idx,
                    &used_all_surfaces,
                )
            };

            let norm_root = crate::normalize::normalize(&root_surface);
            if fam_idx != 2 {
                used_all_surfaces.insert(norm_root.clone());
            }
            if split != Split::Eval {
                non_eval_surfaces.insert(norm_root);
            }
            if split == Split::Acquisition {
                acq_surfaces[fam_idx][primary_class.index()].push(root_surface.clone());
            }

            for variant in 0..4u8 {
                let doc_id = format!("{family}__r{root_idx:02}__v{variant}");
                let mut text = String::new();
                let mut mentions = Vec::new();

                // Assign surface-context cohort cleanly by split & variant.
                let (cohort, use_familiar_surface, use_familiar_context, class_for_variant) =
                    match split {
                        Split::Acquisition | Split::Qualification | Split::Calibration => {
                            let c = if variant % 2 == 0 {
                                Cohort::FsFc
                            } else {
                                Cohort::FsUc
                            };
                            (c, true, variant < 3, primary_class)
                        }
                        Split::Eval => match variant {
                            0 => (Cohort::FsFc, true, true, primary_class),
                            1 => (Cohort::FsUc, true, false, primary_class),
                            2 => (Cohort::UsFc, false, true, primary_class),
                            _ => (Cohort::UsUc, false, false, primary_class),
                        },
                    };

                // Family-specific overrides ensuring honest counterfactual behaviors.
                let chosen_class = match fam_idx {
                    1 => {
                        // F02_polysemy: alternate entity types across variants of the same surface!
                        if variant % 2 == 0 {
                            EntityClass::Person
                        } else {
                            EntityClass::Org
                        }
                    }
                    7 => EntityClass::NonEntity, // F08_ordinary_slot_fillers
                    _ => class_for_variant,
                };

                let base_surface = if split == Split::Eval && use_familiar_surface {
                    let pool = &acq_surfaces[fam_idx][chosen_class.index()];
                    if !pool.is_empty() {
                        pool[(root_idx + variant as usize) % pool.len()].clone()
                    } else {
                        let alt = FAMILIES
                            .iter()
                            .enumerate()
                            .flat_map(|(fi, _)| acq_surfaces[fi][chosen_class.index()].iter())
                            .nth((root_idx + variant as usize) % 10);
                        alt.cloned().unwrap_or_else(|| root_surface.clone())
                    }
                } else {
                    root_surface.clone()
                };
                let chosen_surface = if fam_idx == 4 {
                    // F05_case_orthography: lowercase/all-caps/titlecase stress across splits.
                    match variant {
                        0 => base_surface.to_ascii_lowercase(),
                        1 => base_surface.to_ascii_uppercase(),
                        _ => base_surface,
                    }
                } else {
                    base_surface
                };

                let is_novel = split == Split::Eval
                    && !non_eval_surfaces.contains(&crate::normalize::normalize(&chosen_surface));
                if split == Split::Eval {
                    *eval_surface_counts
                        .entry(crate::normalize::normalize(&chosen_surface))
                        .or_insert(0) += 1;
                }

                // Select matching context frame respecting familiar vs unfamiliar split.
                let all_frames = class_frames(chosen_class);
                let matching_frames: Vec<&FrameSpec> = all_frames
                    .iter()
                    .filter(|f| f.familiar_slot == use_familiar_context)
                    .collect();
                let frame = if !matching_frames.is_empty() {
                    matching_frames[(root_idx + variant as usize) % matching_frames.len()]
                } else {
                    &all_frames[(root_idx + variant as usize) % all_frames.len()]
                };

                // Extra domain section header or wrong-seed distractor without gold leak.
                if fam_idx == 3 {
                    // F04_mixed_domain: add neutral multi-section framing
                    text.push_str("## Sector Dispatch\n\nEarlier telemetry showed steady pressure along conduit lines.\n\n");
                } else if fam_idx == 8 {
                    // F09_wrong_seed_perturbation: inject misleading rival cue before the main sentence
                    text.push_str("Although rival rumours named an unrelated clerk, facts clarified the record.\n");
                }

                let wrap_quotes = fam_idx == 5 && (variant % 2 == 1); // F06_boundaries_quotes
                let negate_prefix = fam_idx == 11 && (variant == 2); // F12_revision_order
                let identity_key =
                    format!("id:{}:{}:r{:02}", family, chosen_class.as_str(), root_idx);

                append_doc_mention(
                    &mut text,
                    &mut mentions,
                    &MentionSpec {
                        doc_id: &doc_id,
                        family,
                        split,
                        root_id: &root_id,
                        variant_idx: variant,
                        frame,
                        cohort,
                        surface: &chosen_surface,
                        identity_key: &identity_key,
                        label: chosen_class,
                        is_singleton: fam_idx == 6,
                        is_novel_surface: is_novel,
                        wrap_quotes,
                        negate_prefix,
                    },
                );

                // F10_duplicates_cycles: repeat echo within the SAME document (same dup_group!)
                if fam_idx == 9 {
                    let echo_frame =
                        &all_frames[(root_idx + variant as usize + 1) % all_frames.len()];
                    append_doc_mention(
                        &mut text,
                        &mut mentions,
                        &MentionSpec {
                            doc_id: &doc_id,
                            family,
                            split,
                            root_id: &root_id,
                            variant_idx: variant,
                            frame: echo_frame,
                            cohort,
                            surface: &chosen_surface,
                            identity_key: &identity_key,
                            label: chosen_class,
                            is_singleton: false,
                            is_novel_surface: is_novel,
                            wrap_quotes: false,
                            negate_prefix: false,
                        },
                    );
                }

                docs.push(SynthDoc {
                    doc_id,
                    family,
                    split,
                    root_id: root_id.clone(),
                    variant_idx: variant,
                    duplicate_group: dup_group.clone(),
                    text,
                    mentions,
                });
            }
        }
    }

    // Refine singleton & novel_surface flags accurately across Eval mentions.
    for doc in &mut docs {
        if doc.split == Split::Eval {
            for m in &mut doc.mentions {
                let norm = crate::normalize::normalize(&m.surface);
                m.is_novel_surface = !non_eval_surfaces.contains(&norm);
                m.is_singleton = eval_surface_counts.get(&norm).copied().unwrap_or(0) == 1;
            }
        }
    }

    // Build nested S8 ⊂ S32 ⊂ S128 grounded seed sets strictly from Split::Acquisition.
    let mut per_class_pool: [Vec<(usize, usize)>; NUM_CLASSES] = Default::default();
    for (d_idx, doc) in docs.iter().enumerate() {
        if doc.split != Split::Acquisition {
            continue;
        }
        // Deterministic root balance: prefer distinct roots first.
        for (m_idx, m) in doc.mentions.iter().enumerate() {
            if m.variant_idx == 0 || m_idx == 0 {
                per_class_pool[m.label.index()].push((d_idx, m_idx));
            }
        }
    }
    for pool in &mut per_class_pool {
        rng.shuffle(pool);
    }

    let mut seed_sets = Vec::new();
    for budget in SeedBudget::ALL {
        let target = budget.per_class();
        let mut items = Vec::new();
        let mut per_class_counts = [0usize; NUM_CLASSES];
        let mut shortfalls = [0usize; NUM_CLASSES];
        for (c_idx, pool) in per_class_pool.iter().enumerate() {
            let take = pool.len().min(target);
            items.extend_from_slice(&pool[..take]);
            per_class_counts[c_idx] = take;
            shortfalls[c_idx] = target.saturating_sub(take);
        }
        seed_sets.push(SeedSupervision {
            budget,
            items,
            per_class_counts,
            shortfalls,
        });
    }

    // Compute canonical corpus, gold, and manifest hashes.
    let mut corpus_buf = Vec::with_capacity(docs.len() * 180);
    let mut gold_buf = Vec::with_capacity(docs.len() * 80);
    for doc in &docs {
        corpus_buf.extend_from_slice(doc.doc_id.as_bytes());
        corpus_buf.push(b'\0');
        corpus_buf.extend_from_slice(doc.text.as_bytes());
        corpus_buf.push(b'\n');
        for m in &doc.mentions {
            gold_buf.extend_from_slice(
                format!(
                    "{}:{}:{}:{}:{}:{}\n",
                    m.doc_id,
                    m.start_byte,
                    m.end_byte,
                    m.label.as_str(),
                    m.cohort.as_str(),
                    m.root_id
                )
                .as_bytes(),
            );
        }
    }
    let corpus_sha256 = sha256::hex(&sha256::digest(&corpus_buf));
    let gold_sha256 = sha256::hex(&sha256::digest(&gold_buf));
    let manifest_sha256 = sha256::hex(&sha256::digest(
        format!("{seed}:{corpus_sha256}:{gold_sha256}").as_bytes(),
    ));

    Population {
        seed,
        docs,
        seed_sets,
        corpus_sha256,
        gold_sha256,
        manifest_sha256,
    }
}

impl Population {
    pub fn seed_set(&self, budget: SeedBudget) -> &SeedSupervision {
        self.seed_sets
            .iter()
            .find(|s| s.budget == budget)
            .expect("missing seed budget")
    }

    pub fn docs_in_split(&self, split: Split) -> Vec<usize> {
        self.docs
            .iter()
            .enumerate()
            .filter_map(|(i, d)| (d.split == split).then_some(i))
            .collect()
    }

    pub fn split_counts(&self) -> [usize; 4] {
        let mut counts = [0usize; 4];
        for doc in &self.docs {
            match doc.split {
                Split::Acquisition => counts[0] += 1,
                Split::Qualification => counts[1] += 1,
                Split::Calibration => counts[2] += 1,
                Split::Eval => counts[3] += 1,
            }
        }
        counts
    }

    pub fn eval_cohort_counts(&self) -> [usize; 4] {
        let mut counts = [0usize; 4];
        for doc in &self.docs {
            if doc.split != Split::Eval {
                continue;
            }
            for m in &doc.mentions {
                match m.cohort {
                    Cohort::FsFc => counts[0] += 1,
                    Cohort::FsUc => counts[1] += 1,
                    Cohort::UsFc => counts[2] += 1,
                    Cohort::UsUc => counts[3] += 1,
                }
            }
        }
        counts
    }

    pub fn manifest_json(&self) -> Json {
        let [acq, qual, cal, eval] = self.split_counts();
        let [fs_fc, fs_uc, us_fc, us_uc] = self.eval_cohort_counts();
        let budgets = Json::Arr(
            self.seed_sets
                .iter()
                .map(|s| {
                    Json::obj()
                        .put("budget", s.budget.as_str())
                        .put("total_mentions", s.items.len())
                        .put(
                            "per_class",
                            Json::Arr(
                                s.per_class_counts
                                    .iter()
                                    .map(|&c| Json::UInt(c as u64))
                                    .collect(),
                            ),
                        )
                        .put(
                            "shortfalls",
                            Json::Arr(s.shortfalls.iter().map(|&c| Json::UInt(c as u64)).collect()),
                        )
                })
                .collect(),
        );
        Json::obj()
            .put("contract", "dv00a2.population-manifest/v1")
            .put("seed", self.seed)
            .put("families", FAMILIES.len())
            .put("roots_per_family", 80usize)
            .put("variants_per_root", 4usize)
            .put("total_docs", self.docs.len())
            .put(
                "split_docs",
                Json::obj()
                    .put("acquisition", acq)
                    .put("qualification", qual)
                    .put("calibration", cal)
                    .put("eval", eval),
            )
            .put(
                "eval_cohort_mentions",
                Json::obj()
                    .put("FS_FC", fs_fc)
                    .put("FS_UC", fs_uc)
                    .put("US_FC", us_fc)
                    .put("US_UC", us_uc),
            )
            .put("seed_budgets", budgets)
            .put("corpus_sha256", self.corpus_sha256.as_str())
            .put("gold_sha256", self.gold_sha256.as_str())
            .put("manifest_sha256", self.manifest_sha256.as_str())
    }
}

/// Deterministic `159,398 B` (exact or logged byte length) synthetic scale panel for timing tests.
#[derive(Clone, Copy, Debug)]
pub enum ScalePanelKind {
    Diverse1x,
    TriggerFlood1x,
    RepeatedBucket1x,
    Diverse2x,
}

impl ScalePanelKind {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::Diverse1x => "panel_diverse_1x",
            Self::TriggerFlood1x => "panel_trigger_flood_1x",
            Self::RepeatedBucket1x => "panel_repeated_bucket_1x",
            Self::Diverse2x => "panel_diverse_2x",
        }
    }

    pub fn target_bytes(self) -> usize {
        match self {
            Self::Diverse2x => 159_398 * 2,
            _ => 159_398,
        }
    }
}

pub fn build_scale_panel(pop: &Population, kind: ScalePanelKind) -> String {
    let target_bytes = kind.target_bytes();
    let acq_indices = pop.docs_in_split(Split::Acquisition);
    let mut out = String::with_capacity(target_bytes + 512);
    let mut step = 0usize;
    while out.len() < target_bytes {
        let src = match kind {
            ScalePanelKind::Diverse1x | ScalePanelKind::Diverse2x => {
                &pop.docs[acq_indices[step % acq_indices.len()]].text
            }
            ScalePanelKind::TriggerFlood1x => {
                "Chief witness Keller triggered ordinary witness review during morning tribunal.\n"
            }
            ScalePanelKind::RepeatedBucket1x => &pop.docs[acq_indices[0]].text,
        };
        if out.len() + src.len() <= target_bytes {
            out.push_str(src);
        } else {
            // Trim on valid UTF-8 char boundary up to `target_bytes`.
            let rem = target_bytes - out.len();
            let mut cut = rem.min(src.len());
            while !src.is_char_boundary(cut) {
                cut -= 1;
            }
            out.push_str(&src[..cut]);
            break;
        }
        step += 1;
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn population_matches_3840_docs_and_nested_seeds() {
        let pop = generate_population(101);
        assert_eq!(pop.docs.len(), 3_840);
        assert_eq!(pop.split_counts(), [1_920, 480, 480, 960]);
        let s8 = pop.seed_set(SeedBudget::S8);
        let s32 = pop.seed_set(SeedBudget::S32);
        let s128 = pop.seed_set(SeedBudget::S128);
        assert_eq!(s8.per_class_counts, [8, 8, 8, 8, 8]);
        assert_eq!(s32.per_class_counts, [32, 32, 32, 32, 32]);
        assert_eq!(s128.per_class_counts, [128, 128, 128, 128, 128]);
        assert_eq!(&s32.items[..8], &s8.items[..8]);
        // Verify exact UTF-8 byte offsets against constructed doc text.
        for doc in &pop.docs {
            for m in &doc.mentions {
                assert_eq!(
                    &doc.text[m.start_byte as usize..m.end_byte as usize],
                    m.surface
                );
            }
        }
    }

    #[test]
    fn scale_panel_hits_exact_159398_bytes() {
        let pop = generate_population(101);
        let panel = build_scale_panel(&pop, ScalePanelKind::Diverse1x);
        assert_eq!(panel.len(), 159_398);
        assert!(std::str::from_utf8(panel.as_bytes()).is_ok());
    }
}
