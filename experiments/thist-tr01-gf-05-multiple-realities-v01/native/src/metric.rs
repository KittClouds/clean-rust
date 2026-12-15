//! Observation contracts across membership factors. A number is called a metric only under a fixed, complete
//! factor contract; everything else is a bound, a score or a refusal.

/// A point of H^2 on the unit hyperboloid.
pub type Point = [f64; 3];

pub fn point(radius: f64, angle: f64) -> Point {
    [radius.cosh(), radius.sinh() * angle.cos(), radius.sinh() * angle.sin()]
}

pub fn origin() -> Point {
    [1.0, 0.0, 0.0]
}

/// Half-chord form of the geodesic distance, stable for nearby points.
pub fn dist(a: &Point, b: &Point) -> f64 {
    let d = [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
    let chord = (-d[0] * d[0] + d[1] * d[1] + d[2] * d[2]).max(0.0);
    2.0 * (chord.sqrt() * 0.5).asinh()
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Slot {
    /// Member with an acquired coordinate.
    Present(Point),
    /// Member; the coordinate is defined but not acquired. Only its radius sketch is held.
    Unacquired { radius: Option<f64> },
    NotMember,
    Unknown,
    Inapplicable,
    Stale,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Absence {
    /// No absence semantics: an explicit non-member is outside the contract.
    None,
    /// Constant absence distance, present distances truncated at twice that value.
    Truncated(f64),
    /// One-point (Katetov) extension at `f(x) = lambda + d(x, origin)`; present distances are unchanged.
    Anchored(f64),
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Observation {
    Exact(f64),
    /// Both ends certain only up to floating rounding.
    Bounded(f64, f64),
    /// A lower bound that holds if the unknown memberships turn out to be memberships.
    ConditionalLower(f64),
    OutsideContract,
}

/// Weighted product observation over a factor set fixed by the contract (never chosen per pair).
pub fn observe(a: &[Slot], b: &[Slot], weight: &[f64], absence: Absence) -> Observation {
    let (mut lo, mut hi) = (0.0f64, 0.0f64);
    let mut conditional = false;
    let mut unbounded = false;
    for ((x, y), &w) in a.iter().zip(b).zip(weight) {
        use Slot::*;
        let (l, h) = match (*x, *y) {
            // A factor that does not apply to one identity cannot be dropped for that pair alone.
            (Inapplicable, _) | (_, Inapplicable) => return Observation::OutsideContract,
            (Unknown | Stale, _) | (_, Unknown | Stale) => {
                conditional = true;
                continue;
            }
            (NotMember, other) | (other, NotMember) => match (absence, other) {
                (Absence::None, _) => return Observation::OutsideContract,
                (_, NotMember) => (0.0, 0.0),
                (Absence::Truncated(l), _) => (l, l),
                (Absence::Anchored(l), Present(p)) => {
                    let v = l + dist(&p, &origin());
                    (v, v)
                }
                (Absence::Anchored(l), Unacquired { radius: Some(r) }) => (l + r, l + r),
                (Absence::Anchored(l), _) => {
                    unbounded = true;
                    (l, l)
                }
            },
            (Present(p), Present(q)) => {
                let mut d = dist(&p, &q);
                if let Absence::Truncated(l) = absence {
                    d = d.min(2.0 * l);
                }
                (d, d)
            }
            (p, q) => {
                let radius = |s: Slot| match s {
                    Present(p) => Some(dist(&p, &origin())),
                    Unacquired { radius } => radius,
                    _ => None,
                };
                let cap = match absence {
                    Absence::Truncated(l) => 2.0 * l,
                    _ => f64::INFINITY,
                };
                match (radius(p), radius(q)) {
                    (Some(r), Some(s)) => ((r - s).abs().min(cap), (r + s).min(cap)),
                    _ => {
                        unbounded |= cap.is_infinite();
                        (0.0, if cap.is_finite() { cap } else { 0.0 })
                    }
                }
            }
        };
        lo += w * l * l;
        hi += w * h * h;
    }
    let lo = lo.sqrt();
    if conditional {
        Observation::ConditionalLower(lo)
    } else if unbounded {
        Observation::Bounded(lo, f64::INFINITY)
    } else {
        let hi = hi.sqrt();
        if hi - lo == 0.0 {
            Observation::Exact(lo)
        } else {
            Observation::Bounded(lo, hi)
        }
    }
}

/// Distance between the nearest occurrences. A score, not a metric.
pub fn closest(a: &[i64], b: &[i64]) -> i64 {
    a.iter().flat_map(|&x| b.iter().map(move |&y| (x - y).abs())).min().expect("non-empty")
}

/// Hausdorff distance between non-empty finite sets in one metric space.
pub fn hausdorff(a: &[i64], b: &[i64]) -> i64 {
    let half = |a: &[i64], b: &[i64]| {
        a.iter().map(|&x| b.iter().map(|&y| (x - y).abs()).min().expect("non-empty")).max().expect("non-empty")
    };
    half(a, b).max(half(b, a))
}

/// Ordered triples violating the triangle inequality for a square distance table.
pub fn triangle_violations(d: &[Vec<f64>], slack: f64) -> u64 {
    let n = d.len();
    let mut bad = 0;
    for a in 0..n {
        for b in 0..n {
            for c in 0..n {
                bad += (d[a][c] > d[a][b] + d[b][c] + slack) as u64;
            }
        }
    }
    bad
}
