// Example 3: Task 2 (Foundry -> Pharos over disposable non-soak fixture).
const syms = await orraenix.codebaseSearch({ query: '' });
const h = await orraenix.toHandle('foundry_symbols', syms.items, syms.generation_id);
const top = await h.topK(5, 'score', true);
const ranked = await top.take(5, 0);
const pathRes = await orraenix.callGraphPath({
  from_symbol: 'GatewayRouter::handle',
  to_symbol: 'PharosEngine::query'
});
const slice = await orraenix.codebaseRead({
  repository: 'disposable-pharos',
  path: 'src/pharos_engine.rs'
});
let blockedErr = null;
try {
  await orraenix.codebaseRead({
    repository: 'disposable-pharos',
    path: 'src/restricted_secret_gate.rs'
  });
} catch (e) {
  blockedErr = e.message;
}
return {
  generation_id: syms.generation_id,
  ranked: ranked.map((x) => ({ repository: x.repository, symbol: x.symbol, score: x.score })),
  edges: pathRes.edges,
  slice_sha256: slice.sha256,
  slice_bytes: slice.bytes,
  blockedErr
};
