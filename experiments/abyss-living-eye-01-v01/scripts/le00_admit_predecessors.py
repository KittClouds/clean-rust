from __future__ import annotations
import hashlib, json, pathlib, shutil, subprocess
from datetime import datetime, timezone

ROOT = pathlib.Path(r"C:\code land\clean-rust\experiments\abyss-living-eye-01-v01")
EXP = pathlib.Path(r"C:\code land\clean-rust\experiments")
RES = ROOT / "results"
RES.mkdir(parents=True, exist_ok=True)


def sha256_file(path: pathlib.Path) -> tuple[int, str]:
    b = path.read_bytes()
    return len(b), hashlib.sha256(b).hexdigest()


def verify_r02_notes() -> list[dict]:
    pins = [
        ("abyss-living-eye-mathematical-pass-i-v01", "r-orraenix-4968fa4d4c1aa074fef646eb2232a99b3227371912c4d09f923ce448b598af57"),
        ("abyss-living-eye-mathematical-pass-ii-v01", "r-orraenix-22f13f104f755a520ed8884ac412b8a2a86cd3a1096419f3f2ec9b1d909512d8"),
        ("abyss-living-eye-mathematical-pass-iii-v01", "r-orraenix-1a9e35f451a7eae931de5bb57d3cf28a4a291a709770224638fb438d30f20724"),
        ("abyss-function-before-economy-standing-directive-v01", "r-orraenix-c301a81cdde0efcfacd6ccf1593d85e2859233c012c63ab3bb07ea94595bb9aa"),
        ("abyss-living-eye-01-owner-go-draft-v01", "r-orraenix-aa460cdb4066a66595aac9856ce9fcfb5ca15efb7f00bf746b0429f55435d39b"),
        ("abyss-living-eye-01-inheritance-receipt-v01", "r-orraenix-5fb88dcc0157bbf45e70a2f435a984b15ac5c7dbf0df1152ee5d239fb10c5d2f"),
    ]
    msgs = [{"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {"protocolVersion": "2024-11-05"}}]
    for idx, (lid, _) in enumerate(pins, start=2):
        msgs.append({
            "jsonrpc": "2.0", "id": idx, "method": "tools/call",
            "params": {"name": "orraenix_record_current", "arguments": {"domain": "notebook", "local_id": lid}},
        })
    p = subprocess.run(
        ["python", "-I", "-B", r"D:\orraenix-workbench-r02\workbench.py", r"D:\orraenix-workbench-r02\orraenix-workspace.exe", r"D:\orraenix-workbench-r02\website-agent.json"],
        input="".join(json.dumps(m) + "\n" for m in msgs),
        capture_output=True, text=True, encoding="utf-8", check=True, timeout=20,
    )
    out = []
    for (lid, expected_rev), line in zip(pins, p.stdout.splitlines()[1:]):
        r = json.loads(line)
        rec = json.loads(r["result"]["content"][0]["text"])
        rev = rec["current_revision_id"]
        out.append({
            "local_id": lid,
            "expected_revision_id": expected_rev,
            "actual_revision_id": rev,
            "revision_match": rev == expected_rev,
            "payload_bytes": rec["payload_length"],
            "payload_sha256": rec["payload_digest"],
        })
    return out


def verify_predecessors() -> dict:
    # 1. AF-01 and AFE-01 manifests
    af_man_path = EXP / "abyss-aperture-forge-01-v01" / "results" / "AF-23-ARTIFACT-SHA256-MANIFEST-V01.json"
    af_sz, af_sha = sha256_file(af_man_path)
    afe_man_path = EXP / "abyss-aperture-forge-01-afe01-v01" / "results" / "AFE-12-ARTIFACT-SHA256-MANIFEST-V01.json"
    afe_sz, afe_sha = sha256_file(afe_man_path)

    # 2. GF-05R artifact inventory & WBII readback
    gf05r_path = EXP / "abyss-our-space-gf-05r-v01" / "results" / "GF05R-ARTIFACT-INVENTORY-V02.json"
    gf_sz, gf_sha = sha256_file(gf05r_path)
    wbii_path = EXP / "abyss-wild-body-02-v01" / "results" / "WBII-PE-D24-ORRAENIX-REGISTRATION-READBACK-V01.json"
    wb_sz, wb_sha = sha256_file(wbii_path)

    # 3. Verify Wild Body admission bundle files
    wb_bundle = pathlib.Path(r"C:\orraenix-data\research-bundles\wild-body-admission-v01")
    wb_man = json.loads((wb_bundle / "SHA256-MANIFEST.json").read_bytes())
    wb_checked = 0
    wb_mismatches = 0
    for rel, meta in wb_man["files"].items():
        fp = wb_bundle.joinpath(*pathlib.PurePosixPath(rel).parts)
        if not fp.is_file():
            wb_mismatches += 1
            continue
        sz, dig = sha256_file(fp)
        wb_checked += 1
        if sz != meta["bytes"] or dig != meta["sha256"]:
            wb_mismatches += 1

    return {
        "af01_manifest": {"path": str(af_man_path), "bytes": af_sz, "sha256": af_sha, "expected": "5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0", "match": af_sha == "5e794d1a3b4a8d5826de9e9ed8a9481a778ce1cf91cfd4eb8d3703ee9ce36af0"},
        "afe01_manifest": {"path": str(afe_man_path), "bytes": afe_sz, "sha256": afe_sha, "expected": "1cd0e0e29453ec04a3806e37e6c506ad108f66f772112780e07b4c30be85c1b4", "match": afe_sha == "1cd0e0e29453ec04a3806e37e6c506ad108f66f772112780e07b4c30be85c1b4"},
        "gf05r_inventory_v02": {"path": str(gf05r_path), "bytes": gf_sz, "sha256": gf_sha},
        "wbii_registration_readback": {"path": str(wbii_path), "bytes": wb_sz, "sha256": wb_sha},
        "wild_body_admission_bundle": {
            "path": str(wb_bundle),
            "files_checked": wb_checked,
            "mismatches": wb_mismatches,
        },
    }


def main():
    d_usage = shutil.disk_usage("D:\\")
    c_usage = shutil.disk_usage("C:\\")
    g_usage = shutil.disk_usage("G:\\")
    r02_notes = verify_r02_notes()
    preds = verify_predecessors()
    assert all(n["revision_match"] for n in r02_notes)
    assert preds["af01_manifest"]["match"] and preds["afe01_manifest"]["match"]
    assert preds["wild_body_admission_bundle"]["mismatches"] == 0

    receipt = {
        "schema": "abyss.living_eye.le00.inheritance_admission.v1",
        "campaign": "abyss-living-eye-01-v01",
        "verified_at_utc": datetime.now(timezone.utc).isoformat(),
        "host_storage": {
            "C_free_bytes": c_usage.free,
            "D_free_bytes": d_usage.free,
            "G_free_bytes": g_usage.free,
            "admitted_build_target": r"D:\abyss-living-eye-01-target",
            "g_drive_untouched": True,
        },
        "pinned_r02_notes": r02_notes,
        "local_predecessors": preds,
        "unavailable_external_bundles": [
            {
                "artifact": "abyss_living_eye_mathematical_inheritance_v01.zip",
                "expected_bytes": 22412,
                "expected_sha256": "96d315406ee80c3c6ab3994efb27815c33bc6e91a8f00ecbe4a95208c9b4fa9f",
                "status": "UNAVAILABLE_ON_HOST",
                "reason": "Portable inheritance ZIP was not transferred to local filesystem (confirmed by R02 note abyss-living-eye-01-inheritance-receipt-v01). No fabricated historical replay claimed; fresh native Rust + independent Python implementations constructed from pinned R02 contracts and Owner GO.",
            },
            {
                "artifact": "ABYSS-LIVING-EYE-OWNER-GO-V01.md",
                "expected_sha256": "cb65a1da4def63215a2c4ef44fcdde0affd8f58d798db4935f8cdbe90738913f",
                "status": "UNAVAILABLE_AS_FILE_ON_HOST",
                "reason": "Full GO text delivered via prompt + R02 draft anchor abyss-living-eye-01-owner-go-draft-v01; standalone file absent from host.",
            },
        ],
        "result": "PASS_WITH_EXPLICIT_UNAVAILABLE_ARCHIVE",
    }
    out_path = RES / "LE00-INHERITANCE-AND-ADMISSION-V01.json"
    out_path.write_text(json.dumps(receipt, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
