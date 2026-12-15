#!/usr/bin/env python3
"""Run one child command with combined output retained as a campaign artifact."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
import subprocess
import sys


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--log", required=True)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command and args.command[0] == "--" else args.command
    if not command:
        parser.error("provide a child command after --")
    log = Path(args.log)
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open("wb") as stream:
        result = subprocess.run(command, stdout=stream, stderr=subprocess.STDOUT, check=False)
    print(json.dumps({
        "command": command,
        "exit_code": result.returncode,
        "log": str(log.resolve()),
        "log_bytes": log.stat().st_size,
    }, separators=(",", ":")))
    return result.returncode


if __name__ == "__main__":
    sys.exit(main())
