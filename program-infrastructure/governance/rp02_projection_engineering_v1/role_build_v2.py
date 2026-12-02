"""Versioned build wrapper: private Windows profile outside the Cargo home.

The V1 guard refusal and files are preserved. No AppData exception is added to
home_policy; all Windows known folders point to this new attempt's scratch.
"""
from __future__ import annotations
from pathlib import Path
import sys

sys.dont_write_bytecode = True
import role_build_v1 as v1

v1.h.SCRATCH = Path(r"C:\rp02-role-build-scratch-20261020-v2")
v1.BUILD_ROOT = Path(r"C:\rp02-build-evidence-20261020-v2")
v1.SOURCE_CLOSURE = (v1.h.REPO / "program-infrastructure/governance/inbox/20261020/"
                      "rp02-projection-engineering-v1/ROOT-SOURCE-CLOSURE-v3.json")
original_environment = v1.h.environment


def environment(root: Path, mode: str) -> dict:
    env = original_environment(root, mode)
    profile = Path(env["TEMP"]) / "windows-profile"
    local, roaming = profile / "AppData/Local", profile / "AppData/Roaming"
    local.mkdir(parents=True, exist_ok=False)
    roaming.mkdir(parents=True, exist_ok=False)
    env.update(USERPROFILE=str(profile), HOME=str(profile), LOCALAPPDATA=str(local),
               APPDATA=str(roaming), HOMEDRIVE=profile.drive,
               HOMEPATH=str(profile)[len(profile.drive):])
    return env


v1.h.environment = environment

if __name__ == "__main__":
    raise SystemExit(v1.main())
