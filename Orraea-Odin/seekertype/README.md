# SeekerType

SeekerType is a native Windows note editor written in Odin. It rebuilds the Velotype editor and the Phoenix extensions as one modular program: block editing, the selection toolbar, entity tags, semantic highlights, narration highlights, agent document operations and lease-based saves, with a live story graph, local AI models, a reading voice and an AI helper that works on the page. It has no Rust, no GPUI and no web view. It draws with Direct2D and DirectWrite through hand-written COM bindings, and it reads and writes plain Markdown files.

Status: **proposed / HOLD**. Attempts `seekertype-a001` to `a005` are registered in the ORRÆNIX Library. The work after a005 (the Kammi page, voices, Hall of Chronicles, saved layout, the seam check of 2026-12-24, and the Tiles view) is not registered. Review so far is AI-only (Claude); no human has reviewed it.

![Note view](evidence/01-note-view.png)

## Build and run

```powershell
.\build.ps1            # every package's tests, then the app -> C:\seekertype-target\seekertype.exe
.\build.ps1 -AtlasBench # also writes results\atlas-bench-*.json
.\build.ps1 -Bench     # also writes results\bench-2000.json and results\bench-20000.json
.\build.ps1 -Run       # build, then start the app
```

Toolchain: Odin `dev-2026-12`. All packages build with `-o:speed -microarch:native -vet` and bounds checks on.

```powershell
C:\seekertype-target\seekertype.exe --workspace D:\Notes --open "Chapter 1.md"
```

The workspace is a folder of `.md` files, scanned four levels deep. Without `--workspace`, SeekerType uses `SEEKERTYPE_WORKSPACE`, or else `%USERPROFILE%\Documents\SeekerType`, and creates a Welcome note if the folder is empty. SeekerType keeps its own state in `<workspace>\.seekertype\`:

| File or folder | Purpose |
|---|---|
| `entities.tsv`, `ner.tsv` | entities you tagged (`Kind<TAB>surface<TAB>label`); entities the finder found, per note |
| `ids.tsv`, `revisions.tsv` | the stable id of each note and folder (it survives a rename), and each note's revision |
| `layout.txt`, `graph-style.txt` | panel sizes and what is open; graph colours and view |
| `atlas/`, `atlas-review.log` | compiled graph scenes (rebuilt when missing); your decisions on proposed relations |
| `memory/`, `memory-index.tsv` | the memory store that recall searches |
| `reader.tsv` | voice, speed, casting and listening bookmarks |
| `kammi/`, `agent-page/` | Kammi's conversations, board and unsettled page changes; requests and replies for other agents |
| `hall/`, `hall-recovery/`, `hall-selection.json` | Hall of Chronicles working files, unsaved chapter drafts, the last chapter opened |
| `trash/` | deleted notes and folders, until you undo |
| `agent-inbox/`, `agent-done/`, `agent-rejected/` | agent drafts (see below) |

## Layout

```
core/     package seeker_core     document model, Markdown, editing, history, page agent, reader and layout logic (no OS calls except workspace I/O)
gfx/      package seeker_gfx      Direct2D / DirectWrite COM bindings, brush and label caches
scene/    package seeker_scene    the six graph spaces, compiled as in R08
backend/  package seeker_backend  Pharos ingest and graph, Syve lexical search, relation review
models/   package seeker_models   entity finder, Jina embeddings, memory recall, relation judge, Breeze voice, Kammi's model
library/  package seeker_library  read-only client for the ORRÆNIX Library
tiles/    package seeker_tiles    the benches and the map of the Tiles view, over the unchanged research tiles
child/    package seeker_child    helper programs that always end with the app
app/      package main            window, panels, input, workers, clipboard, Hall, agent inbox and page, benches
```

`core` never calls `gfx`, and `app` is the only package that does both. Each extension in `core` is a small module over the same `Editor`:

| Module | Velotype / Phoenix role | SeekerType |
|---|---|---|
| `document.odin`, `types.odin` | block tree | flat block array; each block holds visible UTF-8 text plus parallel per-byte `style` (bit_set) and `link` arrays |
| `markdown_block.odin`, `markdown_inline.odin` | Markdown import/export | CommonMark-style delimiter stack (flanking rules, rule of 3); export with minimal escaping; source map from visible offsets to source offsets |
| `editor.odin` | editing commands | insert/delete/split/merge, word motions, block shortcuts (`# `, `- `, `1. `, `> `, `[ ] `, ```` ``` ````, `---`), inline shortcuts (`**b**`, `*i*`, `_i_`, `~~s~~`, `` `c` ``) |
| `changes.odin` | (new) | block change log: every edit declares the block range it touches; consumers patch only those blocks |
| `history.odin` | undo | delta history: each step keeps only the blocks it touched (256 steps / 64 MiB); typing and deleting in one block coalesce |
| `block_commands.odin` | block commands | transform (Paragraph, H1–H6, lists, task, quote, callouts, code); insert (task, quote, callout, divider, code, table) |
| `entities.odin` | entity tags | registry with first-byte buckets, longest match first, word-bounded; skips code; the host validates a tag request (`Editor_Event`) before admitting it |
| `highlights.odin` | semantic + narration paint | separate paint layers tied to revisions; Off / Subtle / Vivid; source → visible projection with a report of requested / applied / unmapped / rejected spans |
| `narration.odin` | reader highlight | passage plan bound to a revision; sentence splitting; word highlight |
| `agent.odin` | agent document ops | Insert_After / Adopt / Remove with an anchor (revision, block id, offset), a kind allow-list, size limits, model id and a SHA-256 context digest; inserted blocks are Provisional |
| `workspace.odin` | lease-based saves | the lease is revision + BLAKE3 of the bytes on disk; a save fails with `Conflict` if the file changed since the lease was taken; writes go to a temp file, sync, then rename |

## Look

The colours, sizes and spacing come from the Velotype default dark theme (`theme.rs`) and the Phoenix shell and selection-toolbar constants:

- **Colours:** editor `#191919`, text `#f0efed`, links `#60a5fa`, selection `#1c3651`; shell canvas `#151718`, accent `#57e2bb`; toolbar `#091310` / `#245448`.
- **Type:** body 17 px with line height 1.6; headings 32 / 24 / 20 / 18 / 16 / 14 px.
- **Layout:** block gap 6, block padding 4 × 12, nested indent 20; the centred column shrinks between 1100 and 2200 px down to 58 % width.
- **Entity colours** are the Phoenix graph palette: Character `#2450e6`, Location `#00c48c`, NPC `#a855f7`, Faction `#17b7a3`, Event `#9a68ff`, Concept `#00a896`, Custom `#71817b`.

The text is Segoe UI, and code uses Cascadia Mono.

The evidence screenshots in `evidence/` were taken from the running app at 175 % scaling:

- `01-note-view.png`: header, lease label and highlights
- `02-selection-toolbar.png`: Paragraph menu, B I U S `<>`, Link, Tag, Copy and read-aloud
- `03-tag-panel-and-kammi.png`: tag kinds, custom kind, KAMMI drawer with mention counts
- `04-tag-applied.png`: "harbor" tagged as a Location from the toolbar; both mentions painted and the tag persisted
- `05-typing-save-sidebar.png`: typed text, a `## ` heading shortcut, Ctrl+S to REV 3, workspace sidebar
- `06-narration.png`: Listen; passage background plus the spoken word
- `07-agent-provisional.png`: an inbox draft inserted as provisional blocks, with Adopt / Discard
- `08-block-kinds.png`: callouts, ordered and nested lists, code with language, divider, Raw table, inline styles
- `09-large-note-end.png`: Ctrl+End then PgUp in a 3,000-block note
- `10-a002-list-enter-renumber.png`: Enter inside an ordered list that starts at 3; the list renumbers to 6 and the new item gets entity paint; KAMMI counts mentions
- `11-a002-undo-restores-list.png`: two undos put the list back to 3, 4, 5 and the note stats back to 19 blocks
- `12-a002-large-note-edit.png`: typing and Enter at the end of a 3,000-block note

The sample story text in these screenshots was written for SeekerType.

## Keys

| Keys | Action |
|---|---|
| Ctrl+S | save (notes also save after 1.5 s idle) |
| Ctrl+Z, Ctrl+Y / Ctrl+Shift+Z | undo, redo |
| Ctrl+B / I / U / E / D | bold, italic, underline, inline code, strikethrough |
| Ctrl+K | search every note (links are made from the selection toolbar) |
| Ctrl+0, Ctrl+1…6 | paragraph, heading 1–6 |
| Ctrl+Enter | toggle the task under the caret |
| Tab / Shift+Tab | indent or outdent list items |
| Ctrl+C / X / V | plain-text clipboard |
| Ctrl+N | new note |
| Ctrl+\ or F2 | workspace sidebar |
| Ctrl+J | right-hand panel (Inspector, Analytics, Kammi) |
| Ctrl+Shift+H | cycle highlight mode |
| Esc | stop the reader, clear the selection, or close a panel |
| Double / triple click | select word / block |
| Ctrl+click | open link (http, https and mailto only) |

While a text box in a panel has the keyboard, or the dock is on Full and hides the note, only Ctrl+S, N, O, J, K, \, Ctrl+Shift+H and F2 still act. The note's editing keys do nothing until you are back in the note.

## What is connected

Each row was used in the running app on 2026-12-24, on a throwaway workspace.

| In the app | Runs on |
|---|---|
| Graph, Story, Atlas control | `pharos-ingest`, `-substrate`, `-graph`, `-eyes`; `graph-render-v2` |
| Build graph (entities found in the open note) | `crystallis-ner` on the GPU |
| Search | `syve-bridge` for words, `bionic-jina` for meaning, fused into one list |
| Verdicts on proposed relations | `bionic-nli` |
| Memory recall (Kammi, Library, Your notes) | `orraea-memory`, `orraea-recall` |
| Research Library (Kammi, Library) and Library answers in chat | the R02 Workbench adapter, reads of the `library` domain only |
| Listen, Voice & Cast | `bionic-audio` (Breeze 2); a Windows voice when Breeze cannot load |
| Hall | the local Foxglove store, read only unless started with `--hall-owner-writes` |
| Kammi | MiniCPM5-2B under llama.cpp, from `C:\seekertype-target\kammi` |

Not connected: OpenRouter, and the Qwen and Supertonic voices. R08's separate graph window and its Narrative and Compare graph scopes are not built.

## The research Library

Kammi's Library tab has two sides: **Your notes**, and **Research Library**, which searches the ORRÆNIX Library and opens its records. In the chat, **Library · on** sends your next questions to the Library instead of the page. Kammi then answers from up to four records and lists them under the answer, each with its own status. Click one to read it.

- **It only reads.** SeekerType starts `workbench.py` with the agent identity `website-agent.json`. That identity could write elsewhere, so `library/client.odin` checks every request before sending it. Only `archive_search`, `records_list`, `record_current` and `source_read` pass, only for the `library` domain, and only with the arguments listed there. Kammi's model never chooses a tool or an argument.
- **What is sent** is the main words of what you typed in the search box or asked with Library on. Notes, the open page and earlier messages are not sent. Text that looks like a key or password is refused.
- **The Workbench logs those words**, with the time and the records found, in `C:\orraenix-data\telemetry\w0-read-traces.jsonl`. That is how the Workbench treats every reader; SeekerType leaves it alone.
- **A Library question can't change anything.** Kammi gets no page and no tools for it, and a tool call in the answer is dropped. Later page work doesn't see that answer either.
- **If nothing fits,** or the Library does not answer, SeekerType says so and the model is not asked.
- **The helper starts with the first search** and ends after 20 idle seconds, with the app, or if the app crashes.

## The Tiles view

**TILES** in the header covers the page with the research tiles, alive. Three benches run the tiles' own code, imported unchanged; the fourth tab is a map. TILES again, Esc or Close puts everything back as it was, and so does opening a note.

| Tab | Tile | What you do |
|---|---|---|
| Heal | `kintsugi-fano` | smash, scribble on or paint a picture of 32 × 32 cells; it mends itself, gold where it was broken, or gives up |
| Trick | `apate` against `qst-v3` and Apate's Shield | choose how many signs Apate may turn, and watch the listener name the key or miss it; compare with the same number turned by chance |
| Alive | `holotsugi-qst` | change the byte four bytes should hold, blur what they see, knock cells out; an ordinary program of the same size runs beside it |
| Map | all of them | every tile of `Tile-Tech`, and who uses whose code; click one for what it is and its status |

- **It is for exploring.** Nothing you do there is a test result, and nothing is written, registered or sent.
- **Keys:** Space plays and pauses, → takes one step, R plays the same again, 1–4 change the tab. They act while the view covers the page.
- **Same again is exact.** Every bench runs on its own numbers and writes down what your hand did. Alive replays the last 100 beats.
- **Apate thinks first.** Her search takes 0.3 to 10 seconds, depending on how many signs she may turn. It runs beside the window.
- **The map is a picture of one day.** `python -I -B tools/tile-map.py` draws it again from `Tile-Tech/tiles.json` and the `import` lines of the tiles; then build. A dot marked "Not in the catalogue" is imported by a tile or states a research status of its own.
- Only these tiles can be played with, and tiles cannot be wired to each other by hand.

## Agent inbox

An agent, or any local tool, writes a Markdown file into `<workspace>\.seekertype\agent-inbox\`. The first line can optionally name the model:

```
model: demo-agent
## Agent note

The ferry office keeps a second ledger.
```

Every 0.5 s, the open note takes the draft. The draft goes through `editor_execute_agent_op`, which checks the anchor revision, the kind allow-list, a limit of 64 blocks and a limit of 512 KiB. The blocks are inserted after the caret block as **Provisional**, marked by an accent bar. The file then moves to `agent-done\<name>.applied`, or to `agent-rejected\<name>.<error>`.

Provisional blocks are **never written to disk**. A save writes `editor_markdown_persisted`, which leaves them out, and Adopt in KAMMI makes them ordinary text. Unsettled changes are kept beside the note in `.seekertype/kammi/pages/` and come back when it is opened again.

## Agents on the open page

The open note is an agent's workspace. It has its own cursor, writes where you can watch, and strikes what it deletes; Keep or Discard settles both in one undo step, and the note's file changes only then.

- **Kammi**: MiniCPM5-2B under llama.cpp, from `C:\seekertype-target\kammi`, a child process that closes with the app. Chat, history, library, board and settings are in the KAMMI panel. Conversations are stored in `.seekertype/kammi/`.
- **Other agents**: put a JSON request in `.seekertype/agent-page/requests/` and read the answer in `replies/`. `HOW-TO.md` in that folder lists the operations. Hall chapters are not offered this way.

## Measured performance

These numbers come from `seekertype.exe --bench` on this machine at 168 DPI with a 1260 × 779 DIP editor viewport. Presentation is immediate (no wait for vblank), so each figure is layout plus D2D command recording plus `EndDraw` submit. The raw data is in `results/bench-*.json`.

| | 2,176 blocks, 439 KB | 21,754 blocks, 4.4 MB |
|---|---|---|
| Parse Markdown | 17.7 ms | 536 ms |
| Cold first frame | 17.7 ms (27 layouts) | 30.7 ms (27 layouts) |
| Warm repaint p50 / p99 | 0.77 / 2.29 ms, **0 layouts** | 0.54 / 0.86 ms, **0 layouts** |
| Scroll frame p50 / p99 | 0.85 / 1.58 ms | 0.73 / 1.26 ms |
| Selection drag | 0 layouts | 0 layouts |
| Keystroke (edit + frame) p50 / p99 | **0.74 / 1.33 ms** | **0.82 / 1.45 ms** |
| Enter, type, Backspace-merge p50 / p99 | 0.72 / 1.27 ms | 0.94 / 2.16 ms |
| Click elsewhere, then type p50 / p99 | 0.78 / 2.35 ms | 0.77 / 1.49 ms |
| Undo 256 steps (total) | 4.8 ms | 42 ms |
| Highlight mode switch | 11.1 ms | 29.8 ms |
| Peak working set | 63.9 MB | 98.8 MB |

How it stays fast:

- **Only blocks near the viewport get a DirectWrite layout**, within ±900 DIP. Other blocks carry an estimated height, and scrolling stays anchored to the first visible block.
- **A frame with no edits creates no layouts.** Layouts are cached per block and keyed by a content hash.
- **An edit touches only the blocks it changed** (a002). See below.
- **Measured text is cached.** UI labels go through a 256-entry measured-label cache, and each colour gets one brush, reused as a DirectWrite drawing effect.

Before lazy layout, the 2,176-block note took 156 ms for its first frame and 124 ms to switch highlight mode. Those runs are in a001's history, not in `results/`.

Warm repaint, cold frame and the mode switch vary by about ±30 % from run to run on this machine; `results/a002-repeat-*.json` holds three repeat runs of each size.

### a002: editing cost no longer depends on note length

In a001 every keystroke rescanned every block for entities and rehashed every block view, and every new undo group copied the whole note. a002 adds a **block change log** to the core:

- Every mutation calls `edit_begin(lo, hi)` before it runs, naming the blocks it may touch. `changed` then records a splice: old blocks `[lo, old_hi)` are now `[lo, new_hi)`.
- Consumers keep a cursor into the log and patch only the blocks a change names. There are three of them: entity paint (`registry_project_changes`), the block views (`splice_views`) and the KAMMI note statistics. A cursor that falls more than 64 changes behind, a note load, a registry change or a width/mode change gives a full rebuild instead.
- **Ordered lists** renumber only the list run around the edit (`renumber_range`). A list's first number is data, not derived, so when renumbering reaches past the edit, the undo entry widens to keep the old numbers.
- **Undo keeps deltas.** Each entry stores the touched blocks and how many blocks replaced them. Undo swaps the two ranges and returns its own change record.

Measured against the a001 code on the same machine (`results/a002-baseline-bench-*.json`, bench v2 with the same scenarios):

| | a001, 2,176 blocks | a002, 2,176 blocks | a001, 21,754 blocks | a002, 21,754 blocks |
|---|---|---|---|---|
| Keystroke p50 | 3.49 ms | 0.74 ms | 27.6 ms | 0.82 ms |
| Keystroke p99 | 4.23 ms | 1.33 ms | 41.9 ms | 1.45 ms |
| Enter / merge p50 | 4.42 ms | 0.72 ms | 56.0 ms | 0.94 ms |
| Click, then type p50 | 4.43 ms | 0.78 ms | 53.9 ms | 0.77 ms |
| Undo steps kept | 34 | 256 | **3** | 256 |
| Undo history size | 66.3 MB | 0.35 MB | 58.7 MB | 0.35 MB |
| Peak working set | 143.7 MB | 63.9 MB | 191.5 MB | 98.8 MB |

At 21,754 blocks, a keystroke's p50 phases are: edit 2.5 µs, entity paint 1.9 µs, layout 115 µs, paint 680 µs.

The bench checks its own result after the scripted edits: `verify_view_mismatches` and `verify_paint_mismatches` compare the incremental state with a from-scratch recompute. Both are 0 at both sizes, with 500 splices and only the initial full rebuild.

The a001 undo depth was a real defect: the 64 MiB cap held only 3 whole-note snapshots of a 4.4 MB note.

### a003: live Pharos atlas and graph renderer

a003 connects the editor to the frozen in-process `pharos-ingest` coordinator and `syve-bridge`, then presents its published cohort through `graph-render-v2`. Note text becomes source material, tags become Pharos entities, and graph mentions retain their evidence spans. Removing a tag rebuilds the backend because the entity registry is additive. The Atlas dock adds Graph, Story, Search and Atlas control views; the inspector exposes clickable evidence sentences. All six R08 spaces work in 3D and map views.

The six Odin layouts matched the R08 Rust compiler on 378 positions (1,134 coordinates); the largest coordinate difference was `5.722046e-06`. The preserved build log records 14/14 core tests, 3/3 scene tests, 1/1 backend test, a successful app build, and both AtlasBench runs. The real-window bench recorded zero GPU errors on an RTX 3080 with Vulkan. The test and bench commands were run in the original a003 session; this close-out did not rerun them.

| AtlasBench workload | Result |
|---|---|
| 2,000 paragraphs / 329,140 source bytes | search p50/p99 9.689/12.190 ms; tag 53.288 ms; untag rebuild 75.507 ms |
| 20,000 paragraphs / 3,278,487 source bytes | search p50/p99 9.761/11.176 ms; tag 346.787 ms; untag rebuild 469.543 ms |
| 20,000 paragraph cold phases | ingest/apply 520.067 ms; story 11.815 ms; scene 43.136 ms; six archives 43.286 ms |

The numbers above are single recorded AtlasBench outputs, not a repeatability study. The reported frame medians track 144 Hz compositor pacing and are not isolated renderer timings. In a003, tagging, untagging and cold start ran on the UI thread; a004 moved them to a worker. Fit leaves some margin around the 3D graph.

The nine a003 real-window screenshots are in [`evidence/`](evidence/): `a003-shot1.png` through `a003-shot4.png`, `a003-story.png`, `a003-search.png`, `a003-caps.png`, `a003-story2.png` and `a003-transit-map.png`. The sample note text is original to SeekerType. A003 remains **proposed / HOLD** after AI-only review; there has been no human review.

Exact source and result custody is recorded in [`SEEKERTYPE-SOURCE-MANIFEST-A003.json`](results/SEEKERTYPE-SOURCE-MANIFEST-A003.json) and [`SEEKERTYPE-A003-RECEIPT.json`](results/SEEKERTYPE-A003-RECEIPT.json), with a SHA-256 sidecar. The raw test output is [`build-log-a003.txt`](results/build-log-a003.txt), and the raw AtlasBench results are [`atlas-bench-2k.json`](results/atlas-bench-2k.json) and [`atlas-bench-20k.json`](results/atlas-bench-20k.json).

## A004: Tombstone untag, incremental story/scene, background worker, GPU timestamps

A004 keeps all six imported ORRÆA packages (`pharos-ingest`, `pharos-substrate`, `pharos-eyes`, `pharos-graph`, `syve-bridge`, `graph-render-v2`) completely untouched and optimizes SeekerType directly:

- **Tombstone untagging (`backend/backend.odin`):** `retired_entity_bitset` hides untagged entities and their mentions across Story, Scene, Evidence, and UI immediately in `< 0.03 ms` (`0` coordinator rebuilds). Re-tagging clears the bit immediately; idle background compaction (`backend_compact`) runs only when retired slots reach `>= 20%` or `>= 32`.
- **Incremental story & scene cache (`backend/backend.odin`, `scene/scene.odin`, `scene/layouts.odin`):** Per-note `Part_Story_Cache` caches chapters, paragraphs, mentions, observation edges, excerpts (copied into per-note text buffers so `blob_arena` growth cannot invalidate slices), and single-pass exact co-occurrence deltas; `splice_story_part` updates single-note edits in place. `scene_compile_space` + `scene_ensure_space` compiles only the active space on save (other five lazily on demand); `torus_layout` caches BLAKE3 jitter per `stable_id`; `hybrid_layout`/`caps_layout`/`transit_layout`/`hopf_layout` and `scene_assign_siblings` use flat arrays/role buckets/lookup tables; `scene_write_phxg2` uses O(n) counting sort, fixed vote array, 2-pass flat CSR, and direct writes into `archive_buf` with zero double-copy.
- **Background Atlas worker (`app/atlas_worker.odin`):** Cold start, saves, tags, untags, and idle compaction run off the UI thread (`WM_APP_ATLAS_DONE`). While `worker_busy` is true, the UI thread paints from cached counters without touching `a.backend`.
- **Hardware Vulkan GPU timestamps (`app/graph_panel.odin`, `app/atlas_bench.odin`):** Uses `graph-render-v2`'s `Gpu_Frame_Timer` (`compute_timestamp_writes` + render-pass `timestampWrites`) to separate true GPU cull/draw duration from 144 Hz compositor pacing.

Tests passed with Odin memory tracking enabled (`0` leaks reported): **14/14 core**, **4/4 scene** (R08 parity over 378 positions / 1,134 coordinates, worst `|odin - rust| = 5.722046e-06`, plus lazy-vs-full space parity), and **2/2 backend** (including tombstone/re-tag/compact and incremental-vs-fresh story/scene/edge parity).

| 20,000-paragraph metric (400 notes, 3,278,487 B) | A003 | A004 |
|---|---:|---:|
| Save refresh total p50 (apply + story + scene + archive) | 51.893 ms (sum) | **12.615 ms** (p99 18.970 ms) |
| Save `story_p50` | 7.973 ms | **0.651 ms** (12.2× faster) |
| Save `scene_p50` | 35.527 ms | **4.961 ms** (7.2× faster) |
| Save `archive_current_space_p50` | 7.058 ms | **5.998 ms** |
| Save `apply_p50` | 1.335 ms | 1.366 ms |
| Untag | 469.543 ms (full rebuild) | **0.0258 ms** tombstone / **9.572 ms** refresh (0 rebuilds; 502.697 ms idle compact) |
| UI-thread async dispatch | synchronous (~0.35–0.64 s block) | **0.0619 ms** |
| Cold `story` + `scene` | 11.815 + 43.136 = 54.951 ms | 44.584 + 6.372 = **50.956 ms** |
| 2K save refresh total p50 | 10.105 ms (sum) | **5.312 ms** (below 144 Hz frame) |
| Search p50 / p99 (30 queries, 720 hits) | 9.761 / 11.176 ms | 9.581 / 11.596 ms |
| 20K GPU render pass p50 (RTX 3080, 1985×1285, 115/115 ordered, 0 errors) | not separated (6.93–15.34 ms paced) | **1.873–3.028 ms** (cull **0.0042–0.0068 ms**) |
| 2K GPU render pass p50 (115/115 ordered, 0 errors) | not separated | **0.313–0.386 ms** (cull **0.0044–0.0063 ms**) |

Observed caveat: space-switch `engine_load_ms` measured `4.235 ms` on `HYBRID` and `17.704–23.613 ms` on `TORUS`–`SIEGEL` at 20K (vs. `6.389–8.837 ms` in A003); both are single recorded AtlasBench runs rather than a repeatability study. No automated UI test suite is present. A004 remains **proposed / HOLD** after AI-only review; there has been no human review.

Custody artifacts: [`SEEKERTYPE-SOURCE-MANIFEST-A004.json`](results/SEEKERTYPE-SOURCE-MANIFEST-A004.json), [`SEEKERTYPE-A004-RECEIPT.json`](results/SEEKERTYPE-A004-RECEIPT.json) (with `.sha256` sidecar), [`build-log-a004.txt`](results/build-log-a004.txt), [`atlas-bench-2k-a004.json`](results/atlas-bench-2k-a004.json), and [`atlas-bench-20k-a004.json`](results/atlas-bench-20k-a004.json).

## Saving many times (2026-12-24)

Measured with `tools/pipeline-bench` on generated notes of about 8 KB, words only, no models. Logs: `results/pipeline-*.log`.

| | Before | Now |
|---|---|---|
| Memory recall, one save after 120 saves of one note (400 notes) | 804 ms | under 0.1 ms; 49 ms when it does store |
| Private memory after those saves | 605 MB | 56 MB (109 MB if every save is stored) |
| A memory question no word matches, 400 notes (3.2 MB) | the program stopped | answers |
| Replaced note text after 3,000 saves (50 notes) | kept: 110 MB | let go of when idle: 27 MB, in 39 ms |
| A deleted note in the graph | still drawn | gone |
| Word index after a save, search open | on the window's thread: 98 ms at 400 notes, 453 ms at 2,000 | on the worker |

- `orraea-recall` indexes every stored revision of a note again each time it changes. So a note being written is stored at most once a minute, and always before a memory question. When old revisions outweigh the notes, memory starts again from the current notes in a new domain. The old one stays on disk and is no longer read. An existing workspace does this once at its next start, if it has enough old revisions.
- `orraea-recall` works in a fixed block of memory without checking whether it is full. The block now follows the size of the notes. Above 1 MB of notes, a question with no matching word no longer reads every note for parts of words.
- One save at 2,000 notes costs about 17 ms on the worker and does not grow with the number of saves.
- The two language models hold about 760 MB, of which the graphics driver keeps about 270 MB after they close.

## Known limits and deviations

These are stated plainly. None of them was hidden from the measurements.

- **Lease, not kernel.** The header reads `DOCUMENT LEASE / REV n / <BLAKE3-12>`, not Phoenix's `KERNEL LEASE`. There is no Phoenix kernel; the lease protects against changes on disk only.
- **Kammi runs a small model.** MiniCPM5-2B can get facts in your story wrong. That is why its changes wait for Keep or Discard.
- **Newer run records hold no findings.** The Library keeps each registered run's name, status and hashes. The write-up is in the Workbench's notebook, which SeekerType does not read. Kammi is told this and says so. Some older records show only a title.
- **The Library's own search does not find newer runs,** so SeekerType also matches the names of all runs. That list is refreshed every 30 minutes.
- **A Library answer is as good as a small model.** The numbers in it say which record it leaned on, not that it read it correctly. Open the record to be sure.
- **The reader speaks with Breeze 2.** It paints the passage being read; only the Windows fallback voice paints word by word. Cloning a voice from a recording, Qwen and Supertonic are not available.
- **The models need this PC.** They load from `C:\seekertype-target` and the frozen model folders. Without them the editor, graph and word search still work (`--no-models`). One running copy uses about 2.5 GB of memory, and Kammi's model about 3 GB of graphics memory while loaded.
- **Hall chapters are not in the graph, search or memory.** They open, read aloud and take edits, but saving is blocked unless you started the app with `--hall-owner-writes`; until then a draft is kept in the workspace.
- **Some edit paths still do linear work, without touching text.** That work is cheap and not text-proportional:
  - Inserting or removing a block moves the block array, which costs about 0.1–0.2 ms at 22K blocks. Undo pays the same, about 0.16 ms per step there.
  - A change in a block's height re-places the blocks below it, which is float arithmetic only.
  - Paint spans after an edited block shift by index.
  - The KAMMI mention counts scan the note's paint spans while the drawer is open.
  - Autosave writes the whole note after an idle pause (54 ms export at 22K blocks).
- **The undo cap counts steps, not bytes,** now that steps are small: 256 steps.
- **Some content stays as Markdown source.** Images, tables, HTML, footnotes and math are Raw blocks: shown and edited as source, and kept on a round trip. Tables are not rendered as grids.
- **Not implemented:** syntax highlighting in code blocks, IME candidate-window placement (IME text still commits), rich paste (paste is plain text), find/replace, spell check, a slash-command menu, dragging blocks, multiple windows. Kammi's and the other panel boxes have no text selection or undo.
- **Unsettled agent changes are never in the note's file.** They are kept in `.seekertype/kammi/pages/` and come back when you open the note again.
- **Backspace at the start of a heading removes its style**, as in Velotype. The cursor is at the start of the title when a note opens, so a stray Backspace there turns the title into plain text. Ctrl+Z brings it back.
- **Windows only** (Win32, D2D, DirectWrite, SAPI).

## Tests

`build.ps1` runs 76 tests: 40 in `core`, 11 in `tiles`, 4 in `scene`, 6 in `backend`, 7 in `library` and 8 in `models`. The `tiles` tests hold every bench against the tile called directly: healing against `kintsugi-fano`'s own `heal`, Apate's plan against her own replay and her published figure, the body against `holotsugi-qst` sighting by sighting, and every "same again" against the first run. The `library` tests use a stand-in adapter that can be slow, broken, oversized or dying; `-LiveLibrary` also reads the real Library. They run with Odin's tracking allocator (any leak fails the run). The model tests load the real models, one test at a time so that they fit on the GPU beside other programs, and skip themselves when the files are absent. The core tests cover:

- round-trip idempotence and inline styles;
- editing and history;
- block commands;
- source projection and tag admission;
- agent ops;
- narration plan;
- the workspace lease, including conflict on an external change;
- inline shortcuts;
- provisional blocks not being saved;
- **change-log soundness** (a002): a seeded random script of 600 edits drives every mutation path. After each edit:
  - every block outside the reported range must be unchanged;
  - a lagging cursor checks composed changes;
  - the document must be a fixed point of the global list renumbering;
  - incremental entity paint must equal a whole-document scan.

  No edit path may fall back to a full change.
- **delta undo** (a002): undo must restore the exact document captured when each entry opened, and redo the state after it. The oracle is a test-only probe compiled only under `odin test`.
- the page agent (writing, striking, Keep and Discard, drafts kept over a reopen), the reader timeline and Replay, the workspace tree, trash and restore;
- the graph toolbar's wrapping, which keys a panel's text box lets through, and the entity finder's result following a renamed note;
- a cursor that falls behind the 64-entry ring, or a note load, reads as a full change;
- undo memory on a 5,000-block note stays under 1 MB for 256 steps.

The build runs the property tests at 4 and 3 seeds. A stress run at 400 seeds each passed: 240,000 random edits for soundness and 160,000 for undo/redo. Its log is `results/a002-stress-log.txt`.

The app layer was checked by driving the real window with synthetic input, as recorded in `evidence/`. It has no automated UI test suite.

**Found during a002's visual check:** the KAMMI mention counts read the projection's scratch buffer. In a001 that buffer held the whole note; after a002 it held only the rescanned blocks, so the counts were wrong (Mara showed 0). The counts now read the semantic paint layer, and screenshot 10 shows correct counts.
