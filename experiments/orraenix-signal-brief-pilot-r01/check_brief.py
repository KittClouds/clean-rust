"""Check the isolated ORRÆNIX fixture for a changed briefing without a model call."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

from server import briefing


def digest(value):
    if not re.fullmatch(r"[0-9a-f]{64}", value):
        raise argparse.ArgumentTypeError("expected a lowercase SHA-256 fingerprint")
    return value


def classify(brief, previous):
    fingerprint = brief["fingerprint"]
    if not brief["orientation"]["current"]:
        return {"status": "orientation_not_current", "fingerprint": fingerprint}
    if fingerprint == previous:
        return {"status": "unchanged", "fingerprint": fingerprint}
    return {"status": "changed", "brief": brief}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--since", type=digest, help="Compare to a previously received full briefing fingerprint")
    args = parser.parse_args()
    try:
        previous = args.since
        if previous is None:
            baseline = Path(__file__).with_name("PILOT-LOCAL-RECEIPT.json")
            previous = digest(json.loads(baseline.read_bytes())["brief"]["fingerprint"])
        result = classify(briefing(), previous)
    except (OSError, ValueError, KeyError, TypeError, IndexError, subprocess.SubprocessError,
            argparse.ArgumentTypeError):
        print('{"status":"unavailable"}')
        return 1
    print(json.dumps(result, separators=(",", ":"), ensure_ascii=False))
    return 0 if result["status"] in {"changed", "unchanged"} else 1


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
