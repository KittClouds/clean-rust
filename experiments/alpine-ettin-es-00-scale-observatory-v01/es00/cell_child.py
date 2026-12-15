"""Child process for one supervised ES-00 cell. Writes its result JSON to spec['out'] (a file, so a large result cannot
block on a full stdout pipe) and prints @@DONE."""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import importlib  # noqa: E402
import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT)]
from es00 import paths  # noqa: E402,F401  (sets predecessor import paths)
from es00.supervisor import self_report  # noqa: E402


def main():
    import faulthandler
    spec = json.loads(sys.argv[1])
    faulthandler.dump_traceback_later(float(spec.get("dump_after_s", 60)), exit=False)
    mod = importlib.import_module(spec["module"])
    result = getattr(mod, spec["func"])(**spec["args"])
    Path(spec["out"]).write_text(json.dumps({"result": result, "self": self_report()}, default=str), encoding="utf-8")
    print("@@DONE", flush=True)


if __name__ == "__main__":
    main()
