use abyss_reference::exact_dyadic_dot;
use bytemuck::try_cast_slice;
use hashbrown::HashSet;
use memchr::memchr;
use memmap2::{Mmap, MmapOptions};
use sha2::{Digest, Sha256};
use std::{cmp::Ordering, fs::File, path::Path};

pub const MAX_FILE_BYTES: u64 = 32 * 1024 * 1024;
pub const MAX_TOTAL_BYTES: u64 = 64 * 1024 * 1024;
pub const MAX_OBJECTS: usize = 16_384;
pub const MAX_DIMENSIONS: usize = 128;
pub const BLOCK: usize = 8;
pub const PAGE_BYTES: u64 = 4096;
const HEADER_BYTES: usize = 64;
const BITPLANE_BITS: usize = 13;

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Error {
    Io(String),
    InvalidHeader,
    LimitExceeded(&'static str),
    InvalidPayload,
    InvalidCoverage(&'static str),
    NonFiniteDecoder,
    DecoderOverflow,
}

impl std::fmt::Display for Error {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        write!(f, "{self:?}")
    }
}
impl std::error::Error for Error {}

#[derive(Debug)]
pub struct Population {
    map: Mmap,
    pub role: usize,
    pub family: usize,
    pub n: usize,
    pub d: usize,
    pub qn: usize,
    pub seed: u64,
    pub bytes: u64,
    source_hash: String,
}

impl Population {
    pub fn open(path: &Path) -> Result<Self, Error> {
        let meta = path.metadata().map_err(|e| Error::Io(e.to_string()))?;
        if meta.len() > MAX_FILE_BYTES {
            return Err(Error::LimitExceeded("fixture file bytes"));
        }
        if meta.len() < HEADER_BYTES as u64 {
            return Err(Error::InvalidPayload);
        }
        let file = File::open(path).map_err(|e| Error::Io(e.to_string()))?;
        // The fixtures are frozen, read-only inputs. The map is never mutated while live.
        let map = unsafe { MmapOptions::new().map(&file) }.map_err(|e| Error::Io(e.to_string()))?;
        let newline = memchr(b'\n', &map[..HEADER_BYTES]).ok_or(Error::InvalidHeader)?;
        let fields = std::str::from_utf8(&map[..newline])
            .map_err(|_| Error::InvalidHeader)?
            .split('|')
            .collect::<Vec<_>>();
        if fields.len() != 8 || fields[0] != "AG4" || fields[1] != "1" {
            return Err(Error::InvalidHeader);
        }
        let role = parse_tag(fields[2], 'R')?;
        let family = parse_tag(fields[3], 'F')?;
        let n = parse_tag(fields[4], 'N')?;
        let d = parse_tag(fields[5], 'D')?;
        let qn = parse_tag(fields[6], 'Q')?;
        let seed = parse_tag(fields[7], 'S')? as u64;
        if n == 0 || n > MAX_OBJECTS {
            return Err(Error::LimitExceeded("object count"));
        }
        if d == 0 || d > MAX_DIMENSIONS {
            return Err(Error::LimitExceeded("dimension count"));
        }
        if qn == 0 || qn > 8 || family > 6 || role > 3 {
            return Err(Error::LimitExceeded("fixture header"));
        }
        let values = n
            .checked_mul(d)
            .and_then(|v| v.checked_add(qn.checked_mul(d)?))
            .ok_or(Error::LimitExceeded("payload dimensions"))?;
        let expected = HEADER_BYTES
            .checked_add(values.checked_mul(4).ok_or(Error::InvalidPayload)?)
            .ok_or(Error::InvalidPayload)?;
        if expected != map.len() {
            return Err(Error::InvalidPayload);
        }
        if HEADER_BYTES % std::mem::align_of::<i32>() != 0 {
            return Err(Error::InvalidPayload);
        }
        let values: &[i32] =
            try_cast_slice(&map[HEADER_BYTES..]).map_err(|_| Error::InvalidPayload)?;
        if values.iter().any(|&value| !(-4095..=4095).contains(&value)) {
            return Err(Error::InvalidPayload);
        }
        let source_hash = format!("{:x}", Sha256::digest(&map[..]));
        Ok(Self {
            bytes: map.len() as u64,
            map,
            role,
            family,
            n,
            d,
            qn,
            seed,
            source_hash,
        })
    }

    fn values(&self) -> &[i32] {
        try_cast_slice(&self.map[HEADER_BYTES..]).expect("validated mmap payload")
    }
    pub fn candidate(&self, id: usize) -> &[i32] {
        let start = id * self.d;
        &self.values()[start..start + self.d]
    }
    pub fn query(&self, id: usize) -> &[i32] {
        let start = self.n * self.d + id * self.d;
        &self.values()[start..start + self.d]
    }
    pub fn generation(&self) -> String {
        format!("gf04-r{}-f{}-s{}", self.role, self.family, self.seed)
    }
    pub fn source_sha256(&self) -> &str {
        &self.source_hash
    }
}

fn parse_tag(value: &str, tag: char) -> Result<usize, Error> {
    value
        .strip_prefix(tag)
        .ok_or(Error::InvalidHeader)?
        .parse()
        .map_err(|_| Error::InvalidHeader)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Key {
    pub score: i128,
    pub id: u32,
}

pub fn key_cmp(left: Key, right: Key) -> Ordering {
    left.score
        .cmp(&right.score)
        .then_with(|| right.id.cmp(&left.id))
}

pub fn exact_scores(pop: &Population, query: &[i32]) -> Vec<Key> {
    let mut rows = Vec::with_capacity(pop.n);
    for id in 0..pop.n {
        let score = query
            .iter()
            .zip(pop.candidate(id))
            .map(|(&q, &x)| i128::from(q) * i128::from(x))
            .sum();
        rows.push(Key {
            score,
            id: id as u32,
        });
    }
    rows.sort_by(|a, b| key_cmp(*b, *a));
    rows
}

#[derive(Clone, Copy, Debug, Default)]
pub struct Certification {
    pub membership: bool,
    pub ordering: bool,
}

pub fn certify_intervals(lows: &[i128], highs: &[i128], k: usize) -> Certification {
    if lows.len() != highs.len() || k == 0 || k > lows.len() {
        return Certification::default();
    }
    let mut order = (0..lows.len()).collect::<Vec<_>>();
    order.sort_by(|&a, &b| {
        key_cmp(
            Key {
                score: lows[b],
                id: b as u32,
            },
            Key {
                score: lows[a],
                id: a as u32,
            },
        )
    });
    let threshold = Key {
        score: lows[order[k - 1]],
        id: order[k - 1] as u32,
    };
    let membership = order[k..].iter().all(|&id| {
        key_cmp(
            Key {
                score: highs[id],
                id: id as u32,
            },
            threshold,
        ) == Ordering::Less
    });
    let ordering = order[..k].windows(2).all(|pair| {
        key_cmp(
            Key {
                score: lows[pair[0]],
                id: pair[0] as u32,
            },
            Key {
                score: highs[pair[1]],
                id: pair[1] as u32,
            },
        ) == Ordering::Greater
    });
    Certification {
        membership,
        ordering,
    }
}

#[derive(Clone, Copy, Debug)]
pub enum Schedule {
    Fixed,
    QueryEnergy,
    Decision,
}

#[derive(Clone, Debug, Default)]
pub struct BlockRun {
    pub rounds: usize,
    pub exact_coordinates_acquired: u64,
    pub logical_source_bytes: u64,
    pub distinct_pages: usize,
    pub membership_round: Option<usize>,
    pub ordering_round: Option<usize>,
    pub certified_ids: Vec<u32>,
    pub certified_membership: bool,
    pub certified_ordering: bool,
}

#[derive(Debug)]
pub struct BlockIndex {
    generation: String,
    source_hash: String,
    n: usize,
    d: usize,
    blocks: usize,
    x_energy: Vec<u64>,
}

impl BlockIndex {
    pub fn build(pop: &Population) -> Self {
        let blocks = pop.d.div_ceil(BLOCK);
        let mut x_energy = vec![0_u64; pop.n * blocks];
        for id in 0..pop.n {
            for b in 0..blocks {
                let mut energy = 0_u64;
                for &value in &pop.candidate(id)[b * BLOCK..((b + 1) * BLOCK).min(pop.d)] {
                    let v = i64::from(value);
                    energy += (v * v) as u64;
                }
                x_energy[id * blocks + b] = energy;
            }
        }
        Self {
            generation: pop.generation(),
            source_hash: pop.source_sha256().to_owned(),
            n: pop.n,
            d: pop.d,
            blocks,
            x_energy,
        }
    }
    pub fn storage_bytes(&self) -> usize {
        self.x_energy.len() * std::mem::size_of::<u64>()
    }
    pub fn coordinate_scan(&self) -> u64 {
        (self.n * self.d) as u64
    }
    pub fn source_bytes_scanned(&self) -> u64 {
        (self.n * self.d * 4) as u64
    }
}

pub fn block_unseen_interval(
    index: &BlockIndex,
    pop: &Population,
    query: &[i32],
    id: usize,
) -> Result<(i128, i128), Error> {
    if index.generation != pop.generation()
        || index.source_hash != pop.source_sha256()
        || index.n != pop.n
        || index.d != pop.d
        || query.len() != pop.d
        || id >= pop.n
    {
        return Err(Error::InvalidCoverage(
            "block interval source/generation mismatch",
        ));
    }
    let mut radius = 0_i128;
    for b in 0..index.blocks {
        let mut q_energy = 0_u128;
        for &value in &query[b * BLOCK..((b + 1) * BLOCK).min(pop.d)] {
            let v = i128::from(value);
            q_energy += (v * v) as u128;
        }
        radius += ceil_sqrt(q_energy * u128::from(index.x_energy[id * index.blocks + b])) as i128;
    }
    Ok((-radius, radius))
}

pub fn run_blocks_with_index(
    pop: &Population,
    index: &BlockIndex,
    q: &[i32],
    k: usize,
    schedule: Schedule,
) -> Result<BlockRun, Error> {
    if index.generation != pop.generation()
        || index.source_hash != pop.source_sha256()
        || index.n != pop.n
        || index.d != pop.d
    {
        return Err(Error::InvalidCoverage(
            "block index generation/source mismatch",
        ));
    }
    let blocks = index.blocks;
    let mut q_energy = vec![0_u128; blocks];
    for b in 0..blocks {
        for j in b * BLOCK..((b + 1) * BLOCK).min(pop.d) {
            let x = i128::from(q[j]);
            q_energy[b] += (x * x) as u128;
        }
    }
    let mut sums = vec![0_i128; pop.n];
    let mut acquired = vec![false; blocks];
    let mut pages = HashSet::<u64>::new();
    let mut output = BlockRun::default();
    let max_rounds = blocks;
    for round in 1..=max_rounds {
        let mut lows = vec![0_i128; pop.n];
        let mut highs = vec![0_i128; pop.n];
        for id in 0..pop.n {
            let mut radius = 0_i128;
            for b in 0..blocks {
                if !acquired[b] {
                    radius += ceil_sqrt(q_energy[b] * u128::from(index.x_energy[id * blocks + b]))
                        as i128;
                }
            }
            lows[id] = sums[id] - radius;
            highs[id] = sums[id] + radius;
        }
        let certified = certify_intervals(&lows, &highs, k);
        if certified.membership && output.membership_round.is_none() {
            output.membership_round = Some(round - 1);
        }
        if certified.ordering && output.ordering_round.is_none() {
            output.ordering_round = Some(round - 1);
        }
        if certified.membership && certified.ordering {
            output.rounds = round - 1;
            output.certified_membership = true;
            output.certified_ordering = true;
            output.certified_ids = interval_order(&lows)
                .into_iter()
                .take(k)
                .map(|id| id as u32)
                .collect();
            output.distinct_pages = pages.len();
            return Ok(output);
        }
        let next = match schedule {
            Schedule::Fixed => (0..blocks).find(|&b| !acquired[b]).unwrap_or(0),
            Schedule::QueryEnergy => (0..blocks)
                .filter(|&b| !acquired[b])
                .max_by_key(|&b| (q_energy[b], ReverseIndex(b)))
                .unwrap_or(0),
            Schedule::Decision => (0..blocks)
                .filter(|&b| !acquired[b])
                .max_by_key(|&b| {
                    let max_r = (0..pop.n)
                        .map(|id| {
                            ceil_sqrt(q_energy[b] * u128::from(index.x_energy[id * blocks + b]))
                        })
                        .max()
                        .unwrap_or(0);
                    (max_r, ReverseIndex(b))
                })
                .unwrap_or(0),
        };
        let start = next * BLOCK;
        let end = (start + BLOCK).min(pop.d);
        for id in 0..pop.n {
            let row = pop.candidate(id);
            let mut block_sum = 0_i128;
            for j in start..end {
                block_sum += i128::from(q[j]) * i128::from(row[j]);
                let byte = (HEADER_BYTES + (id * pop.d + j) * 4) as u64;
                pages.insert(byte / PAGE_BYTES);
            }
            sums[id] += block_sum;
        }
        acquired[next] = true;
        output.rounds = round;
        output.exact_coordinates_acquired += (pop.n * (end - start)) as u64;
        output.logical_source_bytes += (pop.n * (end - start) * 4) as u64;
    }
    output.certified_membership = true;
    output.certified_ordering = true;
    output.membership_round.get_or_insert(output.rounds);
    output.ordering_round.get_or_insert(output.rounds);
    let mut exact_order = (0..pop.n).collect::<Vec<_>>();
    exact_order.sort_by(|&a, &b| {
        key_cmp(
            Key {
                score: sums[b],
                id: b as u32,
            },
            Key {
                score: sums[a],
                id: a as u32,
            },
        )
    });
    output.certified_ids = exact_order
        .into_iter()
        .take(k)
        .map(|id| id as u32)
        .collect();
    output.distinct_pages = pages.len();
    Ok(output)
}

fn interval_order(lows: &[i128]) -> Vec<usize> {
    let mut order = (0..lows.len()).collect::<Vec<_>>();
    order.sort_by(|&a, &b| {
        key_cmp(
            Key {
                score: lows[b],
                id: b as u32,
            },
            Key {
                score: lows[a],
                id: a as u32,
            },
        )
    });
    order
}

#[derive(Clone, Copy, Debug)]
struct ReverseIndex(usize);
impl PartialEq for ReverseIndex {
    fn eq(&self, other: &Self) -> bool {
        self.0 == other.0
    }
}
impl Eq for ReverseIndex {}
impl PartialOrd for ReverseIndex {
    fn partial_cmp(&self, other: &Self) -> Option<Ordering> {
        Some(self.cmp(other))
    }
}
impl Ord for ReverseIndex {
    fn cmp(&self, other: &Self) -> Ordering {
        other.0.cmp(&self.0)
    }
}

fn ceil_sqrt(n: u128) -> u128 {
    if n < 2 {
        return n;
    }
    let mut x = 1_u128 << ((128 - n.leading_zeros() as usize + 1) / 2);
    loop {
        let y = (x + n / x) / 2;
        if y >= x {
            break;
        }
        x = y;
    }
    if x < n / x || x * x < n {
        x + 1
    } else {
        x
    }
}

#[derive(Debug, Clone, Copy)]
pub struct IntInterval {
    pub low: i32,
    pub high: i32,
}

pub fn signed13_interval(raw: u16, acquired_bits: usize) -> IntInterval {
    if acquired_bits == 0 {
        return IntInterval {
            low: -4096,
            high: 4095,
        };
    }
    let shift = BITPLANE_BITS - acquired_bits;
    let prefix = raw >> shift;
    let low_code = prefix << shift;
    let high_code = low_code + ((1_u16 << shift) - 1);
    IntInterval {
        low: signed13(low_code),
        high: signed13(high_code),
    }
}

fn signed13(raw: u16) -> i32 {
    if raw & 0x1000 != 0 {
        i32::from(raw) - 8192
    } else {
        i32::from(raw)
    }
}

#[derive(Debug)]
pub struct BitplaneCodec {
    bytes: Vec<u8>,
    n: usize,
    d: usize,
}

impl BitplaneCodec {
    pub fn encode(pop: &Population) -> Self {
        let count = pop.n * pop.d;
        let mut bytes = vec![0_u8; (count * BITPLANE_BITS).div_ceil(8)];
        for plane in 0..BITPLANE_BITS {
            let shift = BITPLANE_BITS - 1 - plane;
            let base_bit = plane * count;
            for id in 0..pop.n {
                for j in 0..pop.d {
                    let index = id * pop.d + j;
                    let code = (pop.candidate(id)[j] as u16) & 0x1fff;
                    if (code >> shift) & 1 != 0 {
                        set_bit(&mut bytes, base_bit + index);
                    }
                }
            }
        }
        Self {
            bytes,
            n: pop.n,
            d: pop.d,
        }
    }

    pub fn storage_bytes(&self) -> usize {
        self.bytes.len()
    }
    pub fn bytes(&self) -> &[u8] {
        &self.bytes
    }
    fn raw_prefix(&self, index: usize, planes: usize) -> u16 {
        let count = self.n * self.d;
        let mut prefix = 0_u16;
        for plane in 0..planes {
            prefix = (prefix << 1) | u16::from(get_bit(&self.bytes, plane * count + index));
        }
        prefix << (BITPLANE_BITS - planes)
    }
    pub fn interval(&self, id: usize, dim: usize, planes: usize) -> IntInterval {
        if planes == 0 {
            return IntInterval {
                low: -4096,
                high: 4095,
            };
        }
        signed13_interval(self.raw_prefix(id * self.d + dim, planes), planes)
    }
    pub fn score_interval(&self, query: &[i32], id: usize, planes: usize) -> (i128, i128) {
        let mut low = 0_i128;
        let mut high = 0_i128;
        for (j, &q) in query.iter().enumerate() {
            let interval = self.interval(id, j, planes);
            if q >= 0 {
                low += i128::from(q) * i128::from(interval.low);
                high += i128::from(q) * i128::from(interval.high);
            } else {
                low += i128::from(q) * i128::from(interval.high);
                high += i128::from(q) * i128::from(interval.low);
            }
        }
        (low, high)
    }
    pub fn exact_score(&self, query: &[i32], id: usize) -> i128 {
        (0..self.d)
            .map(|j| {
                i128::from(query[j])
                    * i128::from(signed13(self.raw_prefix(id * self.d + j, BITPLANE_BITS)))
            })
            .sum()
    }
}

fn set_bit(bytes: &mut [u8], index: usize) {
    bytes[index / 8] |= 1 << (7 - index % 8);
}
fn get_bit(bytes: &[u8], index: usize) -> u8 {
    (bytes[index / 8] >> (7 - index % 8)) & 1
}

#[derive(Clone, Debug)]
pub struct CoverageReceipt {
    pub generation: String,
    pub source_hash: String,
    pub ranges: Vec<(u32, u32)>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct BoundScope {
    pub generation: String,
    pub source_hash: String,
    pub units: String,
    pub contract: String,
}

pub fn intersect_bounds(
    left_scope: &BoundScope,
    left: (i128, i128),
    right_scope: &BoundScope,
    right: (i128, i128),
) -> Result<(i128, i128), Error> {
    if left_scope != right_scope {
        return Err(Error::InvalidCoverage("incompatible certificate scope"));
    }
    if left.0 > left.1 || right.0 > right.1 {
        return Err(Error::InvalidCoverage("invalid interval"));
    }
    let result = (left.0.max(right.0), left.1.min(right.1));
    if result.0 > result.1 {
        return Err(Error::InvalidCoverage(
            "disjoint valid-certificate intervals",
        ));
    }
    Ok(result)
}

impl CoverageReceipt {
    pub fn verify(&self, pop: &Population, expected_hash: &str) -> Result<(), Error> {
        if self.generation != pop.generation() {
            return Err(Error::InvalidCoverage("stale generation"));
        }
        if self.source_hash != expected_hash {
            return Err(Error::InvalidCoverage("source hash mismatch"));
        }
        let mut seen = HashSet::with_capacity(pop.n);
        for &(start, end) in &self.ranges {
            if start >= end || end > pop.n as u32 {
                return Err(Error::InvalidCoverage("range outside population"));
            }
            for id in start..end {
                if !seen.insert(id) {
                    return Err(Error::InvalidCoverage("overlapping coverage"));
                }
            }
        }
        if seen.len() != pop.n {
            return Err(Error::InvalidCoverage("incomplete population coverage"));
        }
        Ok(())
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct DecoderReceipt {
    pub low: f64,
    pub high: f64,
    pub exact_inside: bool,
    pub width: f64,
}

pub fn decoder_interval(
    q: &[f64],
    x: &[f64],
    basis: &[f64],
    rows: usize,
    cols: usize,
    coeff: &[f64],
) -> Result<DecoderReceipt, Error> {
    if rows != q.len() || rows != x.len() || basis.len() != rows * cols || coeff.len() != cols {
        return Err(Error::InvalidPayload);
    }
    if q.iter()
        .chain(x)
        .chain(basis)
        .chain(coeff)
        .any(|v| !v.is_finite())
    {
        return Err(Error::NonFiniteDecoder);
    }
    let (mut total_low, mut total_high) = (0.0_f64, 0.0_f64);
    for row in 0..rows {
        let (mut decoded_low, mut decoded_high) = (0.0_f64, 0.0_f64);
        for col in 0..cols {
            let product = basis[row * cols + col] * coeff[col];
            if !product.is_finite() {
                return Err(Error::DecoderOverflow);
            }
            decoded_low = down(decoded_low + down(product));
            decoded_high = up(decoded_high + up(product));
            if !decoded_low.is_finite() || !decoded_high.is_finite() {
                return Err(Error::DecoderOverflow);
            }
        }
        let residual_low = down(x[row] - decoded_high);
        let residual_high = up(x[row] - decoded_low);
        let (decoded_score_low, decoded_score_high) =
            multiply_interval(q[row], decoded_low, decoded_high)?;
        let (residual_score_low, residual_score_high) =
            multiply_interval(q[row], residual_low, residual_high)?;
        total_low = down(down(total_low + decoded_score_low) + residual_score_low);
        total_high = up(up(total_high + decoded_score_high) + residual_score_high);
        if !total_low.is_finite() || !total_high.is_finite() {
            return Err(Error::DecoderOverflow);
        }
    }
    let exact = exact_dyadic_dot(q, x).map_err(|_| Error::InvalidPayload)?;
    let low = exact_dyadic_dot(&[total_low], &[1.0]).map_err(|_| Error::InvalidPayload)?;
    let high = exact_dyadic_dot(&[total_high], &[1.0]).map_err(|_| Error::InvalidPayload)?;
    let exact_inside = low <= exact && exact <= high;
    Ok(DecoderReceipt {
        low: total_low,
        high: total_high,
        exact_inside,
        width: total_high - total_low,
    })
}

fn multiply_interval(scalar: f64, low: f64, high: f64) -> Result<(f64, f64), Error> {
    let (a, b) = if scalar >= 0.0 {
        (scalar * low, scalar * high)
    } else {
        (scalar * high, scalar * low)
    };
    if !a.is_finite() || !b.is_finite() {
        return Err(Error::DecoderOverflow);
    }
    Ok((down(a), up(b)))
}
fn up(value: f64) -> f64 {
    if value.is_nan() || value == f64::INFINITY {
        return value;
    }
    if value == 0.0 {
        return f64::from_bits(1);
    }
    let bits = value.to_bits();
    f64::from_bits(if value > 0.0 { bits + 1 } else { bits - 1 })
}
fn down(value: f64) -> f64 {
    if value.is_nan() || value == f64::NEG_INFINITY {
        return value;
    }
    if value == 0.0 {
        return -f64::from_bits(1);
    }
    let bits = value.to_bits();
    f64::from_bits(if value > 0.0 { bits - 1 } else { bits + 1 })
}

pub fn differential_storage_bytes(n: usize, d: usize, group: usize) -> (u64, u64, u64) {
    let raw = (n * d * 4) as u64;
    let centers = n.div_ceil(group) * d * 4;
    let residuals = n * d * 2;
    let pairs = n.saturating_mul(n.saturating_sub(1)) / 2 * 8;
    (raw, (centers + residuals) as u64, pairs as u64)
}

pub fn shared_center_scores(pop: &Population, query: &[i32], group: usize) -> (Vec<Key>, u64, u64) {
    let mut scores = Vec::with_capacity(pop.n);
    for start in (0..pop.n).step_by(group) {
        let center = pop.candidate(start);
        let center_score: i128 = query
            .iter()
            .zip(center)
            .map(|(&q, &x)| i128::from(q) * i128::from(x))
            .sum();
        let end = (start + group).min(pop.n);
        for id in start..end {
            let residual_score: i128 = query
                .iter()
                .zip(pop.candidate(id).iter().zip(center))
                .map(|(&q, (&x, &c))| i128::from(q) * (i128::from(x) - i128::from(c)))
                .sum();
            scores.push(Key {
                score: center_score + residual_score,
                id: id as u32,
            });
        }
    }
    scores.sort_by(|a, b| key_cmp(*b, *a));
    let bytes = differential_storage_bytes(pop.n, pop.d, group);
    (scores, bytes.1, bytes.2)
}

#[derive(Debug)]
pub struct DifferentialIndex {
    generation: String,
    source_hash: String,
    group: usize,
    n: usize,
    d: usize,
    centers: Vec<i32>,
    residuals: Vec<i16>,
    residual_abs_sum: u64,
    residual_abs_max: u16,
}

impl DifferentialIndex {
    pub fn build(pop: &Population, group: usize) -> Result<Self, Error> {
        if group == 0 {
            return Err(Error::InvalidPayload);
        }
        let groups = pop.n.div_ceil(group);
        let mut centers = Vec::with_capacity(groups * pop.d);
        let mut residuals = Vec::with_capacity(pop.n * pop.d);
        let mut residual_abs_sum = 0_u64;
        let mut residual_abs_max = 0_u16;
        for start in (0..pop.n).step_by(group) {
            let center = pop.candidate(start);
            centers.extend_from_slice(center);
            for id in start..(start + group).min(pop.n) {
                for (&x, &c) in pop.candidate(id).iter().zip(center) {
                    let residual = i16::try_from(x - c)
                        .map_err(|_| Error::LimitExceeded("i16 residual codec"))?;
                    residual_abs_sum += u64::from(residual.unsigned_abs());
                    residual_abs_max = residual_abs_max.max(residual.unsigned_abs());
                    residuals.push(residual);
                }
            }
        }
        Ok(Self {
            generation: pop.generation(),
            source_hash: pop.source_sha256().to_owned(),
            group,
            n: pop.n,
            d: pop.d,
            centers,
            residuals,
            residual_abs_sum,
            residual_abs_max,
        })
    }
    pub fn storage_bytes(&self) -> usize {
        self.centers.len() * std::mem::size_of::<i32>()
            + self.residuals.len() * std::mem::size_of::<i16>()
    }
    pub fn mean_abs_residual(&self) -> f64 {
        self.residual_abs_sum as f64 / self.residuals.len().max(1) as f64
    }
    pub fn max_abs_residual(&self) -> u16 {
        self.residual_abs_max
    }
    pub fn score(&self, pop: &Population, query: &[i32]) -> Result<Vec<Key>, Error> {
        if self.generation != pop.generation()
            || self.source_hash != pop.source_sha256()
            || self.n != pop.n
            || self.d != pop.d
            || query.len() != self.d
        {
            return Err(Error::InvalidCoverage(
                "differential generation/source mismatch",
            ));
        }
        let mut output = Vec::with_capacity(self.n);
        let groups = self.n.div_ceil(self.group);
        for group_id in 0..groups {
            let center = &self.centers[group_id * self.d..(group_id + 1) * self.d];
            let center_score: i128 = query
                .iter()
                .zip(center)
                .map(|(&q, &x)| i128::from(q) * i128::from(x))
                .sum();
            let start = group_id * self.group;
            for id in start..(start + self.group).min(self.n) {
                let offset = id * self.d;
                let residual_score: i128 = query
                    .iter()
                    .zip(&self.residuals[offset..offset + self.d])
                    .map(|(&q, &r)| i128::from(q) * i128::from(r))
                    .sum();
                output.push(Key {
                    score: center_score + residual_score,
                    id: id as u32,
                });
            }
        }
        output.sort_by(|a, b| key_cmp(*b, *a));
        Ok(output)
    }
}

#[derive(Clone, Debug)]
pub struct BoxRecord {
    pub start: usize,
    pub end: usize,
    pub low: Vec<i32>,
    pub high: Vec<i32>,
}

pub fn build_boxes(pop: &Population, block_objects: usize) -> Vec<BoxRecord> {
    (0..pop.n)
        .step_by(block_objects)
        .map(|start| {
            let end = (start + block_objects).min(pop.n);
            let mut low = vec![i32::MAX; pop.d];
            let mut high = vec![i32::MIN; pop.d];
            for id in start..end {
                for (j, &x) in pop.candidate(id).iter().enumerate() {
                    low[j] = low[j].min(x);
                    high[j] = high[j].max(x);
                }
            }
            BoxRecord {
                start,
                end,
                low,
                high,
            }
        })
        .collect()
}

pub fn box_score_bound(query: &[i32], record: &BoxRecord) -> (i128, i128) {
    let mut low = 0_i128;
    let mut high = 0_i128;
    for j in 0..query.len() {
        if query[j] >= 0 {
            low += i128::from(query[j]) * i128::from(record.low[j]);
            high += i128::from(query[j]) * i128::from(record.high[j]);
        } else {
            low += i128::from(query[j]) * i128::from(record.high[j]);
            high += i128::from(query[j]) * i128::from(record.low[j]);
        }
    }
    (low, high)
}

pub fn certified_box_topk(
    pop: &Population,
    query: &[i32],
    k: usize,
    coverage: &CoverageReceipt,
    expected_hash: &str,
    block_objects: usize,
) -> Result<(Vec<Key>, usize, usize), Error> {
    coverage.verify(pop, expected_hash)?;
    let boxes = build_boxes(pop, block_objects);
    let bounds = boxes
        .iter()
        .map(|b| box_score_bound(query, b))
        .collect::<Vec<_>>();
    let mut refined = vec![false; boxes.len()];
    let mut exact = Vec::<Key>::new();
    loop {
        let next = (0..boxes.len()).filter(|&i| !refined[i]).max_by(|&a, &b| {
            key_cmp(
                Key {
                    score: bounds[a].1,
                    id: boxes[a].start as u32,
                },
                Key {
                    score: bounds[b].1,
                    id: boxes[b].start as u32,
                },
            )
        });
        let Some(index) = next else {
            exact.sort_by(|a, b| key_cmp(*b, *a));
            exact.truncate(k);
            return Ok((exact, boxes.len(), 0));
        };
        if exact.len() >= k {
            exact.sort_by(|a, b| key_cmp(*b, *a));
            let threshold = exact[k - 1];
            let remaining = (0..boxes.len()).filter(|&i| !refined[i]);
            if remaining.clone().all(|i| {
                key_cmp(
                    Key {
                        score: bounds[i].1,
                        id: boxes[i].start as u32,
                    },
                    threshold,
                ) == Ordering::Less
            }) {
                exact.truncate(k);
                let eliminated = boxes.len() - refined.iter().filter(|&&v| v).count();
                return Ok((exact, refined.iter().filter(|&&v| v).count(), eliminated));
            }
        }
        refined[index] = true;
        for id in boxes[index].start..boxes[index].end {
            let score = query
                .iter()
                .zip(pop.candidate(id))
                .map(|(&q, &x)| i128::from(q) * i128::from(x))
                .sum();
            exact.push(Key {
                score,
                id: id as u32,
            });
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum Decision {
    Certified(Vec<Key>),
    ExactFallback(Vec<Key>),
    Unresolved,
}

pub fn resolve_with_fallback(
    pop: &Population,
    query: &[i32],
    k: usize,
    byte_budget: u64,
    fallback_allowed: bool,
) -> Decision {
    let required = (pop.n * pop.d * 4) as u64;
    if !fallback_allowed || required > byte_budget {
        return Decision::Unresolved;
    }
    Decision::ExactFallback(exact_scores(pop, query).into_iter().take(k).collect())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn signed_bitplane_intervals_enclose_signed_domain() {
        for value in -4096..=4095 {
            let raw = (value as u16) & 0x1fff;
            for bits in 0..=13 {
                let interval = signed13_interval(raw, bits);
                assert!(
                    interval.low <= value && value <= interval.high,
                    "{value} at {bits}"
                );
            }
        }
    }

    #[test]
    fn decoder_bounds_do_not_assume_orthogonality() {
        let receipt = decoder_interval(&[1.0], &[1.0], &[0.5], 1, 1, &[0.5]).unwrap();
        assert!(receipt.exact_inside);
        assert!(receipt.low <= 1.0 && receipt.high >= 1.0);
        let nonorth =
            decoder_interval(&[3.0, 4.0], &[1.0, -2.5], &[0.5, -1.25], 2, 1, &[2.0]).unwrap();
        assert!(nonorth.exact_inside);
        assert!(nonorth.low <= -7.0 && nonorth.high >= -7.0);
        assert_eq!(
            decoder_interval(&[f64::NAN], &[1.0], &[1.0], 1, 1, &[1.0]),
            Err(Error::NonFiniteDecoder)
        );
        assert_eq!(
            decoder_interval(&[f64::MAX], &[1.0], &[2.0], 1, 1, &[2.0]),
            Err(Error::DecoderOverflow)
        );
        let subnormal =
            decoder_interval(&[f64::from_bits(1)], &[1.0], &[1.0], 1, 1, &[1.0]).unwrap();
        assert!(subnormal.exact_inside);
        let cancellation = decoder_interval(
            &[1.0, 1.0, 1.0],
            &[1.0e16, 1.0, -1.0e16],
            &[0.0, 0.0, 0.0],
            3,
            1,
            &[1.0],
        )
        .unwrap();
        assert!(cancellation.exact_inside && cancellation.low <= 1.0 && cancellation.high >= 1.0);
    }

    #[test]
    fn score_key_is_deterministic_under_exact_ties() {
        assert_eq!(
            key_cmp(Key { score: 5, id: 2 }, Key { score: 5, id: 3 }),
            Ordering::Greater
        );
        let c = certify_intervals(&[5, 5, 0], &[5, 5, 0], 2);
        assert!(c.membership && c.ordering);
    }

    #[test]
    fn interval_intersection_requires_compatible_generation_source_units_and_contract() {
        let scope = BoundScope {
            generation: "g1".into(),
            source_hash: "h1".into(),
            units: "Q2^-24 integer".into(),
            contract: "mathematical score".into(),
        };
        assert_eq!(
            intersect_bounds(&scope, (0, 8), &scope, (3, 9)).unwrap(),
            (3, 8)
        );
        let mut stale = scope.clone();
        stale.generation = "g2".into();
        assert_eq!(
            intersect_bounds(&scope, (0, 8), &stale, (3, 9)),
            Err(Error::InvalidCoverage("incompatible certificate scope"))
        );
        assert_eq!(
            intersect_bounds(&scope, (0, 2), &scope, (3, 9)),
            Err(Error::InvalidCoverage(
                "disjoint valid-certificate intervals"
            ))
        );
    }

    #[test]
    fn coverage_rejects_missing_overlap_stale_and_wrong_source() {
        use std::{
            fs,
            io::Write,
            time::{SystemTime, UNIX_EPOCH},
        };
        let path = std::env::temp_dir().join(format!(
            "gf04-cover-{}.abg4",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let mut file = fs::File::create(&path).unwrap();
        let header = b"AG4|1|R0|F0|N3|D1|Q1|S1\n";
        file.write_all(header).unwrap();
        file.write_all(&vec![b' '; HEADER_BYTES - header.len()])
            .unwrap();
        for value in [1_i32, 2, 3, 4] {
            file.write_all(&value.to_le_bytes()).unwrap();
        }
        drop(file);
        let pop = Population::open(&path).unwrap();
        let source = "abc123";
        let valid = CoverageReceipt {
            generation: pop.generation(),
            source_hash: source.into(),
            ranges: vec![(0, 1), (1, 3)],
        };
        assert!(valid.verify(&pop, source).is_ok());
        let index = BlockIndex::build(&pop);
        let second_path = path.with_file_name(format!(
            "gf04-cover-second-{}.abg4",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let mut second_file = fs::File::create(&second_path).unwrap();
        let second_header = b"AG4|1|R0|F0|N3|D1|Q1|S2\n";
        second_file.write_all(second_header).unwrap();
        second_file
            .write_all(&vec![b' '; HEADER_BYTES - second_header.len()])
            .unwrap();
        for value in [1_i32, 2, 3, 4] {
            second_file.write_all(&value.to_le_bytes()).unwrap();
        }
        drop(second_file);
        let second = Population::open(&second_path).unwrap();
        assert!(matches!(
            run_blocks_with_index(&second, &index, &[1], 1, Schedule::Fixed),
            Err(Error::InvalidCoverage(
                "block index generation/source mismatch"
            ))
        ));
        drop(second);
        fs::remove_file(second_path).unwrap();
        let mut bad = valid.clone();
        bad.ranges = vec![(0, 1), (2, 3)];
        assert_eq!(
            bad.verify(&pop, source),
            Err(Error::InvalidCoverage("incomplete population coverage"))
        );
        bad.ranges = vec![(0, 2), (1, 3)];
        assert_eq!(
            bad.verify(&pop, source),
            Err(Error::InvalidCoverage("overlapping coverage"))
        );
        bad.ranges = vec![(0, 3)];
        bad.generation.push_str("-stale");
        assert_eq!(
            bad.verify(&pop, source),
            Err(Error::InvalidCoverage("stale generation"))
        );
        let mut wrong_source = valid;
        wrong_source.source_hash.push('x');
        assert_eq!(
            wrong_source.verify(&pop, source),
            Err(Error::InvalidCoverage("source hash mismatch"))
        );
        drop(pop);
        fs::remove_file(path).unwrap();
    }

    #[test]
    fn fixture_reader_refuses_malformed_payloads_and_overscale_headers() {
        use std::{
            fs,
            time::{SystemTime, UNIX_EPOCH},
        };
        let dir = std::env::temp_dir().join(format!(
            "gf04-loader-{}",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        fs::create_dir_all(&dir).unwrap();
        let good_header = b"AG4|1|R0|F0|N1|D1|Q1|S1\n";
        let mut truncated = vec![b' '; HEADER_BYTES];
        truncated[0] = b'X';
        let bad_header_path = dir.join("header.abg4");
        fs::write(&bad_header_path, truncated).unwrap();
        assert_eq!(
            Population::open(&bad_header_path).unwrap_err(),
            Error::InvalidHeader
        );

        let bad_len_path = dir.join("length.abg4");
        let mut bad_len = vec![b' '; HEADER_BYTES];
        bad_len[..good_header.len()].copy_from_slice(good_header);
        bad_len.extend_from_slice(&1_i32.to_le_bytes());
        fs::write(&bad_len_path, bad_len).unwrap();
        assert_eq!(
            Population::open(&bad_len_path).unwrap_err(),
            Error::InvalidPayload
        );

        let bad_range_path = dir.join("range.abg4");
        let mut bad_range = vec![b' '; HEADER_BYTES];
        bad_range[..good_header.len()].copy_from_slice(good_header);
        bad_range.extend_from_slice(&4096_i32.to_le_bytes());
        bad_range.extend_from_slice(&1_i32.to_le_bytes());
        fs::write(&bad_range_path, bad_range).unwrap();
        assert_eq!(
            Population::open(&bad_range_path).unwrap_err(),
            Error::InvalidPayload
        );

        let too_large_path = dir.join("scale.abg4");
        let too_large = b"AG4|1|R0|F0|N16385|D1|Q1|S1\n";
        let mut oversized = vec![b' '; HEADER_BYTES];
        oversized[..too_large.len()].copy_from_slice(too_large);
        fs::write(&too_large_path, oversized).unwrap();
        assert_eq!(
            Population::open(&too_large_path).unwrap_err(),
            Error::LimitExceeded("object count")
        );
        fs::remove_file(bad_header_path).unwrap();
        fs::remove_file(bad_len_path).unwrap();
        fs::remove_file(bad_range_path).unwrap();
        fs::remove_file(too_large_path).unwrap();
        fs::remove_dir(dir).unwrap();
    }

    #[test]
    fn differential_storage_is_linear_not_quadratic() {
        let (_, factored, pairs) = differential_storage_bytes(16384, 64, 8);
        assert!(factored < pairs);
        assert_eq!(factored, (2048 * 64 * 4 + 16384 * 64 * 2) as u64);
    }

    #[test]
    fn fallback_budget_fails_closed_without_authority() {
        // The explicit state transition is tested using an in-memory one-row fixture.
        use std::{
            fs,
            io::Write,
            time::{SystemTime, UNIX_EPOCH},
        };
        let path = std::env::temp_dir().join(format!(
            "gf04-fallback-{}.abg4",
            SystemTime::now()
                .duration_since(UNIX_EPOCH)
                .unwrap()
                .as_nanos()
        ));
        let mut file = fs::File::create(&path).unwrap();
        let header = b"AG4|1|R0|F0|N1|D1|Q1|S1\n";
        file.write_all(header).unwrap();
        file.write_all(&vec![b' '; HEADER_BYTES - header.len()])
            .unwrap();
        for value in [2_i32, 3] {
            file.write_all(&value.to_le_bytes()).unwrap();
        }
        drop(file);
        let pop = Population::open(&path).unwrap();
        assert_eq!(
            resolve_with_fallback(&pop, &[3], 1, 4, false),
            Decision::Unresolved
        );
        assert_eq!(
            resolve_with_fallback(&pop, &[3], 1, 4, true),
            Decision::ExactFallback(vec![Key { score: 6, id: 0 }])
        );
        assert_eq!(
            resolve_with_fallback(&pop, &[3], 1, 0, true),
            Decision::Unresolved
        );
        drop(pop);
        fs::remove_file(path).unwrap();
    }
}
