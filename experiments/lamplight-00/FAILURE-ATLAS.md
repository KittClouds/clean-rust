# LAMPlight Failure Atlas · Baseline R0

This list separates observed integration limits from model failures. A zero-hit result under a scoped Reader is not evidence that the wider Library has no matching record.

| ID | Observation | Classification | Evidence | Status |
|---|---|---|---|---|
| FA-00-01 | The installed desktop Reader exposes exactly three read-only tools and restricts V3 search to approved record keys. `QPS` returns the approved closeout; `ff-lfm3-09` returns zero. | Infrastructure scope, not LFM3 failure | Live Reader tool results; search basis is literal substring over approved V3 record key/title/summary | Confirmed |
| FA-00-02 | The natural agent missed the approved record when its first query was `QPS Gate C` (zero hits), then abstained after one search. | Model-directed query selection | `lamp-1795995178561-45128`; one search, 159-byte result, 2 model calls | Confirmed |
| FA-00-03 | The exact record-key question succeeded: the agent called `get_experiment` and returned the correct disposition and evidence hash, with redundant wording. | Positive native tool-use case | `lamp-1795995734159-10228`; one successful tool call, one evidence handle, 2 model calls | Confirmed |
| FA-00-04 | A conceptual question generated an exact-query miss, broadened to a hit, then attempted `read_artifact`; the host aborted on the MCP tool error instead of returning the error to the model. | Host recovery defect plus Reader artifact-scope limit | `lamp-1795995751930-5072`; search/search/read-artifact; failed receipt | Confirmed |
| FA-00-05 | A missing-detail question found the QPS record, inspected it, then attempted an artifact read; the host again terminated before the model could recover or abstain. | Host recovery defect plus Reader artifact-scope limit | `lamp-1795995779384-24312`; search/search/get/read-artifact; failed receipt | Confirmed |
| FA-00-06 | The question asking why the approach was not activated found the record after broadening, then hit the same artifact-read failure. | Conceptual retrieval with unavailable artifact path | `lamp-1795995959403-26692`; search/search/search/read-artifact; failed receipt | Confirmed |
| FA-00-07 | The deployment decision question succeeded with a search and exact-record read; the returned NO-GO disposition supported the answer. | Positive conceptual/negative-result case | `lamp-1795995982749-51764`; search/get; 3 model calls | Confirmed |
| FA-00-08 | The fixed one-shot control used the unchanged question, received zero hits, and generated a verbose answer that consumed the full 384-token cap while inaccurately narrating its tool history. | Retrieval and answer-faithfulness failure | `lamp-1795995235868-8932`; 1 search, 0 evidence handles, 384 completion tokens | Confirmed |
| FA-00-09 | The local Reader's `read_artifact` rejects the approved experiment key as “node is not a research artifact”; an opaque artifact ID is rejected as outside the approved Reader scope. Search/get do not expose a linked artifact key to this client. | Reader interface/scope mismatch, not artifact-content evidence | Read-only Reader error results; no artifact body retrieved | Confirmed |

This is a small behavioral pilot on one approved QPS record, not a broad Library benchmark. No aggregate answer-quality score is claimed. All R0 receipts contain metadata and hashes only; no document body, parsed corpus, answer text, or tool output was retained. The failed attempts remain in `runs/`.

## Post-baseline control checks

These are separately labeled implementation checks, not added to the untouched R0 model-behavior counts.

| Check | Result | Evidence |
|---|---|---|
| Deterministic identifier case | The unchanged query missed, the `QPS` term found one record, and exact `get_experiment` returned the record fields. No model server started. | `lamp-1795996381156-41512`; repeated against final release as `lamp-1795996672863-16288` |
| Deterministic conceptual case | The policy found no hit for the conceptual question; it abstained. This confirms the uppercase-token heuristic does not solve identifier-free retrieval. | `lamp-1795996381329-21132` |
| Direct zero-hit case | Host returned an explicit no-evidence abstention without starting LFM3. | `lamp-1795996405084-50588`; repeated against final release as `lamp-1795996673007-52204` |
| Error-only tool probe | Reader returned `tool_error`; the factual-answer guard correctly left the run failed because no successful Library read existed. | `lamp-1795996549200-20880` |
| Error after successful evidence | Search and exact-record read succeeded; `read_artifact` returned an error; the model received it as operation state, reported that no artifact text was returned, and the run completed without artifact content. | `lamp-1795996605121-27980` |

The error-after-evidence case validates the host handoff, not artifact access. The local Reader still exposes only three tools, and its current approved scope does not provide a discoverable linked artifact key or artifact-read access for this record.
