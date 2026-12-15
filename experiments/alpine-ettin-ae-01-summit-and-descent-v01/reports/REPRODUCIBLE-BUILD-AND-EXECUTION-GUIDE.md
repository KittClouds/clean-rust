# REPRODUCIBLE-BUILD-AND-EXECUTION-GUIDE · AE-01

## 1. Build & Verify Rust Core (`ExactS0`, World Engine, `AE_CAPSULE_V1`)
```powershell
cd "C:\code land\clean-rust\experiments\alpine-ettin-ae-01-summit-and-descent-v01"
cargo build --release
cargo test --release
.\target\release\ae01_cli.exe generate-all
.\target\release\ae01_cli.exe eval-s0 --split "D:\Kinetic-Kammi\Research-Banks\AE-01\populations\ae_select.jsonl" --out "reports\eval-s0-ae-select.json"
```

## 2. Run Python Neural Suite (`S1..S4` + `S3-SEAM`, CUDA RTX 3080 / CPU)
```powershell
python -m py_compile python\ae01\*.py
python python\ae01\smoke_test.py
python -u python\ae01\run_matrix_train_eval.py --phase primary --epochs 20 --batch-size 256 --lr 3e-3
python -u python\ae01\run_matrix_train_eval.py --phase controls --epochs 20 --batch-size 256 --lr 3e-3
python -u python\ae01\run_a3_descent.py
python -u python\ae01\run_a4_a5_integrity_continuity.py
python -u python\ae01\run_a6_anatomy_and_bench.py
python -u verifier\run_independent_verifier.py
```
