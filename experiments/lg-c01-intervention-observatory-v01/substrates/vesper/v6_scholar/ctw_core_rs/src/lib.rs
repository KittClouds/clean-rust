use std::slice;

#[derive(Clone, Copy)]
struct Node {
    c0: i32,
    c1: i32,
    a: u32,
    b: u32,
}

fn lgamma_pos(z: f64) -> f64 {
    // IEEE-accurate Lanczos approximation (g=7, n=9 coefficients, relative accuracy < 1e-14)
    const COEFFS: [f64; 9] = [
        0.9999999999998099,
        676.5203681218851,
        -1259.1392167224028,
        771.3234287776531,
        -176.6150291621406,
        12.507343278686905,
        -0.13857109526572012,
        9.984369578019572e-6,
        1.5056327351493116e-7,
    ];
    let x = z - 1.0;
    let mut sum = COEFFS[0];
    for (i, &c) in COEFFS.iter().enumerate().skip(1) {
        sum += c / (x + (i as f64));
    }
    let t = x + 7.5;
    0.5 * (2.0 * std::f64::consts::PI).ln() + (x + 0.5) * t.ln() - t + sum.ln()
}

fn mix_node(
    nodes: &[Node],
    idx: usize,
    cur_depth: usize,
    max_depth: usize,
    lg_half2: f64,
) -> f64 {
    let nd = nodes[idx];
    let ln2 = 2.0_f64.ln();
    let a = nd.a as f64;
    let b = nd.b as f64;
    let q_nats = if nd.a == 0 && nd.b == 0 {
        0.0
    } else {
        lgamma_pos(a + 0.5) + lgamma_pos(b + 0.5) - lgamma_pos(a + b + 1.0) - lg_half2
    };
    let q = q_nats / ln2;
    if cur_depth == max_depth {
        return q;
    }
    let w0 = if nd.c0 >= 0 {
        mix_node(nodes, nd.c0 as usize, cur_depth + 1, max_depth, lg_half2)
    } else {
        0.0
    };
    let w1 = if nd.c1 >= 0 {
        mix_node(nodes, nd.c1 as usize, cur_depth + 1, max_depth, lg_half2)
    } else {
        0.0
    };
    let w = w0 + w1;
    let hi = if q > w { q } else { w };
    let diff = (q - w).abs();
    hi + (1.0 + 2.0_f64.powf(-diff)).log2() - 1.0
}

/// Exact integer bit-trie CTW code length in bits matching `binary_ctw_bits` (<= 1e-12 parity).
#[no_mangle]
pub unsafe extern "C" fn ctw_bits_flat(bits_ptr: *const u8, n_bits: usize, depth: usize) -> f64 {
    if bits_ptr.is_null() || n_bits == 0 {
        return 0.0;
    }
    let seq = slice::from_raw_parts(bits_ptr, n_bits);
    let mut nodes: Vec<Node> = Vec::with_capacity((1usize << (depth.min(14))) + 16);
    nodes.push(Node { c0: -1, c1: -1, a: 0, b: 0 });

    let mask: u32 = if depth >= 32 { u32::MAX } else { (1u32 << depth) - 1 };
    let mut hist: u32 = 0;

    for &raw_b in seq {
        let bit = (raw_b & 1) as u32;
        let mut cur = 0usize;
        if bit == 0 {
            nodes[cur].a += 1;
        } else {
            nodes[cur].b += 1;
        }
        for i in 0..depth {
            let ctx_bit = (hist >> i) & 1;
            let next_idx = if ctx_bit == 0 {
                if nodes[cur].c0 < 0 {
                    let ni = nodes.len() as i32;
                    nodes.push(Node { c0: -1, c1: -1, a: 0, b: 0 });
                    nodes[cur].c0 = ni;
                    ni as usize
                } else {
                    nodes[cur].c0 as usize
                }
            } else {
                if nodes[cur].c1 < 0 {
                    let ni = nodes.len() as i32;
                    nodes.push(Node { c0: -1, c1: -1, a: 0, b: 0 });
                    nodes[cur].c1 = ni;
                    ni as usize
                } else {
                    nodes[cur].c1 as usize
                }
            };
            cur = next_idx;
            if bit == 0 {
                nodes[cur].a += 1;
            } else {
                nodes[cur].b += 1;
            }
        }
        hist = ((hist << 1) | bit) & mask;
    }

    let lg_half2 = 2.0 * lgamma_pos(0.5);
    -mix_node(&nodes, 0, 0, depth, lg_half2)
}
