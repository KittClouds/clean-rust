import json
import sys
import time
from pathlib import Path

assert sys.flags.optimize == 0
mode, output = sys.argv[1:]
if mode == "child-failure":
    sys.exit(23)
if mode == "guard":
    time.sleep(15)
Path(output).write_text(json.dumps({"control": "ok"}) + "\n", encoding="utf-8")
