"""Pin the WTNS-005 development candidate and check the WTNS-004 parent."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import platform
import subprocess
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

PARENT = Path("D:/wtns004")
PARENT_MANIFEST = "9731cc24fac02784cee271639a346967c65a505a6f128eadcb7db9f85a1565a7"
SOURCE = Path(__file__).resolve().parent


def digest(raw):
    return sha256(raw).hexdigest()


def pin(path):
    return digest(path.read_bytes())


def load(path):
    return json.loads(path.read_bytes())


def parent_identity():
    freeze = PARENT / "v01-freeze"
    manifest_path = freeze / "manifest.json"
    assert pin(manifest_path) == PARENT_MANIFEST
    manifest = load(manifest_path)
    assert pin(freeze / "wtns-verify.exe") == manifest["verifier_sha256"]
    archive_path = freeze / "source.zip"
    assert pin(archive_path) == manifest["archive_sha256"]
    with ZipFile(archive_path) as archive:
        assert set(archive.namelist()) == set(manifest["source"])
        for member, expected in manifest["source"].items():
            assert digest(archive.read(member)) == expected, member
    assert pin(SOURCE / "incumbent_propose.py") == manifest["source"]["propose.py"]
    closeout = load(PARENT / "closeout.json")
    for name, expected in closeout["files"].items():
        assert pin(PARENT / name) == expected, name
    assert load(PARENT / "preservation.json")["wtns004_freeze_sha256"] == PARENT_MANIFEST
    return {"identity":manifest["identity"], "manifest_sha256":PARENT_MANIFEST,
            "source_archive_sha256":manifest["archive_sha256"],
            "verifier_sha256":manifest["verifier_sha256"],
            "lexical_proposer_sha256":manifest["source"]["propose.py"],
            "closeout_sha256":pin(PARENT / "closeout.json"),
            "closeout_file_digests_checked":closeout["files"]}


def case_receipts(root, binary_sha, parent_sha):
    results = {}
    for name in ("authority-audit", "authority-linked-replay"):
        receipt = load(root / name / "receipt.json")
        assert receipt["parent_sha256"] == parent_sha
        assert receipt["candidate_sha256"] == binary_sha
        assert receipt["synthetic_ephemeral_issuer_keys"]
        assert len(receipt["cases"]) == 38
        parent_pass = candidate_pass = 0
        for row in receipt["cases"]:
            for arm, arm_result in row["outputs"].items():
                assert arm_result["byte_exact_replay"]
                assert pin(root / name / f"{row['id']}.{arm}.output.json") == arm_result["sha256"]
            parent_pass += row["outputs"]["wtns004"]["pass"]
            candidate_pass += row["outputs"]["hardened"]["pass"]
        assert (parent_pass, candidate_pass) == (34, 38)
        results[name] = {p.name:pin(p) for p in sorted((root/name).iterdir()) if p.is_file()}
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path)
    parser.add_argument("artifacts", type=Path)
    parser.add_argument("comparison", type=Path)
    args = parser.parse_args()
    artifacts = args.artifacts.resolve()
    result = artifacts / "v01-freeze"
    parent = parent_identity()
    binary = args.binary.read_bytes()
    signed_audit = case_receipts(artifacts, digest(binary), parent["verifier_sha256"])
    comparison = load(args.comparison)
    assert comparison["max_regions"] == 24 and comparison["max_tokens"] == 2048
    assert len(comparison["cases"]["opened_wtns003"]["context"]) == 5
    assert len(comparison["cases"]["opened_wtns004"]["context"]) == 4
    assert all(case["same_menu_proposer_replay_equal"]
               for group in comparison["cases"].values()
               for arm in group.values() for case in arm.values())
    inputs = {}
    for branch, receipt_dir in (("opened-input", "opened-v02-lexical"), ("fresh", "fresh-lexical")):
        packet = PARENT / branch / "packet.json"
        packet_sha = pin(packet)
        assert packet_sha == load(PARENT / receipt_dir / "receipt.json")["source_packet_sha256"]
        for case in load(packet)["cases"]:
            for side in ("before", "after"):
                source = case[side]
                path = (packet.parent / source["path"]).resolve()
                assert path.is_relative_to(packet.parent.resolve())
                assert pin(path) == source["sha256"]
        inputs[str(packet)] = packet_sha
    smoke = load(artifacts / "cli-smoke/receipt.json")
    assert smoke["byte_equal"] and smoke["verified_all_selected_spans"]
    for filename, key in (("request", "request_sha256"), ("result", "output_sha256")):
        assert pin(artifacts / f"cli-smoke/{filename}.json") == smoke[key]
    current_smoke = load(artifacts / "cli-smoke-v02/receipt.json")
    assert current_smoke["byte_equal"]
    assert current_smoke["output_sha256"] == smoke["output_sha256"]
    assert current_smoke["selector_sha256"] == pin(SOURCE / "evidence_menu.py")
    assert current_smoke["menu_cli_sha256"] == pin(SOURCE / "menu_cli.py")
    pinned_results = {str(args.comparison.resolve()):pin(args.comparison)}
    for name in ("regressions.txt", "region-review.json", "cli-smoke/receipt.json",
                 "cli-smoke-v02/receipt.json"):
        pinned_results[str(artifacts / name)] = pin(artifacts / name)
    paths = [*SOURCE.glob("*.py"), *SOURCE.glob("*.md"), SOURCE / "Cargo.toml", SOURCE / "Cargo.lock",
             *SOURCE.glob("src/**/*.rs"), *SOURCE.glob("tests/**/*.rs")]
    members = {p.relative_to(SOURCE).as_posix():p.read_bytes() for p in sorted(paths)}
    runtime = {"python":platform.python_version(), "platform":platform.platform(),
               "rustc":subprocess.check_output(["rustc","-Vv"], text=True).strip()}
    result.mkdir(exist_ok=False)
    archive_path = result / "source.zip"
    with ZipFile(archive_path,"x",compression=ZIP_DEFLATED) as archive:
        for name, raw in members.items():
            archive.writestr(ZipInfo(name),raw,compress_type=ZIP_DEFLATED)
    (result / "wtns-verify-hardened.exe").write_bytes(binary)
    manifest = {
        "identity":"WTNS-005-v01-development",
        "stage":"development_candidate_frozen",
        "parent":parent,
        "archive_sha256":pin(archive_path),
        "verifier_sha256":digest(binary),
        "source":{name:digest(raw) for name, raw in members.items()},
        "runtime":runtime,
        "menu":{"variant":"context","max_regions":24,"max_regions_per_side":12,
                "max_tokens":2048,"max_region_tokens":320,"max_region_bytes":1800},
        "opened_input_packet_sha256":inputs,
        "development_result_sha256":pinned_results,
        "authority_fixture_files":signed_audit,
        "fresh_qualification_contact":False,
        "live_custody_contact":False,
        "prose_promoted_to_verified_documentary":False,
    }
    path = result / "manifest.json"
    with path.open("x",encoding="utf8",newline="\n") as handle:
        json.dump(manifest,handle,indent=2,ensure_ascii=False)
        handle.write("\n")
    print(path)
    print(pin(path))


if __name__ == "__main__":
    main()
