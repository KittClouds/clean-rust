"""Versioned host correction; unchanged completed setup and deployed roles.

The original two prelaunch refusals remain immutable. This wrapper replaces only
the trusted host executable after independent review and exact new stage binding.
"""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import boundary_runner_v3 as v3

host = v3.v2.v1
original_binaries = host.binaries
host.EXERCISE = Path(r"C:\rp02-exercise-evidence-20261020-v3")
host.BINDING = host.CONTROL / "BOUNDARY-EXERCISE-BINDING-v3.json"


def binaries():
    records = original_binaries()
    manifest = host.b.load(Path(r"C:\rp02-host-boundary-build-evidence-20261020-v1") / "HOST-BINARY-MANIFEST.json")
    host.b.require(manifest["schema"] == "RP02_HOST_ONLY_BINARY_V1", "HOST_BINARY_SCHEMA")
    binary = manifest["binary"]
    host.b.require(Path(binary["path"]) == Path(r"C:\rp02-host-boundary-build-evidence-20261020-v1\bins\boundary.exe")
                   and host.b.digest_file(Path(binary["path"])) == binary, "HOST_BINARY_CHANGED")
    records["boundary"] = binary
    return records


host.binaries = binaries
if __name__ == "__main__":
    raise SystemExit(host.main())
