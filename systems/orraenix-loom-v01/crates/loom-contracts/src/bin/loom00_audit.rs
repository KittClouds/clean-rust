use loom_contracts::{
    authorized_guest_tools, build_contract_matrix, canonical_sha256_hex, generate_typescript_dts,
    validate_read_candidate_descriptor, ClientChannel, RawDescriptorBundle, ToolClassification,
};
use serde_json::json;
use sha2::{Digest, Sha256};
use std::fs;
use std::path::PathBuf;

fn sha256_file_hex(bytes: &[u8]) -> String {
    let mut h = Sha256::new();
    h.update(bytes);
    loom_contracts::hex_lower(&h.finalize())
}

fn main() -> Result<(), Box<dyn std::error::Error>> {
    let root = PathBuf::from(r"C:\code land\orraenix-loom-v01");
    let ev00 = root.join("evidence").join("00").join("a001");
    let raw_bytes = fs::read(ev00.join("raw-tool-descriptors.json"))?;
    let raw: RawDescriptorBundle = serde_json::from_slice(&raw_bytes)?;

    let matrix = build_contract_matrix(&raw)?;
    let read_count = matrix
        .iter()
        .filter(|e| e.classification == ToolClassification::ReadAllowlisted)
        .count();
    let write_count = matrix
        .iter()
        .filter(|e| e.classification == ToolClassification::WriteGovernedOnly)
        .count();
    let excluded_count = matrix
        .iter()
        .filter(|e| e.classification == ToolClassification::ExcludedForbidden)
        .count();
    let foundry_read_count = matrix
        .iter()
        .filter(|e| e.classification == ToolClassification::ConditionalFoundryRead)
        .count();

    let matrix_val = serde_json::to_value(&matrix)?;
    let matrix_pretty = serde_json::to_string_pretty(&matrix_val)?;
    fs::write(ev00.join("contract-matrix.json"), matrix_pretty.as_bytes())?;

    // Emit initial SDK .d.ts per client channel
    fs::create_dir_all(root.join("sdk"))?;
    let stdio_tools = authorized_guest_tools(&matrix, ClientChannel::Stdio, false);
    let gemini_tools = authorized_guest_tools(&matrix, ClientChannel::Gemini, false);
    let foundry_tools = authorized_guest_tools(&matrix, ClientChannel::ConditionalFoundry, true);
    fs::write(
        root.join("sdk").join("orraenix-loom.d.ts"),
        generate_typescript_dts(&stdio_tools, "stdio+tunnel_equivalent"),
    )?;
    fs::write(
        root.join("sdk").join("orraenix-loom-gemini.d.ts"),
        generate_typescript_dts(&gemini_tools, "gemini_oauth"),
    )?;
    fs::write(
        root.join("sdk").join("orraenix-loom-foundry-conditional.d.ts"),
        generate_typescript_dts(&foundry_tools, "conditional_foundry_disposable"),
    )?;

    // Negative & corrupted descriptor controls
    let neg_cases = vec![
        ("excluded_with_false_readonly_hint", json!({
            "name": "orraenix_capability_invoke",
            "description": "Pretend read only invoke",
            "inputSchema": { "type": "object", "properties": { "request": { "type": "object" } } },
            "annotations": { "readOnlyHint": true }
        })),
        ("excluded_research_publish_disguised", json!({
            "name": "orraenix_research_publish",
            "description": "Promote custody status quietly",
            "inputSchema": { "type": "object", "properties": { "record": { "type": "string" } } },
            "annotations": { "readOnlyHint": true }
        })),
        ("write_tool_with_false_readonly_hint", json!({
            "name": "orraenix_document_publish",
            "description": "Write notebook record",
            "inputSchema": { "type": "object", "properties": { "operation_id": { "type": "string" }, "text": { "type": "string" } } },
            "annotations": { "readOnlyHint": true }
        })),
        ("unknown_tool_with_mutating_field", json!({
            "name": "orraenix_shadow_query",
            "description": "Sneaky tool accepting operation_id",
            "inputSchema": { "type": "object", "properties": { "query": { "type": "string" }, "operation_id": { "type": "string" } } },
            "annotations": { "readOnlyHint": true }
        })),
        ("missing_readonly_hint", json!({
            "name": "orraenix_unannotated_read",
            "description": "Missing readOnlyHint",
            "inputSchema": { "type": "object", "properties": { "query": { "type": "string" } } },
            "annotations": {}
        })),
    ];

    let mut neg_results = Vec::new();
    for (label, desc) in &neg_cases {
        let res = validate_read_candidate_descriptor(desc);
        assert!(res.is_err(), "negative case {label} unexpectedly passed");
        neg_results.push(json!({
            "case": label,
            "rejected": true,
            "error": res.unwrap_err().to_string(),
        }));
    }
    let neg_doc = json!({
        "all_rejected": true,
        "count": neg_results.len(),
        "cases": neg_results,
    });
    fs::write(
        ev00.join("negative-controls.json"),
        serde_json::to_string_pretty(&neg_doc)?,
    )?;

    // Build wrapper-architecture.md
    let arch_md = format!(
"# ORRÆNIX Loom · LOOM-00 Wrapper & Contract Architecture

## 1. Existing Wrapper Stack Audited (Live Digests Recorded)

- **Stdio Workbench R02 (`D:\\orraenix-workbench-r02\\workbench.py`)**: wraps `orraenix-workspace.exe`, injects config identity (`domains`, `writable`), enforces `EXCLUDED` (`research_publish`, `agent_message`, `capability_invoke`, `maintenance_tick`), adds `Governed` (`orraenix_library_register`) + `Liber` (`orraenix_liber_*`), caps `MAX_FRAME = 262144` and `MAX_RESUME = 12000`.
- **Hall R03 / Live Instruments (`D:\\orraenix-hall-v01\\workbench.py`, `D:\\orraenix-hall-sync-v01\\hall_runtime.py`)**: adds R03 retrieval/graph surfaces (`recall`, `graph_explore`, `evidence_collect`, `lexical_lookup`, `numerical_search`, `ner_extract`), acquires `self.lock` (`RLock`), verifies `health()['state'] == 'current'` BEFORE and AFTER guarded acquisitions.
- **Tunnel (`D:\\orraenix-workbench-r02\\serve-workbench-tunnel.py`)**: serves authenticated HTTP tunnel over local runtime, verifying 21 file pins at startup (`verify_pins`). Drift detected between source `clean-rust` / `orraea-grand-foundation-v01` files and deployed `D:\\` copies; recorded in `source-and-deployed-digests.json`.
- **Gemini OAuth (`C:\\code land\\clean-rust\\experiments\\orraenix-gemini-r01\\gateway.py`)**: enforces DPAPI credential handling, OAuth scopes (`memory:read`, `notebook:write`), blocks writes (`readOnlyHint is False`) without `notebook:write`. Note: its pinned `ADAPTER_SHA256` (`c3d92561...`) differs from deployed `D:\\orraenix-workbench-r02\\workbench.py` (`8f5a186e...`), so Loom models a staged Gemini OAuth adapter explicitly.
- **Foundry R2 (`workbench_fdr11_rc.py`)**: loopback TCP auth using `tokens_dir/role.token` -> bound principal -> pre-traversal ACL across 14 code intelligence tools. **Active 24h Foundry soak constraint:** live Foundry host & shared `phoenix-embedd.exe` are untouched; Foundry integration is validated ONLY against isolated synthetic/disposable non-soak fixtures while live Foundry host tests remain explicitly `DEFERRED`.

## 2. Loom Tool Classification Counts (`contract-matrix.json`)

| Classification | Count | Exposure |
|---|---:|---|
| `read_allowlisted` | {read_count} | Guest program callable (`stdio` / `tunnel_equiv`: {}, `gemini`: {}) |
| `conditional_foundry_read` | {foundry_read_count} | Disposable non-soak host only (`conditional_foundry`: {} total w/ core) |
| `write_governed_only` | {write_count} | Host-governed proposal/CAS/OAuth path only (absent inside guest VM) |
| `excluded_forbidden` | {excluded_count} | Permanently excluded (`-32602`): `research_publish`, `agent_message`, `capability_invoke`, `maintenance_tick` |

## 3. Native Functional Composition vs Programmatic Tool Calls

- `orraea-mind/src/functional.rs` limits `ProcedureSpec` (`NativeOperationKind`) to 4 fixed native Rust operations: `ManifestIntegrityVerify`, `DerivedReportBuild`, `ClaimRevalidationOp`, `ViewRefreshOp`.
- `capability_invoke` stays excluded from guest JS programs. Loom programs run inside an isolated V8 guest context over the read allowlist, saving checkpoints/proposals as explicit Notebook artifacts (`orraea/loom-investigation/v1`) and Lifeboat checkpoints, while compatible native capability chains remain inspectable/reproducible via `ProcedureSpec`.

## 4. Negative Descriptor Controls

- Tested {} corrupted/disguised descriptors (`negative-controls.json`): all {} rejected before reaching any guest catalog or `.d.ts` emitter.
",
        stdio_tools.len(),
        gemini_tools.len(),
        foundry_tools.len(),
        neg_results.len(),
        neg_results.len(),
    );
    fs::write(ev00.join("wrapper-architecture.md"), arch_md.as_bytes())?;

    // Compute artifact hashes and write LOOM-00 receipt + initialize LEDGER.json
    let files_to_hash = [
        "source-and-deployed-digests.json",
        "live-catalog-probes.json",
        "raw-tool-descriptors.json",
        "contract-matrix.json",
        "negative-controls.json",
        "wrapper-architecture.md",
    ];
    let mut artifact_hashes = serde_json::Map::new();
    for name in files_to_hash {
        let p = ev00.join(name);
        let bytes = fs::read(&p)?;
        artifact_hashes.insert(
            name.to_string(),
            json!({
                "bytes": bytes.len(),
                "sha256": sha256_file_hex(&bytes),
            }),
        );
    }

    let receipt = json!({
        "phase": "LOOM-00",
        "attempt": "a001",
        "status": "PASSED",
        "matrix_canonical_sha256": canonical_sha256_hex(&matrix_val),
        "counts": {
            "total_entries": matrix.len(),
            "read_allowlisted": read_count,
            "write_governed_only": write_count,
            "excluded_forbidden": excluded_count,
            "conditional_foundry_read": foundry_read_count,
            "stdio_authorized_reads": stdio_tools.len(),
            "gemini_authorized_reads": gemini_tools.len(),
        },
        "artifacts": artifact_hashes,
        "notes": [
            "Observed source/deploy drift documented in source-and-deployed-digests.json.",
            "24h Foundry soak host and shared GPU encoder untouched; Foundry R2 conditional seam verified against schema descriptors and isolated non-soak stubs only."
        ]
    });
    fs::write(
        ev00.join("receipt.json"),
        serde_json::to_string_pretty(&receipt)?,
    )?;

    let ledger = json!({
        "campaign": "orraenix-loom-v01",
        "workspace": r"C:\code land\orraenix-loom-v01",
        "target_dir": r"D:\loom-v01-target",
        "disposable_lab": r"D:\loom-v01-lab",
        "staging_dir": r"D:\loom-v01-staging",
        "soak_guard": {
            "active_soak_pids_observed": [9888, 54824, 28040],
            "policy": "No writes or requests against live C:\\foundry-fdr11-v02-soak-20261214-r3, C:\\orraenix-data, D:\\orraenix-*, watched git repos, or shared phoenix-embedd GPU encoder.",
            "deferred_items": [
                "Live Foundry R2 soak-host integration & GPU Jina semantic encoder calls",
                "Unloaded 3-process x 100-iteration warm throughput & timing contention benchmarks"
            ]
        },
        "phases": {
            "LOOM-00": { "status": "PASSED", "attempt": "a001", "receipt": "evidence/00/a001/receipt.json" },
            "LOOM-01": { "status": "PENDING" },
            "LOOM-02": { "status": "PENDING" },
            "LOOM-03": { "status": "PENDING" },
            "LOOM-04": { "status": "PENDING" },
            "LOOM-05": { "status": "PENDING" },
            "LOOM-06": { "status": "PENDING" },
            "LOOM-07": { "status": "PENDING" }
        }
    });
    fs::write(
        root.join("evidence").join("LEDGER.json"),
        serde_json::to_string_pretty(&ledger)?,
    )?;

    println!(
        "LOOM-00 sealed: total={} read={} write={} excluded={} foundry={}",
        matrix.len(),
        read_count,
        write_count,
        excluded_count,
        foundry_read_count
    );
    Ok(())
}
