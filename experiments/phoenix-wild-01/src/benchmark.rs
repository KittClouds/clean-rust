//! Deterministic, multi-regime exploratory benchmark generator (`TRAIN_WILD`, `DEV_WILD`, `TERMINAL_WILD`).
//!
//! Splits are strictly disjoint across decision families, entity vocabularies,
//! source/session locators, and phrasing/template families. `TERMINAL_WILD` additionally
//! holds out unseen verbs, passive legal constructions, negation patterns, and cutover markers.

use std::collections::{BTreeMap, BTreeSet};

use anyhow::Result;

use crate::schema::{
    validate_contract, Facts, Foil, FoilKind, Hints, Judgment, Kind, Locator, Occurrence,
    Outcome, Passage, PassageEvalMeta, Query, QueryEvalMeta, RegimeId, Shape, SplitName,
    TemporalProvenance, Validity, WildSplit, Witness, Witnesses, Workload, BYTE_BUDGET,
    COMPARISON_DEPTH, ITEM_BUDGET, PRIMARY_DEPTH, SHORTLIST_CAP,
};

struct Rng(u64);

impl Rng {
    fn new(seed: u64) -> Self {
        Self(seed ^ 0x9E37_79B9_7F4A_7C15)
    }

    fn next_u64(&mut self) -> u64 {
        let mut z = self.0;
        self.0 = self.0.wrapping_add(0x9E37_79B9_7F4A_7C15);
        z = (z ^ (z >> 30)).wrapping_mul(0xBF58_476D_1CE4_E5B9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94D0_49BB_1331_11EB);
        z ^ (z >> 31)
    }

    fn range(&mut self, lo: usize, hi: usize) -> usize {
        if hi <= lo {
            return lo;
        }
        lo + (self.next_u64() as usize % (hi - lo))
    }

    fn chance(&mut self, num: usize, den: usize) -> bool {
        self.range(0, den) < num
    }
}

struct SplitLexicon {
    prefixes: &'static [&'static str],
    suffixes: &'static [&'static str],
    verbs: &'static [&'static str],
    passive_participles: &'static [&'static str],
    neg_cues: &'static [&'static str],
    cutover_phrases: &'static [&'static str],
    domains: &'static [&'static str],
    padding_sentences: &'static [&'static str],
    source_ns: &'static str,
    template_tag: &'static str,
}

fn lexicon_for(split: SplitName) -> SplitLexicon {
    match split {
        SplitName::Train => SplitLexicon {
            prefixes: &[
                "Atlas", "Boreal", "Cobalt", "Dune", "Ember", "Falcon", "Granite", "Harbor",
            ],
            suffixes: &["Alpha", "Beta", "Gamma", "Delta", "Core", "Edge", "Mesh", "Gate"],
            verbs: &["routes", "governs", "enforces", "binds"],
            passive_participles: &["routed", "governed", "enforced", "bound"],
            neg_cues: &[
                "Is it false that",
                "Does {} currently not hold authorization for {}?",
                "Is it disproven that",
            ],
            cutover_phrases: &[
                "takes operational effect at epoch",
                "supersedes baseline policy code",
                "effective boundary milestone",
            ],
            domains: &[
                "ingress filtering",
                "failover quotas",
                "key escrow rotation",
                "tenant isolation",
                "audit retention",
                "telemetry routing",
            ],
            padding_sentences: &[
                "Operational runbooks specify deterministic retry windows under transient partition conditions.",
                "Quarterly infrastructure inventories track cluster allocations across regional availability zones.",
                "Maintenance checklists verify checksum integrity prior to rolling node restarts.",
                "Service operators record configuration snapshots during scheduled release windows.",
            ],
            source_ns: "train_ws",
            template_tag: "tpl_train",
        },
        SplitName::Dev => SplitLexicon {
            prefixes: &[
                "Drift", "Echo", "Forge", "Glacier", "Horizon", "Indigo", "Juniper", "Kestrel",
            ],
            suffixes: &["Prime", "North", "South", "East", "West", "Node", "Link", "Vault"],
            verbs: &["delegates", "anchors", "restricts", "authenticates"],
            passive_participles: &["delegated", "anchored", "restricted", "authenticated"],
            neg_cues: &[
                "Did the board deny that",
                "Does {} not hold clearance for {}?",
                "Do records verify whether {} does not hold {}?",
            ],
            cutover_phrases: &[
                "ratified effective cutover for",
                "replaces prior control directive",
                "formal transition checkpoint",
            ],
            domains: &[
                "replication fencing",
                "egress throttling",
                "credential leasing",
                "shard placement",
                "snapshot custody",
                "workload admission",
            ],
            padding_sentences: &[
                "Cluster coordinators maintain bounded buffers to avoid backpressure cascades during peak ingestion.",
                "Compliance appendices document versioned revision chains for regulated deployment tracks.",
                "Engineering notes capture standby behavior across multi-zone failover rehearsals.",
                "Architecture summaries catalog parameter defaults without altering enacted policy states.",
            ],
            source_ns: "dev_ws",
            template_tag: "tpl_dev",
        },
        SplitName::Terminal => SplitLexicon {
            // Completely disjoint entities, unseen verbs, unseen passive legal phrasing,
            // unseen epistemic negation, and unseen cutover phrasing.
            prefixes: &[
                "Vanguard", "Zephyr", "Quarry", "Solstice", "Trident", "Umbra", "Verge", "Warden",
            ],
            suffixes: &["One", "Two", "Apex", "Base", "Ring", "Span", "Tier", "Zone"],
            verbs: &["mandates", "grants", "revokes", "subordinates"],
            passive_participles: &["mandated", "granted", "revoked", "subordinated"],
            neg_cues: &[
                "Is it officially falsified that",
                "Does {} currently refrain from holding {}?",
                "Did the governance panel repudiate that",
            ],
            cutover_phrases: &[
                "takes legal effect at window",
                "supplants prior directive",
                "binding transition boundary",
            ],
            domains: &[
                "jurisdiction handoff",
                "quorum sealing",
                "enclave attestation",
                "ledger compaction",
                "privilege containment",
                "dispatch arbitration",
            ],
            padding_sentences: &[
                "Archival annexes preserve immutable byte offsets across successive workspace generations.",
                "Custody schedules synchronize verification digests before external review panels convene.",
                "Topology bulletins outline boundary constraints under degraded interconnect budgets.",
                "Administrative dockets register sequence markers independently of casual discussion logs.",
            ],
            source_ns: "term_ws",
            template_tag: "tpl_term",
        },
    }
}

fn format_ts(ms: i64) -> String {
    // Standard Gregorian UTC date from Unix epoch milliseconds (Howard Hinnant civil_from_days).
    let z = ms.div_euclid(86_400_000) + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = (z - era * 146_097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    format!("{year:04}-{m:02}-{d:02}")
}

fn pad_to_min_bytes(
    rng: &mut Rng,
    lex: &SplitLexicon,
    header: &str,
    core_sentence: &str,
    footer: &str,
    target_min_bytes: usize,
) -> (String, u64, u64) {
    let mut buf = String::with_capacity(target_min_bytes + 256);
    buf.push_str(header);
    buf.push('\n');
    let core_start = buf.len() as u64;
    buf.push_str(core_sentence);
    let core_end = buf.len() as u64;
    buf.push('\n');
    let mut guard = 0usize;
    while buf.len() + footer.len() + 2 < target_min_bytes && guard < 12 {
        buf.push_str(lex.padding_sentences[guard % lex.padding_sentences.len()]);
        if rng.chance(1, 2) {
            buf.push(' ');
            buf.push_str(lex.padding_sentences[(guard + 1) % lex.padding_sentences.len()]);
        }
        buf.push('\n');
        guard += 1;
    }
    buf.push_str(footer);
    (buf, core_start, core_end)
}

#[allow(clippy::too_many_arguments)]
fn push_passage(
    passages: &mut Vec<Passage>,
    passage_meta: &mut BTreeMap<u64, PassageEvalMeta>,
    source_vocab: &mut BTreeSet<String>,
    entity_vocab: &mut BTreeSet<String>,
    id: u64,
    source: String,
    session: Option<String>,
    text: String,
    attachment_bytes: usize,
    runtime: Facts,
    development: Facts,
    is_authoritative: bool,
    source_tier: &str,
    entity_refs: Vec<String>,
    template_group: String,
) {
    source_vocab.insert(source.clone());
    for e in &entity_refs {
        entity_vocab.insert(e.clone());
    }
    for e in &runtime.entities {
        entity_vocab.insert(e.clone());
    }
    for e in &development.entities {
        entity_vocab.insert(e.clone());
    }
    passages.push(Passage {
        id,
        locator: Locator {
            source,
            version: "v1".to_string(),
            session,
            start_byte: 1000 + id * 4096,
        },
        text,
        attachment_bytes,
        runtime,
        development,
    });
    passage_meta.insert(
        id,
        PassageEvalMeta {
            passage_id: id,
            is_authoritative,
            source_tier: source_tier.to_string(),
            entity_refs,
            template_group,
        },
    );
}

fn make_facts(
    entities: Vec<String>,
    validity: Option<Validity>,
    ref_id: &str,
    src_t: i64,
    ass_t: i64,
    obs_t: i64,
) -> Facts {
    Facts {
        entities,
        validity,
        temporal_provenance: Some(TemporalProvenance {
            reference: ref_id.to_string(),
            source_time_ms: Some(src_t),
            asserted_at_ms: Some(ass_t),
            observed_at_ms: Some(obs_t),
            occurrence: Some(Occurrence {
                from_ms: src_t,
                to_ms: obs_t.max(src_t),
            }),
        }),
    }
}

pub fn generate_split(split: SplitName, seed: u64) -> Result<WildSplit> {
    let mut rng = Rng::new(seed);
    let lex = &lexicon_for(split);
    let fams_per_regime = match split {
        SplitName::Train | SplitName::Dev => 4usize,
        SplitName::Terminal => 5usize,
    };
    let queries_per_family = 5usize;

    let mut passages = Vec::new();
    let mut queries = Vec::new();
    let mut judgments = Vec::new();
    let mut query_meta = BTreeMap::new();
    let mut passage_meta = BTreeMap::new();
    let mut entity_vocab = BTreeSet::new();
    let mut template_vocab = BTreeSet::new();
    let mut source_vocab = BTreeSet::new();
    let mut family_vocab = BTreeSet::new();

    let mut next_pid = 1u64;
    // Fixed timeline anchors (2026 epoch-relative ms)
    let t_early = 1_767_225_600_000_i64; // 2026-01-01
    let t_hist_start = t_early + 35 * 86_400_000;
    let t_hist_mid = t_early + 55 * 86_400_000;
    let t_cutover = t_early + 90 * 86_400_000;
    let t_now = t_early + 140 * 86_400_000;
    let t_retro_obs = t_early + 150 * 86_400_000;

    for (r_idx, &regime) in RegimeId::ALL.iter().enumerate() {
        for f_idx in 0..fams_per_regime {
            let fam_id = format!("fam_{}_r{}_{:02}", split.as_str(), r_idx + 1, f_idx + 1);
            family_vocab.insert(fam_id.clone());

            let p_idx = (r_idx * fams_per_regime + f_idx) % lex.prefixes.len();
            let s_idx = (r_idx + f_idx) % lex.suffixes.len();
            let base_prefix = lex.prefixes[p_idx];
            let base_suffix = lex.suffixes[s_idx];

            for q_idx in 0..queries_per_family {
                let qid = format!("{}_q{:02}", fam_id, q_idx + 1);
                let domain = lex.domains[(r_idx + f_idx + q_idx) % lex.domains.len()];
                let verb = lex.verbs[(f_idx + q_idx) % lex.verbs.len()];
                let pp = lex.passive_participles[(f_idx + q_idx) % lex.passive_participles.len()];

                // Globally unique subject & sibling entity per query across the entire split,
                // preventing cross-regime collisions while preserving prefix-trap siblings.
                let global_q_idx = (r_idx * fams_per_regime + f_idx) * queries_per_family + q_idx + 1;
                let ent_subj = format!("{}-{}-Q{:03}", base_prefix, base_suffix, global_q_idx);
                let ent_sib = format!("{}-{}-Q{:03}x", base_prefix, base_suffix, global_q_idx);
                let ent_obj = format!(
                    "{}-{}-Target{}",
                    lex.prefixes[(p_idx + 3) % lex.prefixes.len()],
                    lex.suffixes[(s_idx + 2) % lex.suffixes.len()],
                    q_idx + 1
                );
                let ent_bystander = format!(
                    "{}-Observer-{}",
                    lex.prefixes[(p_idx + 5) % lex.prefixes.len()],
                    q_idx + 1
                );
                entity_vocab.insert(ent_subj.clone());
                entity_vocab.insert(ent_sib.clone());
                entity_vocab.insert(ent_obj.clone());
                entity_vocab.insert(ent_bystander.clone());

                let pol_old = format!("POL-{:02}{:02}{}", r_idx + 1, f_idx + 1, q_idx + 1);
                let pol_new = format!("POL-{:02}{:02}{}B", r_idx + 1, f_idx + 1, q_idx + 1);
                let cohort_id = format!("Cohort-{}-{}{}", base_prefix, f_idx + 1, q_idx + 1);
                let tier_id = format!("Tier-{}-{}{}", base_prefix, f_idx + 1, q_idx + 1);

                let witness_min_bytes = rng.range(1150, 1450);
                let foil_min_bytes = rng.range(720, 960);
                let attach_sz = rng.range(750, 1120);
                let mut alt_witnesses: Vec<Witness> = Vec::new();
                let mut foils: Vec<Foil> = Vec::new();

                // Helper to decide if runtime facts are visible (~55% of records have runtime metadata).
                let show_rt = |rng: &mut Rng| rng.chance(55, 100);

                let (q_text, shape, hints, outcome, tpl_id) = match regime {
                    RegimeId::R1SingleStateCurrent => {
                        // Active policy vs superseded + noisy chat turns with newer observed_at_ms
                        let pid_gold = next_pid;
                        next_pid += 1;
                        let core = format!(
                            "Active policy {pol_new} ({domain}): {ent_subj} {verb} {ent_obj} under binding rule {pol_new}. Effective from {} with open-ended validity.",
                            format_ts(t_cutover)
                        );
                        let (txt, cs, ce) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Source: ledger/{}/active | Record {pol_new}]", lex.source_ns),
                            &core,
                            &format!("Provenance: ratified decision {pol_new} for {ent_subj}."),
                            witness_min_bytes,
                        );
                        let rt_valid = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let rt = if show_rt(&mut rng) {
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], rt_valid.clone(), &pol_new, t_cutover, t_cutover, t_cutover)
                        } else {
                            make_facts(vec![], None, &pol_new, t_cutover, t_cutover, t_cutover)
                        };
                        let dev = make_facts(vec![ent_subj.clone(), ent_obj.clone()], rt_valid, &pol_new, t_cutover, t_cutover, t_cutover);
                        let base_off = 1000 + pid_gold * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_gold,
                            format!("{}/ledger/active/{}", lex.source_ns, fam_id),
                            Some(format!("sess_{fam_id}_ledger")),
                            txt,
                            attach_sz,
                            rt,
                            dev,
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r1_gold", lex.template_tag),
                        );
                        alt_witnesses.push(Witness {
                            passage_id: pid_gold,
                            start_byte: base_off + cs,
                            end_byte: base_off + ce,
                            requires_attachment: true,
                        });

                        // Superseded predecessor with heavy lexical match
                        let pid_old = next_pid;
                        next_pid += 1;
                        let core_old = format!(
                            "Superseded policy {pol_old} ({domain}): {ent_subj} formerly {verb} {ent_bystander} for {domain}. Superseded at {} and no longer current.",
                            format_ts(t_cutover)
                        );
                        let (txt_o, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Historical Archive | {domain} | {ent_subj}]"),
                            &core_old,
                            &format!("Status: superseded by {pol_new} on {}.", format_ts(t_cutover)),
                            foil_min_bytes,
                        );
                        let old_v = Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) });
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_old,
                            format!("{}/archive/superseded/{}", lex.source_ns, fam_id),
                            None,
                            txt_o,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], old_v.clone(), &pol_old, t_early, t_early, t_cutover),
                            make_facts(vec![ent_subj.clone()], old_v, &pol_old, t_early, t_early, t_cutover),
                            true,
                            "historical_ledger",
                            vec![ent_subj.clone()],
                            format!("{}_r1_old", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_old, kind: FoilKind::WrongState });

                        // 6 noisy chat turns / unratified rumors with newer observed_at_ms & heavy lexical overlap
                        for d_i in 0..6 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let core_d = format!(
                                "Chat discussion on what active {domain} rule currently applies to {ent_subj}: someone proposed {ent_subj} might route via {ent_bystander} instead of {ent_obj}, awaiting verification."
                            );
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Chat Turn #{d_i} | Active {domain} rule for {ent_subj}]"),
                                &core_d,
                                &format!("Unratified conversation turn about {ent_subj} {domain}; not an enacted policy."),
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/chat/ops/{}", lex.source_ns, fam_id),
                                Some(format!("chat_{fam_id}")),
                                txt_d,
                                attach_sz,
                                make_facts(vec![], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                false,
                                "chat_draft",
                                vec![ent_subj.clone()],
                                format!("{}_r1_chat", lex.template_tag),
                            );
                        }

                        // Sibling entity policy
                        let pid_sib = next_pid;
                        next_pid += 1;
                        let (txt_s, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | {ent_sib} | {domain}]"),
                            &format!("Active policy for {ent_sib} ({domain}): {ent_sib} {verb} {ent_bystander} effective {}.", format_ts(t_cutover)),
                            "Applies strictly to sibling component.",
                            foil_min_bytes,
                        );
                        let sv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_sib,
                            format!("{}/ledger/active/{}", lex.source_ns, fam_id),
                            None,
                            txt_s,
                            attach_sz,
                            make_facts(vec![ent_sib.clone()], sv.clone(), &format!("sib_{pid_sib}"), t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_sib.clone()], sv, &format!("sib_{pid_sib}"), t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_sib.clone()],
                            format!("{}_r1_sib", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_sib, kind: FoilKind::WrongSubject });

                        let qt = if split == SplitName::Terminal {
                            format!("Under current enacted rules for {domain}, what target does {ent_subj} bind?")
                        } else {
                            format!("What active {domain} rule currently applies to {ent_subj}?")
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::Supported,
                            format!("{}_r1_q", lex.template_tag),
                        )
                    }

                    RegimeId::R2SingleStateHistorical => {
                        // Target is historical window [t_hist_start, t_cutover) containing t_hist_mid.
                        let pid_hist = next_pid;
                        next_pid += 1;
                        let core = format!(
                            "Historical enacted rule {pol_old} for {domain}: from {} until {}, {ent_subj} {verb} {ent_obj}.",
                            format_ts(t_hist_start),
                            format_ts(t_cutover)
                        );
                        let (txt, cs, ce) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Historical Snapshot | {pol_old}]"),
                            &core,
                            &format!("Valid window: [{} .. {}).", format_ts(t_hist_start), format_ts(t_cutover)),
                            witness_min_bytes,
                        );
                        let hv = Some(Validity { from_ms: t_hist_start, to_ms: Some(t_cutover) });
                        let rt = if show_rt(&mut rng) {
                            make_facts(vec![ent_subj.clone()], hv.clone(), &pol_old, t_hist_start, t_hist_start, t_hist_start)
                        } else {
                            // Runtime validity omitted on ~45% of historical entries -> must infer from prose/dates!
                            make_facts(vec![ent_subj.clone()], None, &pol_old, t_hist_start, t_hist_start, t_hist_start)
                        };
                        let dev = make_facts(vec![ent_subj.clone()], hv, &pol_old, t_hist_start, t_hist_start, t_hist_start);
                        let base_off = 1000 + pid_hist * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_hist,
                            format!("{}/ledger/history/{}", lex.source_ns, fam_id),
                            None,
                            txt,
                            attach_sz,
                            rt,
                            dev,
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r2_gold", lex.template_tag),
                        );
                        alt_witnesses.push(Witness {
                            passage_id: pid_hist,
                            start_byte: base_off + cs,
                            end_byte: base_off + ce,
                            requires_attachment: true,
                        });

                        // Current replacement trap (valid [t_cutover, None))
                        let pid_cur = next_pid;
                        next_pid += 1;
                        let (txt_c, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Current {pol_new} | {ent_subj} {domain}]"),
                            &format!("Current active rule {pol_new} effective {}: {ent_subj} {verb} {ent_bystander} for {domain}.", format_ts(t_cutover)),
                            "Replaces historical regime.",
                            foil_min_bytes,
                        );
                        let cv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_cur,
                            format!("{}/ledger/active/{}", lex.source_ns, fam_id),
                            None,
                            txt_c,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], cv.clone(), &pol_new, t_cutover, t_cutover, t_retro_obs),
                            make_facts(vec![ent_subj.clone()], cv, &pol_new, t_cutover, t_cutover, t_retro_obs),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone()],
                            format!("{}_r2_current_trap", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_cur, kind: FoilKind::WrongState });

                        // 6 retrospective audit / chat distractors with fresh observed_at_ms
                        for d_i in 0..6 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Audit Note #{d_i} | Observed {} | {ent_subj} {domain}]", format_ts(t_retro_obs)),
                                &format!("Retrospective observation on {ent_subj} during {domain} review: current operators mention {ent_bystander} while earlier records varied."),
                                "Observation log only; does not establish historical validity window.",
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/audit/logs/{}", lex.source_ns, fam_id),
                                Some(format!("audit_{fam_id}")),
                                txt_d,
                                attach_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("obs_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                make_facts(vec![ent_subj.clone()], None, &format!("obs_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                false,
                                "audit_log",
                                vec![ent_subj.clone()],
                                format!("{}_r2_obs", lex.template_tag),
                            );
                        }

                        let ts_str = format_ts(t_hist_mid);
                        let qt = if split == SplitName::Terminal {
                            format!("As of {ts_str}, which {domain} mandate applied to {ent_subj}?")
                        } else {
                            format!("What {domain} rule governed {ent_subj} as of {ts_str}?")
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_hist_mid) },
                            Outcome::Supported,
                            format!("{}_r2_q", lex.template_tag),
                        )
                    }

                    RegimeId::R3TransitionSupersession => {
                        // 3 witnesses: W_prior [t_early, t_cutover), W_new [t_cutover, None), W_cutover (low overlap, linked via pol_old/pol_new + cutover marker!)
                        let pid_old = next_pid;
                        next_pid += 1;
                        let (txt_old, cs1, ce1) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Baseline {pol_old}]"),
                            &format!("Prior {domain} rule {pol_old}: {ent_subj} {verb} {ent_bystander} from {} until {}.", format_ts(t_early), format_ts(t_cutover)),
                            &format!("Reference code: {pol_old}."),
                            witness_min_bytes,
                        );
                        let ov = Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) });
                        let b1 = 1000 + pid_old * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_old,
                            format!("{}/ledger/history/{}", lex.source_ns, fam_id),
                            None,
                            txt_old,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], ov.clone(), &pol_old, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone()], ov, &pol_old, t_early, t_early, t_early),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_bystander.clone()],
                            format!("{}_r3_prior", lex.template_tag),
                        );

                        let pid_new = next_pid;
                        next_pid += 1;
                        let (txt_new, cs2, ce2) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Replacement {pol_new}]"),
                            &format!("Updated {domain} rule {pol_new}: {ent_subj} {verb} {ent_obj} starting {} (replaces {pol_old}).", format_ts(t_cutover)),
                            &format!("Reference code: {pol_new}; predecessor {pol_old}."),
                            witness_min_bytes,
                        );
                        let nv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let b2 = 1000 + pid_new * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_new,
                            format!("{}/ledger/active/{}", lex.source_ns, fam_id),
                            None,
                            txt_new,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], nv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], nv, &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r3_new", lex.template_tag),
                        );

                        // Cutover witness deliberately avoids repeating ent_subj or domain!
                        // Linked only by policy code pol_old / pol_new and cutover vocabulary!
                        let pid_cut = next_pid;
                        next_pid += 1;
                        let cut_phrase = lex.cutover_phrases[q_idx % lex.cutover_phrases.len()];
                        let (txt_cut, cs3, ce3) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Governance Minutes | Ratification Log {pol_new}]"),
                            &format!("Schedule decree: directive {pol_new} {cut_phrase} {} and terminates {pol_old} cleanly.", format_ts(t_cutover)),
                            &format!("Ratification receipt binding {pol_old} -> {pol_new}."),
                            witness_min_bytes,
                        );
                        let b3 = 1000 + pid_cut * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_cut,
                            format!("{}/governance/minutes/{}", lex.source_ns, fam_id),
                            None,
                            txt_cut,
                            attach_sz,
                            make_facts(vec![], None, &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], None, &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "governance_minutes",
                            vec![],
                            format!("{}_r3_cutover", lex.template_tag),
                        );

                        alt_witnesses.push(Witness { passage_id: pid_old, start_byte: b1 + cs1, end_byte: b1 + ce1, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pid_new, start_byte: b2 + cs2, end_byte: b2 + ce2, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pid_cut, start_byte: b3 + cs3, end_byte: b3 + ce3, requires_attachment: true });

                        // 8 distractors that match the query text very heavily (chat summaries & drafts)
                        for d_i in 0..8 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Chat Digest #{d_i} | {ent_subj} {domain} change discussion]"),
                                &format!("Team thread discussing how {domain} for {ent_subj} changed recently and debating when the transition occurred."),
                                "Informal thread summary; lacks binding ratification identifiers.",
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/chat/digest/{}", lex.source_ns, fam_id),
                                Some(format!("chat_{fam_id}")),
                                txt_d,
                                attach_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                false,
                                "chat_draft",
                                vec![ent_subj.clone()],
                                format!("{}_r3_chat", lex.template_tag),
                            );
                        }

                        let qt = if split == SplitName::Terminal {
                            format!("How did the {domain} directive for {ent_subj} change, and when did the transition occur?")
                        } else {
                            format!("How did the {domain} policy for {ent_subj} change, and when did the transition take effect?")
                        };
                        (
                            qt,
                            Shape::Transition,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::Supported,
                            format!("{}_r3_q", lex.template_tag),
                        )
                    }

                    RegimeId::R4AuthorityHierarchy => {
                        // Authoritative ledger vs 7 newer informal drafts/chat assertions
                        let pid_auth = next_pid;
                        next_pid += 1;
                        let (txt, cs, ce) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Authoritative Policy Ledger | Enacted {pol_new}]"),
                            &format!("Enacted authoritative decision {pol_new} ({domain}): {ent_subj} {verb} {ent_obj}, ratified for enforcement."),
                            &format!("Authority: Policy Council Ledger; effective {}.", format_ts(t_cutover)),
                            witness_min_bytes,
                        );
                        let av = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let base_off = 1000 + pid_auth * 4096;
                        let rt_r4 = if show_rt(&mut rng) {
                            make_facts(vec![ent_subj.clone()], av.clone(), &pol_new, t_cutover, t_cutover, t_cutover)
                        } else {
                            make_facts(vec![ent_subj.clone()], None, &pol_new, t_cutover, t_cutover, t_cutover)
                        };
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_auth,
                            format!("{}/ledger/authoritative/{}", lex.source_ns, fam_id),
                            None,
                            txt,
                            attach_sz,
                            rt_r4,
                            make_facts(vec![ent_subj.clone()], av, &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r4_gold", lex.template_tag),
                        );
                        alt_witnesses.push(Witness {
                            passage_id: pid_auth,
                            start_byte: base_off + cs,
                            end_byte: base_off + ce,
                            requires_attachment: true,
                        });

                        for d_i in 0..7 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Unratified Draft Proposal #{d_i} | Binding {domain} for {ent_subj}]"),
                                &format!("Draft proposal in chat: which binding authoritative {domain} decision governs {ent_subj}? Maybe {ent_subj} {verb} {ent_bystander}, candidate idea only."),
                                &format!("Status: unratified draft for {ent_subj} {domain}; lower source authority."),
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/drafts/chat/{}", lex.source_ns, fam_id),
                                Some(format!("draft_sess_{fam_id}")),
                                txt_d,
                                attach_sz,
                                // Notice runtime validity omitted or only observed later!
                                make_facts(vec![ent_subj.clone()], None, &format!("draft_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                make_facts(vec![ent_subj.clone()], None, &format!("draft_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                false,
                                "unratified_draft",
                                vec![ent_subj.clone()],
                                format!("{}_r4_draft", lex.template_tag),
                            );
                            if d_i == 0 {
                                foils.push(Foil { passage_id: pid_d, kind: FoilKind::WrongState });
                            }
                        }

                        let qt = if split == SplitName::Terminal {
                            format!("What is the authoritative enacted {domain} ruling for {ent_subj}?")
                        } else {
                            format!("Which binding authoritative {domain} decision governs {ent_subj}?")
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::Supported,
                            format!("{}_r4_q", lex.template_tag),
                        )
                    }

                    RegimeId::R5MultiWitnessSynthesis => {
                        // 3-hop chain across 3 sources:
                        // W1: ent_subj -> cohort_id
                        // W2: cohort_id -> tier_id (NO mention of ent_subj!)
                        // W3: tier_id -> ent_obj exception/rule (NO mention of ent_subj or cohort_id!)
                        let pid1 = next_pid;
                        next_pid += 1;
                        let (txt1, cs1, ce1) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Cohort Registry | {ent_subj}]"),
                            &format!("Membership record: {ent_subj} belongs to {cohort_id} for {domain} scheduling."),
                            &format!("Links {ent_subj} -> {cohort_id}."),
                            witness_min_bytes,
                        );
                        let b1 = 1000 + pid1 * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid1,
                            format!("{}/registry/cohorts/{}", lex.source_ns, fam_id),
                            None,
                            txt1,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), cohort_id.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_id, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone(), cohort_id.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_id, t_early, t_early, t_early),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), cohort_id.clone()],
                            format!("{}_r5_leg1", lex.template_tag),
                        );

                        let pid2 = next_pid;
                        next_pid += 1;
                        let (txt2, cs2, ce2) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Allocation Schedule | {cohort_id}]"),
                            &format!("Cohort rule: members of {cohort_id} are assigned directly to {tier_id} controls."),
                            &format!("Links {cohort_id} -> {tier_id}."),
                            witness_min_bytes,
                        );
                        let b2 = 1000 + pid2 * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid2,
                            format!("{}/ledger/tiers/{}", lex.source_ns, fam_id),
                            None,
                            txt2,
                            attach_sz,
                            make_facts(vec![cohort_id.clone(), tier_id.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_id, t_early, t_early, t_early),
                            make_facts(vec![cohort_id.clone(), tier_id.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_id, t_early, t_early, t_early),
                            true,
                            "authoritative_ledger",
                            vec![cohort_id.clone(), tier_id.clone()],
                            format!("{}_r5_leg2", lex.template_tag),
                        );

                        let pid3 = next_pid;
                        next_pid += 1;
                        let (txt3, cs3, ce3) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Operations Exception | {tier_id}]"),
                            &format!("Dispatch rule: {tier_id} permanently {verb} {ent_obj} during failover windows."),
                            &format!("Controls {tier_id} -> {ent_obj}."),
                            witness_min_bytes,
                        );
                        let b3 = 1000 + pid3 * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid3,
                            format!("{}/ops/exceptions/{}", lex.source_ns, fam_id),
                            Some(format!("ops_{fam_id}")),
                            txt3,
                            attach_sz,
                            make_facts(vec![tier_id.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![tier_id.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![tier_id.clone(), ent_obj.clone()],
                            format!("{}_r5_leg3", lex.template_tag),
                        );

                        alt_witnesses.push(Witness { passage_id: pid1, start_byte: b1 + cs1, end_byte: b1 + ce1, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pid2, start_byte: b2 + cs2, end_byte: b2 + ce2, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pid3, start_byte: b3 + cs3, end_byte: b3 + ce3, requires_attachment: true });

                        // Distractors mentioning ent_subj directly so single-query QPS saturates on ent_subj
                        for d_i in 0..8 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Telemetry Summary #{d_i} | {ent_subj} {domain} failover]"),
                                &format!("Daily log for {ent_subj} during {domain} failover checks: cohort membership and tier assignment determine target handler."),
                                "Summary only; lacks explicit cohort or tier mapping rules.",
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/logs/telemetry/{}", lex.source_ns, fam_id),
                                None,
                                txt_d,
                                attach_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("log_{pid_d}"), t_now, t_now, t_now),
                                make_facts(vec![ent_subj.clone()], None, &format!("log_{pid_d}"), t_now, t_now, t_now),
                                false,
                                "telemetry_log",
                                vec![ent_subj.clone()],
                                format!("{}_r5_trap", lex.template_tag),
                            );
                        }

                        let qt = if split == SplitName::Terminal {
                            format!("Across cohort assignment and tier exception rules, which failover target applies to {ent_subj} for {domain}?")
                        } else {
                            format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?")
                        };
                        (
                            qt,
                            Shape::Other,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::Supported,
                            format!("{}_r5_q", lex.template_tag),
                        )
                    }

                    RegimeId::R6AmbiguousEntityRoleFoil => {
                        // Role inversion & passive voice + bystander trap + wrong relation foil!
                        let use_passive_witness = q_idx % 2 == 1;
                        let pid_gold = next_pid;
                        next_pid += 1;
                        let core = if use_passive_witness {
                            format!("Enacted directive {pol_new} ({domain}): {ent_obj} is {pp} by {ent_subj}.")
                        } else {
                            format!("Enacted directive {pol_new} ({domain}): {ent_subj} {verb} {ent_obj}.")
                        };
                        let (txt, cs, ce) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Role Binding {pol_new}]"),
                            &core,
                            &format!("Directed relation binding {pol_new}."),
                            witness_min_bytes,
                        );
                        let gv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let base_off = 1000 + pid_gold * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_gold,
                            format!("{}/ledger/roles/{}", lex.source_ns, fam_id),
                            None,
                            txt,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r6_gold", lex.template_tag),
                        );
                        alt_witnesses.push(Witness {
                            passage_id: pid_gold,
                            start_byte: base_off + cs,
                            end_byte: base_off + ce,
                            requires_attachment: true,
                        });

                        // Foil 1: Exact argument-role swap (identical tokens, reversed active subject/object!)
                        let pid_swap = next_pid;
                        next_pid += 1;
                        let swap_core = if use_passive_witness {
                            format!("Enacted directive POL-SWAP ({domain}): {ent_subj} is {pp} by {ent_obj}.")
                        } else {
                            format!("Enacted directive POL-SWAP ({domain}): {ent_obj} {verb} {ent_subj}.")
                        };
                        let (txt_sw, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | {domain} | {ent_subj} {ent_obj}]"),
                            &swap_core,
                            &format!("Counter-directional {domain} binding involving {ent_obj} and {ent_subj}."),
                            foil_min_bytes,
                        );
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_swap,
                            format!("{}/ledger/roles/{}", lex.source_ns, fam_id),
                            None,
                            txt_sw,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "POL-SWAP", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "POL-SWAP", t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r6_swap", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_swap, kind: FoilKind::WrongSubject });

                        // Foil 2: Bystander trap ("While X is inspected, Bystander verbs Y")
                        let pid_by = next_pid;
                        next_pid += 1;
                        let (txt_by, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Operations Note | {ent_subj} & {ent_obj}]"),
                            &format!("During {domain} audit of {ent_subj}, {ent_bystander} {verb} {ent_obj} without direct intervention from {ent_subj}."),
                            "Bystander context only.",
                            foil_min_bytes,
                        );
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_by,
                            format!("{}/ops/notes/{}", lex.source_ns, fam_id),
                            None,
                            txt_by,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "BYSTANDER", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "BYSTANDER", t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r6_bystander", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_by, kind: FoilKind::WrongSubject });

                        // Foil 3: Wrong relation ("monitors" instead of target verb)
                        let pid_wr = next_pid;
                        next_pid += 1;
                        let (txt_wr, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Telemetry Config | {ent_subj} {domain}]"),
                            &format!("Metric link for {domain}: {ent_subj} passively observes heartbeat counters on {ent_obj}."),
                            "Monitoring relation only.",
                            foil_min_bytes,
                        );
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_wr,
                            format!("{}/telemetry/links/{}", lex.source_ns, fam_id),
                            None,
                            txt_wr,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "MON-LINK", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], None, "MON-LINK", t_cutover, t_cutover, t_cutover),
                            true,
                            "telemetry_config",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r6_wrongrel", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_wr, kind: FoilKind::WrongRelation });

                        // Foil 4: Second role-swapped/bystander ledger entry so foils outnumber the 3-attachment proxy window
                        let pid_sw2 = next_pid;
                        next_pid += 1;
                        let sw2_core = format!("Enacted directive POL-REV2 ({domain}): {ent_obj} {verb} {ent_subj} independently.");
                        let (txt_sw2, _, _) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Reverse Binding | {domain} | {ent_subj} {ent_obj}]"),
                            &sw2_core,
                            &format!("Secondary reverse binding for {ent_obj} and {ent_subj}."),
                            foil_min_bytes,
                        );
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_sw2,
                            format!("{}/ledger/roles/{}", lex.source_ns, fam_id),
                            None,
                            txt_sw2,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv, "POL-REV2", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], None, "POL-REV2", t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r6_swap2", lex.template_tag),
                        );
                        foils.push(Foil { passage_id: pid_sw2, kind: FoilKind::WrongSubject });

                        // Ask in active OR passive form (so both directions exist in both queries & docs)
                        let qt = if q_idx % 2 == 0 {
                            format!("Under {domain}, is {ent_obj} {pp} by {ent_subj}?")
                        } else {
                            format!("Under {domain}, does {ent_subj} {verb} {ent_obj}?")
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::Supported,
                            format!("{}_r6_q", lex.template_tag),
                        )
                    }

                    RegimeId::R7UnresolvedConflict => {
                        // Two authoritative sources with overlapping active validity claiming opposite rules!
                        let pid_a = next_pid;
                        next_pid += 1;
                        let (txt_a, cs_a, ce_a) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Security Council Ruling | Source-A | {ent_subj}]"),
                            &format!("Source-A authoritative mandate ({domain}): {ent_subj} strictly requires isolation lock on {ent_obj}."),
                            "Valid open-ended; no supersession recorded.",
                            witness_min_bytes,
                        );
                        let ba = 1000 + pid_a * 4096;
                        let av = Some(Validity { from_ms: t_cutover, to_ms: None });
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_a,
                            format!("{}/council-a/mandates/{}", lex.source_ns, fam_id),
                            None,
                            txt_a,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-A", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-A", t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone()],
                            format!("{}_r7_side_a", lex.template_tag),
                        );

                        let pid_b = next_pid;
                        next_pid += 1;
                        let (txt_b, cs_b, ce_b) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Platform Board Directive | Source-B | {ent_subj}]"),
                            &format!("Source-B authoritative directive ({domain}): {ent_subj} explicitly prohibits isolation lock on {ent_obj}."),
                            "Active directive overlapping Source-A; conflict unresolved.",
                            witness_min_bytes,
                        );
                        let bb = 1000 + pid_b * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_b,
                            format!("{}/board-b/directives/{}", lex.source_ns, fam_id),
                            None,
                            txt_b,
                            attach_sz,
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-B", t_cutover + 86_400_000, t_cutover + 86_400_000, t_retro_obs),
                            make_facts(vec![ent_subj.clone()], av, "CONF-B", t_cutover + 86_400_000, t_cutover + 86_400_000, t_retro_obs),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone()],
                            format!("{}_r7_side_b", lex.template_tag),
                        );

                        alt_witnesses.push(Witness { passage_id: pid_a, start_byte: ba + cs_a, end_byte: ba + ce_a, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pid_b, start_byte: bb + cs_b, end_byte: bb + ce_b, requires_attachment: true });

                        for d_i in 0..6 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Ops Chat #{d_i} | Authoritative {ent_subj} isolation lock {domain}]"),
                                &format!("Operators noticed authoritative sources disagree on whether {ent_subj} enforces an isolation lock on {ent_obj} during {domain}."),
                                &format!("Informal comment on {ent_subj} {domain} isolation lock."),
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/chat/ops/{}", lex.source_ns, fam_id),
                                None,
                                txt_d,
                                attach_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{pid_d}"), t_retro_obs, t_retro_obs, t_retro_obs),
                                false,
                                "chat_draft",
                                vec![ent_subj.clone()],
                                format!("{}_r7_chat", lex.template_tag),
                            );
                        }

                        let qt = format!("Do authoritative sources agree on whether {ent_subj} enforces an isolation lock on {ent_obj} for {domain}?");
                        (
                            qt,
                            Shape::Conflict,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::UnresolvedConflict,
                            format!("{}_r7_q", lex.template_tag),
                        )
                    }

                    RegimeId::R8ExplicitNegative => {
                        // Explicit rejection / negation witness vs positive rumor/expired drafts
                        let pid_rej = next_pid;
                        next_pid += 1;
                        let (txt, cs, ce) = pad_to_min_bytes(
                            &mut rng,
                            lex,
                            &format!("[Policy Ledger | Explicit Rejection {pol_new}]"),
                            &format!("Binding rejection {pol_new} ({domain}): {ent_subj} explicitly denies and prohibits {ent_obj}; request rejected."),
                            "Status: explicit negative ruling in force.",
                            witness_min_bytes,
                        );
                        let bv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let base_off = 1000 + pid_rej * 4096;
                        push_passage(
                            &mut passages,
                            &mut passage_meta,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_rej,
                            format!("{}/ledger/rejections/{}", lex.source_ns, fam_id),
                            None,
                            txt,
                            attach_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], bv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], bv, &pol_new, t_cutover, t_cutover, t_cutover),
                            true,
                            "authoritative_ledger",
                            vec![ent_subj.clone(), ent_obj.clone()],
                            format!("{}_r8_gold", lex.template_tag),
                        );
                        alt_witnesses.push(Witness {
                            passage_id: pid_rej,
                            start_byte: base_off + cs,
                            end_byte: base_off + ce,
                            requires_attachment: true,
                        });

                        for d_i in 0..5 {
                            let pid_d = next_pid;
                            next_pid += 1;
                            let (txt_d, _, _) = pad_to_min_bytes(
                                &mut rng,
                                lex,
                                &format!("[Proposal Draft #{d_i} | {ent_subj} {domain}]"),
                                &format!("Proposed allowance: {ent_subj} could permit {ent_obj} under {domain} if approved later."),
                                "Unratified draft proposal.",
                                foil_min_bytes,
                            );
                            push_passage(
                                &mut passages,
                                &mut passage_meta,
                                &mut source_vocab,
                                &mut entity_vocab,
                                pid_d,
                                format!("{}/drafts/proposals/{}", lex.source_ns, fam_id),
                                None,
                                txt_d,
                                attach_sz,
                                make_facts(vec![ent_subj.clone(), ent_obj.clone()], None, &format!("prop_{pid_d}"), t_early, t_early, t_early),
                                make_facts(vec![ent_subj.clone(), ent_obj.clone()], None, &format!("prop_{pid_d}"), t_early, t_early, t_early),
                                false,
                                "unratified_draft",
                                vec![ent_subj.clone(), ent_obj.clone()],
                                format!("{}_r8_trap", lex.template_tag),
                            );
                            if d_i == 0 {
                                foils.push(Foil { passage_id: pid_d, kind: FoilKind::WrongState });
                            }
                        }

                        let cue_idx = q_idx % lex.neg_cues.len();
                        let qt = if cue_idx == 1 {
                            match split {
                                SplitName::Train => format!("Does {ent_subj} currently not hold authorization for {ent_obj} under {domain}?"),
                                SplitName::Dev => format!("Does {ent_subj} not hold clearance for {ent_obj} under {domain}?"),
                                SplitName::Terminal => format!("Does {ent_subj} currently refrain from holding {ent_obj} under {domain}?"),
                            }
                        } else {
                            format!("{} {ent_subj} holds authorization for {ent_obj} under {domain}?", lex.neg_cues[cue_idx])
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::ExplicitNegative,
                            format!("{}_r8_q", lex.template_tag),
                        )
                    }

                    RegimeId::R9InsufficientInSnapshot => {
                        // Genuinely missing evidence inside snapshot: only drafts, expired rules, sibling entity, or 1/2 synthesis legs!
                        let subtype = q_idx % 4;
                        match subtype {
                            0 => {
                                // Only unratified drafts exist
                                for d_i in 0..4 {
                                    let pid_d = next_pid;
                                    next_pid += 1;
                                    let (txt_d, _, _) = pad_to_min_bytes(
                                        &mut rng,
                                        lex,
                                        &format!("[Draft Note #{d_i} | {ent_subj} {domain}]"),
                                        &format!("Unratified suggestion: {ent_subj} might adopt {ent_obj} for {domain}; pending formal vote."),
                                        "No authoritative decision in snapshot.",
                                        foil_min_bytes,
                                    );
                                    push_passage(
                                        &mut passages,
                                        &mut passage_meta,
                                        &mut source_vocab,
                                        &mut entity_vocab,
                                        pid_d,
                                        format!("{}/drafts/{}", lex.source_ns, fam_id),
                                        None,
                                        txt_d,
                                        attach_sz,
                                        make_facts(vec![ent_subj.clone()], None, &format!("dr_{pid_d}"), t_now, t_now, t_now),
                                        make_facts(vec![ent_subj.clone()], None, &format!("dr_{pid_d}"), t_now, t_now, t_now),
                                        false,
                                        "unratified_draft",
                                        vec![ent_subj.clone()],
                                        format!("{}_r9_draftonly", lex.template_tag),
                                    );
                                }
                            }
                            1 => {
                                // Expired policy only [t_early, t_cutover), no current active rule at t_now!
                                let pid_exp = next_pid;
                                next_pid += 1;
                                let (txt_e, _, _) = pad_to_min_bytes(
                                    &mut rng,
                                    lex,
                                    &format!("[Expired Ledger | {pol_old} | {ent_subj}]"),
                                    &format!("Expired {domain} rule {pol_old}: {ent_subj} {verb} {ent_obj} from {} until {}, now expired with no replacement.", format_ts(t_early), format_ts(t_cutover)),
                                    "Expired interval only.",
                                    foil_min_bytes,
                                );
                                let ev = Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) });
                                push_passage(
                                    &mut passages,
                                    &mut passage_meta,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    pid_exp,
                                    format!("{}/ledger/expired/{}", lex.source_ns, fam_id),
                                    None,
                                    txt_e,
                                    attach_sz,
                                    make_facts(vec![ent_subj.clone()], ev.clone(), &pol_old, t_early, t_early, t_early),
                                    make_facts(vec![ent_subj.clone()], ev, &pol_old, t_early, t_early, t_early),
                                    true,
                                    "historical_ledger",
                                    vec![ent_subj.clone()],
                                    format!("{}_r9_expired", lex.template_tag),
                                );
                            }
                            2 => {
                                // Only sibling entity policy exists!
                                let pid_sib = next_pid;
                                next_pid += 1;
                                let (txt_s, _, _) = pad_to_min_bytes(
                                    &mut rng,
                                    lex,
                                    &format!("[Policy Ledger | {ent_sib} | {domain}]"),
                                    &format!("Active policy for sibling {ent_sib}: {ent_sib} {verb} {ent_obj} under {domain}."),
                                    &format!("Note: applies strictly to sibling component {ent_sib}."),
                                    foil_min_bytes,
                                );
                                let sv = Some(Validity { from_ms: t_cutover, to_ms: None });
                                push_passage(
                                    &mut passages,
                                    &mut passage_meta,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    pid_sib,
                                    format!("{}/ledger/active/{}", lex.source_ns, fam_id),
                                    None,
                                    txt_s,
                                    attach_sz,
                                    make_facts(vec![ent_sib.clone()], sv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                                    make_facts(vec![ent_sib.clone()], sv, &pol_new, t_cutover, t_cutover, t_cutover),
                                    true,
                                    "authoritative_ledger",
                                    vec![ent_sib.clone()],
                                    format!("{}_r9_sibonly", lex.template_tag),
                                );
                            }
                            _ => {
                                // Incomplete transition/synthesis: prior decision exists, replacement missing!
                                let pid_p = next_pid;
                                next_pid += 1;
                                let (txt_p, _, _) = pad_to_min_bytes(
                                    &mut rng,
                                    lex,
                                    &format!("[Cohort Registry | {ent_subj}]"),
                                    &format!("{ent_subj} belongs to {cohort_id} for {domain}, pending downstream tier mapping."),
                                    "Partial record; tier mapping absent from snapshot.",
                                    foil_min_bytes,
                                );
                                push_passage(
                                    &mut passages,
                                    &mut passage_meta,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    pid_p,
                                    format!("{}/registry/cohorts/{}", lex.source_ns, fam_id),
                                    None,
                                    txt_p,
                                    attach_sz,
                                    make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_id, t_early, t_early, t_early),
                                    make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_id, t_early, t_early, t_early),
                                    true,
                                    "authoritative_ledger",
                                    vec![ent_subj.clone(), cohort_id.clone()],
                                    format!("{}_r9_partial", lex.template_tag),
                                );
                            }
                        }

                        let (qt, shp, hnt) = if subtype == 3 {
                            (
                                format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?"),
                                Shape::Other,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            )
                        } else {
                            (
                                format!("What active {domain} ruling currently governs {ent_subj}?"),
                                Shape::SingleState,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            )
                        };
                        (qt, shp, hnt, Outcome::Insufficient, format!("{}_r9_q", lex.template_tag))
                    }
                };

                template_vocab.insert(tpl_id.clone());
                let expected_obligations = alt_witnesses.len();
                let alternatives = if outcome == Outcome::Insufficient {
                    Vec::new()
                } else {
                    vec![alt_witnesses]
                };

                queries.push(Query {
                    id: qid.clone(),
                    family: fam_id.clone(),
                    text: q_text,
                    shape,
                    hints,
                });
                judgments.push(Judgment {
                    query_id: qid.clone(),
                    outcome,
                    alternatives,
                    semantic_foils: foils,
                });
                query_meta.insert(
                    qid.clone(),
                    QueryEvalMeta {
                        query_id: qid,
                        regime,
                        template_id: tpl_id,
                        subject_entity: ent_subj,
                        object_entity: ent_obj,
                        target_as_of_ms: if regime == RegimeId::R2SingleStateHistorical {
                            Some(t_hist_mid)
                        } else if matches!(
                            regime,
                            RegimeId::R1SingleStateCurrent
                                | RegimeId::R4AuthorityHierarchy
                                | RegimeId::R6AmbiguousEntityRoleFoil
                                | RegimeId::R8ExplicitNegative
                        ) {
                            Some(t_now)
                        } else {
                            None
                        },
                        expected_obligations,
                        requires_negation_flip: regime == RegimeId::R8ExplicitNegative,
                        requires_conflict_pair: regime == RegimeId::R7UnresolvedConflict,
                    },
                );
            }
        }
    }

    let snapshot = format!("phoenix-wild-01.{}.v1", split.as_str());
    let workload = Workload {
        contract: "phoenix.qps.residual-workload/v1".to_string(),
        snapshot: snapshot.clone(),
        kind: Kind::Fixture,
        authorization_ref: None,
        depths: vec![COMPARISON_DEPTH, PRIMARY_DEPTH],
        primary_depth: PRIMARY_DEPTH,
        item_budget: ITEM_BUDGET,
        byte_budget: BYTE_BUDGET,
        shortlist_cap: SHORTLIST_CAP,
        passages,
        queries,
    };
    let witnesses = Witnesses {
        contract: "phoenix.qps.residual-witnesses/v1".to_string(),
        snapshot,
        adjudication_ref: format!("wild01-synthetic-adjudicator-{}", split.as_str()),
        judgments,
    };

    // Enforce exact qps_residual_map contract compliance!
    validate_contract(&workload, &witnesses)?;

    Ok(WildSplit {
        split,
        seed,
        workload,
        witnesses,
        query_meta,
        passage_meta,
        entity_vocab,
        template_vocab,
        source_vocab,
        family_vocab,
    })
}

pub fn generate_all_splits() -> Result<(WildSplit, WildSplit, WildSplit)> {
    let train = generate_split(SplitName::Train, 0x5749_4C44_0001_0001)?;
    let dev = generate_split(SplitName::Dev, 0x5749_4C44_0002_0002)?;
    let terminal = generate_split(SplitName::Terminal, 0x5749_4C44_0003_0003)?;
    Ok((train, dev, terminal))
}
