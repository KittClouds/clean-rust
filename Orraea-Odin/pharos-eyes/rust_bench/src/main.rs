use std::collections::HashSet;
use std::time::Instant;

use dragonfly_alex::{
    canonicalize_with_offsets, fnv1a64, scan as alex_scan, EntityKind, IdMode, Inventory,
    LexiconInput, ScopeKey,
};
use dragonfly_lev::{Policy, Radius};
use dragonfly_lev_chrysalis::{ApproximateDictionary, Limits as LevLimits, Query, Status as LevStatus};
use dragonfly_nfa::{
    Boundary, CompileLimits, Matches, Pattern, PreparedInput, Program, Region,
    Rule, ScanLimits, Scratch as NfaScratch, Token,
};

const NUM_ENTITIES: usize = 200_000;
const ALPH_SPACE: u64 = 208_827_064_576; // 26^8
const MULT_BIJ: u64 = 131_542_391_107;   // coprime to 26^8

const STOP_WORDS: &[&str] = &[
    "mr", "mrs", "ms", "dr", "prof", "sir", "lady", "lord", "king", "queen", "the", "of", "and",
    "a", "an", "to", "in", "on", "for", "at", "by", "is", "it", "as", "be", "was", "are", "been",
    "with", "from", "into", "that", "this", "has", "have", "had", "his", "her", "its", "their",
    "chapter", "section", "profile", "profiles", "summary", "height", "species", "visuals", "vibe",
    "notes",
];

fn is_stop_word(tok: &str) -> bool {
    let s = if let Some(stripped) = tok.strip_suffix("'s") {
        stripped
    } else if tok.ends_with("s'") {
        &tok[..tok.len() - 1]
    } else {
        tok
    };
    !s.is_empty() && STOP_WORDS.contains(&s)
}

fn fnv1a32(bytes: &[u8]) -> u32 {
    let mut h: u32 = 0x811c_9dc5;
    for &b in bytes {
        h ^= u32::from(b);
        h = h.wrapping_mul(0x0100_0193);
    }
    h
}

fn gen_8char_key(idx: usize, seed: u64) -> String {
    let mut v = ((idx as u64).wrapping_mul(MULT_BIJ).wrapping_add(seed)) % ALPH_SPACE;
    let mut buf = [0u8; 8];
    for ch in &mut buf {
        *ch = b'a' + (v % 26) as u8;
        v /= 26;
    }
    String::from_utf8(buf.to_vec()).unwrap()
}

fn mutate_one_char(s: &str, pos: usize) -> String {
    let mut b = s.as_bytes().to_vec();
    b[pos] = if b[pos] == b'z' { b'a' } else { b[pos] + 1 };
    String::from_utf8(b).unwrap()
}

fn mutate_two_chars(s: &str, pos1: usize, pos2: usize) -> String {
    let mut b = s.as_bytes().to_vec();
    b[pos1] = if b[pos1] == b'z' { b'a' } else { b[pos1] + 1 };
    b[pos2] = if b[pos2] == b'a' { b'b' } else { b[pos2] - 1 };
    String::from_utf8(b).unwrap()
}

fn build_doc(target_bytes: usize, exact_keys: &[String], approx_keys: &[String]) -> String {
    let mut doc = String::with_capacity(target_bytes + 512);
    let mut idx = 0usize;
    while doc.len() < target_bytes {
        let e1 = &exact_keys[(idx * 4) % 400];       // class_bit 1 (Person)
        let e2 = &exact_keys[(idx * 4 + 1) % 400];   // class_bit 2 (Location)
        let f1 = mutate_one_char(&approx_keys[(idx * 7) % 1000], 3);
        match idx % 4 {
            0 => {
                doc.push_str("At the ");
                doc.push_str(&f1);
                doc.push_str(", ");
                doc.push_str(e1);
                doc.push_str(" quiet reported from sector one near ");
                doc.push_str(e2);
                doc.push_str(". ");
            }
            1 => {
                doc.push_str("In this sector alpha ");
                doc.push_str(e2);
                doc.push_str(" was seen by ");
                doc.push_str(e1);
                doc.push_str(" before nightfall. ");
            }
            2 => {
                doc.push_str("The log noted ");
                doc.push_str(e1);
                doc.push_str(" swiftly arrived at ");
                doc.push_str(e2);
                doc.push_str(" for review. ");
            }
            _ => {
                doc.push_str("Watch crews checked valves and gauges near ");
                doc.push_str(&f1);
                doc.push_str(" with steady calm. ");
            }
        }
        idx += 1;
    }
    doc
}

fn tokenize_for_three_eyes<'a>(
    text: &'a str,
    exact_hits: &[dragonfly_alex::KnownMatch],
    entity_classes: &std::collections::HashMap<String, u8>,
) -> (Vec<Token>, Vec<Region>, Vec<(usize, usize, String, bool, bool)>) {
    let (canonical, offsets) = canonicalize_with_offsets(text);
    let bytes = canonical.as_bytes();
    let n = bytes.len();
    let mut tokens = Vec::with_capacity(n / 5);
    let mut regions = Vec::new();
    let mut meta = Vec::with_capacity(n / 5);

    // Pre-mark sentence endings via '.' in raw text boundaries
    let mut pos = 0usize;
    let mut cur_reg_start = 0u32;
    while pos < n {
        while pos < n && bytes[pos] == b' ' {
            pos += 1;
        }
        if pos >= n {
            break;
        }
        let ts = pos;
        while pos < n && bytes[pos] != b' ' {
            pos += 1;
        }
        let te = pos;
        let raw_s = offsets[ts] as u32;
        let raw_e = offsets[te] as u32;
        let word = &canonical[ts..te];
        let tok_id = fnv1a32(word.as_bytes());
        let stop = is_stop_word(word);

        tokens.push(Token {
            id: tok_id,
            start: raw_s,
            end: raw_e,
            classes: 0,
        });
        meta.push((raw_s as usize, raw_e as usize, word.to_string(), stop, false));

        // Detect '.' right after token in raw text to match sentence regions
        let raw_bytes = text.as_bytes();
        if (raw_e as usize) < raw_bytes.len() && raw_bytes[raw_e as usize] == b'.' {
            let tidx = tokens.len() as u32;
            if tidx > cur_reg_start {
                regions.push(Region {
                    first: cur_reg_start,
                    end: tidx,
                });
                cur_reg_start = tidx;
            }
        }
    }
    let tidx = tokens.len() as u32;
    if tidx > cur_reg_start {
        regions.push(Region {
            first: cur_reg_start,
            end: tidx,
        });
    }

    // Bridge Eye I -> Eye II class bits + covered mask (sorted tokens -> binary search)
    for km in exact_hits {
        let mut class_bits: u64 = 0;
        for eid in &km.entity_ids {
            if let Some(&cb) = entity_classes.get(eid) {
                if cb < 60 {
                    class_bits |= 1u64 << cb;
                }
            }
        }
        let lo = tokens.partition_point(|t| (t.end as usize) <= km.source_span.0);
        let mut i = lo;
        while i < tokens.len() && (tokens[i].start as usize) < km.source_span.1 {
            tokens[i].classes |= class_bits;
            meta[i].4 = true;
            i += 1;
        }
    }

    (tokens, regions, meta)
}

fn run_compose(
    text: &str,
    aut: &dragonfly_aho::Automaton,
    inv: &Inventory,
    entity_classes: &std::collections::HashMap<String, u8>,
    nfa: &Program,
    nfa_sc: &mut NfaScratch,
    nfa_out: &mut Matches,
    approx: &ApproximateDictionary,
    approx_radius: Radius,
) -> (usize, usize, usize, u64) {
    let scope = ScopeKey::default();
    let exact_hits = alex_scan(aut, inv, text, &scope, IdMode::Stable).unwrap();
    let (tokens, regions, meta) = tokenize_for_three_eyes(text, &exact_hits, entity_classes);

    let inp = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 1,
        generation: 1,
    };
    nfa.scan(&inp, nfa_sc, &ScanLimits::default(), nfa_out).unwrap();
    let struct_hits = nfa_out.len();

    let mut approx_hits = 0usize;
    let mut hash: u64 = 14695981039346656037;
    for km in &exact_hits {
        hash ^= km.source_span.0 as u64;
        hash = hash.wrapping_mul(1099511628211);
        hash ^= km.source_span.1 as u64;
        hash = hash.wrapping_mul(1099511628211);
    }

    for (_rs, _re, word, stop, covered) in &meta {
        if *stop || *covered || word.len() < 4 || word.chars().count() > 32 {
            continue;
        }
        let ans = approx
            .search(
                Query {
                    text: word,
                    policy: Policy::Osa,
                    radius: approx_radius,
                },
                LevLimits::ENVELOPE,
            )
            .unwrap();
        if let LevStatus::Complete = ans.status {
            if let Some(best_d) = ans.matches.iter().map(|m| m.distance).min() {
                let _ties: Vec<_> = ans.matches.iter().filter(|m| m.distance == best_d).collect();
                approx_hits += 1;
            }
        }
    }

    (exact_hits.len(), struct_hits, approx_hits, hash)
}

fn main() {
    let mut exact_keys = Vec::with_capacity(NUM_ENTITIES);
    let mut approx_keys = Vec::with_capacity(NUM_ENTITIES);
    let mut lex_inputs = Vec::with_capacity(NUM_ENTITIES);
    let mut entity_classes = std::collections::HashMap::with_capacity(NUM_ENTITIES);

    for i in 0..NUM_ENTITIES {
        let ek = gen_8char_key(i, 1_000_003);
        let ak = gen_8char_key(i, 77_000_029);
        let eid = format!("e{}", i);
        if i < 400 {
            let cb = match i % 4 {
                0 => 1u8,
                1 => 2u8,
                _ => 3u8,
            };
            entity_classes.insert(eid.clone(), cb);
        }
        lex_inputs.push(LexiconInput {
            entity_id: eid,
            label: ek.clone(),
            aliases: Vec::new(),
            kind: None,
            scope: ScopeKey::default(),
        });
        exact_keys.push(ek);
        approx_keys.push(ak);
    }

    let t_b1 = Instant::now();
    let (inv, refused) = Inventory::from_inputs(&lex_inputs).unwrap();
    assert!(refused.is_empty());
    let aut = dragonfly_alex::compile(&inv).unwrap();
    let build_eye1_ms = t_b1.elapsed().as_secs_f64() * 1000.0;

    let t_b2 = Instant::now();
    let rules = vec![
        Rule::new(
            1,
            Pattern::seq(vec![
                Pattern::class(1),
                Pattern::gap(0, 4),
                Pattern::capture(
                    0,
                    Pattern::optional(Pattern::literal(fnv1a32(b"quiet"))),
                ),
                Pattern::literal(fnv1a32(b"reported")),
            ]),
        ),
        Rule::new(
            2,
            Pattern::seq(vec![
                Pattern::class(1),
                Pattern::gap(0, 3),
                Pattern::class(2),
            ]),
        ),
        Rule::new(
            3,
            Pattern::seq(vec![
                Pattern::literal(fnv1a32(b"sector")),
                Pattern::any(),
                Pattern::class(2),
            ]),
        ),
        Rule::new(
            4,
            Pattern::seq(vec![
                Pattern::class(1),
                Pattern::capture(0, Pattern::gap(1, 3)),
                Pattern::literal(fnv1a32(b"arrived")),
            ]),
        ),
    ];
    let nfa = Program::compile(&rules, &CompileLimits::default()).unwrap();
    let build_eye2_ms = t_b2.elapsed().as_secs_f64() * 1000.0;

    let t_b3 = Instant::now();
    let approx = ApproximateDictionary::new().unwrap();
    let entries: Vec<(&str, u64)> = approx_keys
        .iter()
        .enumerate()
        .map(|(i, k)| (k.as_str(), i as u64))
        .collect();
    approx.insert_all(entries).unwrap();
    approx.force_rebuild().unwrap();
    let build_eye3_ms = t_b3.elapsed().as_secs_f64() * 1000.0;

    let doc_64k = build_doc(65_536, &exact_keys, &approx_keys);
    let doc_256k = build_doc(262_144, &exact_keys, &approx_keys);

    // 200 selective approx queries (100 radius-1/2 hits + 100 misses)
    let mut queries_200 = Vec::with_capacity(200);
    for q in 0..100 {
        if q % 2 == 0 {
            queries_200.push(mutate_one_char(&approx_keys[q * 997], 4));
        } else {
            queries_200.push(mutate_two_chars(&approx_keys[q * 997], 2, 5));
        }
    }
    for q in 0..100 {
        // Distant negative queries (not in approx_keys)
        queries_200.push(format!("zzzzq{:03}", q));
    }

    let mut nfa_sc = NfaScratch::new();
    let mut nfa_out = Matches::new();
    let scope = ScopeKey::default();

    // Warmup
    let _ = alex_scan(&aut, &inv, &doc_64k, &scope, IdMode::Stable).unwrap();
    let _ = run_compose(
        &doc_64k,
        &aut,
        &inv,
        &entity_classes,
        &nfa,
        &mut nfa_sc,
        &mut nfa_out,
        &approx,
        Radius::ONE,
    );

    // S1: E1_exact_200k_64kb
    let t1 = Instant::now();
    let m1 = alex_scan(&aut, &inv, &doc_64k, &scope, IdMode::Stable).unwrap();
    let e1_ms = t1.elapsed().as_secs_f64() * 1000.0;
    let mut e1_hash: u64 = 14695981039346656037;
    for km in &m1 {
        e1_hash ^= km.source_span.0 as u64;
        e1_hash = e1_hash.wrapping_mul(1099511628211);
        e1_hash ^= km.source_span.1 as u64;
        e1_hash = e1_hash.wrapping_mul(1099511628211);
    }

    // S2: E2_compose_three_eyes_64kb
    let t2 = Instant::now();
    let (e2_exact, e2_struct, e2_approx, e2_hash) = run_compose(
        &doc_64k,
        &aut,
        &inv,
        &entity_classes,
        &nfa,
        &mut nfa_sc,
        &mut nfa_out,
        &approx,
        Radius::ONE,
    );
    let e2_ms = t2.elapsed().as_secs_f64() * 1000.0;

    // S3: E3_heavy_256kb_partitioned (Rust processes whole 256k as baseline)
    let t3 = Instant::now();
    let (e3_exact, e3_struct, e3_approx, e3_hash) = run_compose(
        &doc_256k,
        &aut,
        &inv,
        &entity_classes,
        &nfa,
        &mut nfa_sc,
        &mut nfa_out,
        &approx,
        Radius::ONE,
    );
    let e3_ms = t3.elapsed().as_secs_f64() * 1000.0;

    // S4: E4_selective_approx_200k (200 tokens, OSA radius=2)
    let q_refs: Vec<Query<'_>> = queries_200
        .iter()
        .map(|s| Query {
            text: s.as_str(),
            policy: Policy::Osa,
            radius: Radius::TWO,
        })
        .collect();
    let t4 = Instant::now();
    let ans_list = approx.search_batch(&q_refs, LevLimits::ENVELOPE).unwrap();
    let e4_ms = t4.elapsed().as_secs_f64() * 1000.0;
    let e4_hits = ans_list.iter().filter(|a| !a.matches.is_empty()).count();

    println!(
        "{{\"build_eye1_ms\":{:.3},\"build_eye2_ms\":{:.3},\"build_eye3_ms\":{:.3},\"e1_ms\":{:.3},\"e1_hits\":{},\"e1_hash\":{},\"e2_ms\":{:.3},\"e2_exact\":{},\"e2_struct\":{},\"e2_approx\":{},\"e2_hash\":{},\"e3_ms\":{:.3},\"e3_exact\":{},\"e3_struct\":{},\"e3_approx\":{},\"e3_hash\":{},\"e4_ms\":{:.3},\"e4_hits\":{},\"doc64_bytes\":{},\"doc256_bytes\":{}}}",
        build_eye1_ms,
        build_eye2_ms,
        build_eye3_ms,
        e1_ms,
        m1.len(),
        e1_hash,
        e2_ms,
        e2_exact,
        e2_struct,
        e2_approx,
        e2_hash,
        e3_ms,
        e3_exact,
        e3_struct,
        e3_approx,
        e3_hash,
        e4_ms,
        e4_hits,
        doc_64k.len(),
        doc_256k.len()
    );
    let _ = fnv1a64;
    let _ = Boundary::RegionStart;
    let _ = EntityKind::Character;
    let _ = HashSet::<u32>::new();
}
