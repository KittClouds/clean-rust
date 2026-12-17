//! Transitions between charts of H^m given corresponding landmarks. Signature (-, +, ..., +).
//!
//! Exact part (any dimension, rational coordinates). Theorem used: for future unit points x_1..x_k and
//! y_1..y_k with equal Gram matrices, apply in turn the reflection in w_i = F(x_i) - y_i, where F is the product
//! of the earlier ones (skip w_i = 0). Then: <F x_i, y_j> = <x_i, x_j> = <y_i, y_j> for j < i, so w_i is
//! orthogonal to every earlier y_j and the reflection fixes them; F x_i and y_i have equal norm -1, so the
//! reflection carries one to the other; and w_i is spacelike (<w,w> = 2 cosh d - 2 > 0), so it preserves the
//! time orientation. Hence at most k reflections give a rational future-preserving isometry, with determinant
//! (-1)^(number used). No square roots, inverses or rank decisions.

use num_bigint::BigInt;
use num_rational::BigRational;
use num_traits::{One, Signed, Zero};
use thist_gf04::rng::Rng;

pub type Q = BigRational;
pub type Vector = Vec<Q>;

pub fn q(n: i64, d: i64) -> Q {
    BigRational::new(BigInt::from(n), BigInt::from(d))
}

pub fn mink(a: &[Q], b: &[Q]) -> Q {
    let mut s = -(&a[0] * &b[0]);
    for i in 1..a.len() {
        s += &a[i] * &b[i];
    }
    s
}

pub fn is_future_unit(x: &[Q]) -> bool {
    mink(x, x) == -Q::one() && x[0].is_positive()
}

/// Hyperboloid point of a rational Poincaré-ball point.
pub fn from_ball(p: &[Q]) -> Vector {
    let n: Q = p.iter().map(|c| c * c).fold(Q::zero(), |a, b| a + b);
    let d = Q::one() - &n;
    assert!(d.is_positive(), "outside the ball");
    let mut x = vec![(Q::one() + &n) / &d];
    x.extend(p.iter().map(|c| c * q(2, 1) / &d));
    x
}

pub fn random_point(m: usize, rng: &mut Rng) -> Vector {
    let p: Vec<Q> = (0..m).map(|_| q(rng.below(41) as i64 - 20, 25 * m as i64)).collect();
    from_ball(&p)
}

pub fn reflect(w: &[Q], x: &[Q]) -> Vector {
    let c = mink(x, w) * q(2, 1) / mink(w, w);
    x.iter().zip(w).map(|(x, w)| x - &c * w).collect()
}

/// A Lorentz isometry as the reflections that make it up, applied first to last.
#[derive(Clone, Debug, Default)]
pub struct Isometry {
    pub mirrors: Vec<Vector>,
}

impl Isometry {
    pub fn apply(&self, x: &[Q]) -> Vector {
        self.mirrors.iter().fold(x.to_vec(), |x, w| reflect(w, &x))
    }
    pub fn proper(&self) -> bool {
        self.mirrors.len() % 2 == 0
    }
    pub fn matrix(&self, dim: usize) -> Matrix {
        let mut out = Matrix::identity(dim);
        for j in 0..dim {
            let e: Vector = (0..dim).map(|i| if i == j { Q::one() } else { Q::zero() }).collect();
            for (i, v) in self.apply(&e).into_iter().enumerate() {
                out.0[i][j] = v;
            }
        }
        out
    }
    /// A random future-preserving isometry: by Cartan-Dieudonné, products of spacelike reflections give all.
    pub fn random(m: usize, count: usize, rng: &mut Rng) -> Isometry {
        let mut mirrors = Vec::new();
        while mirrors.len() < count {
            let mut w: Vector = (0..=m).map(|_| q(rng.below(13) as i64 - 6, 1 + rng.below(3) as i64)).collect();
            w[0] /= q(3, 1);
            if mink(&w, &w).is_positive() {
                mirrors.push(w);
            }
        }
        Isometry { mirrors }
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Matrix(pub Vec<Vec<Q>>);

impl Matrix {
    pub fn identity(n: usize) -> Matrix {
        Matrix((0..n).map(|i| (0..n).map(|j| if i == j { Q::one() } else { Q::zero() }).collect()).collect())
    }
    pub fn mul(&self, o: &Matrix) -> Matrix {
        let n = self.0.len();
        Matrix(
            (0..n)
                .map(|i| (0..n).map(|j| (0..n).fold(Q::zero(), |s, k| s + &self.0[i][k] * &o.0[k][j])).collect())
                .collect(),
        )
    }
    /// Inverse of a Lorentz isometry, J F^T J: exact and elimination-free.
    pub fn lorentz_inverse(&self) -> Matrix {
        let n = self.0.len();
        Matrix(
            (0..n)
                .map(|i| {
                    (0..n)
                        .map(|j| if (i == 0) != (j == 0) { -self.0[j][i].clone() } else { self.0[j][i].clone() })
                        .collect()
                })
                .collect(),
        )
    }
    pub fn apply(&self, x: &[Q]) -> Vector {
        self.0.iter().map(|row| row.iter().zip(x).fold(Q::zero(), |s, (a, b)| s + a * b)).collect()
    }
    pub fn determinant(&self) -> Q {
        let mut a = self.0.clone();
        let n = a.len();
        let mut det = Q::one();
        for c in 0..n {
            let Some(p) = (c..n).find(|&r| !a[r][c].is_zero()) else { return Q::zero() };
            if p != c {
                a.swap(p, c);
                det = -det;
            }
            det *= &a[c][c];
            for r in c + 1..n {
                let f = &a[r][c] / &a[c][c];
                for k in c..n {
                    let s = &f * &a[c][k];
                    a[r][k] -= s;
                }
            }
        }
        det
    }
    pub fn is_lorentz(&self) -> bool {
        let n = self.0.len();
        self.lorentz_inverse().mul(self) == Matrix::identity(n)
    }
    /// Bits of the largest numerator or denominator, a measure of exact-arithmetic growth.
    pub fn bits(&self) -> u64 {
        self.0.iter().flatten().map(|v| v.numer().bits().max(v.denom().bits())).max().unwrap_or(0)
    }
}

pub fn gram(x: &[Vector]) -> Vec<Vec<Q>> {
    x.iter().map(|a| x.iter().map(|b| mink(a, b)).collect()).collect()
}

/// Basis of the solutions of `rows * n = 0`.
pub fn nullspace(rows: &[Vector], dim: usize) -> Vec<Vector> {
    let mut a = rows.to_vec();
    let mut pivots: Vec<usize> = Vec::new();
    for c in 0..dim {
        let r = pivots.len();
        let Some(p) = (r..a.len()).find(|&i| !a[i][c].is_zero()) else { continue };
        a.swap(p, r);
        let lead = a[r][c].clone();
        for v in a[r].iter_mut() {
            *v /= &lead;
        }
        for i in 0..a.len() {
            if i != r && !a[i][c].is_zero() {
                let f = a[i][c].clone();
                for k in 0..dim {
                    let s = &f * &a[r][k];
                    a[i][k] -= s;
                }
            }
        }
        pivots.push(c);
    }
    (0..dim)
        .filter(|c| !pivots.contains(c))
        .map(|free| {
            let mut n = vec![Q::zero(); dim];
            n[free] = Q::one();
            for (r, &c) in pivots.iter().enumerate() {
                n[c] = -a[r][free].clone();
            }
            n
        })
        .collect()
}

pub fn rank(x: &[Vector], dim: usize) -> usize {
    dim - nullspace(x, dim).len()
}

#[derive(Debug, PartialEq, Eq)]
pub enum Refusal {
    Empty,
    Shape,
    NotOnHyperboloid,
    /// First pair of landmarks whose mutual distance differs.
    Incompatible(usize, usize),
}

pub struct Alignment {
    pub map: Isometry,
    /// Ambient rank of the landmarks.
    pub rank: usize,
    /// Dimension of the unresolved complement, `m + 1 - rank`: the freedom is the group O(q).
    pub unresolved: usize,
    /// A determinant +1 solution, if one exists.
    pub proper: Option<Isometry>,
}

/// Existence, rank, ambiguity and orientation of a transition carrying each `x_i` to `y_i`.
pub fn align(x: &[Vector], y: &[Vector]) -> Result<Alignment, Refusal> {
    if x.is_empty() {
        return Err(Refusal::Empty);
    }
    let dim = x[0].len();
    if x.len() != y.len() || x.iter().chain(y).any(|v| v.len() != dim) {
        return Err(Refusal::Shape);
    }
    if !x.iter().chain(y).all(|v| is_future_unit(v)) {
        return Err(Refusal::NotOnHyperboloid);
    }
    for i in 0..x.len() {
        for j in 0..i {
            if mink(&x[i], &x[j]) != mink(&y[i], &y[j]) {
                return Err(Refusal::Incompatible(j, i));
            }
        }
    }
    let mut map = Isometry::default();
    for (xi, yi) in x.iter().zip(y) {
        let w: Vector = map.apply(xi).iter().zip(yi).map(|(a, b)| a - b).collect();
        if w.iter().any(|v| !v.is_zero()) {
            map.mirrors.push(w);
        }
    }
    let rank = rank(x, dim);
    let proper = if map.proper() {
        Some(map.clone())
    } else {
        // A further reflection in a vector orthogonal to every target keeps the matches and flips orientation.
        let rows: Vec<Vector> = y
            .iter()
            .map(|v| v.iter().enumerate().map(|(i, c)| if i == 0 { -c.clone() } else { c.clone() }).collect())
            .collect();
        nullspace(&rows, dim).into_iter().next().map(|n| {
            let mut m = map.clone();
            m.mirrors.push(n);
            m
        })
    };
    Ok(Alignment { map, rank, unresolved: dim - rank, proper })
}

pub mod float {
    //! H^3 alignment in FP64, for noisy correspondences.
    use thist_gf04::rng::Rng;

    pub type V = [f64; 4];
    pub type M = [[f64; 4]; 4];

    pub fn gauss(rng: &mut Rng) -> f64 {
        (-2.0 * (1.0 - rng.f()).ln()).sqrt() * (std::f64::consts::TAU * rng.f()).cos()
    }
    pub fn unit3(rng: &mut Rng) -> [f64; 3] {
        loop {
            let v = [gauss(rng), gauss(rng), gauss(rng)];
            let n = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
            if n > 1e-9 {
                return [v[0] / n, v[1] / n, v[2] / n];
            }
        }
    }
    /// Exponential map at the origin.
    pub fn exp(v: [f64; 3]) -> V {
        let r = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
        let s = if r < 1e-300 { 1.0 } else { r.sinh() / r };
        [r.cosh(), s * v[0], s * v[1], s * v[2]]
    }
    pub fn log(x: &V) -> [f64; 3] {
        let n = (x[1] * x[1] + x[2] * x[2] + x[3] * x[3]).sqrt();
        let s = if n < 1e-300 { 1.0 } else { n.asinh() / n };
        [s * x[1], s * x[2], s * x[3]]
    }
    pub fn project(x: V) -> V {
        [(1.0 + x[1] * x[1] + x[2] * x[2] + x[3] * x[3]).sqrt(), x[1], x[2], x[3]]
    }
    pub fn mink(a: &V, b: &V) -> f64 {
        -a[0] * b[0] + a[1] * b[1] + a[2] * b[2] + a[3] * b[3]
    }
    pub fn dist(a: &V, b: &V) -> f64 {
        let d = [a[0] - b[0], a[1] - b[1], a[2] - b[2], a[3] - b[3]];
        2.0 * (mink(&d, &d).max(0.0).sqrt() * 0.5).asinh()
    }
    pub fn apply(f: &M, x: &V) -> V {
        std::array::from_fn(|i| (0..4).map(|k| f[i][k] * x[k]).sum())
    }
    pub fn mul(a: &M, b: &M) -> M {
        std::array::from_fn(|i| std::array::from_fn(|j| (0..4).map(|k| a[i][k] * b[k][j]).sum()))
    }
    pub fn identity() -> M {
        std::array::from_fn(|i| std::array::from_fn(|j| (i == j) as u8 as f64))
    }
    pub fn inverse(f: &M) -> M {
        std::array::from_fn(|i| std::array::from_fn(|j| if (i == 0) != (j == 0) { -f[j][i] } else { f[j][i] }))
    }
    /// The pure boost carrying the origin to `p`.
    pub fn boost(p: &V) -> M {
        std::array::from_fn(|i| {
            std::array::from_fn(|j| match (i, j) {
                (0, 0) => p[0],
                (0, j) => p[j],
                (i, 0) => p[i],
                (i, j) => (i == j) as u8 as f64 + p[i] * p[j] / (1.0 + p[0]),
            })
        })
    }
    pub fn rotation(r: &[[f64; 3]; 3]) -> M {
        let mut m = identity();
        for i in 0..3 {
            for j in 0..3 {
                m[i + 1][j + 1] = r[i][j];
            }
        }
        m
    }
    /// Rodrigues formula for the rotation by `|v|` about `v`.
    pub fn rotation_from(v: [f64; 3]) -> [[f64; 3]; 3] {
        let t = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
        if t < 1e-300 {
            return [[1.0, 0.0, 0.0], [0.0, 1.0, 0.0], [0.0, 0.0, 1.0]];
        }
        let k = [v[0] / t, v[1] / t, v[2] / t];
        let (s, c) = t.sin_cos();
        let cross = [[0.0, -k[2], k[1]], [k[2], 0.0, -k[0]], [-k[1], k[0], 0.0]];
        std::array::from_fn(|i| {
            std::array::from_fn(|j| c * (i == j) as u8 as f64 + s * cross[i][j] + (1.0 - c) * k[i] * k[j])
        })
    }
    /// max |F^T J F - J|.
    pub fn defect(f: &M) -> f64 {
        let col = |j: usize| -> V { std::array::from_fn(|i| f[i][j]) };
        let mut worst = 0.0f64;
        for a in 0..4 {
            for b in 0..4 {
                let want = if a != b { 0.0 } else if a == 0 { -1.0 } else { 1.0 };
                worst = worst.max((mink(&col(a), &col(b)) - want).abs());
            }
        }
        worst
    }

    /// Gaussian elimination with partial pivoting; `b` holds several right-hand sides by row.
    pub fn solve(mut a: Vec<Vec<f64>>, mut b: Vec<Vec<f64>>) -> Option<Vec<Vec<f64>>> {
        let n = a.len();
        for c in 0..n {
            let p = (c..n).max_by(|&i, &j| a[i][c].abs().total_cmp(&a[j][c].abs()))?;
            if a[p][c] == 0.0 {
                return None;
            }
            a.swap(c, p);
            b.swap(c, p);
            for r in 0..n {
                if r != c {
                    let f = a[r][c] / a[c][c];
                    for k in c..n {
                        a[r][k] -= f * a[c][k];
                    }
                    for k in 0..b[r].len() {
                        b[r][k] -= f * b[c][k];
                    }
                }
            }
        }
        for r in 0..n {
            for k in 0..b[r].len() {
                b[r][k] /= a[r][r];
            }
        }
        Some(b)
    }

    /// Unconstrained least squares F = Y X^+ (the deliberately naive baseline).
    pub fn naive(x: &[V], y: &[V]) -> Option<M> {
        // Solve (X X^T) F^T = X Y^T.
        let a = (0..4).map(|i| (0..4).map(|j| x.iter().map(|v| v[i] * v[j]).sum()).collect()).collect();
        let b = (0..4).map(|i| (0..4).map(|j| x.iter().zip(y).map(|(x, y)| x[i] * y[j]).sum()).collect()).collect();
        let t = solve(a, b)?;
        Some(std::array::from_fn(|i| std::array::from_fn(|j| t[j][i])))
    }

    /// Exact-data construction applied to noisy data: an isometry, but it trusts the landmarks in order.
    pub fn mirrors(x: &[V], y: &[V]) -> M {
        let mut f = identity();
        for (a, b) in x.iter().zip(y) {
            let u = apply(&f, a);
            let w: V = std::array::from_fn(|i| u[i] - b[i]);
            let n = mink(&w, &w);
            if n > 0.0 {
                let r: M = std::array::from_fn(|i| {
                    std::array::from_fn(|j| {
                        let jw = if j == 0 { -w[0] } else { w[j] };
                        (i == j) as u8 as f64 - 2.0 * w[i] * jw / n
                    })
                });
                f = mul(&r, &f);
            }
        }
        f
    }

    /// Repair of `mirrors`: always reflect the worst remaining landmark, and stop once every remaining
    /// difference is at the noise floor `tau`. Unused landmarks are not revisited.
    pub fn mirrors_pivoted(x: &[V], y: &[V], tau: f64) -> M {
        let mut f = identity();
        let mut used = vec![false; x.len()];
        for _ in 0..4 {
            let gap = |i: usize, f: &M| {
                let u = apply(f, &x[i]);
                let w: V = std::array::from_fn(|k| u[k] - y[i][k]);
                (mink(&w, &w), w)
            };
            let Some((i, (n, w))) = (0..x.len())
                .filter(|&i| !used[i])
                .map(|i| (i, gap(i, &f)))
                .max_by(|a, b| a.1 .0.total_cmp(&b.1 .0))
            else {
                break;
            };
            if n <= tau * tau {
                break;
            }
            used[i] = true;
            let r: M = std::array::from_fn(|i| {
                std::array::from_fn(|j| {
                    let jw = if j == 0 { -w[0] } else { w[j] };
                    (i == j) as u8 as f64 - 2.0 * w[i] * jw / n
                })
            });
            f = mul(&r, &f);
        }
        f
    }

    /// Proper rotation minimising sum |R a - b|^2 (Horn's quaternion method, Jacobi eigen-solver).
    pub fn horn(a: &[[f64; 3]], b: &[[f64; 3]]) -> [[f64; 3]; 3] {
        let mut s = [[0.0; 3]; 3];
        for (a, b) in a.iter().zip(b) {
            for i in 0..3 {
                for j in 0..3 {
                    s[i][j] += a[i] * b[j];
                }
            }
        }
        let mut n = [
            [s[0][0] + s[1][1] + s[2][2], s[1][2] - s[2][1], s[2][0] - s[0][2], s[0][1] - s[1][0]],
            [s[1][2] - s[2][1], s[0][0] - s[1][1] - s[2][2], s[0][1] + s[1][0], s[2][0] + s[0][2]],
            [s[2][0] - s[0][2], s[0][1] + s[1][0], -s[0][0] + s[1][1] - s[2][2], s[1][2] + s[2][1]],
            [s[0][1] - s[1][0], s[2][0] + s[0][2], s[1][2] + s[2][1], -s[0][0] - s[1][1] + s[2][2]],
        ];
        let mut v = identity();
        for _ in 0..60 {
            for p in 0..3 {
                for q in p + 1..4 {
                    if n[p][q] == 0.0 {
                        continue;
                    }
                    let theta = (n[q][q] - n[p][p]) / (2.0 * n[p][q]);
                    let t = theta.signum() / (theta.abs() + theta.hypot(1.0));
                    let c = 1.0 / t.hypot(1.0);
                    let sn = t * c;
                    for k in 0..4 {
                        let (x, y) = (n[k][p], n[k][q]);
                        n[k][p] = c * x - sn * y;
                        n[k][q] = sn * x + c * y;
                    }
                    for k in 0..4 {
                        let (x, y) = (n[p][k], n[q][k]);
                        n[p][k] = c * x - sn * y;
                        n[q][k] = sn * x + c * y;
                    }
                    for k in 0..4 {
                        let (x, y) = (v[k][p], v[k][q]);
                        v[k][p] = c * x - sn * y;
                        v[k][q] = sn * x + c * y;
                    }
                }
            }
        }
        let best = (0..4).max_by(|&i, &j| n[i][i].total_cmp(&n[j][j])).expect("four");
        let (w, x, y, z) = (v[0][best], v[1][best], v[2][best], v[3][best]);
        [
            [w * w + x * x - y * y - z * z, 2.0 * (x * y - w * z), 2.0 * (x * z + w * y)],
            [2.0 * (x * y + w * z), w * w - x * x + y * y - z * z, 2.0 * (y * z - w * x)],
            [2.0 * (x * z - w * y), 2.0 * (y * z + w * x), w * w - x * x - y * y + z * z],
        ]
    }

    pub fn centroid(x: &[V]) -> V {
        let s: V = std::array::from_fn(|i| x.iter().map(|v| v[i]).sum());
        let n = (-mink(&s, &s)).sqrt();
        std::array::from_fn(|i| s[i] / n)
    }

    /// Recentre both sides on a corresponding pair of points, align the rotation, place back.
    pub fn procrustes(x: &[V], y: &[V], cx: &V, cy: &V) -> M {
        let (bx, by) = (boost(cx), boost(cy));
        let (ix, iy) = (inverse(&bx), inverse(&by));
        let a: Vec<_> = x.iter().map(|v| log(&apply(&ix, v))).collect();
        let b: Vec<_> = y.iter().map(|v| log(&apply(&iy, v))).collect();
        mul(&by, &mul(&rotation(&horn(&a, &b)), &ix))
    }

    /// Levenberg-Marquardt on the six-dimensional group, minimising squared geodesic landmark error.
    pub fn refine(mut f: M, x: &[V], y: &[V], rounds: usize) -> M {
        let step = |f: &M, p: &[f64]| {
            mul(f, &mul(&boost(&exp([p[0], p[1], p[2]])), &rotation(&rotation_from([p[3], p[4], p[5]]))))
        };
        let residual = |f: &M| -> Vec<f64> {
            x.iter().zip(y).flat_map(|(x, y)| log(&apply(&inverse(&boost(y)), &apply(f, x)))).collect()
        };
        let cost = |r: &[f64]| r.iter().map(|v| v * v).sum::<f64>();
        let mut damp = 1e-6;
        for _ in 0..rounds {
            let r0 = residual(&f);
            let h = 1e-7;
            let jac: Vec<Vec<f64>> = (0..6)
                .map(|k| {
                    let mut p = [0.0; 6];
                    p[k] = h;
                    let plus = residual(&step(&f, &p));
                    p[k] = -h;
                    let minus = residual(&step(&f, &p));
                    plus.iter().zip(&minus).map(|(a, b)| (a - b) / (2.0 * h)).collect()
                })
                .collect();
            let trace: f64 = (0..6).map(|i| jac[i].iter().map(|v| v * v).sum::<f64>()).sum();
            let a = (0..6)
                .map(|i| {
                    (0..6)
                        .map(|j| {
                            let d = if i == j { damp * trace / 6.0 } else { 0.0 };
                            jac[i].iter().zip(&jac[j]).map(|(a, b)| a * b).sum::<f64>() + d
                        })
                        .collect()
                })
                .collect();
            let b = (0..6).map(|i| vec![-jac[i].iter().zip(&r0).map(|(a, b)| a * b).sum::<f64>()]).collect();
            let Some(delta) = solve(a, b) else { break };
            let p: Vec<f64> = delta.iter().map(|v| v[0]).collect();
            let next = step(&f, &p);
            if cost(&residual(&next)) <= cost(&r0) {
                f = next;
                damp *= 0.3;
            } else {
                damp *= 10.0;
            }
        }
        f
    }
}
