"""Same independent audit build with the reviewed v4 implementation closure."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import build_audit_v1 as prior
import role_build_v3  # exact existing package, on prior's first frozen search root
prior.h.SCRATCH = Path(r"C:\rp02-audit-build-scratch-20261020-v2")
prior.OUTPUT = Path(r"C:\rp02-independent-audit-build-evidence-20261020-v2")
if __name__ == "__main__":
    raise SystemExit(prior.main())
