use std::alloc::Layout;

pub const MAX_CANDIDATE_BYTES: usize = 512 * 1024 * 1024;
pub const MAX_GRAPH_BYTES: usize = 512 * 1024 * 1024;
pub const MAX_FIXTURE_BYTES: usize = 512 * 1024 * 1024;

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum ResourceError {
    SizeOverflow,
    CandidateLimitExceeded { requested: usize, limit: usize },
    AllocationFailed { requested: usize },
}

pub fn checked_bytes<T>(len: usize) -> Result<usize, ResourceError> {
    Layout::array::<T>(len)
        .map(|layout| layout.size())
        .map_err(|_| ResourceError::SizeOverflow)
}

pub fn admit_bytes(bytes: usize, limit: usize) -> Result<(), ResourceError> {
    if bytes > limit {
        return Err(ResourceError::CandidateLimitExceeded {
            requested: bytes,
            limit,
        });
    }
    Ok(())
}

pub fn try_vec_filled<T: Clone + Default>(
    len: usize,
    limit: usize,
) -> Result<Vec<T>, ResourceError> {
    let requested = checked_bytes::<T>(len)?;
    admit_bytes(requested, limit)?;
    let mut values = Vec::new();
    values
        .try_reserve_exact(len)
        .map_err(|_| ResourceError::AllocationFailed { requested })?;
    values.resize(len, T::default());
    let actual = checked_bytes::<T>(values.capacity())?;
    admit_bytes(actual, limit)?;
    Ok(values)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn checked_sizes_reject_overflow_and_over_budget() {
        assert_eq!(
            checked_bytes::<u64>(usize::MAX),
            Err(ResourceError::SizeOverflow)
        );
        assert_eq!(
            try_vec_filled::<u64>(8, 32),
            Err(ResourceError::CandidateLimitExceeded {
                requested: 64,
                limit: 32
            })
        );
        assert_eq!(try_vec_filled::<u32>(8, 32).unwrap().len(), 8);
    }
}
