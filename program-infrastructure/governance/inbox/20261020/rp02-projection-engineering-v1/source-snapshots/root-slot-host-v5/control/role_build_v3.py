"""Versioned path-comparison repair build; prior build/setup attempts preserved."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import role_build_v2 as v2
v2.v1.h.SCRATCH = Path(r"C:\rp02-role-build-scratch-20261020-v3")
v2.v1.BUILD_ROOT = Path(r"C:\rp02-build-evidence-20261020-v3")
v2.v1.h.FIXTURES = Path(r"C:\rp02-fixtures-20261020-v2")
v2.v1.SOURCE_CLOSURE = (v2.v1.h.REPO / "program-infrastructure/governance/inbox/20261020/"
                        "rp02-projection-engineering-v1/ROOT-SOURCE-CLOSURE-v4.json")
if __name__ == "__main__":
    raise SystemExit(v2.v1.main())
