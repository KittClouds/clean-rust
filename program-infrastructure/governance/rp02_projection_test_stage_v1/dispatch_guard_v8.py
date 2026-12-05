"""Chief dispatch contract for frozen V3 build replay plus Rust tests, version 8."""
from __future__ import annotations
import importlib.util
from pathlib import Path
REPO=Path(r"C:\code land\clean-rust")
GOV=REPO/"program-infrastructure/governance"
INBOX=GOV/"inbox/20261021/rp02-projection-boundary-v2"
ENG3=GOV/"rp02_projection_engineering_v3"
ENG4=GOV/"rp02_projection_engineering_v4"
HERE=GOV/"rp02_projection_test_stage_v1"
BASE_PATH=ENG3/"rp02_local_dispatch_guard_v3.py"
spec=importlib.util.spec_from_file_location("rp02_test_base_dispatch_v3",BASE_PATH)
if spec is None or spec.loader is None: raise RuntimeError("BASE_DISPATCH_UNAVAILABLE")
_BASE=importlib.util.module_from_spec(spec); spec.loader.exec_module(_BASE)
_BASE.SOURCE_CLOSURE=INBOX/"RUST-V3-SOURCE-CLOSURE-v6.json"
_BASE.SOURCE_SNAPSHOT=INBOX/"RUST-V3-SOURCE-SNAPSHOT-v6.zip"
_BASE.SOURCE_ROOTS=(*_BASE.SOURCE_ROOTS,ENG4)
_BASE_EXPECTED_OUTPUTS=_BASE.expected_outputs
SOURCE_CLOSURE=_BASE.SOURCE_CLOSURE
SOURCE_SNAPSHOT=_BASE.SOURCE_SNAPSHOT
SOURCE_ROOTS=_BASE.SOURCE_ROOTS
BUILD={"stage_id":"RP02_SYNTHETIC_RUST_V3_BUILD_V2",
 "attempt_id":"rp02.synthetic.rust-v3-build.v4",
 "request_prefix":"chief-rp02-rust-v3-build-20261021-v4",
 "registration_root":INBOX/"rust-v3-build-v4",
 "output_root":Path(r"C:\rp02-v3-build-evidence-20261021-v4"),
 "runner":ENG4/"stage_rust_v7.py"}
TEST={"stage_id":"RP02_SYNTHETIC_RUST_V3_TEST_V8",
 "attempt_id":"rp02.synthetic.rust-v3-test.v8",
 "request_prefix":"chief-rp02-rust-v3-test-20261021-v8",
 "registration_root":INBOX/"rust-v3-test-v8",
 "output_root":Path(r"C:\rp02-v3-test-evidence-20261021-v8"),
 "runner":HERE/"test_stage_v8.py"}
STAGES={"build":BUILD,"test":TEST}
_BASE.STAGES=STAGES


def __getattr__(name: str):
 return getattr(_BASE,name)

def expected_outputs(mode: str)->list[str]:
 if mode=="build": return _BASE_EXPECTED_OUTPUTS(mode)
 if mode=="test": return _BASE_EXPECTED_OUTPUTS(mode)+["BUILD-OUTPUT-REPLAY.json"]
 raise RuntimeError("TEST_STAGE_MODE")
_BASE.expected_outputs=expected_outputs

def verify_dispatch(mode: str, registration_root: str, runner: Path)->None:
 if mode!="test": raise RuntimeError("TEST_STAGE_MODE")
 binding=STAGES[mode]
 if (Path(registration_root).resolve(strict=True)!=binding["registration_root"].resolve(strict=False)
     or runner.resolve(strict=True)!=binding["runner"].resolve(strict=True)):
  raise RuntimeError("TEST_STAGE_ENTRYPOINT_MISMATCH")
 _BASE.verify_dispatch(mode,registration_root,runner)
