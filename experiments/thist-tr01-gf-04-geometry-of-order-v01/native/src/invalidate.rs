//! OrderDependencyInvalidator. A radial order observation depends on (O, X, Y, K, relation contract). It stays
//! valid under a change only if every geometric participant underwent the same isometry (or none moved).

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Stamp {
    /// Identity of the accumulated isometry applied to this point; equal deltas mean equal motion.
    pub motion: u64,
    /// Non-isometric coordinate edits.
    pub revision: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Dependency {
    pub origin: Stamp,
    pub apex: Stamp,
    pub target: Stamp,
    pub k_revision: u64,
    pub contract_revision: u64,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Verdict {
    Valid,
    Stale(&'static str),
}

pub fn check(recorded: &Dependency, now: &Dependency) -> Verdict {
    if recorded.k_revision != now.k_revision {
        return Verdict::Stale("cone parameter changed");
    }
    if recorded.contract_revision != now.contract_revision {
        return Verdict::Stale("relation contract changed");
    }
    let delta = |a: Stamp, b: Stamp| (b.motion.wrapping_sub(a.motion), b.revision.wrapping_sub(a.revision));
    let (o, x, y) = (delta(recorded.origin, now.origin), delta(recorded.apex, now.apex), delta(recorded.target, now.target));
    if o.1 != 0 || x.1 != 0 || y.1 != 0 {
        return Verdict::Stale("coordinate revision changed");
    }
    if o.0 == x.0 && x.0 == y.0 {
        Verdict::Valid
    } else {
        Verdict::Stale("mixed motion")
    }
}

/// The GF03 pairwise distance rule, kept as a comparison arm: it looks only at the two endpoints.
pub fn pairwise_rule_stale(recorded: &Dependency, now: &Dependency) -> bool {
    now.apex.motion.wrapping_sub(recorded.apex.motion) != now.target.motion.wrapping_sub(recorded.target.motion)
}
