"""Chief metadata preparation for the two suspended-token AccessCheck proof."""
from pathlib import Path
import hashlib
import json

HERE = Path(__file__).resolve().parent
REPO = HERE.parents[2]
INBOX = REPO / "program-infrastructure/governance/inbox/20261020/rp02-projection-completion-v1"


def identity(raw):
    return "sha256:" + hashlib.sha256(raw).hexdigest()


def save(path, value):
    raw = json.dumps(value, sort_keys=True, separators=(",", ":")).encode()
    with path.open("xb") as stream:
        stream.write(raw)
    return identity(raw)


def main():
    binding = json.loads((INBOX / "TOKEN-DIAGNOSTIC-BINDING-v1.json").read_bytes())
    binding.update(schema="RP02_LPAC_ACCESSCHECK_BINDING_V2",
                   script_sha256=identity((HERE / "token_accesscheck_v2.py").read_bytes()),
                   v1_dependency_sha256=identity((HERE / "token_diagnostic_v1.py").read_bytes()))
    binding_path = INBOX / "LPAC-ACCESSCHECK-BINDING-v2.json"
    binding_id = save(binding_path, binding)
    operation = json.loads((INBOX / "TOKEN-DIAGNOSTIC-OPERATION-v1.json").read_bytes())
    source_files = {Path(p) for p in operation["source_files"]}
    source_files.update(p for p in HERE.iterdir() if p.suffix in {".py", ".json"})
    source_files.add(binding_path)
    operation.update(stage_id="RP02_SYNTHETIC_LPAC_ACCESSCHECK_PROOF_V2",
        attempt_id="rp02.synthetic.lpac-accesscheck-proof.v2",
        request_prefix="chief-rp02-lpac-accesscheck-20261020-v2",
        registration_root=str(INBOX / "lpac-accesscheck-proof-v2"),
        output_root=r"C:\rp02-lpac-accesscheck-20261020-v2",
        command=[operation["command"][0], "-B", str(HERE / "token_accesscheck_v2.py"), str(binding_path), binding_id],
        scope="Prospective validation mechanism amendment sha256:5248a4f13be3259e052923dcb04708846e4406b508b28aaae7208fa7bb77829d. Exactly two sequential never-resumed synthetic children, same frozen image/package SID with LPAC optout1 vs ordinary optout0. Documented AccessCheck on unchanged impersonation duplicates; fixed five-row positive/negative matrix, strict API-success/decision distinction, no privileges used, full identity/layout consistency. No class46 retry, native/private API, token adjustment, role work, private input/key or historical access. This proves only finite access semantics, never full isolation certification.",
        source_files=sorted(map(str, source_files)),
        operation_limits={"max_children_total": 2, "max_concurrent_children": 1,
            "child_never_resumed": True, "memory_bytes": 134217728,
            "cpu_rate": 2000, "cpu_seconds": 5, "wall_ms": 15000,
            "network": False, "historical_access": False, "model_execution": False,
            "signing_keys": False, "token_adjustment": False})
    oid = save(INBOX / "LPAC-ACCESSCHECK-OPERATION-v2.json", operation)
    print(json.dumps({"operation": oid, "binding": binding_id, "source_files": len(source_files)}))


if __name__ == "__main__":
    main()
