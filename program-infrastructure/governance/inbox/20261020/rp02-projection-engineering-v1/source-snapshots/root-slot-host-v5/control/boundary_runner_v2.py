"""Same exact boundary contract, consuming the role-separated V2 build."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import boundary_runner_v1 as v1
v1.BUILD = Path(r"C:\rp02-build-evidence-20261020-v2")
if __name__ == "__main__":
    raise SystemExit(v1.main())
