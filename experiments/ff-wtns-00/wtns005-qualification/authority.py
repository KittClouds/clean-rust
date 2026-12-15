"""Replay the frozen signed sandbox controls in a separate stratum."""
import argparse
import json
from pathlib import Path
import subprocess

from contract import CANDIDATE, PARENT, arm_manifests, digest, load, pin, require, verify_definition, write


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("evaluator",type=Path)
    parser.add_argument("out",type=Path)
    args = parser.parse_args()
    verify_definition(args.evaluator)
    manifest = arm_manifests()[CANDIDATE]
    sandbox = CANDIDATE.parent/"authority-audit"
    for name,expected in manifest["authority_fixture_files"]["authority-audit"].items():
        require(pin(sandbox/name) == expected, f"sandbox fixture changed: {name}")
    cases = {}
    counts = {"wtns004":0,"hardened":0}
    for row in load(sandbox/"receipt.json")["cases"]:
        name = row["id"]
        outcomes = {}
        for arm,binary in (("wtns004",PARENT/"wtns-verify.exe"),
                           ("hardened",CANDIDATE/"wtns-verify-hardened.exe")):
            trust = sandbox/f"{name}.{arm}.trust.json"
            trust_pin = "0"*64 if name == "wrong-out-of-band-pin" else pin(trust)
            request = sandbox/f"{name}.request.json"
            actual = subprocess.run([str(binary),"verify",str(request),str(trust),trust_pin],
                                    capture_output=True,check=False)
            data = actual.stdout if actual.returncode == 0 else json.dumps(
                {"returncode":actual.returncode,"stderr":actual.stderr.decode()},
                ensure_ascii=False,separators=(",",":")).encode()
            prior = row["outputs"][arm]
            require(digest(data) == prior["sha256"], f"authority replay mismatch: {name}/{arm}")
            counts[arm] += prior["pass"]
            outcomes[arm] = {"contract_pass":prior["pass"],"byte_exact":True,"output_sha256":digest(data)}
        cases[name] = outcomes
    write(args.out,{"stage":"frozen_development_authority_control_replay","fresh_source_cases":0,
                    "operational_keys":False,"cases":cases,"passes":counts,
                    "fixture_receipt_sha256":pin(sandbox/"receipt.json")})


if __name__ == "__main__":
    main()
