"""Chief-only exact synthetic-stage registration under mechanism amendment v2."""
from pathlib import Path
import sys

sys.dont_write_bytecode = True
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / "rp02_projection_engineering_v1"))
import register_stage as stage

stage.PARENT = "sha256:12a563fc0b6fef02033c2605eddb7e58706d8d2f856a656c0b7e8e6a7b264baa"

if __name__ == "__main__":
    stage.main()
