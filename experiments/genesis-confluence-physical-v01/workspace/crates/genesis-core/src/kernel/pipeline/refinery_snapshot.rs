//! Construction-free restoration of the closed GEN and GEN-ACQ W1-H/IDX-P1 configurations.

use super::GenEngine;

#[cfg(feature = "idx_p1")]
impl GenEngine {
    pub(crate) fn to_refinery_binary_state_v2(&self) -> Result<Vec<u8>, crate::GenesisError> {
        let configuration_id = crate::refinery_config::configuration_id(self.profile, self.acq)
            .ok_or(crate::GenesisError::InvalidArtifact(
                "query engine configuration is outside the Refinery snapshot vocabulary",
            ))?;
        if self.v3.is_some() || self.index.refinery_has_entropy() {
            return Err(crate::GenesisError::InvalidArtifact(
                "GEN-V3 and entropy query states are not supported by this format revision",
            ));
        }
        let canonical = crate::refinery_config::resolve(configuration_id)
            .expect("configuration id came from the closed resolver");
        let expected_fingerprint = crate::refinery_config::variant_fingerprint(&canonical.variant());
        if crate::refinery_config::variant_fingerprint(&self.config) != expected_fingerprint {
            return Err(crate::GenesisError::InvalidArtifact(
                "query engine parameters differ from the registered frozen configuration",
            ));
        }
        self.index
            .to_refinery_binary_state_v2()
            .map_err(crate::GenesisError::InvalidArtifact)
    }

    pub(crate) fn from_refinery_binary_state_v2(
        bytes: &[u8],
        expected_configuration_id: &str,
        budget: &mut crate::compiled_format::v2::DecodeBudget,
    ) -> Result<Self, crate::GenesisError> {
        let build = crate::refinery_config::resolve(expected_configuration_id).ok_or(
            crate::GenesisError::CompiledIdentityMismatch("unsupported configuration"),
        )?;
        let config = build.variant();
        let index = crate::direct_runtime::DenseIndex::from_refinery_binary_state_v2(
            bytes,
            config.clone(),
            build.acq,
            budget,
        )?;
        Ok(Self {
            profile: build.profile,
            config,
            index,
            acq: build.acq,
            v3: None,
        })
    }

    pub(crate) fn to_refinery_state(&self) -> Result<Vec<u8>, crate::GenesisError> {
        let configuration_id = crate::refinery_config::configuration_id(self.profile, self.acq)
            .ok_or(crate::GenesisError::InvalidArtifact(
                "query engine configuration is outside the Refinery snapshot vocabulary",
            ))?;
        if self.v3.is_some() || self.index.refinery_has_entropy() {
            return Err(crate::GenesisError::InvalidArtifact(
                "GEN-V3 and entropy query states are not supported by this format revision",
            ));
        }
        let canonical = crate::refinery_config::resolve(configuration_id)
            .expect("configuration id came from the closed resolver");
        let expected_fingerprint =
            crate::refinery_config::variant_fingerprint(&canonical.variant());
        if crate::refinery_config::variant_fingerprint(&self.config) != expected_fingerprint {
            return Err(crate::GenesisError::InvalidArtifact(
                "query engine parameters differ from the registered frozen configuration",
            ));
        }
        self.index
            .to_refinery_state()
            .map_err(crate::GenesisError::Json)
    }

    pub(crate) fn from_refinery_state(
        bytes: &[u8],
        expected_configuration_id: &str,
    ) -> Result<Self, crate::GenesisError> {
        let build = crate::refinery_config::resolve(expected_configuration_id).ok_or(
            crate::GenesisError::CompiledIdentityMismatch("unsupported configuration"),
        )?;
        let config = build.variant();
        let index = crate::direct_runtime::DenseIndex::from_refinery_state(
            bytes,
            config.clone(),
            build.acq,
        )?;
        Ok(Self {
            profile: build.profile,
            config,
            index,
            acq: build.acq,
            v3: None,
        })
    }

    pub(crate) fn refinery_document_ids(&self) -> &[u64] {
        self.index.refinery_document_ids()
    }

    pub(crate) fn refinery_document_text_bytes(&self) -> &[usize] {
        self.index.refinery_document_text_bytes()
    }
}
