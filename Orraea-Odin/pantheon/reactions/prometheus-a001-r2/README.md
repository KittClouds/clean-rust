# PANTHEON-PROMETHEUS-a001-R2 · Layer I · The Living Wire

**Operation:** Ouroboros · **Campaign:** `ginger-kitsune-odin-lab-v01`  
**Scientific lead:** Luz · **Engineering lead:** Maeris  
**Engineering completion classification:** **`COMPLETE`** (Attempt `a002`; invalidated Attempt `a001` preserved and registered as `failed` per Section 20)  
**Authority:** `proposed` · **Scientific qualification:** **`HOLD`** · **Review:** `ai_only_self_audit`

---

## 1. Mission & Core Achievement
`PANTHEON-PROMETHEUS-a001-R2` establishes genuine, donor-native, causally isolated computational cooperation among four frozen Odin organs — **AXON** (`axon_tile`), **DENDRITE** (`dendrite_axon`), **QST-V3** (`qst-v3`), and **WALSHVEIL** (`walshveil`) — with explicit field-level ABI adapters, strict 8-owner state isolation, 18/18 mandatory causal preflight fixtures + 6/6 negative-control fault detections, 10/10 independent clean-room Python checks, exact transport conservation (`0` violations across `2.105 B` enqueued frames), `117/117` unchanged donor custody (`0/0/0`), and a full **600.059-second** monotonic 5-phase principal reactor (`14,899,685` trials, `1,907,159,680` environmental ticks, `10,127,519` independent histories, `255` distinct canonical configurations).

## 2. Build & Reproduction Commands
- **Native source:** `src/{abi_adapters,habitats,wire_engine,preflight,reactor}.odin`
- **Build command:**
  ```powershell
  & "C:\Tools\Odin\dev-2026-12\odin.exe" build "C:\code land\clean-rust\Orraea-Odin\pantheon\reactions\prometheus-a001-r2\src" `
    -collection:kitsune="C:\code land\clean-rust\Orraea-Odin\kitsune-fst\src" `
    -out:"C:\orraea-odin-target\pantheon\runs\prometheus-a001-r2\prometheus_r2_a002.exe" `
    -o:speed -microarch:native -vet -vet-nil-deref -vet-uninitialized -warnings-as-errors
  ```
- **Preflight only:** `prometheus_r2_a002.exe --mode=preflight`
- **Full 600 s principal reactor + replay:** `prometheus_r2_a002.exe --mode=reactor --seconds=600`
- **Independent Python verifier:** `python verify_prometheus_r2.py`

## 3. Deliverable Index
- **Architecture Contracts:** `DONOR-INTERFACE-MAP.md`, `ABI-ADAPTER-CONTRACT.md`, `INFORMATION-FLOW-CONTRACT.md`
- **Preflight & Verification:** `PREFLIGHT-RECEIPT.json`, `PREFLIGHT-NEGATIVE-CONTROLS.json`, `PREFLIGHT-FIXTURES-TRACE.json`, `PYTHON-VERIFICATION.json`, `DETERMINISTIC-REPLAY.json`
- **Scientific Reports:** `RESULTS.md`, `REACTION-ATLAS.md`, `TOPOLOGY-ATLAS.md`, `EMERGENCE-REPORT.md`, `DISCOVERY-LEDGER.md`, `FAILURE-LEDGER.md`, `INSPECTION-AND-CLEANUP.md`
- **Data Tables & Receipts:** `REACTION-POPULATION.csv`, `FUNCTIONAL-FRONTIERS.csv`, `PAIRED-ABLATIONS.csv`, `HABITAT-RESULTS.csv`, `HOLDOUT-RESULTS.csv`, `RETAINED-SPECIMENS.json`, `DONOR-INVOCATION-ACCOUNTING.json`, `TRANSPORT-CONSERVATION.json`, `RUNTIME-ACCOUNTING.json`
- **Custody & R02:** `CUSTODY-BASELINE.json`, `CUSTODY-RECEIPT.json`, `SOURCE-MANIFEST.json`, `ARTIFACT-MANIFEST.json`, `WORKBENCH-RECEIPT-PROMETHEUS-A001-R2.json`, and preserved invalidated `attempts/attempt1-invalid/` (`ATTEMPT1-FAILURE-RECEIPT.json`, `WORKBENCH-RECEIPT-ATTEMPT1-INVALID.json`).
