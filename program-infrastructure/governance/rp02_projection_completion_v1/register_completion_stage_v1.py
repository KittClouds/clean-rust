"""Chief-only binding of exact synthetic completion stages under owner approval.

This reuses the accepted local gateway and resource/lease policy. It does not
launch a workload, grant historical access, or change the existing Library.
"""
from pathlib import Path
import sys

sys.dont_write_bytecode = True
OLD = Path(__file__).resolve().parent.parent / "rp02_projection_engineering_v1"
sys.path.insert(0, str(OLD))
import register_stage as stage

stage.PARENT = "sha256:a744ef5a525fd4914da6258dfeac8a151888f28749ec0977238cab437ab6214e"

if __name__ == "__main__":
    stage.main()
