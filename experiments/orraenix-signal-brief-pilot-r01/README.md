# ORRÆNIX Signal Brief Pilot R01

The local connection is `orraenix-signal-brief-pilot-r01`. It offers one argument-free tool, `orraenix_signal_brief_pilot_read`, for the synthetic Alignment project. The tool reads the maintained orientation, the open obligation and the exact evidence through the pinned Workbench adapter. It returns stable resource and revision handles, half-open source coordinates, the exact UTF-8 excerpt, its SHA-256 and a briefing fingerprint.

The fixture lives at `D:\orraenix-signal-brief-pilot-r01`. The pilot host config pins the fixture scientist to Library and Notebook with an empty write scope and functional execution disabled. The MCP wrapper exposes no generic tool forwarding. The existing Kammi registrations and Workbench source are separate from this pilot.

Run the local verification from this directory with `python verify.py`. The archived receipt records a read of four orientation entries, one pending obligation and 61 source bytes. It also verifies refusals for a mutation and a domain override, stable repeat reads, and unchanged SQLite database bytes. The first check encountered SQLite's Windows extended path spelling. The wrapper now compares actual file identity and the archived receipt is from the corrected check.

Remove only the pilot from local Codex discovery with `codex mcp remove orraenix-signal-brief-pilot-r01`.

## ChatGPT Work verification

The private Platform tunnel `orraenix-signal-brief-pilot-r01` was created with the linked ChatGPT workspace. The isolated Windows client is OpenAI's v0.0.22 release. Its archive matched the vendor digest `20dc25781971fdb99e6fe60fcdd154f1f1b49f4159438f5f63bb0e5e685727b1`. The local profile uses an ephemeral loopback health listener. Windows paths in its stdio command use forward slashes because the client's command parser treats backslashes as escapes.

Run `Start-PilotTunnel.ps1` in a visible Windows PowerShell window. Enter the dedicated Platform runtime key at the masked prompt. The launcher passes it to the tunnel client through the environment for this process lifetime. The stdio bootstrap removes key variables before it loads the verified pilot server. The only MCP surface is the single synthetic read. On startup the client writes the loopback health base URL to `D:\orraenix-signal-brief-pilot-r01\pilot-tunnel-health.url`.

The website plugin `ORRÆNIX Signal Brief Pilot R01` is connected through that tunnel. The app uses the linked workspace's tunnel access with no separate app OAuth for this synthetic fixture. The owner entered a one-day Platform key restricted to Tunnels Read and Use. The tunnel reported HTTP 200 for live and ready status.

The live website call and the one-time `ORRÆNIX Signal Brief R01 · Pilot check` both returned the local receipt's evidence digest and briefing fingerprint. The scheduler recorded one completed run and a finished schedule. The recorded start was about 97 seconds earlier than its nominal timestamp, so this run verifies scheduled tool access. Exact timing remains unverified.

Evidence is in `PILOT-CHATGPT-WORK-RECEIPT.json` and `PILOT-SCHEDULED-RECEIPT.json`. Future website calls depend on the local tunnel client running with a valid key.

## Routine checks

Run `python -B check_brief.py` in this directory for a model-free check against the archived baseline. It reads the current pilot once and returns only a status and fingerprint when the briefing is unchanged. Pass `--since` with the fingerprint of a later briefing to compare against that receipt. Changed results contain the complete briefing. Unavailable or noncurrent results are reported explicitly.

The workbench pilot's on-demand website tool remains the way to request the full read in ChatGPT. `PILOT-OPERATING-RECEIPT.json` records one fresh connector read, its measured response bytes, and the local check controls. Response bytes are not billed token measurements.
