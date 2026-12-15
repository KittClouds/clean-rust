# Phoenix Sandbox ↔ Forge ↔ Kammi Library

## New-agent handoff plan · v01

**Date:** 2026-11-28

**Purpose:** Connect the isolated Phoenix sandbox to its analysis runner and the read-only Kammi Lab Library without disturbing the original Phoenix app.

**Status:** Detailed execution plan; no new benchmark or production promotion is authorized by this document alone.

## 1. Assignment

Work toward a reproducible, privacy-bounded Phoenix sandbox that can:

1. Keep the original Phoenix app and its workspace operating independently.
2. Run Phoenix document analysis through the sandbox's explicitly configured GLiNER/NLI analysis runner.
3. Query the Kammi Lab Library through its read-only MCP connection.
4. Use a local KAMMI language model for any private Enoch material.
5. Keep all new parsed documents, mentions, indexes, cache payloads, and graph products transient until a final winning run is approved.
6. Preserve complete metadata evidence for every successful, failed, deferred, and superseded attempt.

This plan distinguishes four systems that must not be conflated:

| System | Responsibility | Boundary |
| --- | --- | --- |
| Phoenix application and workspace | UI, documents, Reader, local chat state | Sandbox and original app remain separate |
| Forge analysis runner | Parsing, GLiNER/NLI, cache, frames, graph compilation | Candidate processing backend; no production promotion |
| KAMMI model provider | Conversation and tool-result summarization | Local provider required before private text is used |
| Kammi Lab Library MCP | Read-only retrieval of approved V3 research records and artifacts | It is a reference source, not the Forge parser or a write destination |

Reader/TTS is a separate subsystem. Its successful playback does not qualify the analysis runner, Library connection, or Forge output.

## 2. Controlling records

Read these first and preserve their precedence:

1. `FLIGHT_CLOSEOUT_DECISION_R1.md` — closes the current Enoch flight and sets its evidence and promotion limits.
2. `NEXT_RESEARCH_PASS_R2.md` — defines the next research questions; it explicitly says the agenda is not itself execution authorization.
3. `FORGE_ENOCH_FOLLOW_ON_LEDGER_R6.json` — consolidated current flight metadata and lineage.
4. `PLAN.md` and `README.md` — historical protocols and receipts. Use them to find exact runners and prior failures; do not let older proposals override the closeout or R2.

SHA-256 at handoff:

| File | SHA-256 |
| --- | --- |
| `FLIGHT_CLOSEOUT_DECISION_R1.md` | `d84d7ec3f7ba1b80e237eb65ae7b8569bf6d5cad4664f0cfdef12eea44c639a` |
| `NEXT_RESEARCH_PASS_R2.md` | `c12549d32a733c4f0b087d7db8f6ab6b90ba73a0b1568e3878dd30c336410268` |
| `FORGE_ENOCH_FOLLOW_ON_LEDGER_R6.json` | `8eafef1e9c2fecacda3382bb3ecad173e5e9033a1ff966facff2deb3f785f21d` |

## 3. Current state at handoff

Treat the following as reported or previously observed state, not as a substitute for a fresh preflight. Process IDs, endpoints, settings, and hashes can change.

### Phoenix apps and source tree

- Two Phoenix Native windows have been observed: the original installed build and a sandbox build from `C:\code land\clean-rust\phoenix-native\target\release\phoenix-shell.exe`.
- The original app uses a separate `speaker-qa` workspace and an explicitly configured analysis producer. The sandbox uses `C:\phoenix-data\kammi-mcp-sandbox\workspace-v1.json` and its own KAMMI SQLite database.
- The sandbox was reported restarted as PID `21080`. Re-discover the process and capture its current executable, arguments, start time, workspace, and log paths before relying on that PID.
- The shared `phoenix-native` source tree was heavily dirty at the last inspection: 44 modified tracked files, thousands of added lines, and numerous untracked files. Do not run `git reset`, `git clean`, broad checkout, stage, or commit commands. Do not rebuild the shared release target until the owner has frozen or checkpointed the working tree.
- This handoff adds only this Markdown file. Separate uncommitted UI changes already exist in `apps/phoenix-shell-proof/src/shell/reader/transport.rs`, `apps/phoenix-shell-proof/src/shell/reader/cast_panel.rs`, and `apps/phoenix-shell-proof/src/shell/atlas_control/overview.rs`. Those changes have not been built or tested and are not present in the running binary.

### Sandbox launcher, analysis, and Reader

- The owner reports that the sandbox launcher now passes `--producer`, `--ner-model-root`, and `--nli-model-root`, and writes `phoenix-shell.out.log` and `phoenix-shell.err.log` in the sandbox directory.
- The owner reports that the sandbox Reader config now points at `phoenix-breeze-voices-worker.exe` and the NVMe model copy. The prior config is backed up as `workspace-v1.reader.json.bak-20261128`.
- The owner reports that Alyssa read all three passages and finished with “Reading complete.” Treat that as a successful Reader playback report. Recheck it after any rebuild that changes Reader code or config.
- Analysis model warm-up in the sandbox and actual GPU operator placement have not yet been confirmed. Passing model paths or selecting a CUDA provider is not proof that operators ran on GPU.

### Library and KAMMI privacy

- The Phoenix MCP client defaults to the loopback endpoint `http://127.0.0.1:4196/mcp/v1`; its current default tool policy is read-only. Reconfirm the endpoint and tool allowlist from the running build.
- Previous live tests reported successful `connector_whoami`, board ping, Library search, record lookup, and artifact read. Repeat only the minimum read-only checks needed to bind the sandbox's current identity and service.
- The sandbox KAMMI settings previously showed OpenRouter `openrouter/free`. Verify current settings. Do not send Enoch text, parsed spans, or any private source content to OpenRouter or another remote model.
- The KAMMI SQLite store persists conversation messages. MCP receipts record query arguments and result hashes rather than raw Library result bodies, but this does not make the surrounding chat transcript ephemeral. Verify the exact current persistence behavior before corpus use.
- Never display, copy, log, or include `phoenix_native.token`, OAuth secrets, or other credentials in the handoff or receipts.

### Existing Forge results and scientific limits

- The source-view planner won four replicated Enoch B01 paired runs with exact planner parity. Its retained artifact is an offset-based source view, not a copy of Enoch text. Preserve it and its receipt unchanged.
- The existing Enoch source-view artifact is `artifacts/phoenix-forge-enoch-source-views-v01.bin` (SHA-256 `02fce97ebc786bedebe09f968f77774eb7e52749229b157eb977a64669dde972`). Its sidecar is `artifacts/phoenix-forge-enoch-source-views-v01.receipt.json` (SHA-256 `fe182c82142498d7b073b6c36456eb773d8dd620b558e5ba6fdb1c1fbb66c24a`). Both are prior winning-run artifacts; do not overwrite them.
- CPU NER is the exact implementation reference for regression comparisons; it is not semantic ground truth.
- CUDA has executed, but it is not qualified: the F01 R5 diagnostic found 4,421 shared mention identities, two identities unique to each provider, and one shared-coordinate label-set disagreement. Both CPU and CUDA differed from frozen B08. The diagnostic timing is not an accepted speed claim; operator-level placement and semantic quality remain unproven.
- The F03 transient CPU NER cache passed the recorded unchanged-refresh and tested insertion/deletion parity cases. That does not qualify incremental meaning frames or graph reconstruction.
- F04–F06 established repeatable evidence integration, but emitted zero semantic facts, roles, and semantic relationships by design. Semantic convergence is not qualified.
- The existing closeout requires independent human-adjudicated evidence for semantic-quality comparisons. Do not select CPU as truth merely because it is the reference implementation.

## 4. Frozen scope and data rules

The only natural-language corpus for this plan is:

`D:\1-story\1-Notes Central\1- Core story\Newest Data\1-clean data\Lore\part 2\World\1-rewrite\!1-notes\! V5 rewite\E notes\F notes\THE COMPLETE Enoch.txt`

The closeout records a source size of `329,220` bytes and SHA-256 `1fc90eda440053332599a1c88b4f89fae3174a4ded2129b2a3524e59019e40df`. Recheck both before any new run. A mismatch is a new source revision and requires a new frozen manifest; do not silently reuse an old receipt.

Do not access or index the Bible, other story or manuscript collections, Library documents, or KESTREL data in this campaign. KESTREL work is limited to a future interface and dependency-identity design.

Retention rules:

- During each attempt, keep source text, parsed documents, mentions, indexes, cache payloads, frames, and graph products in memory or explicitly disposable scratch storage.
- Do not put Enoch text or derived text-bearing products in KAMMI messages, SQLite history, MCP logs, stdout/stderr, crash dumps, profiles, receipts, or Library records.
- Use a local KAMMI model and a sandbox database/workspace that cannot persist private prompts or answers. If this cannot be demonstrated, stop before opening Enoch in the app.
- Preserve metadata-only success, failure, deferral, and supersession receipts: hashes, build/model/runtime identities, aggregate counts, timings, resource measurements, and bounded conclusions.
- Only after a final winning run and explicit owner approval may that run’s parsed documents be retained. Discard intermediate candidate outputs. Keep the pre-existing source-view artifact and all prior receipts unchanged.
- If receipts are later reconciled to V3, send only scrubbed metadata receipts through an approved write path. The Phoenix MCP Library endpoint is read-only; do not attempt to use it for writes.

## 5. Required connection topology

```text
Original Phoenix app ── original workspace and runner (leave operating)

Phoenix sandbox app ── separate sandbox workspace
  ├─ Forge analysis runner ── GLiNER/NLI model roots
  ├─ KAMMI ── local llama.cpp provider for private work
  ├─ Library MCP ── read-only loopback V3 research retrieval
  └─ Reader ── recorded-voice-capable Breeze worker
```

The Library connection supplies references to KAMMI. It does not replace the Phoenix analysis producer, import Enoch automatically, or authorize writes. Forge is the candidate document-processing backend. Reader/TTS remains separate.

## 6. Work sequence and gates

### Phase 0 — Inventory and protect in-progress work

1. Re-read the three controlling records and verify their hashes against Section 2.
2. Capture fresh process inventory for both Phoenix apps: PID, full executable path, executable SHA-256, command line, start time, workspace, current logs, and open ports.
3. Record the sandbox launch script, Reader config and backup hashes, model/worker file hashes, current KAMMI provider/model, MCP endpoint, and database location. Check token presence and ACL without reading its contents.
4. Inspect `git status --short` and relevant diffs before editing or building. Preserve all existing modifications. Do not stage or commit other work.
5. Use an isolated Cargo target under `D:\phoenix-target-overgraph\...` for Forge runners. Do not overwrite the release executable while the sandbox uses it. A sandbox UI rebuild must wait for a clean source checkpoint or use an explicitly isolated source snapshot.

**Gate 0:** both app identities and workspaces are recorded; no process was stopped; no dirty work was overwritten; no Enoch content was read by the agent.

### Phase 1 — Close the private-data path

1. Set the sandbox KAMMI provider to a verified local `llama.cpp` endpoint and model. Record only model path/identity and configuration hashes; never reveal API keys.
2. Ensure the sandbox chat database will not persist Enoch prompts or answers. Use a disposable workspace/database for the flight or implement and verify a non-persistent benchmark path.
3. Review stdout/stderr and diagnostic formatting using synthetic input. Ensure errors contain paths, stage names, and codes, not source excerpts or mention surfaces.
4. Keep remote Library retrieval separate from private Enoch inference. Do not send Enoch content to the Library MCP, OpenRouter, Gemini, ChatGPT, or any other remote service.

**Gate 1:** demonstrate local model routing and non-persistence with synthetic text, including a cold restart/readback of the sandbox database. If either property is uncertain, do not open the Enoch source.

### Phase 2 — Qualify the read-only Library connection

1. From the sandbox build, confirm the MCP endpoint is the intended loopback URL and inspect the tool list and read-only allowlist.
2. Call the authenticated identity tool and record provider, connection identity, scopes, and transport without exposing credentials.
3. Make one bounded Library search and one approved record/artifact read. Confirm the result is a tool response from the live service, not project context or remembered output.
4. Exercise the namespace-denial check using the established prohibited namespace case. Record the exact denial class/code.
5. Confirm there were zero Library writes, board posts, and corpus uploads.

**Gate 2:** live identity, allowed read, and negative boundary are all recorded for the sandbox connection. Do not infer that the Library contains the Enoch parse results.

### Phase 3 — Qualify the sandbox processing runner

1. Verify that the sandbox launch script supplies the producer, NER root, and NLI root together, and that every path resolves to the intended pinned files.
2. Open Atlas Control in the sandbox and record `configured`, `ready`, and `resident` states plus producer PID, warm receipt, and model-load timings.
3. Prove device execution from operator/runtime evidence. Record provider registration, operator placement, CPU fallback, runtime DLL identities, GPU utilization/memory, and free system RAM. A CUDA flag alone is insufficient.
4. Do not stop the original app or another foreground workload to create an idle GPU. If the predeclared resource threshold is not met, record `DEFERRED_GPU_BUSY` and retry in a fresh run after the workload naturally clears.
5. Use only a tiny synthetic document for the first end-to-end app-to-runner smoke. Confirm source coordinates and output identity survive the Phoenix boundary; keep the output disposable.

**Gate 3:** configured and warm runtime, evidenced device placement, source-coordinate smoke, and clean resource receipt. If CUDA output is not correct, retain CPU as the engineering reference and CUDA as an unqualified candidate.

### Phase 4 — Rebuild and verify the Phoenix UI integration

The following source edits are present but not live in the reported sandbox binary:

- `apps/phoenix-shell-proof/src/shell/reader/transport.rs`: failed narration status opens Playback Details.
- `apps/phoenix-shell-proof/src/shell/reader/cast_panel.rs`: the actual Reader error is above the voice cards.
- `apps/phoenix-shell-proof/src/shell/atlas_control/overview.rs`: workspace, KAMMI provider/model, and Library endpoint are shown in Atlas Control Overview.

1. Before building, establish a clean checkpoint of all intended source changes. The tree is broadly dirty and `cast_panel.rs` already contains voice-work changes; never revert or format the entire file without reviewing its diff.
2. Build the exact sandbox app from that checkpoint into a separate target location. Preserve the current running app until the new binary has a distinct path/hash and is ready to launch.
3. Verify the runtime cards display actual workspace, active provider/model, and the endpoint used by `McpClientConfig`; do not display secrets.
4. Trigger a synthetic Reader failure and verify the status button opens details and the actual error is visible before voice cards. Confirm the three-passage Alyssa playback still finishes successfully.

**Gate 4:** rebuilt binary identity is recorded; runtime cards match live config; both Reader error visibility and successful playback are verified; original Phoenix remains untouched.

### Phase 5 — Enoch-only correctness and semantic evaluation

Begin only after Gates 1–3 pass and the benchmark has explicit owner authorization.

1. Freeze source hash, model and tokenizer hashes, labels, thresholds, precision, window boundaries, provider versions, environment, and output-coordinate contract.
2. Before comparing CPU and CUDA semantics, create and freeze an independently human-adjudicated Enoch evidence set and scoring rules. Blind provider identity where practical.
3. Report exact CPU parity as an engineering metric separately from precision/recall and adjudicator disagreement. CPU is not the semantic oracle.
4. Diagnose the known CPU/CUDA identity and label-set mismatch before broad speed comparisons. Diagnose F02 batch identity drift under fixed shapes, masks, and boundaries before ranking batch sizes.
5. Integrate ALEX and GLiNER evidence through the common source representation, then produce Dynamic Chunking frames and graph facts/roles/relationships only when supported by evidence. Preserve unresolved identities and ambiguous relations; never invent output to meet a count target.

**Gate 5:** correctness and semantic scores are produced from frozen evidence, with unresolved cases and disagreement reported. No provider promotion based only on speed, self-agreement, or CPU parity.

### Phase 6 — Incremental compilation and performance loop

1. Carry forward only the qualified transient CPU NER cache behavior: unchanged refresh and the recorded insertion/deletion cases. Reconfirm its exact baseline receipt before extending it.
2. Extend cache dependencies one stage at a time through source binding, ALEX matches, meaning frames, evidence anchors, and graph assembly.
3. Exercise unchanged refresh, one-chapter edit/insertion/deletion, downstream offset shifts, and changes to model, dictionary, configuration, and graph rules.
4. For every incremental case, compare stable IDs, ordering, provenance, invariants, and outputs against a clean full rebuild. Measure avoided neural and reconstruction work, not just cache lookup latency.
5. Freeze candidate/control inputs and protocol before timing. Use interleaved paired runs, warmups, repeated trials, stage and end-to-end latency, peak RAM, GPU memory, resource availability, throughput, and exact output checks. Keep benchmark thresholds fixed before seeing results.
6. Preserve every success, failure, timeout, deferral, and superseded attempt under a new receipt filename. Do not overwrite historical receipts or omit failed attempts from the closeout.

**Gate 6:** full rebuild equivalence for all required edits/dependencies; repeatable performance advantage under the predeclared rule; no unexplained output drift or resource regression.

### Phase 7 — Final winner and retention

1. Select a winner only after semantic evidence, correctness, end-to-end performance, and resource gates pass. If none passes, report `NO_WINNER` and retain parsed data transiently only.
2. For the approved final winning run, persist only the parsed products explicitly allowed by the owner. Bind every retained artifact to the exact Enoch source hash, model/config hashes, runner build, and winning receipt.
3. Read back and hash-verify retained artifacts. Confirm no losing candidate parse, intermediate graph, raw source text, mention surfaces, or unauthorized corpus data remains.
4. Prepare a source-free lineage bundle of all success/failure/deferral receipts and sanitized logs. If an authorized V3 write path is designated later, publish only that metadata bundle; the sandbox MCP connection itself is read-only.
5. Do not switch the original app to Forge or modify production until a separate promotion decision is recorded.

## 7. Acceptance checklist

The agent’s closeout must state PASS, FAIL, DEFERRED, or NOT RUN for each item and cite the receipt or artifact:

- [ ] Original and sandbox process identities and workspaces are distinct and recorded.
- [ ] Sandbox launch arguments and model/worker hashes match the intended configuration.
- [ ] KAMMI uses the approved local provider for private work; no Enoch text entered a remote provider.
- [ ] No Enoch prompt or parse output persisted in chat SQLite, logs, profiles, MCP receipts, or Library records during experiments.
- [ ] Sandbox MCP identity, bounded Library read, and negative namespace denial were verified live.
- [ ] Analysis model warm-up, actual operator placement, CPU fallback, resource use, and output-coordinate checks are recorded.
- [ ] Reader details open correctly and Alyssa playback reaches “Reading complete.”
- [ ] CPU/CUDA semantic evaluation uses frozen independent adjudication; CPU is not called ground truth.
- [ ] Incremental stages match clean rebuilds for all required edits and invalidations.
- [ ] Every success, failure, timeout, and resource deferral has an immutable metadata-only receipt.
- [ ] Only the approved final winner’s parsed products are retained; all other parsed products are transient.
- [ ] No production runner, original workspace, V3 custody material, or out-of-scope corpus was modified or exposed.

## 8. Agent operating rules and closeout format

- Make small, reviewable changes; keep individual source files under 800 lines where practical. Prefer measured algorithm/data-layout improvements over clever low-level changes.
- Preserve all dirty work and historical attempts. Never perform broad cleanup or destructive rollback to get a clean build.
- Use unit, smoke, and performance tests required by the repository instructions, but do not run a long GPU campaign without a fresh resource preflight and an authorized protocol.
- If a step fails, keep its failure receipt, fix only the bounded cause, and rerun under a new attempt ID.
- Stop before private corpus use if local model routing, ephemeral storage, or source-free logging cannot be proved.
- Stop before model inference if required device/resource limits fail; do not stop unrelated live workloads to manufacture a benchmark window.
- Stop before any Library write, public exposure, production switch, corpus expansion, or retained parsed-data promotion unless that specific action is authorized.

Return one consolidated handoff containing:

1. Current process, binary, workspace, provider, endpoint, and model identities.
2. A phase-by-phase status matrix with PASS/FAIL/DEFERRED/NOT RUN and evidence paths.
3. Every receipt path and SHA-256, including failures and deferrals.
4. Semantic results against the frozen adjudicated evidence and separate CPU parity results.
5. End-to-end latency, per-stage timing, RAM/VRAM, device-placement evidence, and resource deferrals.
6. Exact transient-data cleanup and any final-winner retained artifact identities.
7. Confirmation that the original Phoenix app remained available and that production and out-of-scope corpora were untouched.
8. A clear disposition: `SANDBOX_CONNECTION_QUALIFIED`, `SANDBOX_CONNECTION_READY_WITH_GATES_OPEN`, or `SANDBOX_CONNECTION_BLOCKED_WITH_EVIDENCE`.

