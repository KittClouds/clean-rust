use genesis_types::SourceByteSpan;
use serde::{Deserialize, Serialize};
use std::path::{Component, Path};

pub const REQUEST_SCHEMA: &str = "genesis.inspect.request/v1";
pub const MAX_REQUEST_BYTES: usize = 64 * 1024;
pub const MAX_RETRIEVAL_HITS: usize = 128;
pub const MAX_ANCHORS: usize = 4_096;
pub const MAX_GRAPH_EDGES: u64 = 4_096;
pub const MAX_GRAPH_STATES: usize = 4_096;
pub const MAX_GRAPH_FRONTIER: usize = 4_096;
pub const MAX_GRAPH_DEPTH: u32 = 16;
pub const MAX_SOURCE_BYTES: usize = 1024 * 1024;
pub const MAX_RECEIPT_BYTES: usize = 1024 * 1024;

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum GraphProviderName {
    TransientCsr,
    ParentBoundMmapSidecar,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum RegionKindName {
    Document,
    Chapter,
    Paragraph,
    Sentence,
    Chunk,
    Span,
}

#[derive(Clone, Copy, Debug, Deserialize, Eq, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
enum AuthorityStatus {
    Unavailable,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct InspectorRequest {
    pub schema: String,
    pub request_id: String,
    operation: String,
    fixture_id: String,
    fixture_manifest_sha256: String,
    source: SourcePin,
    retrieval: RetrievalRequest,
    structural: StructuralPin,
    graph: GraphPin,
    pub region_kind: RegionKindName,
    pub region_id: Option<u64>,
    source_anchor: Option<AnchorPin>,
    limits: RequestLimits,
    pub include_source_bytes: bool,
    source_permission_context: String,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct SourcePin {
    namespace: u64,
    doc_id: u64,
    revision: u64,
    content_blake3: String,
    byte_len: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct RetrievalRequest {
    index_sha256: String,
    query: String,
    candidate_limit: usize,
    max_anchors: usize,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct StructuralPin {
    artifact_sha256: String,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct AnchorPin {
    start_byte: u32,
    end_byte: u32,
}

#[derive(Clone, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct GraphPin {
    namespace: u64,
    provider: GraphProviderName,
    pgg2_sha256: String,
    generation_blake3: String,
    node_mapping_sha256: String,
    topology_revision: u64,
    authority_status: AuthorityStatus,
    sidecar_sha256: Option<String>,
    max_edges: u64,
    max_states: usize,
    max_frontier: usize,
    max_depth: u32,
}

#[derive(Clone, Copy, Debug, Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
pub struct RequestLimits {
    pub max_source_bytes: usize,
    pub max_receipt_bytes: usize,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RequestError {
    Schema,
    RequestSize,
    RequestId,
    InvalidAnchorRange,
    UnsupportedOperation,
    MissingIdentity,
    InvalidDigest,
    InvalidRetrievalLimit,
    InvalidQuery,
    UnsupportedRegion,
    InvalidPermissionContext,
    InvalidGraphLimit,
    ProviderPinMismatch,
    SourceLimit,
    ReceiptLimit,
    InvalidFixturePath,
}

impl InspectorRequest {
    pub fn parse(bytes: &[u8]) -> Result<Self, RequestError> {
        if bytes.len() > MAX_REQUEST_BYTES {
            return Err(RequestError::RequestSize);
        }
        let request: Self = serde_json::from_slice(bytes).map_err(|_| RequestError::Schema)?;
        request.validate()?;
        Ok(request)
    }

    pub fn validate(&self) -> Result<(), RequestError> {
        if self.schema != REQUEST_SCHEMA {
            return Err(RequestError::Schema);
        }
        if self.request_id.is_empty() || self.request_id.len() > 128 {
            return Err(RequestError::RequestId);
        }
        match self.operation.as_str() {
            "inspect" => {}
            _ => return Err(RequestError::UnsupportedOperation),
        }
        if self.fixture_id.is_empty()
            || self.fixture_id.len() > 128
            || Path::new(&self.fixture_id).is_absolute()
            || Path::new(&self.fixture_id)
                .components()
                .any(|component| !matches!(component, Component::Normal(_)))
            || self.fixture_id.contains(':')
        {
            return Err(RequestError::InvalidFixturePath);
        }
        if self.source.namespace == 0
            || self.source.doc_id == 0
            || self.source.revision == 0
            || self.source.byte_len == 0
        {
            return Err(RequestError::MissingIdentity);
        }
        parse_hex32(&self.source.content_blake3)?;
        parse_hex32(&self.fixture_manifest_sha256)?;
        parse_hex32(&self.retrieval.index_sha256)?;
        parse_hex32(&self.structural.artifact_sha256)?;
        parse_hex32(&self.graph.pgg2_sha256)?;
        parse_hex32(&self.graph.generation_blake3)?;
        parse_hex32(&self.graph.node_mapping_sha256)?;
        if let Some(sidecar) = &self.graph.sidecar_sha256 {
            parse_hex32(sidecar)?;
        }
        if self.retrieval.candidate_limit == 0
            || self.retrieval.candidate_limit > MAX_RETRIEVAL_HITS
            || self.retrieval.max_anchors == 0
            || self.retrieval.max_anchors > MAX_ANCHORS
        {
            return Err(RequestError::InvalidRetrievalLimit);
        }
        if self.retrieval.query.trim().is_empty() || self.retrieval.query.len() > 512 {
            return Err(RequestError::InvalidQuery);
        }
        if self.region_id == Some(0) {
            return Err(RequestError::MissingIdentity);
        }
        if self.source_anchor.is_some_and(|anchor| {
            anchor.start_byte >= anchor.end_byte || anchor.end_byte as usize > self.source.byte_len
        }) {
            return Err(RequestError::InvalidAnchorRange);
        }
        if self.source_permission_context != "explicit_local_fixture" {
            return Err(RequestError::InvalidPermissionContext);
        }
        match self.graph.authority_status {
            AuthorityStatus::Unavailable => {}
        }
        if self.graph.max_edges == 0
            || self.graph.max_edges > MAX_GRAPH_EDGES
            || self.graph.max_states == 0
            || self.graph.max_states > MAX_GRAPH_STATES
            || self.graph.max_frontier == 0
            || self.graph.max_frontier > MAX_GRAPH_FRONTIER
            || self.graph.max_depth > MAX_GRAPH_DEPTH
        {
            return Err(RequestError::InvalidGraphLimit);
        }
        if self.graph.namespace == 0 {
            return Err(RequestError::MissingIdentity);
        }
        if self.graph.provider == GraphProviderName::ParentBoundMmapSidecar
            && self.graph.sidecar_sha256.is_none()
        {
            return Err(RequestError::ProviderPinMismatch);
        }
        if self.graph.provider == GraphProviderName::TransientCsr
            && self.graph.sidecar_sha256.is_some()
        {
            return Err(RequestError::ProviderPinMismatch);
        }
        if self.limits.max_source_bytes == 0
            || self.limits.max_source_bytes > MAX_SOURCE_BYTES
            || self.source.byte_len > self.limits.max_source_bytes
        {
            return Err(RequestError::SourceLimit);
        }
        if self.limits.max_receipt_bytes < 1024 || self.limits.max_receipt_bytes > MAX_RECEIPT_BYTES
        {
            return Err(RequestError::ReceiptLimit);
        }
        Ok(())
    }

    pub(crate) fn source_pin(&self) -> (u64, u64, u64, [u8; 32], usize) {
        (
            self.source.namespace,
            self.source.doc_id,
            self.source.revision,
            parse_hex32(&self.source.content_blake3).expect("validated source digest"),
            self.source.byte_len,
        )
    }

    pub(crate) fn retrieval_pin(&self) -> (&str, &str, usize, usize) {
        (
            &self.retrieval.index_sha256,
            &self.retrieval.query,
            self.retrieval.candidate_limit,
            self.retrieval.max_anchors,
        )
    }

    pub(crate) fn structural_hash(&self) -> [u8; 32] {
        parse_hex32(&self.structural.artifact_sha256).expect("validated structural digest")
    }

    pub(crate) fn fixture_manifest_hash(&self) -> [u8; 32] {
        parse_hex32(&self.fixture_manifest_sha256).expect("validated fixture manifest digest")
    }

    pub(crate) fn fixture_id(&self) -> &str {
        &self.fixture_id
    }

    pub(crate) fn graph_pin(&self) -> ([u8; 32], [u8; 32], [u8; 32], u64) {
        (
            parse_hex32(&self.graph.pgg2_sha256).expect("validated PGG2 digest"),
            parse_hex32(&self.graph.generation_blake3).expect("validated generation digest"),
            parse_hex32(&self.graph.node_mapping_sha256).expect("validated node mapping digest"),
            self.graph.topology_revision,
        )
    }

    pub(crate) fn provider(&self) -> GraphProviderName {
        self.graph.provider
    }

    pub(crate) fn graph_namespace(&self) -> u64 {
        self.graph.namespace
    }

    pub(crate) fn region_id(&self) -> Option<u64> {
        self.region_id
    }

    pub(crate) fn source_anchor(&self) -> Option<SourceByteSpan> {
        self.source_anchor.map(|anchor| SourceByteSpan {
            start_byte: anchor.start_byte,
            end_byte: anchor.end_byte,
        })
    }

    pub(crate) fn graph_limits(&self) -> (u64, usize, usize, u32) {
        (
            self.graph.max_edges,
            self.graph.max_states,
            self.graph.max_frontier,
            self.graph.max_depth,
        )
    }

    pub(crate) fn sidecar_hash(&self) -> Option<[u8; 32]> {
        self.graph
            .sidecar_sha256
            .as_deref()
            .map(|value| parse_hex32(value).expect("validated sidecar digest"))
    }

    pub(crate) fn query(&self) -> &str {
        &self.retrieval.query
    }

    pub(crate) fn candidate_limit(&self) -> usize {
        self.retrieval.candidate_limit
    }

    pub(crate) fn max_anchors(&self) -> usize {
        self.retrieval.max_anchors
    }

    pub fn limits(&self) -> RequestLimits {
        self.limits
    }
}

pub(crate) fn parse_hex32(value: &str) -> Result<[u8; 32], RequestError> {
    if value.len() != 64 {
        return Err(RequestError::InvalidDigest);
    }
    let mut result = [0_u8; 32];
    for (index, pair) in value.as_bytes().chunks_exact(2).enumerate() {
        let high = hex_nibble(pair[0]).ok_or(RequestError::InvalidDigest)?;
        let low = hex_nibble(pair[1]).ok_or(RequestError::InvalidDigest)?;
        result[index] = high << 4 | low;
    }
    Ok(result)
}

fn hex_nibble(byte: u8) -> Option<u8> {
    match byte {
        b'0'..=b'9' => Some(byte - b'0'),
        b'a'..=b'f' => Some(byte - b'a' + 10),
        b'A'..=b'F' => Some(byte - b'A' + 10),
        _ => None,
    }
}
