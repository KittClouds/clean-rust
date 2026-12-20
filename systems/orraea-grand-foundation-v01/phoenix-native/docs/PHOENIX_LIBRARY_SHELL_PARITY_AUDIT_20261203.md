# Phoenix Library shell parity audit and integration plan

**2026-12-03 · Disposition: Library shell fails Reader and Story Atlas parity.**

The green build is the UI and behavior reference. The red build is the Library-enabled candidate. Both displayed the same Quicksave manuscript: the saved document payloads were byte-for-byte equal (159,478 UTF-8 bytes, SHA-256 `9e05f34c517233cc3d7e6b5d4fc5eed2ba4fc723459c59ba20ad4d28bed3f802`). The green document is entry 3 in `C:/phoenix-data/speaker-qa-20260928/shortrun/workspace.json`. The red document is entry 7 in `C:/phoenix-data/kammi-mcp-sandbox/workspace-v1.json`. Local entry IDs, registry state, scene artifacts and Reader sessions differ.

## Running builds

| | Green reference | Red candidate |
| --- | --- | --- |
| Running process | PID 8412 | PID 51004 |
| Executable | `C:/phoenix-bin/phoenix-source-authority-r2-20261119/phoenix-shell.exe` | `C:/code land/clean-rust/phoenix-native/target/release/phoenix-shell.exe` |
| Executable SHA-256 | `c36e591824279e21842fa5e501b641e8ace08427264c9457b38b2949a9fd4d6f` | `9f5ddfc39875c9f35200b607e8aa9451ee5d2e2c898afe0903558ef0ae81a8ae` |
| Source evidence | Release manifest matches the binary hash and identifies clean commit `8df7cb62eb03f671d0c733252a3de89ea22a2eab` in `D:/phoenix-story-gate0-20261114` | Local release executable and a working checkout with existing edits. The exact source state used to compile this binary is unpinned. The inspected source agrees with the observed UI. |
| Graph startup | Explicit scene publication root and `--require-full-scene` | Startup log shows a registry-only scene. Quicksave later shows **Current** after its local analysis and publication. |

## What the side-by-side check established

| Feature | Green | Red |
| --- | --- | --- |
| Story Atlas and Reader together | **Pass.** Dock stayed under the full Graph while narration advanced. | **Fail.** Opened Quicksave's Story Atlas, then clicked Reader. The entire graph and its toolbar were replaced by the manuscript view. |
| Timeline and transport | **Pass for observed controls.** Timeline, elapsed and remaining time, previous/next, ±15 seconds, Cast, follow, voice, bookmark and details were present. Back 15 seconds moved paused playback from `0:24`, passage 5, to `0:09`, passage 3. The scrubber track was visible. Dragging the thumb was outside this check. | **Fail.** The compact bar has Listen/Resume, chapter navigation, voice, bookmark and details. It lacks the time scrubber, elapsed/remaining display and ±15-second controls. |
| Graph glow during narration | **Pass for visible behavior.** At `0:07` / passage 3 and `0:16` / passage 5, lit nodes visibly changed while the graph stayed in place. Pause held the position. Rewind changed the glow while paused. Reader was left paused after the check. | **Fail.** The graph vanishes on Reader open. The candidate source only projects narration ranges into the editor and has no `ReaderGlow` transport or renderer path. A chrome-only fix would still leave graph highlighting missing. |
| Local document analysis | Green shows 85 identities. | Quicksave's Atlas Control shows **Current**, 86 entities, 9,751 scene edges. The same manuscript bytes do not imply the same registry or scene generation. The identity count difference merits a matched-input comparison separate from the Reader repair. |
| Audible output | This check observed progression, seek and glow on screen. | The operator confirmed audible **Replay** on the short QA note. The earlier silent first Listen remains a separate open issue. |

## Source seams

- Layout. In the [red view](<C:/code land/clean-rust/phoenix-native/apps/phoenix-shell-proof/src/shell/view.rs:490>), `reader.open` selects an editor-only layout. The [gold view](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/view.rs:514) composes the editor or drawer first, then adds the Reader underneath. Preserve that composition in both docked and full Graph layouts.
- Transport. Gold [transport](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/transport.rs:142) dispatches time seeks to the [worker](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/worker.rs:506). Its [timeline](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/timeline.rs:15) learns clip durations. The worker seeds from cached clips, and unheard portions may still be estimated. Bring over the worker, cache, tempo and timeline dependencies together with the controls.
- Binding. Gold [Reader highlight](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/shell/reader/highlight.rs:25) checks graph document ID, revision and content hash against the Reader's saved lease. The [graph window](D:/phoenix-story-gate0-20261114/apps/phoenix-shell-proof/src/graph_window.rs:357) resolves the spoken byte ranges through the verified [source index](D:/phoenix-story-gate0-20261114/crates/phoenix-app-core/src/source_scope.rs:254). The [renderer](D:/phoenix-story-gate0-20261114/crates/graph-render-wgpu/src/renderer/reader_glow.rs:70) applies glow to bound passage, evidence and entity nodes. The Library shell's [highlight code](<C:/code land/clean-rust/phoenix-native/apps/phoenix-shell-proof/src/shell/reader/highlight.rs:21>) only paints editor text.
- Library. The red build's [Library surface](<C:/code land/clean-rust/phoenix-native/apps/phoenix-shell-proof/src/shell/kammi/lab_ui.rs:475>) and [MCP tool routing](<C:/code land/clean-rust/phoenix-native/apps/phoenix-shell-proof/src/shell/kammi/provider.rs:609>) are separate from the local document producer and Story Atlas. Preserve the Library's QPS search, artifact/record tools, history and Research Graph when adopting the gold shell. Verify which QPS route is selected with an actual tool response.

## Integration plan

1. **Start from the pinned gold source in an isolated checkout.** Capture the exact candidate source diff, including outstanding Reader and Kammi changes, before building. Build the gold baseline there first. Port the Library/Kammi integration and the candidate's verified TTS fixes into that baseline as reviewable changes. Keep the gold Graph, Story and Reader composition as the reference. The gold repo contains the known-good glow and scrubber commits (`1b180c88`, `70d15248`, `b7874369`, `216aa157`, `6e359789`) and the later source-authority fixes at the pinned release. Use these commits to identify dependencies and resolve overlaps.
2. **Keep the playback and graph binding together.** Carry the Reader session and cache contracts, timing/seek commands, source index, renderer state and shader as a set. Drive glow from the playable passage position and saved byte ranges. At graph command consumption, check document identity, revision, content hash and scene generation, so a queued event from a seek, document switch or republish cannot light nodes in a different scene. Clear or resynchronize the effect after scene replacement and Reader shutdown. Keep the Story Atlas as the narration target when the separate Library Research Graph is selected.
3. **Build a versioned candidate.** Use a separate output directory and executable. Launch with a copy of the Library test workspace, a private publication root and separate Reader and SQLite stores. Preserve the Library connection, the configured local models, the Breeze recorded-voice worker and the candidate's existing TTS fixes. Exercise the publication path from a saved note and again after a restart. Clone both the registry and publication inputs when comparing graph counts. Compare object bindings and topology only when those inputs are pinned.
4. **Run UI and source-level acceptance against Quicksave.** Record the build hash, test document hash, graph generation, Reader status and source range at each observation. Judge the highlight against the bound passage/evidence/entity IDs for that scene. Two matching screenshots alone cannot establish correct source binding.

| Acceptance check | Required result |
| --- | --- |
| Open Reader before and after Graph, in full and docked views | Graph retains the viewport, toolbar and camera. Dock stays usable with Voices or KAMMI open. |
| Fresh Listen, resume mid-note, Replay after completion | Fresh start and Replay produce audible output. Mid-note resume starts at the saved position. An end checkpoint has an explicit Replay path instead of a silent successful Listen. Use a human listener or capture the application's audio output. |
| Drag scrubber and use each ±15-second button, while playing and paused | Passage and elapsed time move to the requested position. Audio and graph glow follow that position. A paused seek stays paused. Include cached and uncached targets and end-of-note bounds. |
| Narrate several Quicksave passages with distinct bound nodes | Gold and candidate both show glow advance from one passage to the next. Validate actual node membership from each build's verified scene. Compare editor highlight when switching back to text. |
| Pause, resume, toggle follow, stop and close | Match the gold pause behavior (held glow and position). Resume advances the effect. Stop and completion clear the effect. Follow changes camera behavior without changing the bound node IDs. |
| Change notes, edit and save, republish a scene during playback or seek | Suppress glow until Reader lease and graph authority agree, then bind the new scene. Exercise a mismatched content hash and a same-revision document switch. |
| Check Library and local producer | Read-only QPS lookup returns the expected live record and evidence hash. Library Research Graph and saved history still open. Quicksave's local analysis publishes a current full scene and reloads after restart. |

This was a comparison and planning pass. The live actions were navigation and the gold Reader playback, pause and rewind, which moved its saved listening position. No application source or executable was changed. The candidate still needs the integration and acceptance checks above.
