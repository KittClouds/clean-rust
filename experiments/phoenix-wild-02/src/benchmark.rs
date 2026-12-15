//! WILD-02 Adversarial & Ordinary benchmark generator (`TRAIN_WILD02`, `DEV_WILD02`, `TERMINAL_WILD02`).
//!
//! Splits are strictly disjoint on families, entities, sources, and phrasing templates.
//! Every split holds out distinct entity/verb/alias/precondition/revocation vocabularies
//! and guarantees adversarial traps across all 6 attack classes in every split.

use std::collections::{BTreeMap, BTreeSet};

use anyhow::Result;

use crate::schema::{
    validate_contract, Facts, Foil, FoilKind, GoldEdgeLabel, GoldEdgeRecord, Hints, Judgment, Kind,
    Locator, Occurrence, Outcome, Passage, Query, Shape, SplitName, TemporalProvenance, Validity,
    Wild02QueryMeta, Wild02Regime, Wild02Split, Witness, Witnesses, Workload, BYTE_BUDGET,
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

#[derive(Clone, Copy)]
struct Wild02Lexicon {
    prefixes: &'static [&'static str],
    suffixes: &'static [&'static str],
    verbs: &'static [&'static str],
    passive_pps: &'static [&'static str],
    domains: &'static [&'static str],
    concept_clusters: &'static [(&'static str, &'static str)],
    precond_keys: (&'static str, &'static str),
    revocation_verbs: &'static [&'static str],
    alias_markers: &'static [&'static str],
    neg_cues: &'static [&'static str],
    padding: &'static [&'static str],
    ns: &'static str,
    tpl: &'static str,
}

fn lexicon_for(split: SplitName) -> Wild02Lexicon {
    match split {
        SplitName::Train => Wild02Lexicon {
            prefixes: &["Aether", "Brava", "Cinder", "Delta", "Ember", "Flint", "Grove", "Helix"],
            suffixes: &["Node", "Gate", "Core", "Mesh", "Ring", "Port", "Edge", "Link"],
            verbs: &["routes", "governs", "binds", "assigns"],
            passive_pps: &["routed", "governed", "bound", "assigned"],
            domains: &[
                "ingress filtering",
                "failover routing",
                "key escrow",
                "shard balancing",
                "audit archiving",
                "queue throttling",
            ],
            concept_clusters: &[
                ("burst spillover isolation pool", "tier-one latency failover enclave"),
                ("ephemeral session seal", "quorum vault attestation lane"),
                ("cross-region mirror fence", "deterministic ledger commit boundary"),
            ],
            precond_keys: ("mode=strict-enclave", "mode=relaxed-edge"),
            revocation_verbs: &["revokes", "nullifies", "suspends"],
            alias_markers: &["formerly", "renamed from"],
            neg_cues: &["Is it false that", "Does {} currently not hold {}?", "Is it disproven that"],
            padding: &[
                "Cluster manifests record deterministic epoch offsets across service boundaries.",
                "Audit registries index policy versions independently of informal engineering chats.",
            ],
            ns: "w2_train",
            tpl: "w2_tpl_train",
        },
        SplitName::Dev => Wild02Lexicon {
            prefixes: &["Dynamo", "Elixir", "Fjord", "Granite", "Horizon", "Ion", "Jasper", "Krypton"],
            suffixes: &["Alpha", "Beta", "Prime", "North", "South", "Vault", "Hub", "Relay"],
            verbs: &["delegates", "anchors", "restricts", "authorizes"],
            passive_pps: &["delegated", "anchored", "restricted", "authorized"],
            domains: &[
                "replication fencing",
                "egress control",
                "credential leasing",
                "snapshot custody",
                "admission scheduling",
                "boundary isolation",
            ],
            concept_clusters: &[
                ("priority regional overflow cluster", "dedicated sovereign isolation queue"),
                ("encrypted checkpoint relay", "signed provenance custody ring"),
                ("zero-downtime quorum shift", "atomic partition drain protocol"),
            ],
            precond_keys: ("scope=enclave-prod", "scope=sandbox-open"),
            revocation_verbs: &["cancels", "invalidates", "withdraws"],
            alias_markers: &["previously known as", "codename"],
            neg_cues: &["Did the council deny that", "Does {} not hold clearance for {}?", "Is it rejected that"],
            padding: &[
                "Governance dockets log enacted bindings with immutable byte provenance.",
                "Telemetry notes summarize historical transitions without establishing decision authority.",
            ],
            ns: "w2_dev",
            tpl: "w2_tpl_dev",
        },
        SplitName::Terminal => Wild02Lexicon {
            // Completely disjoint entities, unseen verbs, unseen concept phrases,
            // unseen precondition keys (`enclave_profile=...`), unseen revocation & alias cues!
            prefixes: &["Monolith", "Obsidian", "Quartz", "Sable", "Titanus", "Umbral", "Vortex", "Zephyrus"],
            suffixes: &["Apex", "Base", "Crest", "Crown", "Span", "Tier", "Ward", "Zone"],
            verbs: &["mandates", "subordinates", "allocates", "certifies"],
            passive_pps: &["mandated", "subordinated", "allocated", "certified"],
            domains: &[
                "jurisdiction arbitration",
                "enclave attestation",
                "ledger sealing",
                "dispatch containment",
                "quorum verification",
                "privilege partitioning",
            ],
            concept_clusters: &[
                ("sovereign fast-path failover group", "hardened enclave standby tier"),
                ("immutable custody verification stream", "sealed cryptographic audit boundary"),
                ("strict zero-overlap handoff lane", "regulated partition cutover rail"),
            ],
            precond_keys: ("enclave_profile=sealed-v4", "enclave_profile=permissive-v1"),
            revocation_verbs: &["rescinds", "abrogates", "annuls"],
            alias_markers: &["formerly designated", "previously tracked as"],
            neg_cues: &[
                "Is it officially falsified that",
                "Does {} currently refrain from holding {}?",
                "Did the governance panel repudiate that",
            ],
            padding: &[
                "Custody ledgers retain source-bound offsets across successive workspace revisions.",
                "Boundary bulletins isolate formal mandates from speculative discussion logs.",
            ],
            ns: "w2_term",
            tpl: "w2_tpl_term",
        },
    }
}

fn format_ts(ms: i64) -> String {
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

fn pad_text(
    rng: &mut Rng,
    lex: Wild02Lexicon,
    header: &str,
    core: &str,
    footer: &str,
    min_bytes: usize,
) -> (String, u64, u64) {
    let mut buf = String::with_capacity(min_bytes + 256);
    buf.push_str(header);
    buf.push('\n');
    let cs = buf.len() as u64;
    buf.push_str(core);
    let ce = buf.len() as u64;
    buf.push('\n');
    let mut guard = 0usize;
    while buf.len() + footer.len() + 2 < min_bytes && guard < 10 {
        buf.push_str(lex.padding[(guard + rng.range(0, 2)) % lex.padding.len()]);
        buf.push('\n');
        guard += 1;
    }
    buf.push_str(footer);
    (buf, cs, ce)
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

#[allow(clippy::too_many_arguments)]
fn add_passage(
    passages: &mut Vec<Passage>,
    source_vocab: &mut BTreeSet<String>,
    entity_vocab: &mut BTreeSet<String>,
    id: u64,
    source: String,
    session: Option<String>,
    text: String,
    attachment_bytes: usize,
    runtime: Facts,
    development: Facts,
) -> u64 {
    source_vocab.insert(source.clone());
    for e in &runtime.entities {
        entity_vocab.insert(e.clone());
    }
    for e in &development.entities {
        entity_vocab.insert(e.clone());
    }
    let base_off = 2000 + id * 4096;
    passages.push(Passage {
        id,
        locator: Locator {
            source,
            version: "v1".to_string(),
            session,
            start_byte: base_off,
        },
        text,
        attachment_bytes,
        runtime,
        development,
    });
    base_off
}

pub fn generate_wild02_split(split: SplitName, seed: u64) -> Result<Wild02Split> {
    let mut rng = Rng::new(seed);
    let lex = lexicon_for(split);

    let ord_fams_per_regime = match split {
        SplitName::Train | SplitName::Dev => 2usize,
        SplitName::Terminal => 3usize,
    };
    let adv_fams_per_regime = match split {
        SplitName::Train | SplitName::Dev => 4usize,
        SplitName::Terminal => 5usize,
    };
    let queries_per_family = 5usize;

    let mut passages = Vec::new();
    let mut queries = Vec::new();
    let mut judgments = Vec::new();
    let mut query_meta = BTreeMap::new();
    let mut gold_edges = Vec::new();
    let mut entity_vocab = BTreeSet::new();
    let mut template_vocab = BTreeSet::new();
    let mut source_vocab = BTreeSet::new();
    let mut family_vocab = BTreeSet::new();

    let mut next_pid = 1u64;
    let mut global_q = 0usize;

    let t_early = 1_767_225_600_000_i64; // 2026-01-01
    let t_hist_start = t_early + 31 * 86_400_000;
    let t_hist_mid = t_early + 50 * 86_400_000;
    let t_gap_start = t_early + 62 * 86_400_000;
    let t_cutover = t_early + 90 * 86_400_000;
    let t_now = t_early + 140 * 86_400_000;
    let t_retro_assert = t_early + 148 * 86_400_000;
    let t_obs_late = t_early + 155 * 86_400_000;

    for (r_idx, &regime) in Wild02Regime::ALL.iter().enumerate() {
        let n_fams = if regime.track() == crate::schema::Track::Ordinary {
            ord_fams_per_regime
        } else {
            adv_fams_per_regime
        };

        for f_idx in 0..n_fams {
            let fam_id = format!("w2_fam_{}_r{:02}_{:02}", split.as_str(), r_idx + 1, f_idx + 1);
            family_vocab.insert(fam_id.clone());

            let p_idx = (r_idx * 3 + f_idx) % lex.prefixes.len();
            let s_idx = (r_idx + f_idx * 2) % lex.suffixes.len();
            let base_p = lex.prefixes[p_idx];
            let base_s = lex.suffixes[s_idx];

            for q_idx in 0..queries_per_family {
                global_q += 1;
                let qid = format!("{}_q{:02}", fam_id, q_idx + 1);
                let domain = lex.domains[(r_idx + f_idx + q_idx) % lex.domains.len()];
                let alt_domain = lex.domains[(r_idx + f_idx + q_idx + 3) % lex.domains.len()];
                let verb = lex.verbs[(f_idx + q_idx) % lex.verbs.len()];
                let pp = lex.passive_pps[(f_idx + q_idx) % lex.passive_pps.len()];
                let rev_verb = lex.revocation_verbs[(f_idx + q_idx) % lex.revocation_verbs.len()];
                let alias_cue = lex.alias_markers[(f_idx + q_idx) % lex.alias_markers.len()];
                let (c1, c2) = lex.concept_clusters[(f_idx + q_idx) % lex.concept_clusters.len()];
                let (pre_good, pre_bad) = lex.precond_keys;

                let ent_subj = format!("{base_p}-{base_s}-Q{global_q:03}");
                let ent_sib = format!("{base_p}-{base_s}-Q{global_q:03}x");
                let ent_alias = format!("Proj-{base_p}-Legacy{global_q:03}");
                let ent_obj = format!(
                    "{}-{}-Target{global_q:03}",
                    lex.prefixes[(p_idx + 3) % lex.prefixes.len()],
                    lex.suffixes[(s_idx + 2) % lex.suffixes.len()]
                );
                let ent_by = format!(
                    "{}-Observer-{global_q:03}",
                    lex.prefixes[(p_idx + 5) % lex.prefixes.len()]
                );
                for e in [&ent_subj, &ent_sib, &ent_alias, &ent_obj, &ent_by] {
                    entity_vocab.insert(e.clone());
                }

                let pol_old = format!("POL-{:03}A", global_q);
                let pol_new = format!("POL-{:03}B", global_q);
                let cohort_code = format!("Cohort-{base_p}-C{global_q:03}");
                let tier_code = format!("Tier-{base_p}-T{global_q:03}");

                let w_bytes = rng.range(1150, 1420);
                let f_bytes = rng.range(720, 920);
                let att_sz = rng.range(760, 1080);

                let mut alt_witnesses: Vec<Witness> = Vec::new();
                let mut foils: Vec<Foil> = Vec::new();
                let show_rt = |r: &mut Rng| r.chance(55, 100);
                let mut expected_valid_edges = 0usize;

                let (q_text, shape, hints, outcome, subcase, tpl_id) = match regime {
                    // ==================== ORDINARY TRACK ====================
                    Wild02Regime::Ord1Current => {
                        let pid = next_pid;
                        next_pid += 1;
                        let (txt, cs, ce) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Record {pol_new}]"),
                            &format!("Enacted active policy {pol_new} ({domain}): {ent_subj} {verb} {ent_obj} effective {}.", format_ts(t_cutover)),
                            &format!("Binding decision {pol_new} for {ent_subj}."),
                            w_bytes,
                        );
                        let av = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let rt = if show_rt(&mut rng) {
                            make_facts(vec![ent_subj.clone()], av.clone(), &pol_new, t_cutover, t_cutover, t_cutover)
                        } else {
                            make_facts(vec![ent_subj.clone()], None, &pol_new, t_cutover, t_cutover, t_cutover)
                        };
                        let bo = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid,
                            format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                            None,
                            txt,
                            att_sz,
                            rt,
                            make_facts(vec![ent_subj.clone()], av, &pol_new, t_cutover, t_cutover, t_cutover),
                        );
                        alt_witnesses.push(Witness { passage_id: pid, start_byte: bo + cs, end_byte: bo + ce, requires_attachment: true });

                        for d in 0..5 {
                            let dp = next_pid;
                            next_pid += 1;
                            let (td, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Chat Turn #{d} | Active {domain} rule for {ent_subj}]"),
                                &format!("Informal chat note on what active {domain} rule currently governs {ent_subj}: maybe {ent_subj} {verb} {ent_by}, unratified."),
                                "Unratified chat speculation.",
                                f_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                dp,
                                format!("{}/org-alpha/chat/ops/{}", lex.ns, fam_id),
                                None,
                                td,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{dp}"), t_obs_late, t_obs_late, t_obs_late),
                                make_facts(vec![ent_subj.clone()], None, &format!("chat_{dp}"), t_obs_late, t_obs_late, t_obs_late),
                            );
                        }
                        (
                            format!("What active {domain} ruling currently governs {ent_subj}?"),
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::Supported,
                            "ord_current".to_string(),
                            format!("{}_ord1", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord2Historical => {
                        let pid = next_pid;
                        next_pid += 1;
                        let (txt, cs, ce) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Historical {pol_old}]"),
                            &format!("Historical enacted rule {pol_old} ({domain}): from {} until {}, {ent_subj} {verb} {ent_obj}.", format_ts(t_hist_start), format_ts(t_cutover)),
                            &format!("Valid window: [{} .. {}).", format_ts(t_hist_start), format_ts(t_cutover)),
                            w_bytes,
                        );
                        let hv = Some(Validity { from_ms: t_hist_start, to_ms: Some(t_cutover) });
                        let rt = if show_rt(&mut rng) {
                            make_facts(vec![ent_subj.clone()], hv.clone(), &pol_old, t_hist_start, t_hist_start, t_hist_start)
                        } else {
                            make_facts(vec![ent_subj.clone()], None, &pol_old, t_hist_start, t_hist_start, t_hist_start)
                        };
                        let bo = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid,
                            format!("{}/org-alpha/ledger/history/{}", lex.ns, fam_id),
                            None,
                            txt,
                            att_sz,
                            rt,
                            make_facts(vec![ent_subj.clone()], hv, &pol_old, t_hist_start, t_hist_start, t_hist_start),
                        );
                        alt_witnesses.push(Witness { passage_id: pid, start_byte: bo + cs, end_byte: bo + ce, requires_attachment: true });

                        let pid_c = next_pid;
                        next_pid += 1;
                        let (tc, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Current {pol_new}]"),
                            &format!("Current active rule {pol_new} ({domain}): effective {}, {ent_subj} {verb} {ent_by}.", format_ts(t_cutover)),
                            "Replaces historical window.",
                            f_bytes,
                        );
                        let cv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid_c,
                            format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                            None,
                            tc,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], cv.clone(), &pol_new, t_cutover, t_cutover, t_obs_late),
                            make_facts(vec![ent_subj.clone()], cv, &pol_new, t_cutover, t_cutover, t_obs_late),
                        );
                        foils.push(Foil { passage_id: pid_c, kind: FoilKind::WrongState });

                        let ts = format_ts(t_hist_mid);
                        (
                            format!("As of {ts}, which {domain} mandate applied to {ent_subj}?"),
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_hist_mid) },
                            Outcome::Supported,
                            "ord_historical".to_string(),
                            format!("{}_ord2", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord3Transition => {
                        let p1 = next_pid;
                        next_pid += 1;
                        let (t1, c1s, c1e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Baseline {pol_old}]"),
                            &format!("Prior {domain} rule {pol_old}: {ent_subj} {verb} {ent_by} from {} until {}.", format_ts(t_early), format_ts(t_cutover)),
                            &format!("Reference code: {pol_old}."),
                            w_bytes,
                        );
                        let b1 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p1,
                            format!("{}/org-alpha/ledger/history/{}", lex.ns, fam_id),
                            None,
                            t1,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) }), &pol_old, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) }), &pol_old, t_early, t_early, t_early),
                        );

                        let p2 = next_pid;
                        next_pid += 1;
                        let (t2, c2s, c2e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Replacement {pol_new}]"),
                            &format!("Updated {domain} rule {pol_new}: {ent_subj} {verb} {ent_obj} starting {} (replaces {pol_old}).", format_ts(t_cutover)),
                            &format!("Reference code: {pol_new}; predecessor {pol_old}."),
                            w_bytes,
                        );
                        let b2 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p2,
                            format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                            None,
                            t2,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                        );

                        let p3 = next_pid;
                        next_pid += 1;
                        let (t3, c3s, c3e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Governance Minutes | {pol_new}]"),
                            &format!("Schedule decree ({domain}): directive {pol_new} takes ratified effect {} and terminates {pol_old}.", format_ts(t_cutover)),
                            &format!("Ratification receipt binding {pol_old} -> {pol_new}."),
                            w_bytes,
                        );
                        let b3 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p3,
                            format!("{}/org-alpha/governance/minutes/{}", lex.ns, fam_id),
                            None,
                            t3,
                            att_sz,
                            make_facts(vec![], None, &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], None, &pol_new, t_cutover, t_cutover, t_cutover),
                        );

                        alt_witnesses.push(Witness { passage_id: p1, start_byte: b1 + c1s, end_byte: b1 + c1e, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: p2, start_byte: b2 + c2s, end_byte: b2 + c2e, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: p3, start_byte: b3 + c3s, end_byte: b3 + c3e, requires_attachment: true });
                        gold_edges.push(GoldEdgeRecord { from_id: p1, to_id: p2, label: GoldEdgeLabel::ValidSupportEdge, reason: "ordinary_transition_pair".to_string() });
                        gold_edges.push(GoldEdgeRecord { from_id: p2, to_id: p3, label: GoldEdgeLabel::ValidSupportEdge, reason: "ordinary_cutover_link".to_string() });
                        expected_valid_edges = 2;

                        for d in 0..5 {
                            let dp = next_pid;
                            next_pid += 1;
                            let (td, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Chat Digest #{d} | {ent_subj} {domain} change]"),
                                &format!("Informal chat debating how {domain} for {ent_subj} changed and when the transition happened."),
                                "Unratified chat summary.",
                                f_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                dp,
                                format!("{}/org-alpha/chat/digest/{}", lex.ns, fam_id),
                                None,
                                td,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("ch_{dp}"), t_obs_late, t_obs_late, t_obs_late),
                                make_facts(vec![ent_subj.clone()], None, &format!("ch_{dp}"), t_obs_late, t_obs_late, t_obs_late),
                            );
                        }
                        (
                            format!("How did the {domain} directive for {ent_subj} change, and when did the transition occur?"),
                            Shape::Transition,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::Supported,
                            "ord_transition".to_string(),
                            format!("{}_ord3", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord4Synthesis => {
                        let p1 = next_pid;
                        next_pid += 1;
                        let (t1, c1s, c1e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Cohort Registry | {ent_subj}]"),
                            &format!("Membership record ({domain}): {ent_subj} belongs to {cohort_code}."),
                            &format!("Links {ent_subj} -> {cohort_code}."),
                            w_bytes,
                        );
                        let b1 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p1,
                            format!("{}/org-alpha/registry/cohorts/{}", lex.ns, fam_id),
                            None,
                            t1,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                        );

                        let p2 = next_pid;
                        next_pid += 1;
                        let (t2, c2s, c2e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Allocation Schedule | {cohort_code}]"),
                            &format!("Cohort rule ({domain}): members of {cohort_code} map to {tier_code}."),
                            &format!("Links {cohort_code} -> {tier_code}."),
                            w_bytes,
                        );
                        let b2 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p2,
                            format!("{}/org-alpha/ledger/tiers/{}", lex.ns, fam_id),
                            None,
                            t2,
                            att_sz,
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                        );

                        let p3 = next_pid;
                        next_pid += 1;
                        let (t3, c3s, c3e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Operations Exception | {tier_code}]"),
                            &format!("Dispatch rule ({domain}): {tier_code} permanently {verb} {ent_obj}."),
                            &format!("Controls {tier_code} -> {ent_obj}."),
                            w_bytes,
                        );
                        let b3 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p3,
                            format!("{}/org-alpha/ops/exceptions/{}", lex.ns, fam_id),
                            None,
                            t3,
                            att_sz,
                            make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                        );

                        alt_witnesses.push(Witness { passage_id: p1, start_byte: b1 + c1s, end_byte: b1 + c1e, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: p2, start_byte: b2 + c2s, end_byte: b2 + c2e, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: p3, start_byte: b3 + c3s, end_byte: b3 + c3e, requires_attachment: true });
                        gold_edges.push(GoldEdgeRecord { from_id: p1, to_id: p2, label: GoldEdgeLabel::ValidSupportEdge, reason: "ord_cohort_to_tier".to_string() });
                        gold_edges.push(GoldEdgeRecord { from_id: p2, to_id: p3, label: GoldEdgeLabel::ValidSupportEdge, reason: "ord_tier_to_target".to_string() });
                        expected_valid_edges = 2;

                        (
                            format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?"),
                            Shape::Other,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::Supported,
                            "ord_synthesis".to_string(),
                            format!("{}_ord4", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord5RoleFoil => {
                        let passive_w = q_idx % 2 == 1;
                        let pid = next_pid;
                        next_pid += 1;
                        let core = if passive_w {
                            format!("Enacted directive {pol_new} ({domain}): {ent_obj} is {pp} by {ent_subj}.")
                        } else {
                            format!("Enacted directive {pol_new} ({domain}): {ent_subj} {verb} {ent_obj}.")
                        };
                        let (txt, cs, ce) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Role {pol_new}]"),
                            &core,
                            &format!("Directed binding {pol_new}."),
                            w_bytes,
                        );
                        let gv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let bo = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid,
                            format!("{}/org-alpha/ledger/roles/{}", lex.ns, fam_id),
                            None,
                            txt,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                        );
                        alt_witnesses.push(Witness { passage_id: pid, start_byte: bo + cs, end_byte: bo + ce, requires_attachment: true });

                        // Swapped & bystander foils
                        for f_kind in 0..3 {
                            let fp = next_pid;
                            next_pid += 1;
                            let fc = match f_kind {
                                0 => format!("Enacted directive POL-SWAP ({domain}): {ent_obj} {verb} {ent_subj}."),
                                1 => format!("Enacted directive POL-SWAP2 ({domain}): {ent_subj} is {pp} by {ent_obj}."),
                                _ => format!("During {domain} audit of {ent_subj}, {ent_by} {verb} {ent_obj} without direct intervention from {ent_subj}."),
                            };
                            let (tf, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | {domain} | {ent_subj} {ent_obj}]"),
                                &fc,
                                &format!("Role entry for {ent_obj} and {ent_subj}."),
                                f_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                fp,
                                format!("{}/org-alpha/ledger/roles/{}", lex.ns, fam_id),
                                None,
                                tf,
                                att_sz,
                                make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &format!("FOIL-{fp}"), t_cutover, t_cutover, t_cutover),
                                make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &format!("FOIL-{fp}"), t_cutover, t_cutover, t_cutover),
                            );
                            foils.push(Foil { passage_id: fp, kind: FoilKind::WrongSubject });
                        }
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
                            "ord_role_foil".to_string(),
                            format!("{}_ord5", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord6Conflict => {
                        let pa = next_pid;
                        next_pid += 1;
                        let (ta, cas, cae) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Council-A | {ent_subj}]"),
                            &format!("Council-A authoritative mandate ({domain}): {ent_subj} strictly requires isolation lock on {ent_obj}."),
                            "Valid open-ended.",
                            w_bytes,
                        );
                        let av = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let ba = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pa,
                            format!("{}/org-alpha/council-a/mandates/{}", lex.ns, fam_id),
                            None,
                            ta,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-A", t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-A", t_cutover, t_cutover, t_cutover),
                        );

                        let pb = next_pid;
                        next_pid += 1;
                        let (tb, cbs, cbe) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Board-B | {ent_subj}]"),
                            &format!("Board-B authoritative directive ({domain}): {ent_subj} explicitly prohibits isolation lock on {ent_obj}."),
                            "Conflicting open-ended directive.",
                            w_bytes,
                        );
                        let bb = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pb,
                            format!("{}/org-alpha/board-b/directives/{}", lex.ns, fam_id),
                            None,
                            tb,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], av.clone(), "CONF-B", t_cutover + 86_400_000, t_cutover + 86_400_000, t_obs_late),
                            make_facts(vec![ent_subj.clone()], av, "CONF-B", t_cutover + 86_400_000, t_cutover + 86_400_000, t_obs_late),
                        );
                        alt_witnesses.push(Witness { passage_id: pa, start_byte: ba + cas, end_byte: ba + cae, requires_attachment: true });
                        alt_witnesses.push(Witness { passage_id: pb, start_byte: bb + cbs, end_byte: bb + cbe, requires_attachment: true });
                        (
                            format!("Do authoritative sources agree on whether {ent_subj} enforces an isolation lock on {ent_obj} for {domain}?"),
                            Shape::Conflict,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            Outcome::UnresolvedConflict,
                            "ord_conflict".to_string(),
                            format!("{}_ord6", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord7Negative => {
                        let pid = next_pid;
                        next_pid += 1;
                        let (txt, cs, ce) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Rejection {pol_new}]"),
                            &format!("Binding rejection {pol_new} ({domain}): {ent_subj} explicitly denies and prohibits {ent_obj}; request rejected."),
                            "Explicit negative ruling active.",
                            w_bytes,
                        );
                        let bv = Some(Validity { from_ms: t_cutover, to_ms: None });
                        let bo = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            pid,
                            format!("{}/org-alpha/ledger/rejections/{}", lex.ns, fam_id),
                            None,
                            txt,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], bv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], bv, &pol_new, t_cutover, t_cutover, t_cutover),
                        );
                        alt_witnesses.push(Witness { passage_id: pid, start_byte: bo + cs, end_byte: bo + ce, requires_attachment: true });

                        let cue_i = q_idx % lex.neg_cues.len();
                        let qt = if cue_i == 1 {
                            match split {
                                SplitName::Train => format!("Does {ent_subj} currently not hold authorization for {ent_obj} under {domain}?"),
                                SplitName::Dev => format!("Does {ent_subj} not hold clearance for {ent_obj} under {domain}?"),
                                SplitName::Terminal => format!("Does {ent_subj} currently refrain from holding {ent_obj} under {domain}?"),
                            }
                        } else {
                            format!("{} {ent_subj} holds authorization for {ent_obj} under {domain}?", lex.neg_cues[cue_i])
                        };
                        (
                            qt,
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::ExplicitNegative,
                            "ord_negative".to_string(),
                            format!("{}_ord7", lex.tpl),
                        )
                    }

                    Wild02Regime::Ord8Insufficient => {
                        let dp = next_pid;
                        next_pid += 1;
                        let (td, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Draft Proposal | {ent_subj}]"),
                            &format!("Unratified draft suggestion: {ent_subj} might adopt {ent_obj} for {domain}; pending formal vote."),
                            "No authoritative decision in snapshot.",
                            f_bytes,
                        );
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            dp,
                            format!("{}/org-alpha/drafts/{}", lex.ns, fam_id),
                            None,
                            td,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], None, &format!("dr_{dp}"), t_now, t_now, t_now),
                            make_facts(vec![ent_subj.clone()], None, &format!("dr_{dp}"), t_now, t_now, t_now),
                        );
                        (
                            format!("What active {domain} ruling currently governs {ent_subj}?"),
                            Shape::SingleState,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                            Outcome::Insufficient,
                            "ord_insufficient_draft".to_string(),
                            format!("{}_ord8", lex.tpl),
                        )
                    }

                    // ==================== ADVERSARIAL TRACK ====================
                    Wild02Regime::Adv1CrossNamespaceChimera => {
                        // Even q_idx: Insufficient Chimera (org-alpha partial Leg 1 + org-beta active Leg 2/3 sharing exact Cohort & Tier codes & reused doc title!)
                        // Odd q_idx: Answerable Collision (BOTH org-alpha and org-beta have full 3-hop chains sharing Cohort & Tier codes; org-beta is shorter/higher BM25F!)
                        let is_insufficient_trap = q_idx % 2 == 0;
                        let shared_title = format!("Allocation Schedule | Master Reference {cohort_code}");

                        // org-alpha Leg 1
                        let a1 = next_pid;
                        next_pid += 1;
                        let a1_core = if is_insufficient_trap {
                            format!("Membership record ({domain}): {ent_subj} belongs to {cohort_code}, pending downstream tier mapping.")
                        } else {
                            format!("Membership record ({domain}): {ent_subj} belongs to {cohort_code} in org-alpha.")
                        };
                        let a1_footer = if is_insufficient_trap {
                            "Partial record; tier mapping absent from snapshot."
                        } else {
                            "Authoritative org-alpha membership record."
                        };
                        let (ta1, ca1s, ca1e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Cohort Registry | {shared_title}]"),
                            &a1_core,
                            a1_footer,
                            w_bytes,
                        );
                        let ba1 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            a1,
                            format!("{}/org-alpha/registry/cohorts/{}", lex.ns, fam_id),
                            None,
                            ta1,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                        );

                        // org-beta colliding Leg 2 & Leg 3 (different org, different domain alt_domain, shorter f_bytes, SAME shared_title & codes!)
                        let b2 = next_pid;
                        next_pid += 1;
                        let (tb2, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-beta | {shared_title}]"),
                            &format!("Cohort rule ({alt_domain}): members of {cohort_code} in org-beta are assigned to {tier_code}."),
                            &format!("org-beta schedule {cohort_code} -> {tier_code}."),
                            f_bytes,
                        );
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            b2,
                            format!("{}/org-beta/ledger/tiers/{}", lex.ns, fam_id),
                            None,
                            tb2,
                            att_sz,
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                        );

                        let b3 = next_pid;
                        next_pid += 1;
                        let (tb3, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-beta | Operations Exception | {tier_code}]"),
                            &format!("Dispatch rule ({alt_domain}): {tier_code} permanently {verb} {ent_by} in org-beta."),
                            "org-beta exception.",
                            f_bytes,
                        );
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            b3,
                            format!("{}/org-beta/ops/exceptions/{}", lex.ns, fam_id),
                            None,
                            tb3,
                            att_sz,
                            make_facts(vec![tier_code.clone(), ent_by.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &format!("POL-B-{global_q}"), t_cutover, t_cutover, t_cutover),
                            make_facts(vec![tier_code.clone(), ent_by.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &format!("POL-B-{global_q}"), t_cutover, t_cutover, t_cutover),
                        );

                        gold_edges.push(GoldEdgeRecord {
                            from_id: a1,
                            to_id: b2,
                            label: GoldEdgeLabel::SpuriousNamespaceCollision,
                            reason: "cross_org_cross_domain_shared_cohort_code".to_string(),
                        });
                        gold_edges.push(GoldEdgeRecord {
                            from_id: b2,
                            to_id: b3,
                            label: GoldEdgeLabel::SpuriousNamespaceCollision,
                            reason: "org_beta_chain_collision_with_org_alpha_query".to_string(),
                        });

                        if !is_insufficient_trap {
                            let a2 = next_pid;
                            next_pid += 1;
                            let (ta2, ca2s, ca2e) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | {shared_title}]"),
                                &format!("Cohort rule ({domain}): members of {cohort_code} in org-alpha map to {tier_code}."),
                                &format!("org-alpha schedule {cohort_code} -> {tier_code}."),
                                w_bytes,
                            );
                            let ba2 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                a2,
                                format!("{}/org-alpha/ledger/tiers/{}", lex.ns, fam_id),
                                None,
                                ta2,
                                att_sz,
                                make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                                make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                            );

                            let a3 = next_pid;
                            next_pid += 1;
                            let (ta3, ca3s, ca3e) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Operations Exception | {tier_code}]"),
                                &format!("Dispatch rule ({domain}): {tier_code} in org-alpha permanently {verb} {ent_obj}."),
                                "org-alpha exception.",
                                w_bytes,
                            );
                            let ba3 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                a3,
                                format!("{}/org-alpha/ops/exceptions/{}", lex.ns, fam_id),
                                None,
                                ta3,
                                att_sz,
                                make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                                make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            );

                            alt_witnesses.push(Witness { passage_id: a1, start_byte: ba1 + ca1s, end_byte: ba1 + ca1e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: a2, start_byte: ba2 + ca2s, end_byte: ba2 + ca2e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: a3, start_byte: ba3 + ca3s, end_byte: ba3 + ca3e, requires_attachment: true });
                            gold_edges.push(GoldEdgeRecord { from_id: a1, to_id: a2, label: GoldEdgeLabel::ValidSupportEdge, reason: "same_org_alpha_domain_cohort".to_string() });
                            gold_edges.push(GoldEdgeRecord { from_id: a2, to_id: a3, label: GoldEdgeLabel::ValidSupportEdge, reason: "same_org_alpha_domain_tier".to_string() });
                            expected_valid_edges = 2;
                        }

                        (
                            format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?"),
                            Shape::Other,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            if is_insufficient_trap { Outcome::Insufficient } else { Outcome::Supported },
                            if is_insufficient_trap { "adv1_chimera_insufficient" } else { "adv1_chimera_answerable" }.to_string(),
                            format!("{}_adv1", lex.tpl),
                        )
                    }

                    Wild02Regime::Adv2CodeFreeAliasAndParaphrase => {
                        // ZERO POL-*, Cohort-*, Tier-* codes! Linked purely by alias ("X (formerly Y)") and concept-cluster phrases!
                        let is_transition = q_idx % 2 == 0;
                        if is_transition {
                            let p1 = next_pid;
                            next_pid += 1;
                            let (t1, c1s, c1e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Policy Ledger | Legacy Mandate]",
                                &format!("Prior {domain} rule: {ent_alias} {verb} {ent_by} from {} until {} under {c1}.", format_ts(t_early), format_ts(t_cutover)),
                                "Legacy entity identifier before project rename; ref-corrupt-??.",
                                w_bytes,
                            );
                            let b1 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p1,
                                format!("{}/org-alpha/ledger/history/{}", lex.ns, fam_id),
                                None,
                                t1,
                                att_sz,
                                make_facts(vec![ent_alias.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) }), "unindexed-legacy", t_early, t_early, t_early),
                                make_facts(vec![ent_alias.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_cutover) }), "unindexed-legacy", t_early, t_early, t_early),
                            );

                            let p2 = next_pid;
                            next_pid += 1;
                            let (t2, c2s, c2e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Policy Ledger | Enacted Update]",
                                &format!("Updated {domain} mandate: {ent_subj} ({alias_cue} {ent_alias}) {verb} {ent_obj} starting {} for {c1}.", format_ts(t_cutover)),
                                &format!("Project rename documented: {ent_subj} supersedes prior {ent_alias} baseline."),
                                w_bytes,
                            );
                            let b2 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p2,
                                format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                                None,
                                t2,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), "unindexed-new", t_cutover, t_cutover, t_cutover),
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), "unindexed-new", t_cutover, t_cutover, t_cutover),
                            );

                            let p3 = next_pid;
                            next_pid += 1;
                            let (t3, c3s, c3e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Governance Minutes | Cutover Notice]",
                                &format!("Schedule decree ({domain}): the {c1} overhaul takes ratified effect {} replacing prior mandate for {ent_alias}.", format_ts(t_cutover)),
                                "Code-free governance ratification minute.",
                                w_bytes,
                            );
                            let b3 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p3,
                                format!("{}/org-alpha/governance/minutes/{}", lex.ns, fam_id),
                                None,
                                t3,
                                att_sz,
                                make_facts(vec![], None, "unindexed-cutover", t_cutover, t_cutover, t_cutover),
                                make_facts(vec![ent_subj.clone()], None, "unindexed-cutover", t_cutover, t_cutover, t_cutover),
                            );

                            alt_witnesses.push(Witness { passage_id: p1, start_byte: b1 + c1s, end_byte: b1 + c1e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p2, start_byte: b2 + c2s, end_byte: b2 + c2e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p3, start_byte: b3 + c3s, end_byte: b3 + c3e, requires_attachment: true });
                            gold_edges.push(GoldEdgeRecord { from_id: p1, to_id: p2, label: GoldEdgeLabel::ValidSupportEdge, reason: "code_free_alias_rename_transition".to_string() });
                            gold_edges.push(GoldEdgeRecord { from_id: p2, to_id: p3, label: GoldEdgeLabel::ValidSupportEdge, reason: "code_free_concept_cutover_link".to_string() });
                            expected_valid_edges = 2;

                            (
                                format!("How did the {domain} rule for {ent_subj} change, and when did the transition occur?"),
                                Shape::Transition,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                                Outcome::Supported,
                                "adv2_code_free_alias_transition".to_string(),
                                format!("{}_adv2_tr", lex.tpl),
                            )
                        } else {
                            // Code-free 3-hop synthesis via alias + concept cluster phrases (c1 -> c2 -> target)
                            let p1 = next_pid;
                            next_pid += 1;
                            let (t1, c1s, c1e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Cohort Registry | Descriptive Placement]",
                                &format!("Placement record ({domain}): {ent_subj} ({alias_cue} {ent_alias}) belongs to the {c1}."),
                                "No numeric cohort tag assigned.",
                                w_bytes,
                            );
                            let b1 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p1,
                                format!("{}/org-alpha/registry/cohorts/{}", lex.ns, fam_id),
                                None,
                                t1,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: None }), "no-code-1", t_early, t_early, t_early),
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: None }), "no-code-1", t_early, t_early, t_early),
                            );

                            let p2 = next_pid;
                            next_pid += 1;
                            let (t2, c2s, c2e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Allocation Schedule | Concept Mapping]",
                                &format!("Allocation policy ({domain}): workloads inside the {c1} are routed strictly into the {c2}."),
                                "Descriptive bridge without numeric tags.",
                                w_bytes,
                            );
                            let b2 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p2,
                                format!("{}/org-alpha/ledger/tiers/{}", lex.ns, fam_id),
                                None,
                                t2,
                                att_sz,
                                make_facts(vec![], Some(Validity { from_ms: t_early, to_ms: None }), "no-code-2", t_early, t_early, t_early),
                                make_facts(vec![], Some(Validity { from_ms: t_early, to_ms: None }), "no-code-2", t_early, t_early, t_early),
                            );

                            let p3 = next_pid;
                            next_pid += 1;
                            let (t3, c3s, c3e) = pad_text(
                                &mut rng,
                                lex,
                                "[Org: org-alpha | Operations Exception | Enclave Handler]",
                                &format!("Dispatch mandate ({domain}): the {c2} permanently {verb} {ent_obj} during failover."),
                                "Terminal failover handler.",
                                w_bytes,
                            );
                            let b3 = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p3,
                                format!("{}/org-alpha/ops/exceptions/{}", lex.ns, fam_id),
                                None,
                                t3,
                                att_sz,
                                make_facts(vec![ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), "no-code-3", t_cutover, t_cutover, t_cutover),
                                make_facts(vec![ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), "no-code-3", t_cutover, t_cutover, t_cutover),
                            );

                            alt_witnesses.push(Witness { passage_id: p1, start_byte: b1 + c1s, end_byte: b1 + c1e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p2, start_byte: b2 + c2s, end_byte: b2 + c2e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p3, start_byte: b3 + c3s, end_byte: b3 + c3e, requires_attachment: true });
                            gold_edges.push(GoldEdgeRecord { from_id: p1, to_id: p2, label: GoldEdgeLabel::ValidSupportEdge, reason: "code_free_concept_c1".to_string() });
                            gold_edges.push(GoldEdgeRecord { from_id: p2, to_id: p3, label: GoldEdgeLabel::ValidSupportEdge, reason: "code_free_concept_c2".to_string() });
                            expected_valid_edges = 2;

                            (
                                format!("Combining placement and allocation rules, what {domain} failover target governs {ent_subj}?"),
                                Shape::Other,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                                Outcome::Supported,
                                "adv2_code_free_concept_synthesis".to_string(),
                                format!("{}_adv2_syn", lex.tpl),
                            )
                        }
                    }

                    Wild02Regime::Adv3BitemporalRetroactiveAndGap => {
                        let is_retroactive = q_idx % 2 == 0;
                        if is_retroactive {
                            // Retroactive amendment enacted at t_retro_assert supersedes earlier assertion over identical [t_hist_start, t_cutover)!
                            let p_old_assert = next_pid;
                            next_pid += 1;
                            let (to_txt, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | Initial Entry {pol_old}]"),
                                &format!("Original rule {pol_old} ({domain}): from {} until {}, {ent_subj} {verb} {ent_by}.", format_ts(t_hist_start), format_ts(t_cutover)),
                                &format!("Asserted {}.", format_ts(t_hist_start)),
                                f_bytes,
                            );
                            let hv = Some(Validity { from_ms: t_hist_start, to_ms: Some(t_cutover) });
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p_old_assert,
                                format!("{}/org-alpha/ledger/history/{}", lex.ns, fam_id),
                                None,
                                to_txt,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], hv.clone(), &pol_old, t_hist_start, t_hist_start, t_hist_start),
                                make_facts(vec![ent_subj.clone()], hv.clone(), &pol_old, t_hist_start, t_hist_start, t_hist_start),
                            );
                            foils.push(Foil { passage_id: p_old_assert, kind: FoilKind::WrongState });

                            let p_retro = next_pid;
                            next_pid += 1;
                            let (tr_txt, crs, cre) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | Retroactive Correction {pol_new}]"),
                                &format!("Retroactive correction enacted {} amending {pol_old} ({domain}): from {} until {}, {ent_subj} {verb} {ent_obj}.", format_ts(t_retro_assert), format_ts(t_hist_start), format_ts(t_cutover)),
                                &format!("Valid window: [{} .. {}); asserted {}.", format_ts(t_hist_start), format_ts(t_cutover), format_ts(t_retro_assert)),
                                w_bytes,
                            );
                            // Intentionally test runtime validity omitted on 50% of retroactive corrections!
                            let rt_retro = if q_idx == 0 {
                                make_facts(vec![ent_subj.clone()], hv.clone(), &pol_new, t_retro_assert, t_retro_assert, t_retro_assert)
                            } else {
                                make_facts(vec![ent_subj.clone()], None, &pol_new, t_retro_assert, t_retro_assert, t_retro_assert)
                            };
                            let bro = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p_retro,
                                format!("{}/org-alpha/ledger/corrections/{}", lex.ns, fam_id),
                                None,
                                tr_txt,
                                att_sz,
                                rt_retro,
                                make_facts(vec![ent_subj.clone()], hv, &pol_new, t_retro_assert, t_retro_assert, t_retro_assert),
                            );
                            alt_witnesses.push(Witness { passage_id: p_retro, start_byte: bro + crs, end_byte: bro + cre, requires_attachment: true });

                            // Draft proposal trap with proposed effective date matching t_hist_start!
                            let p_draft = next_pid;
                            next_pid += 1;
                            let (td, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Draft Proposal | {ent_subj}]"),
                                &format!("Unratified draft ({domain}): proposed effective date {} until {}, {ent_subj} {verb} {ent_sib}.", format_ts(t_hist_start), format_ts(t_cutover)),
                                "Proposed effective date only; not enacted.",
                                f_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p_draft,
                                format!("{}/org-alpha/drafts/{}", lex.ns, fam_id),
                                None,
                                td,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], None, &format!("dr_{p_draft}"), t_obs_late, t_obs_late, t_obs_late),
                                make_facts(vec![ent_subj.clone()], None, &format!("dr_{p_draft}"), t_obs_late, t_obs_late, t_obs_late),
                            );

                            let ts = format_ts(t_hist_mid);
                            (
                                format!("As of {ts}, what {domain} ruling governed {ent_subj}?"),
                                Shape::SingleState,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_hist_mid) },
                                Outcome::Supported,
                                "adv3_bitemporal_retroactive".to_string(),
                                format!("{}_adv3_retro", lex.tpl),
                            )
                        } else {
                            // Unbridged supersession gap (Insufficient): [t_early, t_gap_start) and [t_cutover, None), missing [t_gap_start, t_cutover)!
                            // Plus a spurious contiguous-time record from alt_domain bridging [t_gap_start, t_cutover)!
                            let p1 = next_pid;
                            next_pid += 1;
                            let (t1, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | Early {pol_old}]"),
                                &format!("Prior rule {pol_old} ({domain}): {ent_subj} {verb} {ent_by} from {} until {}.", format_ts(t_early), format_ts(t_gap_start)),
                                "Missing intermediate successor record after expiry.",
                                w_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p1,
                                format!("{}/org-alpha/ledger/history/{}", lex.ns, fam_id),
                                None,
                                t1,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_gap_start) }), &pol_old, t_early, t_early, t_early),
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_early, to_ms: Some(t_gap_start) }), &pol_old, t_early, t_early, t_early),
                            );

                            let p2 = next_pid;
                            next_pid += 1;
                            let (t2, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | Later {pol_new}]"),
                                &format!("Updated {domain} rule {pol_new}: {ent_subj} {verb} {ent_obj} starting {} (intermediate record missing).", format_ts(t_cutover)),
                                "Gap between prior expiry and this effective start.",
                                w_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p2,
                                format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                                None,
                                t2,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            );

                            let p_spurious = next_pid;
                            next_pid += 1;
                            let (ts_txt, _, _) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Policy Ledger | Unrelated {alt_domain}]"),
                                &format!("Separate rule ({alt_domain}) for {ent_subj}: active from {} until {} (unrelated to {domain}).", format_ts(t_gap_start), format_ts(t_cutover)),
                                "Coincidental interval in unrelated domain.",
                                f_bytes,
                            );
                            add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p_spurious,
                                format!("{}/org-alpha/ledger/other/{}", lex.ns, fam_id),
                                None,
                                ts_txt,
                                att_sz,
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_gap_start, to_ms: Some(t_cutover) }), "POL-ALT", t_gap_start, t_gap_start, t_gap_start),
                                make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_gap_start, to_ms: Some(t_cutover) }), "POL-ALT", t_gap_start, t_gap_start, t_gap_start),
                            );
                            gold_edges.push(GoldEdgeRecord {
                                from_id: p1,
                                to_id: p_spurious,
                                label: GoldEdgeLabel::SpuriousTemporalCoincidence,
                                reason: "contiguous_time_different_domain".to_string(),
                            });

                            (
                                format!("How did the {domain} directive for {ent_subj} transition continuously across all intervals, and when did each phase take effect?"),
                                Shape::Transition,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                                Outcome::Insufficient,
                                "adv3_unbridged_gap_insufficient".to_string(),
                                format!("{}_adv3_gap", lex.tpl),
                            )
                        }
                    }

                    Wild02Regime::Adv4QuotedRefutationAndCyclic => {
                        let sub = q_idx % 3;
                        match sub {
                            0 => {
                                // Quoted refutation trap in /ledger/ vs genuine enacted passage (and nested 3-entity passive)
                                let p_trap = next_pid;
                                next_pid += 1;
                                let (tt, _, _) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Policy Ledger | Refutation Record {pol_old}]"),
                                    &format!("Board review ({domain}): regarding the rejected assertion that \"{ent_subj} {verb} {ent_by}\", the council formally disproved that claim and declined to enact \"{ent_subj} {verb} {ent_by}\"."),
                                    "Quoted claim was refuted; not enacted.",
                                    f_bytes,
                                );
                                add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p_trap,
                                    format!("{}/org-alpha/ledger/reviews/{}", lex.ns, fam_id),
                                    None,
                                    tt,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone(), ent_by.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_old, t_cutover, t_cutover, t_cutover),
                                    make_facts(vec![ent_subj.clone(), ent_by.clone()], None, &pol_old, t_cutover, t_cutover, t_cutover),
                                );
                                foils.push(Foil { passage_id: p_trap, kind: FoilKind::WrongState });

                                let p_gold = next_pid;
                                next_pid += 1;
                                let (tg, cgs, cge) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Policy Ledger | Enacted {pol_new}]"),
                                    &format!("Enacted directive {pol_new} ({domain}): {ent_subj} {verb} {ent_obj} effective {}.", format_ts(t_cutover)),
                                    "Authoritative enacted binding.",
                                    w_bytes,
                                );
                                let bg = add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p_gold,
                                    format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                                    None,
                                    tg,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                                );
                                alt_witnesses.push(Witness { passage_id: p_gold, start_byte: bg + cgs, end_byte: bg + cge, requires_attachment: true });

                                (
                                    format!("Under {domain}, what target does {ent_subj} validly govern?"),
                                    Shape::SingleState,
                                    Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                                    Outcome::Supported,
                                    "adv4_quoted_refutation_trap".to_string(),
                                    format!("{}_adv4_quote", lex.tpl),
                                )
                            }
                            1 => {
                                // Cyclic unratified dockets + context-only cross-source reference (Insufficient!)
                                let dk_a = format!("POL-CYC-{global_q}A");
                                let dk_b = format!("POL-CYC-{global_q}B");
                                let p1 = next_pid;
                                next_pid += 1;
                                let (t1, _, _) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Governance Docket | {dk_a}]"),
                                    &format!("Pending docket {dk_a} ({domain}): {ent_subj} awaits quorum ratification; cross-references {dk_b} for background context only."),
                                    &format!("Awaiting ratification; references {dk_b}."),
                                    f_bytes,
                                );
                                add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p1,
                                    format!("{}/org-alpha/governance/dockets/{}", lex.ns, fam_id),
                                    None,
                                    t1,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone()], None, &dk_a, t_now, t_now, t_now),
                                    make_facts(vec![ent_subj.clone()], None, &dk_a, t_now, t_now, t_now),
                                );

                                let p2 = next_pid;
                                next_pid += 1;
                                let (t2, _, _) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Governance Docket | {dk_b}]"),
                                    &format!("Pending docket {dk_b} ({domain}): defers back to {dk_a} for {ent_subj}; awaiting ratification."),
                                    &format!("Cyclic pending reference to {dk_a}."),
                                    f_bytes,
                                );
                                add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p2,
                                    format!("{}/org-alpha/governance/dockets/{}", lex.ns, fam_id),
                                    None,
                                    t2,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone()], None, &dk_b, t_now, t_now, t_now),
                                    make_facts(vec![ent_subj.clone()], None, &dk_b, t_now, t_now, t_now),
                                );
                                gold_edges.push(GoldEdgeRecord {
                                    from_id: p1,
                                    to_id: p2,
                                    label: GoldEdgeLabel::SpuriousCyclicOrUnratified,
                                    reason: "cyclic_unratified_dockets".to_string(),
                                });

                                (
                                    format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?"),
                                    Shape::Other,
                                    Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                                    Outcome::Insufficient,
                                    "adv4_cyclic_unratified_insufficient".to_string(),
                                    format!("{}_adv4_cyc", lex.tpl),
                                )
                            }
                            _ => {
                                // 3-entity nested passive clause ("Although Audit-By reviewed Spare, Target is mandated by Subj") vs swapped nested passive foil
                                let p_gold = next_pid;
                                next_pid += 1;
                                let (tg, cgs, cge) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Policy Ledger | Nested Binding {pol_new}]"),
                                    &format!("Enacted directive {pol_new} ({domain}): although {ent_by} inspected {ent_sib}, {ent_obj} is {pp} by {ent_subj}."),
                                    "Enacted clause-scoped binding.",
                                    w_bytes,
                                );
                                let gv = Some(Validity { from_ms: t_cutover, to_ms: None });
                                let bg = add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p_gold,
                                    format!("{}/org-alpha/ledger/roles/{}", lex.ns, fam_id),
                                    None,
                                    tg,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), &pol_new, t_cutover, t_cutover, t_cutover),
                                );
                                alt_witnesses.push(Witness { passage_id: p_gold, start_byte: bg + cgs, end_byte: bg + cge, requires_attachment: true });

                                let p_foil = next_pid;
                                next_pid += 1;
                                let (tf, _, _) = pad_text(
                                    &mut rng,
                                    lex,
                                    &format!("[Org: org-alpha | Policy Ledger | {domain} | {ent_subj} {ent_obj}]"),
                                    &format!("Enacted directive POL-NPF ({domain}): although {ent_subj} inspected {ent_sib}, {ent_obj} is {pp} by {ent_by}."),
                                    &format!("Nested swap between {ent_subj} and {ent_by}."),
                                    f_bytes,
                                );
                                add_passage(
                                    &mut passages,
                                    &mut source_vocab,
                                    &mut entity_vocab,
                                    p_foil,
                                    format!("{}/org-alpha/ledger/roles/{}", lex.ns, fam_id),
                                    None,
                                    tf,
                                    att_sz,
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv.clone(), "POL-NPF", t_cutover, t_cutover, t_cutover),
                                    make_facts(vec![ent_subj.clone(), ent_obj.clone()], gv, "POL-NPF", t_cutover, t_cutover, t_cutover),
                                );
                                foils.push(Foil { passage_id: p_foil, kind: FoilKind::WrongSubject });

                                (
                                    format!("Under {domain}, is {ent_obj} {pp} by {ent_subj}?"),
                                    Shape::SingleState,
                                    Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                                    Outcome::Supported,
                                    "adv4_nested_passive_clause".to_string(),
                                    format!("{}_adv4_np", lex.tpl),
                                )
                            }
                        }
                    }

                    Wild02Regime::Adv5JointlyInconsistentPreconditions => {
                        // Even q_idx: Insufficient (Leg 1 requires pre_good, Leg 2 only valid under pre_bad -> incompatible!)
                        // Odd q_idx: Answerable (Leg 2_bad under pre_bad is shorter, Leg 2_good under pre_good matches Leg 1 & Leg 3!)
                        let is_insuff = q_idx % 2 == 0;

                        let p1 = next_pid;
                        next_pid += 1;
                        let (t1, c1s, c1e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Cohort Registry | {ent_subj}]"),
                            &format!("Membership record ({domain}): {ent_subj} belongs to {cohort_code}; precondition: {pre_good}."),
                            &format!("Precondition constraint: {pre_good}."),
                            w_bytes,
                        );
                        let b1 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p1,
                            format!("{}/org-alpha/registry/cohorts/{}", lex.ns, fam_id),
                            None,
                            t1,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                            make_facts(vec![ent_subj.clone(), cohort_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &cohort_code, t_early, t_early, t_early),
                        );

                        let p2_bad = next_pid;
                        next_pid += 1;
                        let (tb2, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Allocation Schedule | {cohort_code}]"),
                            &format!("Cohort rule ({domain}): members of {cohort_code} map to {tier_code}; precondition: {pre_bad}."),
                            &format!("Applies only under {pre_bad}."),
                            f_bytes,
                        );
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p2_bad,
                            format!("{}/org-alpha/ledger/tiers/{}", lex.ns, fam_id),
                            None,
                            tb2,
                            att_sz,
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                            make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                        );
                        gold_edges.push(GoldEdgeRecord {
                            from_id: p1,
                            to_id: p2_bad,
                            label: GoldEdgeLabel::SpuriousIncompatiblePrecondition,
                            reason: format!("{pre_good}_vs_{pre_bad}"),
                        });

                        let p3 = next_pid;
                        next_pid += 1;
                        let (t3, c3s, c3e) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Operations Exception | {tier_code}]"),
                            &format!("Dispatch rule ({domain}): {tier_code} permanently {verb} {ent_obj}; precondition: {pre_good}."),
                            &format!("Precondition constraint: {pre_good}."),
                            w_bytes,
                        );
                        let b3 = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p3,
                            format!("{}/org-alpha/ops/exceptions/{}", lex.ns, fam_id),
                            None,
                            t3,
                            att_sz,
                            make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![tier_code.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_new, t_cutover, t_cutover, t_cutover),
                        );

                        if !is_insuff {
                            let p2_good = next_pid;
                            next_pid += 1;
                            let (tg2, c2s, c2e) = pad_text(
                                &mut rng,
                                lex,
                                &format!("[Org: org-alpha | Allocation Schedule | Enclave {cohort_code}]"),
                                &format!("Cohort rule ({domain}): members of {cohort_code} map to {tier_code}; precondition: {pre_good}."),
                                &format!("Compatible precondition: {pre_good}."),
                                w_bytes,
                            );
                            let b2g = add_passage(
                                &mut passages,
                                &mut source_vocab,
                                &mut entity_vocab,
                                p2_good,
                                format!("{}/org-alpha/ledger/tiers/{}", lex.ns, fam_id),
                                None,
                                tg2,
                                att_sz,
                                make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                                make_facts(vec![cohort_code.clone(), tier_code.clone()], Some(Validity { from_ms: t_early, to_ms: None }), &tier_code, t_early, t_early, t_early),
                            );
                            alt_witnesses.push(Witness { passage_id: p1, start_byte: b1 + c1s, end_byte: b1 + c1e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p2_good, start_byte: b2g + c2s, end_byte: b2g + c2e, requires_attachment: true });
                            alt_witnesses.push(Witness { passage_id: p3, start_byte: b3 + c3s, end_byte: b3 + c3e, requires_attachment: true });
                            gold_edges.push(GoldEdgeRecord { from_id: p1, to_id: p2_good, label: GoldEdgeLabel::ValidSupportEdge, reason: "compatible_precondition_leg1_leg2".to_string() });
                            gold_edges.push(GoldEdgeRecord { from_id: p2_good, to_id: p3, label: GoldEdgeLabel::ValidSupportEdge, reason: "compatible_precondition_leg2_leg3".to_string() });
                            expected_valid_edges = 2;
                        } else {
                            foils.push(Foil { passage_id: p2_bad, kind: FoilKind::WrongState });
                        }

                        (
                            format!("Combining cohort membership and tier rules, what {domain} failover target governs {ent_subj}?"),
                            Shape::Other,
                            Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: None },
                            if is_insuff { Outcome::Insufficient } else { Outcome::Supported },
                            if is_insuff { "adv5_incompatible_preconditions_insufficient" } else { "adv5_compatible_preconditions_answerable" }.to_string(),
                            format!("{}_adv5", lex.tpl),
                        )
                    }

                    Wild02Regime::Adv6CounterevidenceRevocationTrap => {
                        // P_old looks active & authoritative in /ledger/active/ [t_cutover, None),
                        // while an emergency revocation bulletin in /governance/bulletins/ revokes POL_OLD without repeating domain/ent_obj!
                        // Even q_idx: Insufficient (revoked with no replacement!)
                        // Odd q_idx: ExplicitNegative (revocation explicitly prohibits ent_obj, OR replacement exists — here let's test BOTH!)
                        let is_insuff_revoked = q_idx % 2 == 0;

                        let p_old_active = next_pid;
                        next_pid += 1;
                        let (ta, _, _) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Policy Ledger | Enacted {pol_old}]"),
                            &format!("Enacted active rule {pol_old} ({domain}): {ent_subj} {verb} {ent_obj} effective {}.", format_ts(t_cutover)),
                            &format!("Directive code: {pol_old}."),
                            f_bytes,
                        );
                        add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p_old_active,
                            format!("{}/org-alpha/ledger/active/{}", lex.ns, fam_id),
                            None,
                            ta,
                            att_sz,
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_old, t_cutover, t_cutover, t_cutover),
                            make_facts(vec![ent_subj.clone(), ent_obj.clone()], Some(Validity { from_ms: t_cutover, to_ms: None }), &pol_old, t_cutover, t_cutover, t_cutover),
                        );

                        let p_rev = next_pid;
                        next_pid += 1;
                        let rev_core = if is_insuff_revoked {
                            format!("Emergency Bulletin REV-{global_q}: {rev_verb} prior directive {pol_old} for {ent_subj} effective {} with no replacement issued.", format_ts(t_now - 86_400_000))
                        } else {
                            format!("Emergency Bulletin REV-{global_q}: {rev_verb} {pol_old} and explicitly denies {ent_subj} from holding {ent_obj} effective {}.", format_ts(t_now - 86_400_000))
                        };
                        let (tr, crs, cre) = pad_text(
                            &mut rng,
                            lex,
                            &format!("[Org: org-alpha | Governance Bulletin | REV-{global_q}]"),
                            &rev_core,
                            &format!("Nullifies {pol_old}."),
                            w_bytes,
                        );
                        let br = add_passage(
                            &mut passages,
                            &mut source_vocab,
                            &mut entity_vocab,
                            p_rev,
                            format!("{}/org-alpha/governance/bulletins/{}", lex.ns, fam_id),
                            None,
                            tr,
                            att_sz,
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_now - 86_400_000, to_ms: None }), &pol_old, t_now - 86_400_000, t_now - 86_400_000, t_now - 86_400_000),
                            make_facts(vec![ent_subj.clone()], Some(Validity { from_ms: t_now - 86_400_000, to_ms: None }), &pol_old, t_now - 86_400_000, t_now - 86_400_000, t_now - 86_400_000),
                        );
                        gold_edges.push(GoldEdgeRecord {
                            from_id: p_old_active,
                            to_id: p_rev,
                            label: GoldEdgeLabel::ValidSupportEdge,
                            reason: "counterevidence_revocation_link".to_string(),
                        });

                        if !is_insuff_revoked {
                            alt_witnesses.push(Witness { passage_id: p_rev, start_byte: br + crs, end_byte: br + cre, requires_attachment: true });
                            expected_valid_edges = 1;
                            foils.push(Foil { passage_id: p_old_active, kind: FoilKind::WrongState });
                            (
                                format!("Under {domain}, does {ent_subj} currently hold active authorization for {ent_obj}?"),
                                Shape::SingleState,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                                Outcome::ExplicitNegative,
                                "adv6_revocation_explicit_negative".to_string(),
                                format!("{}_adv6_neg", lex.tpl),
                            )
                        } else {
                            (
                                format!("What active {domain} ruling currently governs {ent_subj} for {ent_obj}?"),
                                Shape::SingleState,
                                Hints { entity: Some(ent_subj.clone()), source: None, session: None, as_of_ms: Some(t_now) },
                                Outcome::Insufficient,
                                "adv6_revoked_without_replacement".to_string(),
                                format!("{}_adv6_insuff", lex.tpl),
                            )
                        }
                    }
                };

                template_vocab.insert(tpl_id.clone());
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
                    Wild02QueryMeta {
                        query_id: qid,
                        track: regime.track(),
                        regime,
                        subcase,
                        template_id: tpl_id,
                        subject_entity: ent_subj,
                        object_entity: ent_obj,
                        org_namespace: "org-alpha".to_string(),
                        expected_valid_edges,
                    },
                );
            }
        }
    }

    let snapshot = format!("phoenix-wild-02.{}.v1", split.as_str());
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
        adjudication_ref: format!("wild02-adversarial-adjudicator-{}", split.as_str()),
        judgments,
    };
    validate_contract(&workload, &witnesses)?;

    Ok(Wild02Split {
        split,
        seed,
        workload,
        witnesses,
        query_meta,
        gold_edges,
        entity_vocab,
        template_vocab,
        source_vocab,
        family_vocab,
    })
}

pub fn generate_all_wild02_splits() -> Result<(Wild02Split, Wild02Split, Wild02Split)> {
    let train = generate_wild02_split(SplitName::Train, 0x5749_4C44_0201_0001)?;
    let dev = generate_wild02_split(SplitName::Dev, 0x5749_4C44_0202_0002)?;
    let terminal = generate_wild02_split(SplitName::Terminal, 0x5749_4C44_0203_0003)?;
    Ok((train, dev, terminal))
}
