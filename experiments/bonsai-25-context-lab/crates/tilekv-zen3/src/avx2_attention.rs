use crate::kv_layout::{
    GQA_RATIO, HEAD_DIM, KvFormat, N_KV_HEADS, Q_BLOCK_SIZE, TileKvLayerStore, f16_to_f32,
};

#[cfg(target_arch = "x86_64")]
use std::arch::x86_64::*;

/// Online-softmax partition state for exact split attention (`B25-C1`, `B25-C2`, `B25-D0`).
/// Shape across one KV head group of `M = GQA_RATIO * n_q_tokens`:
/// - `m_max`: `[M]` log-sum-exp running max
/// - `l_sum`: `[M]` unnormalized exp-sum
/// - `out`: `[M * HEAD_DIM]` weighted value numerator *prior* to dividing by `l_sum` (unnormalized `l_sum * O`)
#[derive(Clone, Debug)]
pub struct PartialAttentionState {
    pub m_rows: usize,
    pub m_max: Vec<f32>,
    pub l_sum: Vec<f32>,
    pub out_num: Vec<f32>,
}

impl PartialAttentionState {
    pub fn empty(m_rows: usize) -> Self {
        Self {
            m_rows,
            m_max: vec![f32::NEG_INFINITY; m_rows],
            l_sum: vec![0.0_f32; m_rows],
            out_num: vec![0.0_f32; m_rows * HEAD_DIM],
        }
    }

    pub fn finalize_normalized(&self) -> Vec<f32> {
        let mut out = vec![0.0_f32; self.m_rows * HEAD_DIM];
        for r in 0..self.m_rows {
            let inv_l = if self.l_sum[r] > 0.0 {
                1.0 / self.l_sum[r]
            } else {
                0.0
            };
            let src = &self.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
            let dst = &mut out[r * HEAD_DIM..(r + 1) * HEAD_DIM];
            for d in 0..HEAD_DIM {
                dst[d] = src[d] * inv_l;
            }
        }
        out
    }
}

/// Mathematically exact online-softmax merge across GPU suffix and CPU prefix partitions.
pub fn merge_partial_attention(
    a: &PartialAttentionState,
    b: &PartialAttentionState,
) -> PartialAttentionState {
    assert_eq!(a.m_rows, b.m_rows);
    let m_rows = a.m_rows;
    let mut out = PartialAttentionState::empty(m_rows);
    for r in 0..m_rows {
        let ma = a.m_max[r];
        let mb = b.m_max[r];
        if a.l_sum[r] == 0.0 && b.l_sum[r] == 0.0 {
            continue;
        }
        let m_new = ma.max(mb);
        let wa = if a.l_sum[r] > 0.0 { (ma - m_new).exp() } else { 0.0 };
        let wb = if b.l_sum[r] > 0.0 { (mb - m_new).exp() } else { 0.0 };
        out.m_max[r] = m_new;
        out.l_sum[r] = wa * a.l_sum[r] + wb * b.l_sum[r];
        let src_a = &a.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
        let src_b = &b.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
        let dst = &mut out.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
        for d in 0..HEAD_DIM {
            dst[d] = wa * src_a[d] + wb * src_b[d];
        }
    }
    out
}

/// Scalar exact reference for a single KV head group (`q_group` shape `[m_rows, HEAD_DIM]`, `m_rows = 6 * n_tok_q`).
pub fn attention_kv_head_scalar(
    store: &TileKvLayerStore,
    kv_head: usize,
    q_group: &[f32],
    m_rows: usize,
    scale: f32,
) -> PartialAttentionState {
    let mut state = PartialAttentionState::empty(m_rows);
    let stride = store.format.bytes_per_head_vec();
    let k_buf = &store.k_heads[kv_head];
    let v_buf = &store.v_heads[kv_head];
    let bias = &store.k_bias.k_mean_per_kv_head[kv_head];

    // Precompute O(M * d) constant query dot against K mean bias once (zero per-token cost!)
    let mut bias_dots = vec![0.0_f32; m_rows];
    for r in 0..m_rows {
        let qr = &q_group[r * HEAD_DIM..(r + 1) * HEAD_DIM];
        let mut s = 0.0_f32;
        for d in 0..HEAD_DIM {
            s += qr[d] * bias[d];
        }
        bias_dots[r] = s;
    }

    let mut k_dec = [0.0_f32; HEAD_DIM];
    let mut v_dec = [0.0_f32; HEAD_DIM];
    for t in 0..store.len_tokens {
        let off = t * stride;
        decode_vec(store.format, &k_buf[off..off + stride], &mut k_dec);
        decode_vec(store.format, &v_buf[off..off + stride], &mut v_dec);
        for r in 0..m_rows {
            let qr = &q_group[r * HEAD_DIM..(r + 1) * HEAD_DIM];
            let mut dot = bias_dots[r];
            for d in 0..HEAD_DIM {
                dot += qr[d] * k_dec[d];
            }
            let logit = dot * scale;
            let m_prev = state.m_max[r];
            let m_new = m_prev.max(logit);
            let alpha = if state.l_sum[r] > 0.0 {
                (m_prev - m_new).exp()
            } else {
                0.0
            };
            let w_t = (logit - m_new).exp();
            state.m_max[r] = m_new;
            state.l_sum[r] = alpha * state.l_sum[r] + w_t;
            let dst = &mut state.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
            for d in 0..HEAD_DIM {
                dst[d] = alpha * dst[d] + w_t * v_dec[d];
            }
        }
    }
    state
}

fn decode_vec(fmt: KvFormat, src: &[u8], dst: &mut [f32; HEAD_DIM]) {
    match fmt {
        KvFormat::Fp16 => {
            for i in 0..HEAD_DIM {
                let bits = u16::from_le_bytes([src[i * 2], src[i * 2 + 1]]);
                dst[i] = f16_to_f32(bits);
            }
        }
        KvFormat::Q8_0 => {
            for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                let blk = &src[b * 34..(b + 1) * 34];
                let d = f16_to_f32(u16::from_le_bytes([blk[0], blk[1]]));
                for i in 0..Q_BLOCK_SIZE {
                    dst[b * Q_BLOCK_SIZE + i] = (blk[2 + i] as i8 as f32) * d;
                }
            }
        }
        KvFormat::Q4_0 => {
            for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                let blk = &src[b * 18..(b + 1) * 18];
                let d = f16_to_f32(u16::from_le_bytes([blk[0], blk[1]]));
                for j in 0..16 {
                    let byte = blk[2 + j];
                    let x0 = ((byte & 0x0f) as i32) - 8;
                    let x1 = (((byte >> 4) & 0x0f) as i32) - 8;
                    dst[b * Q_BLOCK_SIZE + j] = (x0 as f32) * d;
                    dst[b * Q_BLOCK_SIZE + j + 16] = (x1 as f32) * d;
                }
            }
        }
    }
}

/// Parallel Zen 3 Read-Sharing Attention across all `N_KV_HEADS = 4` KV heads (or split token shards)
/// for one full-attention layer (`n_q_tokens` in `1..=4`, `m_rows_per_kv = 6 * n_q_tokens`).
pub fn attention_layer_scalar(
    store: &TileKvLayerStore,
    q_all_heads: &[f32], // [n_q_tokens * 24 * 256] grouped as [N_KV_HEADS][GQA_RATIO * n_q_tokens][256]
    n_q_tokens: usize,
    scale: f32,
) -> Vec<PartialAttentionState> {
    let m_rows = GQA_RATIO * n_q_tokens;
    (0..N_KV_HEADS)
        .map(|h| {
            let q_slice = &q_all_heads[h * m_rows * HEAD_DIM..(h + 1) * m_rows * HEAD_DIM];
            attention_kv_head_scalar(store, h, q_slice, m_rows, scale)
        })
        .collect()
}

use std::sync::atomic::{AtomicBool, AtomicUsize, Ordering};
use std::sync::{Arc, Condvar, Mutex, OnceLock};

struct WorkerTaskSlot {
    func: usize, // fn(*const (), usize) cast as usize
    ctx: usize,  // *const () cast as usize
    workers: usize,
    epoch: usize,
}

struct PoolInner {
    mu: Mutex<WorkerTaskSlot>,
    cv: Condvar,
    done: AtomicUsize,
    shutdown: AtomicBool,
}

/// Persistent worker pool for zero-spawn Zen 3 layer attention sweeps.
pub struct TileKvThreadPool {
    inner: Arc<PoolInner>,
    threads: Vec<std::thread::JoinHandle<()>>,
}

impl TileKvThreadPool {
    pub fn new(max_threads: usize) -> Self {
        let cap = max_threads.clamp(1, 32);
        let inner = Arc::new(PoolInner {
            mu: Mutex::new(WorkerTaskSlot {
                func: 0,
                ctx: 0,
                workers: 0,
                epoch: 0,
            }),
            cv: Condvar::new(),
            done: AtomicUsize::new(0),
            shutdown: AtomicBool::new(false),
        });
        let mut threads = Vec::with_capacity(cap.saturating_sub(1));
        for worker_id in 1..cap {
            let shared = Arc::clone(&inner);
            let h = std::thread::Builder::new()
                .name(format!("tilekv-w{worker_id}"))
                .spawn(move || {
                    let mut seen_epoch = 0usize;
                    loop {
                        let (func, ctx, workers, epoch) = {
                            let mut guard = shared.mu.lock().expect("pool mutex poisoned");
                            while guard.epoch == seen_epoch && !shared.shutdown.load(Ordering::Acquire) {
                                guard = shared.cv.wait(guard).expect("pool cv poisoned");
                            }
                            if shared.shutdown.load(Ordering::Acquire) {
                                return;
                            }
                            (guard.func, guard.ctx, guard.workers, guard.epoch)
                        };
                        seen_epoch = epoch;
                        if worker_id < workers && func != 0 {
                            // SAFETY: `execute_scoped` keeps `ctx` valid until `done == workers - 1`.
                            let f: fn(*const (), usize) = unsafe { std::mem::transmute(func) };
                            f(ctx as *const (), worker_id);
                            shared.done.fetch_add(1, Ordering::Release);
                        }
                    }
                })
                .expect("failed to spawn tilekv worker");
            threads.push(h);
        }
        Self { inner, threads }
    }

    pub fn max_threads(&self) -> usize {
        self.threads.len() + 1
    }

    /// Runs `f(worker_id)` across `workers` threads (`0..workers`, with caller as `0`) synchronously.
    pub fn execute_scoped<F>(&self, num_threads: usize, f: &F)
    where
        F: Fn(usize) + Sync,
    {
        let workers = num_threads.clamp(1, self.max_threads());
        if workers == 1 {
            f(0);
            return;
        }
        fn trampoline<F: Fn(usize) + Sync>(ctx: *const (), wid: usize) {
            // SAFETY: caller blocks until all workers finish `f(wid)`.
            let closure = unsafe { &*(ctx as *const F) };
            closure(wid);
        }
        let fn_ptr = trampoline::<F> as fn(*const (), usize) as usize;
        let ctx_ptr = (f as *const F) as usize;

        self.inner.done.store(0, Ordering::Release);
        {
            let mut guard = self.inner.mu.lock().expect("pool mutex poisoned");
            guard.func = fn_ptr;
            guard.ctx = ctx_ptr;
            guard.workers = workers;
            guard.epoch = guard.epoch.wrapping_add(1);
            self.inner.cv.notify_all();
        }
        f(0);
        while self.inner.done.load(Ordering::Acquire) < (workers - 1) {
            std::hint::spin_loop();
        }
    }
}

impl Drop for TileKvThreadPool {
    fn drop(&mut self) {
        self.inner.shutdown.store(true, Ordering::Release);
        {
            let _guard = self.inner.mu.lock().expect("pool mutex poisoned");
            self.inner.cv.notify_all();
        }
        for h in self.threads.drain(..) {
            let _ = h.join();
        }
    }
}

fn global_pool() -> &'static TileKvThreadPool {
    static POOL: OnceLock<TileKvThreadPool> = OnceLock::new();
    POOL.get_or_init(|| TileKvThreadPool::new(16))
}

/// Multi-threaded AVX2+FMA+F16C Zen 3 read-sharing tiled prefix attention across one full layer.
/// Splits across `num_threads` using a persistent zero-spawn pool and merges via exact LSE.
pub fn attention_layer_avx2_tiled(
    store: &TileKvLayerStore,
    q_all_heads: &[f32],
    n_q_tokens: usize,
    scale: f32,
    num_threads: usize,
) -> Vec<PartialAttentionState> {
    attention_layer_avx2_with_pool(global_pool(), store, q_all_heads, n_q_tokens, scale, num_threads)
}

/// Persistent-pool entry point for 16-layer cold sweeps without `OnceLock` overhead.
pub fn attention_layer_avx2_with_pool(
    pool: &TileKvThreadPool,
    store: &TileKvLayerStore,
    q_all_heads: &[f32],
    n_q_tokens: usize,
    scale: f32,
    num_threads: usize,
) -> Vec<PartialAttentionState> {
    let m_rows = GQA_RATIO * n_q_tokens;
    let total_t = store.len_tokens;
    if total_t == 0 {
        return vec![PartialAttentionState::empty(m_rows); N_KV_HEADS];
    }

    #[cfg(target_arch = "x86_64")]
    let has_avx2 = is_x86_feature_detected!("avx2")
        && is_x86_feature_detected!("fma")
        && is_x86_feature_detected!("f16c");
    #[cfg(not(target_arch = "x86_64"))]
    let has_avx2 = false;

    if !has_avx2 {
        return attention_layer_scalar(store, q_all_heads, n_q_tokens, scale);
    }

    let workers = num_threads.clamp(1, pool.max_threads());
    let splits_per_head = (workers / N_KV_HEADS).max(1);
    let chunk_t = total_t.div_ceil(splits_per_head).max(1);

    let mut tasks = Vec::with_capacity(N_KV_HEADS * splits_per_head);
    for h in 0..N_KV_HEADS {
        let mut start = 0usize;
        while start < total_t {
            let end = (start + chunk_t).min(total_t);
            tasks.push((h, start, end));
            start = end;
        }
    }

    let n_tasks = tasks.len();
    let per_worker: Vec<Mutex<Vec<(usize, PartialAttentionState)>>> =
        (0..workers).map(|_| Mutex::new(Vec::new())).collect();

    pool.execute_scoped(workers, &|wid| {
        let batch = n_tasks.div_ceil(workers);
        let lo = wid * batch;
        let hi = (lo + batch).min(n_tasks);
        if lo >= hi {
            return;
        }
        let mut local = Vec::with_capacity(hi - lo);
        for &(h, t0, t1) in &tasks[lo..hi] {
            let q_slice = &q_all_heads[h * m_rows * HEAD_DIM..(h + 1) * m_rows * HEAD_DIM];
            // SAFETY: runtime check above confirmed avx2 + fma + f16c
            let st = unsafe {
                attention_kv_slice_avx2(store, h, q_slice, m_rows, scale, t0, t1)
            };
            local.push((h, st));
        }
        *per_worker[wid].lock().expect("worker slot") = local;
    });

    let mut merged = vec![PartialAttentionState::empty(m_rows); N_KV_HEADS];
    for slot in per_worker {
        let parts = slot.into_inner().expect("worker slot");
        for (h, part) in parts {
            merged[h] = merge_partial_attention(&merged[h], &part);
        }
    }
    merged
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma,f16c")]
unsafe fn attention_kv_slice_avx2(
    store: &TileKvLayerStore,
    kv_head: usize,
    q_group: &[f32],
    m_rows: usize,
    scale: f32,
    t_start: usize,
    t_end: usize,
) -> PartialAttentionState {
    let mut state = PartialAttentionState::empty(m_rows);
    let stride = store.format.bytes_per_head_vec();
    let k_buf = &store.k_heads[kv_head];
    let v_buf = &store.v_heads[kv_head];
    let bias = &store.k_bias.k_mean_per_kv_head[kv_head];

    let mut bias_dots = [0.0_f32; 32];
    debug_assert!(m_rows <= 32);
    for (r, slot) in bias_dots.iter_mut().enumerate().take(m_rows) {
        let qr = &q_group[r * HEAD_DIM..(r + 1) * HEAD_DIM];
        unsafe {
            *slot = hdot_256_avx2(qr.as_ptr(), bias.as_ptr());
        }
    }

    // Tile across 16 K tokens (16 KiB <= 32 KiB L1d) with zero per-tile heap allocations.
    const TILE: usize = 16;
    let mut k_tile = [[0.0_f32; HEAD_DIM]; TILE];
    let mut v_vec = [0.0_f32; HEAD_DIM];
    let mut logits = [[0.0_f32; TILE]; 32];
    let mut weights = [[0.0_f32; TILE]; 32];

    let mut t = t_start;
    while t < t_end {
        let n_tile = (t_end - t).min(TILE);
        for (dt, k_slot) in k_tile.iter_mut().enumerate().take(n_tile) {
            let off = (t + dt) * stride;
            unsafe {
                decode_vec_avx2(store.format, k_buf[off..off + stride].as_ptr(), k_slot.as_mut_ptr());
            }
        }

        // Read-sharing K*Q pass in 6-row groups (matches 6:1 GQA ratio cleanly in YMM registers)
        let mut r_base = 0usize;
        while r_base + 6 <= m_rows {
            for dt in 0..n_tile {
                let d6 = unsafe {
                    hdot6_256_avx2(
                        [
                            q_group[(r_base) * HEAD_DIM..].as_ptr(),
                            q_group[(r_base + 1) * HEAD_DIM..].as_ptr(),
                            q_group[(r_base + 2) * HEAD_DIM..].as_ptr(),
                            q_group[(r_base + 3) * HEAD_DIM..].as_ptr(),
                            q_group[(r_base + 4) * HEAD_DIM..].as_ptr(),
                            q_group[(r_base + 5) * HEAD_DIM..].as_ptr(),
                        ],
                        k_tile[dt].as_ptr(),
                    )
                };
                for (sub, &d_val) in d6.iter().enumerate() {
                    let r = r_base + sub;
                    logits[r][dt] = (d_val + bias_dots[r]) * scale;
                }
            }
            r_base += 6;
        }
        for r in r_base..m_rows {
            let qr = &q_group[r * HEAD_DIM..(r + 1) * HEAD_DIM];
            for dt in 0..n_tile {
                let d_val = unsafe { hdot_256_avx2(qr.as_ptr(), k_tile[dt].as_ptr()) };
                logits[r][dt] = (d_val + bias_dots[r]) * scale;
            }
        }

        // Online softmax weights for all rows + rescale existing out_num if max increased
        for r in 0..m_rows {
            let mut tile_max = f32::NEG_INFINITY;
            for &l_val in logits[r].iter().take(n_tile) {
                if l_val > tile_max {
                    tile_max = l_val;
                }
            }
            let m_prev = state.m_max[r];
            let m_new = m_prev.max(tile_max);
            let alpha = if state.l_sum[r] > 0.0 {
                (m_prev - m_new).exp()
            } else {
                0.0
            };
            if state.l_sum[r] > 0.0 && alpha != 1.0 {
                let dst = &mut state.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
                unsafe {
                    scale_vec_256_avx2(dst.as_mut_ptr(), alpha);
                }
            }
            let mut sum_w = alpha * state.l_sum[r];
            if n_tile == TILE {
                unsafe {
                    let s0 = fast_exp8_sum_avx2(logits[r].as_ptr(), m_new, weights[r].as_mut_ptr());
                    let s1 = fast_exp8_sum_avx2(logits[r].as_ptr().add(8), m_new, weights[r].as_mut_ptr().add(8));
                    sum_w += s0 + s1;
                }
            } else {
                for dt in 0..n_tile {
                    let w = (logits[r][dt] - m_new).exp();
                    weights[r][dt] = w;
                    sum_w += w;
                }
            }
            state.m_max[r] = m_new;
            state.l_sum[r] = sum_w;
        }

        // Batched 4-token V pass: decode 4 V vectors into 4 KiB L1, load/store each dst row ONCE per 4 tokens (4x less L1 traffic!)
        let mut dt_base = 0usize;
        let mut v4 = [[0.0_f32; HEAD_DIM]; 4];
        while dt_base + 4 <= n_tile {
            for (k, v_slot) in v4.iter_mut().enumerate() {
                let off = (t + dt_base + k) * stride;
                unsafe {
                    decode_vec_avx2(store.format, v_buf[off..off + stride].as_ptr(), v_slot.as_mut_ptr());
                }
            }
            for (r, w_row) in weights.iter().enumerate().take(m_rows) {
                let w4 = [
                    w_row[dt_base],
                    w_row[dt_base + 1],
                    w_row[dt_base + 2],
                    w_row[dt_base + 3],
                ];
                let dst = &mut state.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
                unsafe {
                    fma_v4_256_avx2(
                        dst.as_mut_ptr(),
                        [v4[0].as_ptr(), v4[1].as_ptr(), v4[2].as_ptr(), v4[3].as_ptr()],
                        w4,
                    );
                }
            }
            dt_base += 4;
        }
        for dt in dt_base..n_tile {
            let off = (t + dt) * stride;
            unsafe {
                decode_vec_avx2(store.format, v_buf[off..off + stride].as_ptr(), v_vec.as_mut_ptr());
            }
            for (r, w_row) in weights.iter().enumerate().take(m_rows) {
                let w = w_row[dt];
                if w > 0.0 {
                    let dst = &mut state.out_num[r * HEAD_DIM..(r + 1) * HEAD_DIM];
                    unsafe {
                        fma_vec_256_avx2(dst.as_mut_ptr(), v_vec.as_ptr(), w);
                    }
                }
            }
        }
        t += n_tile;
    }
    state
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn hdot6_256_avx2(q_ptrs: [*const f32; 6], k: *const f32) -> [f32; 6] {
    unsafe {
        let mut a0 = _mm256_setzero_ps();
        let mut a1 = _mm256_setzero_ps();
        let mut a2 = _mm256_setzero_ps();
        let mut a3 = _mm256_setzero_ps();
        let mut a4 = _mm256_setzero_ps();
        let mut a5 = _mm256_setzero_ps();
        for off in (0..HEAD_DIM).step_by(8) {
            let vk = _mm256_loadu_ps(k.add(off));
            a0 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[0].add(off)), vk, a0);
            a1 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[1].add(off)), vk, a1);
            a2 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[2].add(off)), vk, a2);
            a3 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[3].add(off)), vk, a3);
            a4 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[4].add(off)), vk, a4);
            a5 = _mm256_fmadd_ps(_mm256_loadu_ps(q_ptrs[5].add(off)), vk, a5);
        }
        [
            hsum_avx2(a0),
            hsum_avx2(a1),
            hsum_avx2(a2),
            hsum_avx2(a3),
            hsum_avx2(a4),
            hsum_avx2(a5),
        ]
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn hsum_avx2(s: __m256) -> f32 {
    let hi = _mm256_extractf128_ps(s, 1);
    let lo = _mm256_castps256_ps128(s);
    let v = _mm_add_ps(lo, hi);
    let v = _mm_hadd_ps(v, v);
    let v = _mm_hadd_ps(v, v);
    _mm_cvtss_f32(v)
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn hdot_256_avx2(a: *const f32, b: *const f32) -> f32 {
    unsafe {
        let mut acc0 = _mm256_setzero_ps();
        let mut acc1 = _mm256_setzero_ps();
        let mut acc2 = _mm256_setzero_ps();
        let mut acc3 = _mm256_setzero_ps();
        for blk in 0..8 {
            let off = blk * 32;
            acc0 = _mm256_fmadd_ps(_mm256_loadu_ps(a.add(off)), _mm256_loadu_ps(b.add(off)), acc0);
            acc1 = _mm256_fmadd_ps(_mm256_loadu_ps(a.add(off + 8)), _mm256_loadu_ps(b.add(off + 8)), acc1);
            acc2 = _mm256_fmadd_ps(_mm256_loadu_ps(a.add(off + 16)), _mm256_loadu_ps(b.add(off + 16)), acc2);
            acc3 = _mm256_fmadd_ps(_mm256_loadu_ps(a.add(off + 24)), _mm256_loadu_ps(b.add(off + 24)), acc3);
        }
        let s01 = _mm256_add_ps(acc0, acc1);
        let s23 = _mm256_add_ps(acc2, acc3);
        let s = _mm256_add_ps(s01, s23);
        let hi = _mm256_extractf128_ps(s, 1);
        let lo = _mm256_castps256_ps128(s);
        let v = _mm_add_ps(lo, hi);
        let v = _mm_hadd_ps(v, v);
        let v = _mm_hadd_ps(v, v);
        _mm_cvtss_f32(v)
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2")]
unsafe fn scale_vec_256_avx2(dst: *mut f32, alpha: f32) {
    unsafe {
        let va = _mm256_set1_ps(alpha);
        for off in (0..HEAD_DIM).step_by(8) {
            let v = _mm256_loadu_ps(dst.add(off));
            _mm256_storeu_ps(dst.add(off), _mm256_mul_ps(v, va));
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn fast_exp8_sum_avx2(logits: *const f32, m_new: f32, out_w: *mut f32) -> f32 {
    unsafe {
        let vm = _mm256_set1_ps(m_new);
        let vx = _mm256_sub_ps(_mm256_loadu_ps(logits), vm);
        let clamp_lo = _mm256_set1_ps(-87.33654);
        let x = _mm256_max_ps(vx, clamp_lo);
        let log2e = _mm256_set1_ps(std::f32::consts::LOG2_E);
        let ln2_hi = _mm256_set1_ps(f32::from_bits(0x3f31_8000));
        let ln2_lo = _mm256_set1_ps(-2.1219444e-4);

        let k_f = _mm256_round_ps::<0x08>(_mm256_mul_ps(x, log2e));
        let mut r = _mm256_fnmadd_ps(k_f, ln2_hi, x);
        r = _mm256_fnmadd_ps(k_f, ln2_lo, r);

        let c5 = _mm256_set1_ps(0.008333334);
        let c4 = _mm256_set1_ps(0.041666668);
        let c3 = _mm256_set1_ps(0.16666667);
        let c2 = _mm256_set1_ps(0.5);
        let c1 = _mm256_set1_ps(1.0);
        let mut p = _mm256_fmadd_ps(c5, r, c4);
        p = _mm256_fmadd_ps(p, r, c3);
        p = _mm256_fmadd_ps(p, r, c2);
        p = _mm256_fmadd_ps(p, r, c1);
        p = _mm256_fmadd_ps(p, r, c1);

        let k_i = _mm256_cvtps_epi32(k_f);
        let pow2_i = _mm256_slli_epi32(_mm256_add_epi32(k_i, _mm256_set1_epi32(127)), 23);
        let res = _mm256_mul_ps(p, _mm256_castsi256_ps(pow2_i));
        let zero_mask = _mm256_cmp_ps::<0x1e>(vx, clamp_lo);
        let res = _mm256_and_ps(res, zero_mask);
        _mm256_storeu_ps(out_w, res);
        hsum_avx2(res)
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn fma_v4_256_avx2(dst: *mut f32, srcs: [*const f32; 4], w: [f32; 4]) {
    unsafe {
        let w0 = _mm256_set1_ps(w[0]);
        let w1 = _mm256_set1_ps(w[1]);
        let w2 = _mm256_set1_ps(w[2]);
        let w3 = _mm256_set1_ps(w[3]);
        for off in (0..HEAD_DIM).step_by(8) {
            let mut vd = _mm256_loadu_ps(dst.add(off));
            vd = _mm256_fmadd_ps(_mm256_loadu_ps(srcs[0].add(off)), w0, vd);
            vd = _mm256_fmadd_ps(_mm256_loadu_ps(srcs[1].add(off)), w1, vd);
            vd = _mm256_fmadd_ps(_mm256_loadu_ps(srcs[2].add(off)), w2, vd);
            vd = _mm256_fmadd_ps(_mm256_loadu_ps(srcs[3].add(off)), w3, vd);
            _mm256_storeu_ps(dst.add(off), vd);
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,fma")]
unsafe fn fma_vec_256_avx2(dst: *mut f32, src: *const f32, w: f32) {
    unsafe {
        let vw = _mm256_set1_ps(w);
        for off in (0..HEAD_DIM).step_by(8) {
            let vd = _mm256_loadu_ps(dst.add(off));
            let vs = _mm256_loadu_ps(src.add(off));
            _mm256_storeu_ps(dst.add(off), _mm256_fmadd_ps(vs, vw, vd));
        }
    }
}

#[cfg(target_arch = "x86_64")]
#[target_feature(enable = "avx2,f16c")]
unsafe fn decode_vec_avx2(fmt: KvFormat, src: *const u8, dst: *mut f32) {
    unsafe {
        match fmt {
            KvFormat::Fp16 => {
                for off in (0..HEAD_DIM).step_by(8) {
                    let h8 = _mm_loadu_si128(src.add(off * 2) as *const __m128i);
                    let f8 = _mm256_cvtph_ps(h8);
                    _mm256_storeu_ps(dst.add(off), f8);
                }
            }
            KvFormat::Q8_0 => {
                for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                    let blk = src.add(b * 34);
                    let d_h = _mm_set1_epi16(std::ptr::read_unaligned(blk as *const i16));
                    let vd = _mm256_cvtph_ps(d_h);
                    for sub in (0..Q_BLOCK_SIZE).step_by(8) {
                        let raw8 = _mm_loadl_epi64(blk.add(2 + sub) as *const __m128i);
                        let i32_8 = _mm256_cvtepi8_epi32(raw8);
                        let f32_8 = _mm256_cvtepi32_ps(i32_8);
                        _mm256_storeu_ps(dst.add(b * Q_BLOCK_SIZE + sub), _mm256_mul_ps(f32_8, vd));
                    }
                }
            }
            KvFormat::Q4_0 => {
                let mask16 = _mm_set1_epi8(0x0f);
                let bias8 = _mm_set1_epi8(8);
                for b in 0..(HEAD_DIM / Q_BLOCK_SIZE) {
                    let blk = src.add(b * 18);
                    let d_h = _mm_set1_epi16(std::ptr::read_unaligned(blk as *const i16));
                    let vd = _mm256_cvtph_ps(d_h);
                    let p16 = _mm_loadu_si128(blk.add(2) as *const __m128i);
                    let lo16 = _mm_sub_epi8(_mm_and_si128(p16, mask16), bias8);
                    let hi16 = _mm_sub_epi8(_mm_and_si128(_mm_srli_epi16(p16, 4), mask16), bias8);
                    let l0 = _mm256_mul_ps(_mm256_cvtepi32_ps(_mm256_cvtepi8_epi32(lo16)), vd);
                    let l1 = _mm256_mul_ps(_mm256_cvtepi32_ps(_mm256_cvtepi8_epi32(_mm_srli_si128(lo16, 8))), vd);
                    let h0 = _mm256_mul_ps(_mm256_cvtepi32_ps(_mm256_cvtepi8_epi32(hi16)), vd);
                    let h1 = _mm256_mul_ps(_mm256_cvtepi32_ps(_mm256_cvtepi8_epi32(_mm_srli_si128(hi16, 8))), vd);
                    _mm256_storeu_ps(dst.add(b * Q_BLOCK_SIZE), l0);
                    _mm256_storeu_ps(dst.add(b * Q_BLOCK_SIZE + 8), l1);
                    _mm256_storeu_ps(dst.add(b * Q_BLOCK_SIZE + 16), h0);
                    _mm256_storeu_ps(dst.add(b * Q_BLOCK_SIZE + 24), h1);
                }
            }
        }
    }
}
