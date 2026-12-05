"""Independent audit build pinned to the host-correction source closure v5."""
from pathlib import Path
import sys
sys.dont_write_bytecode = True
import build_audit_v2 as prior
prior.prior.v1.SOURCE_CLOSURE = (prior.prior.h.REPO / "program-infrastructure/governance/inbox/20261020/"
                               "rp02-projection-engineering-v1/ROOT-SOURCE-CLOSURE-v5.json")
prior.prior.h.SCRATCH = Path(r"C:\rp02-audit-build-scratch-20261020-v3")
prior.prior.OUTPUT = Path(r"C:\rp02-independent-audit-build-evidence-20261020-v3")
if __name__ == "__main__":
    raise SystemExit(prior.prior.main())
