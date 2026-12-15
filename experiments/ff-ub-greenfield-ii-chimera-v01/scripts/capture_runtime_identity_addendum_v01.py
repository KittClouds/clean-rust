"""Post-run package inventory supplement for the Chimera v02 receipt."""

from __future__ import annotations

import hashlib
import importlib.metadata
import json
import platform
from datetime import datetime, timezone
from pathlib import Path


def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(block)
    return h.hexdigest()


def main() -> None:
    dist = importlib.metadata.distribution("gliner2")
    package_root = Path(dist.locate_file("gliner2")).resolve()
    modules = []
    tree = hashlib.sha256()
    for path in sorted(package_root.rglob("*.py")):
        rel = path.relative_to(package_root).as_posix()
        file_hash = digest(path)
        size = path.stat().st_size
        modules.append({"path": rel, "bytes": size, "sha256": file_hash})
        tree.update(rel.encode("utf-8") + b"\0" + size.to_bytes(8, "little") + bytes.fromhex(file_hash))
    packages = {}
    for name in ("gliner2", "torch", "torch-geometric", "transformers", "psutil",
                 "numpy", "tokenizers", "safetensors"):
        packages[name] = importlib.metadata.version(name)
    result = {
        "format": "CHIMERA_RUNTIME_IDENTITY_ADDENDUM_V01",
        "run_id": "chimera-identity-resolution-v02",
        "captured_utc": datetime.now(timezone.utc).isoformat(),
        "capture_timing": "post-run supplement; package identity was not included in the precontact inventory",
        "reason": "The preflight queried distribution 'gliner', while the executed first_light.py imports 'gliner2'.",
        "python": platform.python_version(),
        "python_executable": str(Path(__import__("sys").executable).resolve()),
        "packages": packages,
        "gliner2_distribution_root": str(package_root),
        "gliner2_python_module_count": len(modules),
        "gliner2_source_tree_sha256": tree.hexdigest(),
        "gliner2_modules": modules,
        "interpretation": (
            "This supplements but does not retroactively change the pre-run receipt. It records the installed "
            "package source after the completed run; no package installation or environment change was performed."
        ),
    }
    output = Path(__file__).resolve().parents[1] / "runs" / "identity-resolution-v02" / "RUNTIME-IDENTITY-ADDENDUM-v01.json"
    output.write_text(json.dumps(result, indent=2, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"status": "CAPTURED_POST_RUN", "gliner2": packages["gliner2"],
                      "module_count": len(modules), "output": str(output)}, indent=2))


if __name__ == "__main__":
    main()
