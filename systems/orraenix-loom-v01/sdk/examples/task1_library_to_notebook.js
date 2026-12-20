// Example 1: Task 1 (Library -> Notebook) compact source-verified citation synthesis.
// Run under orraenix_program_run against authorized read-only allowlist.
const graph = await orraenix.researchGraph({
  domain: 'library',
  center: { key: { domain_id: 'library', local_id: 'alignment-project' }, revision_id: 'project-1' },
  hops: 2,
  limit: 16
});
const targets = ['alignment-project', 'alignment-run', 'alignment-artifact'];
const metas = await orraenix.batchReads(
  targets.map((local_id) => ({ tool: 'orraenix_record_current', args: { domain: 'library', local_id } }))
);
const slices = await orraenix.batchReads(
  metas.map((m) => ({
    tool: 'orraenix_source_read',
    args: {
      domain: 'library',
      reference: { key: m.data.key, revision_id: m.data.current_revision_id },
      offset: 0,
      length: m.data.payload_length
    }
  }))
);
const hNodes = await orraenix.toHandle('library_nodes', graph.nodes, 'library-head-v1');
const sci = await hNodes.filter({ field: 'family', equals: 'scientific' });
const top = await sci.take(5, 0);
return {
  scientific_count: sci.count,
  edges_count: graph.edges.length,
  slices_read: slices.map((s) => ({
    id: s.data.reference.key.local_id,
    rev: s.data.reference.revision_id,
    bytes: s.data.length,
    text: s.data.data
  })),
  top_ids: top.map((n) => n.key.local_id)
};
