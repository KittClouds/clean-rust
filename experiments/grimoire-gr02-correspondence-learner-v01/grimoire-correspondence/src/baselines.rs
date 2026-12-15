//! Comparison learners of the GR-02 experimental contract, section 4.
//!
//! B0 never acquires. B1 memorises observation key to status and never receives a program, so it
//! can only predict statuses of keys it has seen. B2 takes the first informative observation and
//! picks the lowest predicate key among its survivors.

use crate::learner::{acquire, hypotheses, status_name, Observation, Setting, StatusName};
use std::collections::BTreeMap;

/// B0: no acquisition. The anchor stays unresolved, so there is never a predicate answer.
pub fn b0() -> Option<String> {
    None
}

/// B1: observation key to status. Built from statuses only.
pub struct B1 {
    memory: BTreeMap<String, StatusName>,
}

impl B1 {
    pub fn learn(setting: &Setting, observations: &[Observation]) -> B1 {
        let mut memory = BTreeMap::new();
        for o in observations {
            let key = o.key(&setting.worlds[o.world]);
            memory.entry(key).or_insert(status_name(&o.status));
        }
        B1 { memory }
    }

    /// Predicted status for an observation whose key was seen in learning; `None` for unseen keys.
    pub fn predict(&self, setting: &Setting, obs: &Observation) -> Option<StatusName> {
        self.memory.get(&obs.key(&setting.worlds[obs.world])).copied()
    }
}

/// B2: after the first observation that eliminates a hypothesis, the lowest-keyed survivor.
/// `None` when no observation is informative.
pub fn b2(setting: &Setting, observations: &[Observation]) -> Option<String> {
    let initial = hypotheses(setting).len();
    for i in 1..=observations.len() {
        let acq = acquire(setting, &observations[..i]);
        if acq.survivors.len() < initial {
            return acq.survivors.into_iter().min();
        }
    }
    None
}
