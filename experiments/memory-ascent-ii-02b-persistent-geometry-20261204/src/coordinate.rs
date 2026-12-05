use memory_ascent_bc1::{Database, RevisionRef};
use serde::Serialize;

use crate::persistence::{GenerationState, VectorEntry, VectorPassport, inspect_generation};

#[derive(Clone, Debug, Serialize)]
pub struct CoordinateResolution {
    pub state: GenerationState,
    pub ordinal: u32,
    pub entry: Option<VectorEntry>,
    pub historical_read_explicitly_allowed: bool,
}

pub fn resolve_ordinal(
    db: &Database,
    generation: &RevisionRef,
    active_resource: &str,
    ordinal: u32,
    allow_historical: bool,
) -> Result<CoordinateResolution, Box<dyn std::error::Error>> {
    let inspection = inspect_generation(db, generation, active_resource)?;
    let can_read = inspection.readable(allow_historical);
    let entry = if can_read {
        let revision = db.get_revision(generation)?;
        let passport: VectorPassport = serde_json::from_slice(&revision.payload)?;
        passport
            .entries
            .iter()
            .find(|entry| entry.ordinal == ordinal)
            .cloned()
    } else {
        None
    };
    Ok(CoordinateResolution {
        state: inspection.state,
        ordinal,
        entry,
        historical_read_explicitly_allowed: allow_historical
            && inspection.state == GenerationState::Stale
            && can_read,
    })
}
