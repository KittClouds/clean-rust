#!/usr/bin/env python3
"""Run a child command with stdout and stderr written to a log inside the supervised output root.

Used so that build and test logs are created inside the campaign output root (charged to the
aggregate ceiling) rather than outside it. The supervisor's Job Object covers this wrapper and
every descendant. Exit code is the child's exit code.

Usage: atlas_child_logged.py --log PATH -- COMMAND [ARGS...]
"""
from __future__ import annotations

import argparse
from pathlib import Path
import subprocess
import sys


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--log", required=True, type=Path)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()
    command = args.command[1:] if args.command and args.command[0] == "--" else args.command
    if not command:
        parser.error("provide a command after --")
    args.log.parent.mkdir(parents=True, exist_ok=True)
    with args.log.open("wb") as log:
        log.write(("$ " + " ".join(command) + "\n").encode("utf-8"))
        log.flush()
        proc = subprocess.run(command, stdout=log, stderr=subprocess.STDOUT)
        log.write(f"\n[atlas_child_logged] exit {proc.returncode}\n".encode("utf-8"))
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main())
