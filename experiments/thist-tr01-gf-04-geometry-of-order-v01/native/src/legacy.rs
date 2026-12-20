//! C0: the historical hybrid cone evaluator (`hybrid_space.rs` at aeb19021, blob de33e112), transcribed for two
//! of its relation profiles. It combines a semantic angular aperture with radial descent. Not an order.

#[derive(Clone, Copy)]
pub struct Profile {
    pub name: &'static str,
    base: f32,
    min: f32,
    max: f32,
    narrowing: f32,
    min_delta: f32,
    same_level: f32,
    reverse: f32,
    max_delta: f32,
}

pub const TYPE_HIERARCHY: Profile =
    Profile { name: "TypeHierarchy", base: 0.55, min: 0.16, max: 0.62, narrowing: 0.28, min_delta: 0.035, same_level: 0.045, reverse: 0.055, max_delta: 2.75 };
pub const DOCUMENT_CONTAINMENT: Profile =
    Profile { name: "DocumentContainment", base: 1.80, min: 0.72, max: 1.95, narrowing: 0.03, min_delta: 0.018, same_level: 0.070, reverse: 0.080, max_delta: 4.50 };

pub struct Eval {
    /// Aperture and radial-descent conditions both hold.
    pub contained: bool,
    /// The historical verdict is a parent–child placement (strong or weak).
    pub placement: bool,
}

pub fn evaluate(p: &Profile, parent: &(Vec<f32>, f32), child: &(Vec<f32>, f32)) -> Eval {
    let dot: f32 = parent.0.iter().zip(&child.0).map(|(a, b)| a * b).sum::<f32>().clamp(-1.0, 1.0);
    let offset = dot.acos();
    let aperture = (p.base / (1.0 + p.narrowing * parent.1.max(0.0))).clamp(p.min, p.max);
    let delta = child.1 - parent.1;
    let inside = offset <= aperture;
    let descent = delta >= p.min_delta;
    let placement =
        !(delta < -p.reverse) && delta.abs() > p.same_level && inside && descent && delta <= p.max_delta;
    Eval { contained: inside && descent, placement }
}
