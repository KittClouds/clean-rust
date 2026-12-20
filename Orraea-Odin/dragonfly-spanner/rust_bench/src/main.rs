use std::env;
use std::time::Instant;

use dragonfly_nfa::{
    CompileLimits, Matches, Pattern, PreparedInput, Program, Region, Rule,
    ScanLimits, Scratch, Token,
};

struct Prng(u64);

impl Prng {
    fn next_u64(&mut self) -> u64 {
        self.0 = self.0.wrapping_add(0x9e37_79b9_7f4a_7c15);
        let mut z = self.0;
        z = (z ^ (z >> 30)).wrapping_mul(0xbf58_476d_1ce4_e5b9);
        z = (z ^ (z >> 27)).wrapping_mul(0x94d0_49bb_1331_11eb);
        z ^ (z >> 31)
    }
    fn range(&mut self, n: u32) -> u32 {
        (self.next_u64() % (n as u64)) as u32
    }
}

fn fnv_mix_u64(h: &mut u64, v: u64) {
    *h ^= v;
    *h = h.wrapping_mul(0x0100_0000_01b3);
}

fn matches_checksum(m: &Matches) -> u64 {
    let mut h: u64 = 0xcbf2_9ce4_8422_2325;
    fnv_mix_u64(&mut h, m.len() as u64);
    for mv in m.iter() {
        fnv_mix_u64(&mut h, mv.rule.0 as u64);
        fnv_mix_u64(&mut h, mv.region as u64);
        fnv_mix_u64(&mut h, mv.token_start as u64);
        fnv_mix_u64(&mut h, mv.token_end as u64);
        fnv_mix_u64(&mut h, mv.byte_start as u64);
        fnv_mix_u64(&mut h, mv.byte_end as u64);
        fnv_mix_u64(&mut h, mv.captures.len() as u64);
        for c in mv.captures {
            match c {
                None => fnv_mix_u64(&mut h, 0),
                Some(cs) => {
                    fnv_mix_u64(&mut h, 1);
                    fnv_mix_u64(&mut h, cs.token_start as u64);
                    fnv_mix_u64(&mut h, cs.token_end as u64);
                    fnv_mix_u64(&mut h, cs.byte_start as u64);
                    fnv_mix_u64(&mut h, cs.byte_end as u64);
                }
            }
        }
    }
    h
}

fn build_regions(n: usize) -> Vec<Region> {
    let mut regs = Vec::with_capacity(20);
    let step = n / 20;
    for i in 0..20 {
        let first = (i * step) as u32;
        let end = if i == 19 { n as u32 } else { ((i + 1) * step) as u32 };
        regs.push(Region { first, end });
    }
    regs
}

fn gen_w1_sparse() -> (Vec<Rule>, Vec<Token>, Vec<Region>) {
    let mut rules = Vec::with_capacity(64);
    for r in 0u32..64 {
        let pat = if r % 2 == 0 {
            Pattern::seq(vec![
                Pattern::class((r % 16) as u8),
                Pattern::gap(0, 2),
                Pattern::literal(1000 + r),
                Pattern::class(((r + 1) % 16) as u8),
            ])
        } else {
            Pattern::seq(vec![
                Pattern::capture(
                    0,
                    Pattern::repeat(Pattern::class((r % 16) as u8), 1, 2),
                ),
                Pattern::literal(2000 + r),
                Pattern::capture(
                    1,
                    Pattern::repeat(Pattern::class(((r + 3) % 16) as u8), 1, 2),
                ),
            ])
        };
        rules.push(Rule::new(r, pat));
    }

    let n = 200_000usize;
    let mut rng = Prng(0xa008_0001_0000_0001);
    let mut tokens = Vec::with_capacity(n);
    let mut cursor = 0u32;
    for i in 0..n {
        let w = 2 + rng.range(6);
        let mut id = rng.range(500);
        let mut classes = (1u64 << rng.range(16)) | (1u64 << rng.range(16));
        if i % 200 == 100 {
            let r = ((i / 200) % 64) as u32;
            id = if r % 2 == 0 { 1000 + r } else { 2000 + r };
            classes = 1u64 << (r % 16);
        }
        tokens.push(Token {
            id,
            start: cursor,
            end: cursor + w,
            classes,
        });
        cursor += w + 1;
    }
    (rules, tokens, build_regions(n))
}

fn gen_w2_capture_heavy() -> (Vec<Rule>, Vec<Token>, Vec<Region>) {
    let mut rules = Vec::with_capacity(8);
    for r in 0u32..8 {
        let pat = Pattern::seq(vec![
            Pattern::capture(
                0,
                Pattern::repeat(Pattern::class(r as u8), 1, 4),
            ),
            Pattern::literal(500 + r),
            Pattern::capture(
                1,
                Pattern::repeat(Pattern::class((r + 8) as u8), 1, 4),
            ),
        ]);
        rules.push(Rule::new(r, pat));
    }

    let n = 200_000usize;
    let mut rng = Prng(0xa008_0002_0000_0002);
    let mut tokens = Vec::with_capacity(n);
    let mut cursor = 0u32;
    for i in 0..n {
        let w = 2 + rng.range(5);
        let phase = i % 10;
        let cluster = ((i / 10) % 8) as u32;
        let (id, classes) = match phase {
            1 | 2 => (10 + cluster, 1u64 << cluster),
            3 => (500 + cluster, 0),
            4 | 5 => (20 + cluster, 1u64 << (cluster + 8)),
            _ => (rng.range(400), 1u64 << (20 + rng.range(12))),
        };
        tokens.push(Token {
            id,
            start: cursor,
            end: cursor + w,
            classes,
        });
        cursor += w + 1;
    }
    (rules, tokens, build_regions(n))
}

fn gen_w3_capture_free() -> (Vec<Rule>, Vec<Token>, Vec<Region>) {
    let mut rules = Vec::with_capacity(32);
    for r in 0u32..32 {
        let pat = if r < 16 {
            Pattern::seq(vec![
                Pattern::class((r % 16) as u8),
                Pattern::gap(0, 3),
                Pattern::literal(3000 + r),
                Pattern::optional(Pattern::class(((r + 2) % 16) as u8)),
            ])
        } else {
            Pattern::seq(vec![
                Pattern::class((16 + (r % 16)) as u8),
                Pattern::gap(1, 3),
                Pattern::class((32 + (r % 16)) as u8),
            ])
        };
        rules.push(Rule::new(r, pat));
    }

    let n = 200_000usize;
    let mut rng = Prng(0xa008_0003_0000_0003);
    let mut tokens = Vec::with_capacity(n);
    let mut cursor = 0u32;
    for i in 0..n {
        let w = 2 + rng.range(5);
        let mut id = rng.range(500);
        let mut classes = 1u64 << rng.range(16);
        if i % 25 == 5 {
            let r = ((i / 25) % 16) as u32;
            id = 3000 + r;
        } else if i % 25 == 12 {
            let r = ((i / 25) % 16) as u32;
            classes |= 1u64 << (16 + r);
        } else if i % 25 == 14 {
            let r = ((i / 25) % 16) as u32;
            classes |= 1u64 << (32 + r);
        }
        tokens.push(Token {
            id,
            start: cursor,
            end: cursor + w,
            classes,
        });
        cursor += w + 1;
    }
    (rules, tokens, build_regions(n))
}

fn main() {
    let args: Vec<String> = env::args().collect();
    let workload = args.get(1).map(|s| s.as_str()).unwrap_or("W1_sparse");
    let iters: usize = args
        .get(2)
        .and_then(|s| s.parse::<usize>().ok())
        .unwrap_or(5);

    let (rules, tokens, regions) = match workload {
        "W1_sparse" => gen_w1_sparse(),
        "W2_capture_heavy" => gen_w2_capture_heavy(),
        "W3_capture_free" => gen_w3_capture_free(),
        other => panic!("Unknown workload: {}", other),
    };

    let t0 = Instant::now();
    let prog = Program::compile(&rules, &CompileLimits::default()).expect("compile failed");
    let compile_ms = t0.elapsed().as_secs_f64() * 1000.0;

    let input = PreparedInput {
        tokens: &tokens,
        regions: &regions,
        normalization: 1,
        generation: 1,
    };
    let limits = ScanLimits::default();
    let mut scratch = Scratch::new();
    let mut matches = Matches::new();

    // Warmup
    let tw0 = Instant::now();
    prog.scan(&input, &mut scratch, &limits, &mut matches)
        .expect("warmup failed");
    let warmup_ms = tw0.elapsed().as_secs_f64() * 1000.0;
    let count = matches.len();
    let csum = matches_checksum(&matches);
    if args.get(3).map(|s| s.as_str()) == Some("--dump") {
        for (idx, mv) in matches.iter().take(5).enumerate() {
            eprintln!("RUST M[{}]: {:?}", idx, (mv.rule.0, mv.region, mv.token_start, mv.token_end, mv.byte_start, mv.byte_end, mv.captures.len()));
        }
    }

    let mut samples = Vec::with_capacity(iters);
    for _ in 0..iters {
        let ts = Instant::now();
        prog.scan(&input, &mut scratch, &limits, &mut matches)
            .expect("scan failed");
        let ms = ts.elapsed().as_secs_f64() * 1000.0;
        assert_eq!(matches.len(), count);
        assert_eq!(matches_checksum(&matches), csum);
        samples.push(ms);
    }

    let mut sorted = samples.clone();
    sorted.sort_by(|a, b| a.partial_cmp(b).unwrap());
    let median_ms = sorted[sorted.len() / 2];

    println!(
        "{{\"engine\":\"rust_dragonfly_nfa\",\"workload\":\"{}\",\"tokens\":{},\"rules\":{},\"compile_ms\":{:.6},\"warmup_ms\":{:.6},\"median_ms\":{:.6},\"samples_ms\":{:?},\"matches\":{},\"checksum\":\"{:016x}\"}}",
        workload,
        tokens.len(),
        rules.len(),
        compile_ms,
        warmup_ms,
        median_ms,
        samples,
        count,
        csum
    );
}
