# Cast-to-TTS audit: r05 live app

Checked 2026-12-06, 21:00–21:02 local (UTC-05:00; 02:00–02:02Z on 12-07).
Read-only. No tracked file changed; nothing staged, committed, pushed, tagged or switched. No process stopped or started. No Library, Custody or credential material touched. No command sent to the app's control pipe. No build or test run. This file is the only new path (untracked).

Labels used below: **verified-live** (seen in the running system's files, logs or processes), **verified-in-code** (read in source; not executed), **assumed** (inferred, not observed).

R05 = `C:\code land\phoenix-library-shell-integrated-20261203` (the r05 source checkout). All `file:line` references are under R05 unless marked `clean-rust:`. R05's working tree equals commit `5d16cb29` (verified-live: `HEAD` is `5d16cb29`, status is clean).

---

## 0. Brief answer

1. The cast path that reaches TTS lives entirely in the Phoenix native shell's Reader. It does not use the Kammi Library or `kammi_v3_worker`. The "graph" is the in-app scene graph (speaker evidence published as graph generation v2) plus the entity registry.
2. **In the live r05 workspace the graph-to-voice path is switched off.** The entity voice ledger `entity-media-v1.json` does not exist, so the overlay returns nothing and no character voice reaches TTS. Every segment is narrated by the saved book voice, "Alyssa" (assumed for the per-segment detail; see §4).
3. Most cast failures are silent. The largest silent loss in code is that any save of a note orphans its manual cast, because the cast file is keyed to the exact note revision and content.

## 1. Reading of "r05" used

- **r05 = the Phoenix native shell build `phoenix-library-shell-integrated-20261203-r05`.** Staged at `C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r05\phoenix-shell.exe`, SHA-256 `4A95D569…CB8C92215` (verified-live). Its receipt `release-stage.json` names source commit `5d16cb29` and says it was built to `D:\phoenix-target-product-20260923\release\phoenix-library-shell.exe`. That built file exists and has the same hash (verified-live). That the binary was compiled from `5d16cb29` rests on the receipt, not a rebuild (assumed).
- **Running instance:** PID 28888, `phoenix-shell.exe`, started 2026-12-03 11:45:53, responding at check time. Its command line uses the r05 workspace `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\workspace-v1.json` and the r05 `reader-tts-storage-v1` (verified-live via `workspace-v1.reader.json`). Its executable hash matches the staged build (verified-live).
- **Not r05, also running:** PID 8412, `phoenix-shell.exe` from `phoenix-source-authority-r2-20261119`, workspace `C:\phoenix-data\speaker-qa-20260928\shortrun`. Only its command line was read (verified-live). It was not inspected further.
- **Branch note:** the task named `lexicon-chrysalis-first-flight-v01`. The clean-rust checkout (`C:\code land\clean-rust`) is on `dragonfly-lev-v01`. The r05 source is on `codex/phoenix-library-shell-integrated-20261203` at `5d16cb29`, clean (verified-live). The cast code under audit is not in clean-rust (§5, R13).
- **Source-of-truth copy:** all code findings below are from R05 at `5d16cb29`, not from `clean-rust:phoenix-native/`.

## 2. Cast-to-TTS path (hops, in order)

Each hop is verified-in-code unless marked.

**Graph side: where dialogue comes from**

1. Speaker evidence from the scene compiler: `crates/phoenix-app-core/src/scene_authority_v2.rs:319-330` (`speaker_evidence`, uses the Alex lexicon).
2. Revision gate: `crates/phoenix-app-core/src/appearances.rs:22-34` (`AppearanceKey::from_snapshot`). The active lease token must match, and the graph header's entry, `document_revision` and `content_hash` must match the lease. Otherwise it returns `None`.
3. Appearance index: `appearances.rs:154-166` (`AppearanceIndex::build`); `:212-215` groups dialogue rows per entity; `:307` `SpeakerEvidence::from_record`; `:322` `effective_speakers`.

**Voice link: where an entity gets a voice**

4. UI assigns a voice to an entity: `apps/phoenix-shell-proof/src/shell/bible/media.rs:155-157` (`MediaChange::Voice(Some(choice))`), then `:259-276` `save_entity_media` → `EntityMedia::update_owned`.
5. Ledger file: `crates/phoenix-workspace/src/entity_media.rs:385-386` puts it at `<workspace folder>\entity-media-v1.json`. Applied at `:318`. Read at `:142-163`; a **missing file is an empty ledger** (`:146-154`). Voices resolved per book at `:192-220`; unknown entities are skipped silently (`:204-206`).

**Reader start (UI → worker)**

6. `apps/phoenix-shell-proof/src/shell/reader/mod.rs:154-207` (`start_reader_document`). Refuses if the note is dirty (`:166-170`). `:177` refreshes the book voice. `:189-202` builds linked dialogue from `kernel_snapshot()` (empty if `None`, `:190-192`) and calls `worker::start_with_linked_dialogue(…, self.reader.selected_voice, …)`.
7. Linked dialogue: `reader/entity_dialogue.rs:11-13` (no story book → empty), `:14-16` (`EntityMedia::load` error → empty, no log), `:19-21` (no voice links → empty), `:22-24` (no index → empty), `:25-37` (rows of range, entity, voice).
8. Story book for the note: `crates/phoenix-workspace/src/story.rs:26-38`. A note with no explicit book gets `SingleNote(entry)`, so this lookup is not the blocker here.

**Narrator (book voice)**

9. `reader/mod.rs:339-352` (`refresh_reader_book_voice`), `:354-375` (`load_reader_voice_choices`). Saved book voice `voices/selected-<book>` (`crates/phoenix-reader-session/src/cast.rs:286-307`). Fallback to first choice: `mod.rs:372-374`.

**Worker run**

10. `reader/worker.rs:264` `Config::read` (`reader.json`, storage path `:124-148`).
11. `worker.rs:302-304` loads voices: `reader/voices.rs:162-220` (library, default "Calm narrator" when list empty) and `:224-247` (Supertonic styles, when Supertonic is configured).
12. `worker.rs:305-311` loads the saved manual cast `voices/cast-<document digest>` (`cast.rs:241-257`). A missing file returns `Ok(None)` (`cast.rs:243-245`).
13. **Graph overlay:** `worker.rs:313-318` calls `reader/entity_cast.rs::overlay` (`:46-143`):
    - empty linked lines → `None` (`:53-55`);
    - narrator = selected voice, else saved narrator, else first voice (`:58-60`);
    - one GPU engine per book (`:72-76`);
    - per segment: manual assignment wins (`:91-93`); eligibility (`:94-96`, `eligible` at `:163-185`: the segment must be exactly the quote plus quote marks or whitespace);
    - voice lookup and skips (`:97-113`: missing voice, Supertonic without config, engine conflict; all silent);
    - member added with the voice's name (`:114-129`; 256-member cap silent at `:120-122`);
    - assignment appended (`:130-133`);
    - member key = `blake3::derive_key(…entity-character/v1, entity id)` (`:152-154`).
14. Error handling: `worker.rs:313-317` turns an overlay error into `tracing::warn!` and no overlay. `:318` stores the **pre-overlay** saved cast in `explicit` (`Option::replace` returns the old value), so manual assignments persist only the saved cast, not overlay rows.
15. `worker.rs:319-340` `prepare`: on error with an overlay present, `:333-337` logs a warn and restores the saved cast, then prepares again. Silent to the UI.
16. Per-segment voice table: `reader/voices.rs:48-160`: narrator `:70-72`; per-segment resolution `:77-82` → `cast.rs:145-169` (unassigned → narrator; a span crossing a boundary → error); unknown voice → error `:88-90`; instruction `:109-117`; reference asset check `:118-130`; identity `:137` (`engines.rs:107-136`); slot `:144`.
17. Engines: `reader/engines.rs:71-106` (`for_plan`, same narrator rule `:77-79`); `:37-44` mixed Breeze and Qwen → error; `:45-68` opens GPU and CPU bundles; `:147-166` providers (warm Breeze adopted at `:151`).
18. Session identity: `worker.rs:349-365`. The session id hashes plan id and voice binding, so a changed voice table means a new session.
19. Job: `worker.rs:658-672`. Text = plan segment's spoken text. Voice = `voices[slots[segment]]` (`:670`).
20. Cache and request: `reader/prefetch.rs:76` (cache check), `:82-90` (`Request{instruction, seed}`), `:91-96` (Supertonic style path), `:98-108` (GPU `generate_voiced_streamed(request, job.voice.asset, …)`).
21. **The TTS call:** `crates/phoenix-tts-native/src/supervisor.rs:120-198`. Bounds incl. empty text `:131-144`; Qwen rule `:151-153`; identity and audio key `:154-158`; cache hit `:160-163`; header kind VOICED or plain `:171-173`; text, instruction, voice bytes sent `:185-198`.
22. Status label (GUI only): `worker.rs:711` `voice_name = voices[slots[p.segment]].name`. No log line records the voice.

**Manual cast (UI → disk)**

23. `reader/studio.rs:346-365`: "Assign {name}" buttons. The name is free text; the voice is the clicked button's choice.
24. `worker.rs:420-448` `Command::Assign`: narrator `:429-431`; `assign_passage` `:432-443`; message and cancel `:444-446` (the run ends; the user presses Listen again).
25. `reader/voices.rs:321-370` `assign_passage`: empty-name check `:332-335`; character key = `blake3(lower-case trimmed name)` `:336`; member update `:351-353`; assignment replace `:362-367`; save `:368` → `cast.rs:229-240` writes `voices/cast-<document digest>`.

**Graph identity note.** The Reader's graph is the in-app scene graph. The `kammi` reference on the Reader path is a UI flag only (`reader/highlight.rs:30`). `phoenix-kammi-store` and `workspace-v1.kammi-v2.sqlite` are not used by the cast path (verified-in-code).

## 3. Live observations

| Time (local) | Observation | Label |
|---|---|---|
| 2026-12-06 21:01:26 -05:00 | Check time. PID 28888 running, responding; started 2026-12-03 11:45:53. | verified-live |
| 21:0x | Executable hash = staged = `D:` built copy = receipt `4A95D569…CB8C92215`. | verified-live |
| 21:0x | Only child process of PID 28888 is `conhost.exe`. No Breeze, Qwen or Supertonic worker is running now (warm Breeze releases when idle). | verified-live |
| 2026-12-03 11:45:54 | Last write to stdout (`phoenix-20261203T164553931Z.out.log`). One line: `PHOENIX_SCENE_PUBLICATION_ACTIVE generation=5 registry_revision=2 nodes=6375 edges=8554 entities=86`. No tracing line since. | verified-live |
| 2026-12-06 20:32:54 | Last write to stderr (`…164553931Z.err.log`, 58 lines). Contains `PHOENIX_READER_STAGE` blocks, incl. `cast ms=1`, `bundles ms=596`, `first-audio ms=89`. Glow lines: `document=7 revision=1`, segments 16–19 `playing=true`, ending `playing=false` at segment 19. **Zero** lines matching WARN, warn, Optional, unavailable or "Reader stopped". The only "cast" matches are the `PHOENIX_READER_STAGE cast` timing lines. | verified-live |
| 2026-12-06 20:32:54 | Session file `reader-tts-storage-v1\sessions\e6deb321…` written, same second as the stderr write. Attributed to PID 28888: only it uses this storage (assumed). | verified-live / assumed |
| 2026-12-06 20:33:00 | `reader-tts-storage-v1\cache` last written. 61 files. Cache contains no voice names (0 matches for "Alyssa" and "Calm narrator"). | verified-live |
| 21:0x | `voices\`: **zero** `cast-*` files. Only `selected-232bf896…` (65 bytes, written 2026-12-03 11:41:55). | verified-live |
| 21:0x | Decoding `selected-232bf896…`: bytes 33–64 = fingerprint `5b4ba1ec…`, a profile file in `voices\`, text "Alyssa" / "Reference voice from the supplied Alyssa recording." | verified-live |
| 21:0x | `entity-media-v1.json` **absent** anywhere under the r05 data root (recursive search). `entity-registry-v1.json` is present (2026-12-03 02:28:33). | verified-live |
| 21:0x | Active entry 7 = "Quicksave Chapter Test" (`workspace-v1.json`). `documents-v1\0000000000000007.phxdoc`, 159,558 bytes, last written 2026-12-03 02:28:24. | verified-live |
| 21:0x | Quoted speech in that document (regex, approximate, **not** the planner): 912 quoted spans; about 480 share a sentence with narration, about 432 stand alone. | verified-live (approximate) |
| 2026-12-03 (PID 46952) | Playback receipts `playback-alyssa-first.json`, `-replay.json`, `-quicksave.json`: `UnmutedWithSignal: true`, peaks 0.95 / 0.95 / 0.81. Shows non-silent output from an earlier run. Does not identify the voice. | verified-live |
| 21:0x | Pipe `\\.\pipe\phoenix-native-agent-…` for PID 28888 is listed in `workspace-v1.json.agent-control-v1.json`. `phx app status` reports app and kernel metrics only; no Reader, voice or cast field (`phoenix-shell-proof/src/shell/agent_control.rs:218-243`). **Not queried.** | verified-in-code |

## 4. Requested versus received (live)

- **Requested by the graph:** none. No ledger, so `linked_dialogue` returns empty and `overlay` returns `None` (`entity_dialogue.rs:14-21`; `entity_cast.rs:53-55`). **verified-live + verified-in-code.**
- **Requested manually:** none. No `cast-*` file exists. **verified-live.**
- **Received by TTS:** the saved book voice, "Alyssa", for every segment. Basis: `selected-*` file, the narrator rule (`voices.rs:70-72`), and the `bundles` stage in the 20:32 run. **assumed.** The app records no per-request voice, so this cannot be checked from logs.
- **Mismatch observed in the live run:** none. The live state cannot produce a requested-versus-received mismatch, because no cast is requested. The risks in §5 are latent.

## 5. Mismatches and risks, ranked

Severity is for the user's expectation that a cast reaches TTS.

**R1 (High, silent) The graph-cast never reaches TTS in the live r05 workspace.** `entity-media-v1.json` is absent (verified-live), so `linked_dialogue` returns empty (`entity_dialogue.rs:19-21`) and the overlay is `None`. No warning is produced at any level (`entity_cast.rs:53-55` is a silent return). Impact: every character line is narrated by the book voice and nothing says so. Settle: see U4.

**R2 (High, silent) Any save of a note orphans its manual cast.** The cast file key is `digest("phoenix.cast-document/v1", DocumentBinding)` (`cast.rs:235-242`). `DocumentBinding` includes `revision` and `content` (`plan.rs:22-27`). After a save, `load_cast` looks up a new key and gets `Ok(None)` (`cast.rs:243-245`). The old file stays in `voices\`. No message. Not run live: no cast file exists, so the orphan path is unobserved. Settle: U5.

**R3 (High, silent) Attributed speech goes to the narrator.** `eligible` requires the planner segment to be exactly the quote (`entity_cast.rs:163-185`). The planner splits on Unicode sentence boundaries (`planner/segments.rs:9-22`) and has no quote-boundary split (no quote handling in `crates/phoenix-reader-session/src/planner/`, verified by grep). So `"Go!" Mara called.` is one segment and is narrated. Silent skips also occur for an unknown voice, Supertonic without config, an engine conflict (`entity_cast.rs:98-113`), and the 256-member cap (`:120-122`). Approximate live exposure: about half the quoted spans in document 7 (§3). Dormant until R1 is fixed.

**R4 (Medium, silent) Empty overlay on several error paths.** Any of these returns an empty overlay with no log: `EntityMedia::load` error (`entity_dialogue.rs:14-16`, a corrupt ledger is treated as absent); no kernel snapshot (`mod.rs:190-192`); no appearance index (`entity_dialogue.rs:22-24`). The revision gate (`appearances.rs:24-34`) also empties the overlay after any save until the scene graph is republished for the new revision. Republish timing not measured (U8).

**R5 (Medium, invisible to the user) Overlay failure is logged only to stdout.** `worker.rs:313-317` and `:333-337` log `tracing::warn!` and fall back to the saved narration. The subscriber is `tracing_subscriber::fmt()` (`apps/phoenix-shell-proof/src/main.rs:414-420`), whose default writer is stdout, so these lines land in `*.out.log`. The UI does not show that a graph cast was dropped. The live stdout has none (verified-live), which is consistent with no overlay (L1 is dormant).

**R6 (Medium, session-ending) An empty character name stops the whole Reader.** The "Assign" button checks only that a lease exists and the Reader is not finished (`studio.rs:346-365`). `assign_passage` rejects an empty name (`voices.rs:332-335`). The `?` at `worker.rs:432-443` ends `run`, so the status becomes "Reader stopped: Enter a character name" (`worker.rs:238-243`). Not run.

**R7 (Medium) Duplicate and ambiguous characters.** Manual keys are `blake3(lower-case name)` (`voices.rs:336`). Graph keys come from the entity id (`entity_cast.rs:152-154`). The same display name can therefore appear as two members. `validate` checks key uniqueness only, not name uniqueness (`cast.rs:113-125`). Typing "mara" against an existing "Mara" silently overwrites that member's voice (`voices.rs:351-353`). Not run.

**R8 (Medium, silent default) Missing book voice falls back to "Calm narrator".** If no `selected-*` file exists, the first voice is used. That is the built-in "Calm narrator", a designed Breeze voice with no reference (`voices.rs:21-25`, `:224-227` pushes Supertonic styles after it, `mod.rs:372-374`, `voices.rs:70-72`). Not hit live: the file exists.

**R9 (Low) Graph-derived members show the voice's name, not the character's.** `entity_cast.rs:123-128` sets `name: spec.profile.name`. The cast panel would read "Alyssa" as the character.

**R10 (Low) Saved narrator is partly ignored.** Unassigned passages use the selected book voice, not `cast.narrator` (`voices.rs:70-72`; `cast.rs:143-144` documents this). `assign_passage` writes the current book voice into `cast.narrator` (`voices.rs:350`). The stored narrator can drift.

**R11 (Low) Listening position resets when the voice table changes.** The session id includes the voice binding (`worker.rs:349-353`), so a new voice table opens a new session (`:358-364`). Two session files exist (verified-live), which fits this but does not prove it.

**R12 (Low, loud) A cast referencing a removed voice blocks the Reader.** `load_cast` errors on a missing voice file (`cast.rs:251-255`, `:323-337`), and `worker.rs:308-310` propagates it. The user sees a failure, not a silent change.

**R13 (Process) The clean-rust copy is not the r05 source.** Of 765 paths in both trees, 167 differ at HEAD. R05 has 130 paths clean-rust lacks, including `entity_cast.rs`, `entity_dialogue.rs`, `enrollment.rs`, `restart.rs`, `startup_buffer.rs`, `timeline.rs`, `warm.rs` and `crates/phoenix-workspace/src/entity_media.rs`. Clean-rust has 113 paths R05 lacks (none in reader, cast or TTS). Any reading, audit or edit of the cast in clean-rust is reading different code. (verified-in-code: tree comparison, HEAD blobs, scratch lists in the session scratchpad.)

**R14 (Process) Branch named in the task is not the checkout branch.** See §1.

**Positive checks (verified-in-code):** audio cache keys include voice identity (`supervisor.rs:154-158`, `prefetch.rs:76`), and voice bytes are sent per request (`supervisor.rs:190-198`), so a cast change does not reuse stale audio. Empty spoken blocks are rejected at plan time (`planner/render.rs:110-113`) and again in the native call (`supervisor.rs:137`). Mixed Breeze and Qwen books fail loudly (`engines.rs:37-44`).

## 6. Relation to the AutoCast plan (lead, not a fact)

The memory note `autocast-speaker-plan` (dated 2026-09-28, 68 days old) pins a five-slice plan. Against R05 at `5d16cb29`:

- Entity-keyed members: present (`entity_cast.rs:152-154`).
- Entity-to-voice links at book level, user assignments win, partial segment goes to narrator: present (`entity_cast.rs:91-96`; `entity_media.rs:192-220`).
- Revision-gated inferred dialogue: present (`appearances.rs:24-34`).
- Planner split at quote boundaries: **absent** (R3).
- Name "AutoCast": not used in the code (no matches in R05 source or docs).

## 7. Not verified, and what would settle each item

- **U1. Which voice each TTS request carried.** Nothing logs it; `voice_name` is GUI-only (`worker.rs:711`). Settle: a copy workspace run with a log line added in a test build, or capturing the worker request (`supervisor.rs:168-198`). Not done.
- **U2. That the 20:32 run used "Alyssa" for every segment.** Settle: a GUI check of the Reader voice label (needs computer-use access approval), or the U1 capture. Not done.
- **U3. Whether the live graph holds speaker evidence for document 7.** Settle: decode the published graph generation v2 pages under `scene-publications-v1`, or check via the note-stat command on the pipe (not sent). Not done.
- **U4. Whether a voice ledger ever existed for r05, and whether its absence is intended.** Settle: open the Bible entity-media view for this workspace (read-only), or ask the owner.
- **U5. R2 (orphaning on save) and R6 (empty name stops Reader).** Settle: a controlled run on a copy of the workspace, not the live one. Not run.
- **U6. That the `D:` build equals source `5d16cb29`.** Settle: rebuild `5d16cb29` in a clean worktree and compare SHA-256. Reproducibility unknown. Not run.
- **U7. Exact overlay-skip rate for document 7 (R3).** The 912 and about 480 figures are a regex, not the planner. Settle: run `plan_markdown` on document 7 and count skips. Needs a build. Not run.
- **U8. How long the overlay stays empty after a save (R4).** Settle: time from an edit to the next `PHOENIX_SCENE_PUBLICATION_ACTIVE` on a copy. Not run.
- **U9. What PID 8412 reads or writes.** Its workspace is not the r05 one (verified-live, command line). Its storage was not inspected.
- **U10. Whether the r05 reader storage is written only by PID 28888.** Inferred from its command line and the single matching storage path. Settle: `Get-Process` and file-handle inspection for PID 8412 against r05 paths.

## 8. Method and limits

- Source read from R05 working tree, clean at `5d16cb29` (verified-live).
- Live state read from files, process list, command lines, hashes, logs and storage. The control pipe was identified but not queried. No screenshots taken.
- Storage decoded by byte offset: `VoiceChoice` is id (32 bytes), revision (varint), fingerprint (32 bytes); profile files are named by fingerprint hex.
- Document-7 quote counts are a regex approximation. They are not planner output.
- Scratch lists (tree blobs, path sets) are under the session scratchpad: `C:\Users\shuga\AppData\Local\Temp\claude\s\322968885530\scratchpad\`.
