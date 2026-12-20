# Phase A live resource observation

Capture taken on 2026-12-12 from PID 35044 through local process counters and read-only `/health` and published generation manifests.

The process has a 2.15 GiB private-byte reading (2,312,806,400 B), a 1.01 GiB working set at capture (1,081,577,472 B), and a 3.12 GiB peak working set (3,347,152,896 B). The live library reports 25,483 indexed files and 1,250,971,364 indexed bytes. The hybrid runtime is enabled and loaded. Its work queue was empty and `hybrid_dirty` was false during this capture.

Five live generation directories were retained at capture. They each hold roughly 616 MB (615.8–616.2 MB). Their manifests report 36,196–36,220 spans, with 1–16 new embeddings per generation (2, 4, 4, 1, 16). Build times range from 18.7 to 25.7 seconds, and WILD-02 graph construction alone took 6.8–7.9 seconds. This directly supports repeated full-generation work despite embedding reuse. It does not establish that the disk files account for an equal amount of resident memory. Source: `receipts/LIVE-RESOURCE-OBSERVATION-V01.json`.

The last of the five, `live-20261212T195037802Z`, includes this commission's own draft. See `reports/WATCHED-ROOT-SELF-TRIGGER-FINDING-V01.md`.

The executable has ONNX Runtime loaded. The active engine source shows owned snapshot records, maps, quantized indexes, lexical state and graph passages. Their individual resident allocations have not yet been measured. The live capture does not isolate cold, idle, warm and publication memory states. Those measurements require the separately copied runtime.

The configured live-generation retention count is three, while CURRENT and PREVIOUS are protected from pruning. Five retained directories are consistent with that policy. Store disk usage was about 3.03 GiB.

## Corrections (2026-12-12, after review)

The first version of this report did not match its own receipt:
- working set was given as 1.66 GiB; the receipt records 1,081,577,472 B (1.01 GiB);
- spans were given as 36,193–36,204 and new embeddings as 1–4, copied from the earlier observation table; the receipt's five generations show 36,196–36,220 spans and 1–16 new embeddings;
- WILD-02 construction was given as 7.1–8.1 s; the receipt shows 6.8–7.9 s.

The conclusion (full-size generations for small changes) is unchanged.

## Limits

This is a point-in-time live sample. No service restart, query, refresh, store write or configuration change was initiated. Working set is not private memory. Component memory, disk traffic during a publication, and run-to-run variation remain to be measured on the copy.

## Append-only follow-up after watched-root relocation

The final removal publication after moving Phase A out of `experiments` is recorded in `reports/WATCHED-ROOT-SELF-TRIGGER-FINDING-V01.md`. It rebuilt a 615,935,425-byte generation with 36,204 spans and zero new embeddings in 18.77 seconds. Its reported peak working set was 3,075,604,480 bytes. This observation supersedes neither the earlier point-in-time process sample nor the historical generation measurements. It remains a whole-process peak, not component attribution.
