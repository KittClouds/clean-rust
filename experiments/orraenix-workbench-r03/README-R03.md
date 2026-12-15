# ORRÆNIX R03 · Native Observatory

Status: **local release candidate; live catalog activation pending**.

This adapter keeps the inherited R02 native tools and adds seven scientist-facing instruments. It reuses the Rust workspace; it does not reimplement retrieval, graph traversal, evidence resolution or Notebook persistence.

## Local launch

Run from a trusted host with Python 3 and the two matching native executables:

```text
python workbench.py <R03 executable> <R03 host config> --legacy-worker <R02 executable> --legacy-config <R02 host config>
```

The adapter keeps one native R02 worker and one native R03 worker alive for the session. Chrysalis is loaded once in the R03 worker and reused. The host configuration supplies the host-authenticated principal, admitted domains and writable Notebook scope; callers cannot provide a principal. The deployment must protect that configuration and its database path. See `ORRAENIX-R03-HOST-CONFIG-TEMPLATE-V01.json` for the shape. Its placeholder paths are not usable configuration.

The tool list contains the inherited 36 operations plus `lexical_lookup`, `numerical_search`, `recall`, `graph_explore`, `evidence_collect`, `ner_extract` and `connection_propose`. The four existing exclusions remain excluded: `research_publish`, `agent_message`, `capability_invoke` and `maintenance_tick`.

All advertised schemas are closed and typed. The exported inventory is `ORRAENIX-R03-TOOL-INVENTORY-V01.json`; the compact 43-tool list is 54,330 bytes. Lifeboat resume requires an exact capsule revision and explicit item expansion; source-reference expansion is refused and must use source/evidence tools.

## Current operating limits

- Lexical lookup requires a separately admitted Chrysalis snapshot with a verified digest, generation, source manifest and domain permissions. The live Library generation currently exposed is BM25F and is not an interchangeable Chrysalis snapshot.
- Numerical search requires an admitted First Breath store, pinned generation and matching host query encoder. The R03 tool performs activation, authorized search, exact source resolution and release in one call; its live success path is still unqualified. Separately, ORRÆA LongMemEval Arm F completed 500 cases using disposable per-case stores, verified 5,000 source intervals, released all 500 stores, and ran a Chrysalis shadow lookup (496 complete, 4 incomplete) without changing the frozen A–E results. See `ORRAENIX-R03-FIRST-BREATH-LME-INHERITANCE-V01.json`; this is numerical evaluation evidence, not a persistent operational store or R03 remote-tool qualification.
- `ner_extract` returns an explicit unavailable result. The available Phoenix route performs full analysis, and no extraction-only source-bound route is admitted. The frozen GLiNER candidate is not promoted.
- Connection proposals write only a proposed Notebook record and never promote a canonical relationship.
- The connected remote catalog still has 36 tools. This local package has not been installed into that hosted catalog.

No live content, production database, model weights, encoder or vector store is included in this release package.

## Verification

`R03-SYNTHETIC-QUALIFICATION-RECEIPT.json` records the synthetic vertical slice. It covers inherited archive-search parity, actual stdio tool listing and calls, persistent worker reuse, exact source evidence, graph completion and budget cutoff, stale generation refusal, permission checks and noncanonical Notebook proposals. It does not qualify live Chrysalis activation, the R03 First Breath remote-tool path, semantic extraction or production authorization. The existing LongMemEval First Breath arm is recorded separately and was not rerun for R03.
