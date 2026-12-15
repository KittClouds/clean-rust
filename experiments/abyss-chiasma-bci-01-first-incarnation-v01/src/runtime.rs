use crate::explicit::Candidate;

const MAGIC: &[u8; 4] = b"CHX1";
const HEADER_BYTES: usize = 41;

#[derive(Clone, Debug)]
pub struct CompiledBody {
    world_count: usize,
    contract_digest: [u8; 32],
    cell_to_state: Box<[u16]>,
    readouts: Box<[u8]>,
    transitions: Box<[[u16; 4]]>,
}

impl CompiledBody {
    pub fn encode(
        candidate: &Candidate,
        world_count: usize,
        contract_digest: [u8; 32],
    ) -> Result<Vec<u8>, String> {
        if !(1..=8).contains(&world_count)
            || candidate.cell_to_state.len() != (1usize << world_count)
        {
            return Err("candidate dimensions do not match supported world count".into());
        }
        let states = candidate.readouts.len();
        if states == 0
            || states > u16::MAX as usize
            || states > candidate.cell_to_state.len()
            || candidate.transitions.len() != states
        {
            return Err("candidate state table dimensions are invalid".into());
        }
        let cells = candidate.cell_to_state.len();
        if cells > u16::MAX as usize {
            return Err("candidate cell domain exceeds binary format".into());
        }
        let capacity = HEADER_BYTES + cells * 2 + states + states * 8;
        let mut bytes = Vec::with_capacity(capacity);
        bytes.extend_from_slice(MAGIC);
        bytes.push(world_count as u8);
        bytes.extend_from_slice(&contract_digest);
        bytes.extend_from_slice(&(states as u16).to_le_bytes());
        bytes.extend_from_slice(&(cells as u16).to_le_bytes());
        for &state in &candidate.cell_to_state {
            if usize::from(state) >= states {
                return Err("candidate cell map target is outside state domain".into());
            }
            bytes.extend_from_slice(&state.to_le_bytes());
        }
        if candidate.readouts.iter().any(|&value| value > 3) {
            return Err("candidate readout outside output-set domain".into());
        }
        bytes.extend_from_slice(&candidate.readouts);
        for row in &candidate.transitions {
            for &state in row {
                if usize::from(state) >= states {
                    return Err("candidate transition target is outside state domain".into());
                }
                bytes.extend_from_slice(&state.to_le_bytes());
            }
        }
        Ok(bytes)
    }

    pub fn decode(bytes: &[u8]) -> Result<Self, String> {
        if bytes.len() < HEADER_BYTES || &bytes[..4] != MAGIC {
            return Err("compiled body magic or header is invalid".into());
        }
        let world_count = usize::from(bytes[4]);
        if !(1..=8).contains(&world_count) {
            return Err("compiled body world count is unsupported".into());
        }
        let contract_digest: [u8; 32] = bytes[5..37]
            .try_into()
            .map_err(|_| "contract digest is truncated")?;
        let states = usize::from(u16::from_le_bytes([bytes[37], bytes[38]]));
        let cells = usize::from(u16::from_le_bytes([bytes[39], bytes[40]]));
        if states == 0 || states > cells || cells != 1usize << world_count {
            return Err("compiled body dimensions are inconsistent".into());
        }
        let expected = HEADER_BYTES
            .checked_add(cells.checked_mul(2).ok_or("cell map length overflow")?)
            .and_then(|n| n.checked_add(states))
            .and_then(|n| n.checked_add(states.checked_mul(8)?))
            .ok_or("compiled body length overflow")?;
        if bytes.len() != expected {
            return Err("compiled body payload length is not exact".into());
        }
        let mut offset = HEADER_BYTES;
        let mut cell_to_state = Vec::with_capacity(cells);
        let mut state_seen = vec![false; states];
        for _ in 0..cells {
            let state = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
            let index = usize::from(state);
            if index >= states {
                return Err("compiled cell map target is outside state domain".into());
            }
            state_seen[index] = true;
            cell_to_state.push(state);
            offset += 2;
        }
        if state_seen.iter().any(|&seen| !seen) {
            return Err("compiled body contains an unreferenced state".into());
        }
        let readouts = bytes[offset..offset + states].to_vec().into_boxed_slice();
        if readouts.iter().any(|&value| value > 3) {
            return Err("compiled readout is outside the complete output-set domain".into());
        }
        offset += states;
        let mut transitions = Vec::with_capacity(states);
        for _ in 0..states {
            let mut row = [0u16; 4];
            for target in &mut row {
                *target = u16::from_le_bytes([bytes[offset], bytes[offset + 1]]);
                if usize::from(*target) >= states {
                    return Err("compiled transition target is outside state domain".into());
                }
                offset += 2;
            }
            transitions.push(row);
        }
        Ok(Self {
            world_count,
            contract_digest,
            cell_to_state: cell_to_state.into_boxed_slice(),
            readouts,
            transitions: transitions.into_boxed_slice(),
        })
    }

    pub fn world_count(&self) -> usize {
        self.world_count
    }
    pub fn contract_digest(&self) -> [u8; 32] {
        self.contract_digest
    }

    pub fn initialize(&self, exact_initial_cell: u16) -> Result<u16, String> {
        self.cell_to_state
            .get(usize::from(exact_initial_cell))
            .copied()
            .ok_or_else(|| "initial cell outside compiled domain".into())
    }

    pub fn readout(&self, state: u16) -> Result<u8, String> {
        self.readouts
            .get(usize::from(state))
            .copied()
            .ok_or_else(|| "compiled state outside domain".into())
    }

    pub fn advance(&self, state: u16, operation: usize, receipt: u8) -> Result<u16, String> {
        if operation > 1 || receipt > 1 {
            return Err("operation or receipt outside compiled alphabet".into());
        }
        let label = operation * 2 + usize::from(receipt);
        self.transitions
            .get(usize::from(state))
            .map(|row| row[label])
            .ok_or_else(|| "compiled state outside domain".into())
    }
}
