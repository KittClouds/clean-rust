#!/usr/bin/env python3
"""Expand the hash-bound supervisor arguments in-process (Windows command limit)."""
import importlib.util
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("atlas_handoff_gate", HERE / "atlas_bound_run_v9.py")
gate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gate)
path, sha = Path(sys.argv[1]).resolve(), sys.argv[2]
manifest = gate.base.read_manifest(path, sha)
gate.verify_bindings(manifest, path, sha)
gate.verify_tree(manifest)
command = gate.v4.v3.build_supervisor_args_v3(manifest, path, sha)
spec = importlib.util.spec_from_file_location("atlas_handoff_supervisor", gate.SUPERVISOR)
supervisor = importlib.util.module_from_spec(spec)
spec.loader.exec_module(supervisor)
raise SystemExit(supervisor.main(command[2:]))
