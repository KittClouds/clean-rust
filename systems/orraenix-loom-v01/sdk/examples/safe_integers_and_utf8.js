// Example 2: Safe 53-bit JavaScript integer handling & multi-byte UTF-8 boundary check.
const safeId = inputs.exact_u64_str; // Passed as string when > Number.MAX_SAFE_INTEGER
const inspected = await orraenix.recordInspect({
  domain: 'library',
  reference: { key: { domain_id: 'library', local_id: 'alignment-artifact' }, revision_id: 'artifact-1' }
});
const slice = await orraenix.sourceRead({
  domain: 'library',
  reference: { key: inspected.key, revision_id: inspected.revision_id },
  offset: 0,
  length: inspected.payload_length
});
return {
  safeIdPreserved: safeId === '9007199254740993',
  utf8Text: slice.data,
  payloadLength: slice.length
};
