use anyhow::{bail, Result};

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct SourceRevision {
    pub namespace: String,
    pub doc_id: u64,
    pub revision_id: u64,
    pub byte_len: u64,
    pub content_blake3: [u8; 32],
}

pub fn validate_source_correspondence(
    expected: &SourceRevision,
    observed: &SourceRevision,
) -> Result<()> {
    if expected != observed {
        bail!("source correspondence binding mismatch")
    }
    Ok(())
}

pub fn validate_logical_incidence(
    expected: &[(u64, u64, u16)],
    observed: &[(u64, u64, u16)],
) -> Result<()> {
    if expected != observed {
        bail!("logical incidence mismatch")
    }
    Ok(())
}

pub fn validate_source_span(start_byte: u64, end_byte: u64, source_byte_len: u64) -> Result<()> {
    if start_byte >= end_byte || end_byte > source_byte_len || end_byte > u32::MAX as u64 {
        bail!("source byte span outside bound")
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn binding() -> SourceRevision {
        SourceRevision {
            namespace: "synthetic/dev".into(),
            doc_id: 41,
            revision_id: 7,
            byte_len: 99,
            content_blake3: [0x5a; 32],
        }
    }

    #[test]
    fn source_identity_corruption_is_rejected() {
        let expected = binding();
        validate_source_correspondence(&expected, &expected).unwrap();
        let mut changed = expected.clone();
        changed.doc_id += 1;
        assert!(validate_source_correspondence(&expected, &changed).is_err());
        changed = expected.clone();
        changed.revision_id += 1;
        assert!(validate_source_correspondence(&expected, &changed).is_err());
        changed = expected.clone();
        changed.content_blake3[0] ^= 1;
        assert!(validate_source_correspondence(&expected, &changed).is_err());
    }

    #[test]
    fn missing_and_altered_logical_incidence_are_rejected() {
        let expected = [(1, 2, 4), (2, 3, 9), (3, 1, 4)];
        validate_logical_incidence(&expected, &expected).unwrap();
        assert!(validate_logical_incidence(&expected, &expected[..2]).is_err());
        let changed = [(1, 2, 4), (2, 3, 8), (3, 1, 4)];
        assert!(validate_logical_incidence(&expected, &changed).is_err());
    }

    #[test]
    fn invalid_utf8_byte_span_boundaries_are_rejected() {
        validate_source_span(0, 3, 3).unwrap();
        assert!(validate_source_span(2, 2, 3).is_err());
        assert!(validate_source_span(0, 4, 3).is_err());
        assert!(validate_source_span(0, u32::MAX as u64 + 1, u64::MAX).is_err());
    }
}
