use std::time::Instant;

struct Rng(u64);
impl Rng {
    #[inline(always)]
    fn next(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
}

fn gen_200k_patterns() -> Vec<Vec<u8>> {
    let mut rng = Rng(0x2026_1217_beef_cafe);
    let mut out = Vec::with_capacity(200_000);
    let mods = [
        b"authority" as &[u8],
        b"catalog",
        b"retrieval",
        b"graph",
        b"storage",
        b"runtime",
        b"transport",
        b"kernel",
    ];
    let syms = [
        b"FastBoundaryEngine" as &[u8],
        b"FoundryAuthorityResolver",
        b"PharosGraphBuilder",
        b"GenesisPostingScanner",
        b"ChrysalisSlabCatalog",
        b"DragonflyWavefront",
        b"OrraeaVaultSnapshot",
        b"KitsuneTraceReader",
    ];
    for i in 0..200_000usize {
        let m = mods[(i / 7) % mods.len()];
        let s = syms[(i * 3) % syms.len()];
        let tail_num = rng.next() % 100_000;
        let line = format!(
            "ns_{:03}::{}::{}_{:06}_{:05}",
            i % 256,
            std::str::from_utf8(m).unwrap(),
            std::str::from_utf8(s).unwrap(),
            i,
            tail_num
        );
        out.push(line.into_bytes());
    }
    out
}

fn gen_64_patterns() -> Vec<Vec<u8>> {
    let mut out = Vec::with_capacity(64);
    for i in 0..64usize {
        out.push(format!("fast_pat_{:02}_sentinel_{:02}", i, (i * 7) % 100).into_bytes());
    }
    out
}

fn gen_haystack_64mb(pats: &[Vec<u8>], seed: u64) -> Vec<u8> {
    const N: usize = 64 * 1024 * 1024;
    let mut rng = Rng(seed);
    let mut buf = vec![b' '; N];
    // Fill with non-whitespace realistic ASCII prose/code noise that rarely trips full matches cleanly
    let fillers = b"abcdefghijklmnopqrstuvwxyz_ 0123456789 \n";
    // Fill in 8 KiB chunk pattern repeated with variations so generation takes < 80ms, and plant ~50k real hits
    let mut template = [0u8; 8192];
    for b in template.iter_mut() {
        *b = fillers[(rng.next() as usize) % fillers.len()];
    }
    for off in (0..N).step_by(8192) {
        buf[off..off + 8192].copy_from_slice(&template);
    }
    // Plant 40,000 exact pattern occurrences across the 64 MiB buffer (~0.5% match density)
    let stride = N / 40_000;
    for i in 0..40_000usize {
        let pos = i * stride + ((rng.next() as usize) % 512);
        let p = &pats[(rng.next() as usize) % pats.len()];
        if pos + p.len() <= N {
            buf[pos..pos + p.len()].copy_from_slice(p);
        }
    }
    buf
}

#[inline(always)]
fn fold_hash(acc: &mut u64, s: u32, e: u32, id: u32) {
    let v = (u64::from(s) << 32) ^ (u64::from(e) << 16) ^ u64::from(id);
    *acc = acc.wrapping_add(v.wrapping_mul(0x9e37_79b9_7f4a_7c15));
}

fn main() {
    let pat_bytes_200k = gen_200k_patterns();
    let pats_200k: Vec<dragonfly_aho::Pattern<'_>> = pat_bytes_200k
        .iter()
        .enumerate()
        .map(|(i, b)| dragonfly_aho::Pattern { bytes: b, id: (i + 1) as u32 })
        .collect();
    let pats_200k_dw: Vec<dragonfly_aho_dw::Pattern<'_>> = pat_bytes_200k
        .iter()
        .enumerate()
        .map(|(i, b)| dragonfly_aho_dw::Pattern { bytes: b, id: (i + 1) as u32 })
        .collect();

    let pat_bytes_64 = gen_64_patterns();
    let pats_64_r2: Vec<dragonfly_aho::Pattern<'_>> = pat_bytes_64
        .iter()
        .enumerate()
        .map(|(i, b)| dragonfly_aho::Pattern { bytes: b, id: (i + 1) as u32 })
        .collect();
    let pats_64_dw: Vec<dragonfly_aho_dw::Pattern<'_>> = pat_bytes_64
        .iter()
        .enumerate()
        .map(|(i, b)| dragonfly_aho_dw::Pattern { bytes: b, id: (i + 1) as u32 })
        .collect();

    let hay_200k = gen_haystack_64mb(&pat_bytes_200k, 0xaaaa_bbbb_cccc_dddd);
    let hay_64 = gen_haystack_64mb(&pat_bytes_64, 0x1111_2222_3333_4444);

    // 1. Build 200k
    let t_b_r2 = Instant::now();
    let r2_200k = dragonfly_aho::Automaton::build(&pats_200k, dragonfly_aho::Limits::ENVELOPE).unwrap();
    let r2_build_ms = t_b_r2.elapsed().as_secs_f64() * 1000.0;
    let r2_stats = r2_200k.stats();

    let t_b_dw = Instant::now();
    let dw_200k = dragonfly_aho_dw::Automaton::build(&pats_200k_dw, dragonfly_aho_dw::Limits::ENVELOPE).unwrap();
    let dw_build_ms = t_b_dw.elapsed().as_secs_f64() * 1000.0;
    let dw_stats = dw_200k.stats();

    // 2. Scan 64 MiB (200k patterns): overlapping & leftmost_longest
    let mut r2_ov_acc = 0u64;
    let t_r2_ov = Instant::now();
    let r2_ov_rep = r2_200k
        .overlapping(&hay_200k, dragonfly_aho::Budget::UNLIMITED, |m| {
            fold_hash(&mut r2_ov_acc, m.start, m.end, m.id);
            dragonfly_aho::Control::Continue
        })
        .unwrap();
    let r2_ov_ms = t_r2_ov.elapsed().as_secs_f64() * 1000.0;

    let mut r2_sc = dragonfly_aho::Scratch::new();
    let mut r2_ll_acc = 0u64;
    let t_r2_ll = Instant::now();
    let r2_ll_rep = r2_200k
        .leftmost_longest(&hay_200k, &mut r2_sc, dragonfly_aho::Budget::UNLIMITED, |m| {
            fold_hash(&mut r2_ll_acc, m.start, m.end, m.id);
            dragonfly_aho::Control::Continue
        })
        .unwrap();
    let r2_ll_ms = t_r2_ll.elapsed().as_secs_f64() * 1000.0;

    let mut dw_ov_acc = 0u64;
    let t_dw_ov = Instant::now();
    let dw_ov_rep = dw_200k
        .overlapping(&hay_200k, dragonfly_aho_dw::Budget::UNLIMITED, |m| {
            fold_hash(&mut dw_ov_acc, m.start, m.end, m.id);
            dragonfly_aho_dw::Control::Continue
        })
        .unwrap();
    let dw_ov_ms = t_dw_ov.elapsed().as_secs_f64() * 1000.0;

    let mut dw_sc = dragonfly_aho_dw::Scratch::new();
    let mut dw_ll_acc = 0u64;
    let t_dw_ll = Instant::now();
    let dw_ll_rep = dw_200k
        .leftmost_longest(&hay_200k, &mut dw_sc, dragonfly_aho_dw::Budget::UNLIMITED, |m| {
            fold_hash(&mut dw_ll_acc, m.start, m.end, m.id);
            dragonfly_aho_dw::Control::Continue
        })
        .unwrap();
    let dw_ll_ms = t_dw_ll.elapsed().as_secs_f64() * 1000.0;

    assert_eq!(r2_ov_rep.matches, dw_ov_rep.matches);
    assert_eq!(r2_ov_acc, dw_ov_acc);
    assert_eq!(r2_ll_rep.matches, dw_ll_rep.matches);
    assert_eq!(r2_ll_acc, dw_ll_acc);

    // 3. Scan 64 MiB (64 patterns)
    let r2_64 = dragonfly_aho::Automaton::build(&pats_64_r2, dragonfly_aho::Limits::ENVELOPE).unwrap();
    let dw_64 = dragonfly_aho_dw::Automaton::build(&pats_64_dw, dragonfly_aho_dw::Limits::ENVELOPE).unwrap();

    let mut r2_sm_acc = 0u64;
    let t_r2_sm = Instant::now();
    let r2_sm_rep = r2_64
        .overlapping(&hay_64, dragonfly_aho::Budget::UNLIMITED, |m| {
            fold_hash(&mut r2_sm_acc, m.start, m.end, m.id);
            dragonfly_aho::Control::Continue
        })
        .unwrap();
    let r2_sm_ms = t_r2_sm.elapsed().as_secs_f64() * 1000.0;

    let mut dw_sm_acc = 0u64;
    let t_dw_sm = Instant::now();
    let dw_sm_rep = dw_64
        .overlapping(&hay_64, dragonfly_aho_dw::Budget::UNLIMITED, |m| {
            fold_hash(&mut dw_sm_acc, m.start, m.end, m.id);
            dragonfly_aho_dw::Control::Continue
        })
        .unwrap();
    let dw_sm_ms = t_dw_sm.elapsed().as_secs_f64() * 1000.0;

    assert_eq!(r2_sm_rep.matches, dw_sm_rep.matches);
    assert_eq!(r2_sm_acc, dw_sm_acc);

    // 4. Adversarial leftmost_longest: {"a", "a^255 b"} on "a^100000 Z"
    let mut p_long = vec![b'a'; 256];
    p_long[255] = b'b';
    let adv_hay = {
        let mut v = vec![b'a'; 100_001];
        v[100_000] = b'Z';
        v
    };
    let r2_adv = dragonfly_aho::Automaton::build(
        &[
            dragonfly_aho::Pattern { bytes: b"a", id: 1 },
            dragonfly_aho::Pattern { bytes: &p_long, id: 2 },
        ],
        dragonfly_aho::Limits::ENVELOPE,
    )
    .unwrap();
    let dw_adv = dragonfly_aho_dw::Automaton::build(
        &[
            dragonfly_aho_dw::Pattern { bytes: b"a", id: 1 },
            dragonfly_aho_dw::Pattern { bytes: &p_long, id: 2 },
        ],
        dragonfly_aho_dw::Limits::ENVELOPE,
    )
    .unwrap();

    let mut r2_adv_acc = 0u64;
    let t_r2_adv = Instant::now();
    let r2_adv_rep = r2_adv
        .leftmost_longest(&adv_hay, &mut r2_sc, dragonfly_aho::Budget::UNLIMITED, |m| {
            fold_hash(&mut r2_adv_acc, m.start, m.end, m.id);
            dragonfly_aho::Control::Continue
        })
        .unwrap();
    let r2_adv_ms = t_r2_adv.elapsed().as_secs_f64() * 1000.0;

    let mut dw_adv_acc = 0u64;
    let t_dw_adv = Instant::now();
    let dw_adv_rep = dw_adv
        .leftmost_longest(&adv_hay, &mut dw_sc, dragonfly_aho_dw::Budget::UNLIMITED, |m| {
            fold_hash(&mut dw_adv_acc, m.start, m.end, m.id);
            dragonfly_aho_dw::Control::Continue
        })
        .unwrap();
    let dw_adv_ms = t_dw_adv.elapsed().as_secs_f64() * 1000.0;

    assert_eq!(r2_adv_rep.matches, 100_000);
    assert_eq!(dw_adv_rep.matches, 100_000);

    println!(
        concat!(
            "{{\"r2_build_ms\":{:.3},\"r2_states\":{},\"r2_bytes\":{},",
            "\"dw_build_ms\":{:.3},\"dw_slots\":{},\"dw_states\":{},\"dw_bytes\":{},",
            "\"r2_sparse_ov_ms\":{:.3},\"r2_sparse_ll_ms\":{:.3},",
            "\"dw_sparse_ov_ms\":{:.3},\"dw_sparse_ll_ms\":{:.3},",
            "\"sparse_ov_matches\":{},\"sparse_ov_hash\":{},\"sparse_ll_matches\":{},\"sparse_ll_hash\":{},",
            "\"r2_small_ov_ms\":{:.3},\"dw_small_ov_ms\":{:.3},\"small_matches\":{},\"small_hash\":{},",
            "\"r2_adv_ms\":{:.3},\"dw_adv_ms\":{:.3},\"adv_hash\":{}}}"
        ),
        r2_build_ms,
        r2_stats.states,
        r2_stats.retained_bytes,
        dw_build_ms,
        dw_stats.slots,
        dw_stats.states,
        dw_stats.retained_bytes,
        r2_ov_ms,
        r2_ll_ms,
        dw_ov_ms,
        dw_ll_ms,
        r2_ov_rep.matches,
        r2_ov_acc,
        r2_ll_rep.matches,
        r2_ll_acc,
        r2_sm_ms,
        dw_sm_ms,
        r2_sm_rep.matches,
        r2_sm_acc,
        r2_adv_ms,
        dw_adv_ms,
        r2_adv_acc,
    );
}
