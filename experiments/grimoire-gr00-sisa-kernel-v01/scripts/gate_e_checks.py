#!/usr/bin/env python3
"""Gate E checks for GR-00 SISA-K0 v02: fmt, clippy, tests, deterministic replay, unsafe scan, dependencies.

Writes receipts/GR00-V02-GATE-E-CHECKS.json. Standard library only. Uses absolute paths throughout.
"""
import hashlib
import json
import os
import re
import subprocess
import sys

ROOT = sys.argv[1]
WS = os.path.join(ROOT, "workspace")
SCRATCH = sys.argv[2]
RECEIPT = os.path.join(ROOT, "receipts", "GR00-V02-GATE-E-CHECKS.json")
RUNNER = os.path.join(WS, "target", "debug", "examples", "k0_fixture_run.exe")


def run(cmd, cwd):
    p = subprocess.run(cmd, cwd=cwd, capture_output=True, text=True)
    return p.returncode, p.stdout + p.stderr


def sha256_bytes(b):
    return hashlib.sha256(b).hexdigest()


checks = []

rc, out = run(["cargo", "build", "-p", "grimoire-k0", "--example", "k0_fixture_run", "--offline"], WS)
checks.append({"check": "build example runner", "exit": rc, "pass": rc == 0})

rc, out = run(["cargo", "fmt", "-p", "grimoire-k0", "--", "--check"], WS)
checks.append({"check": "cargo fmt --check", "exit": rc, "pass": rc == 0})

rc, out = run(["cargo", "clippy", "-p", "grimoire-k0", "--all-targets", "--offline", "--", "-D", "warnings"], WS)
checks.append({"check": "cargo clippy --all-targets -D warnings", "exit": rc, "pass": rc == 0})

rc, out = run(["cargo", "test", "-p", "grimoire-k0", "--offline"], WS)
passed = sum(int(m) for m in re.findall(r"test result: ok\. (\d+) passed", out))
failed = sum(int(m) for m in re.findall(r"(\d+) failed", out))
checks.append({"check": "cargo test -p grimoire-k0 --offline", "exit": rc, "passed": passed, "failed": failed, "pass": rc == 0 and failed == 0})

with open(RUNNER, "rb") as fh:
    pass
fixture = os.path.join(ROOT, "fixtures", "dev-population-v02.gr00")
hashes = []
for i in range(2):
    p = subprocess.run([RUNNER, fixture], capture_output=True)
    hashes.append(sha256_bytes(p.stdout))
    os.makedirs(SCRATCH, exist_ok=True)
checks.append({
    "check": "deterministic replay: two runs of the Rust runner on the development population",
    "run_1_stdout_sha256": hashes[0], "run_2_stdout_sha256": hashes[1],
    "pass": hashes[0] == hashes[1],
})

kernel_dir = os.path.join(WS, "crates", "grimoire-k0")
unsafe_hits = []
for dirpath, _, names in os.walk(os.path.join(kernel_dir, "src")):
    for n in names:
        if n.endswith(".rs"):
            with open(os.path.join(dirpath, n), encoding="utf-8") as fh:
                for ln, line in enumerate(fh, 1):
                    if re.search(r"\bunsafe\b", line) and "forbid(unsafe_code)" not in line:
                        unsafe_hits.append("%s:%d" % (n, ln))
lib_text = open(os.path.join(kernel_dir, "src", "lib.rs"), encoding="utf-8").read()
checks.append({
    "check": "no unsafe code in kernel source; crate forbids it",
    "unsafe_hits": unsafe_hits,
    "forbid_present": "#![forbid(unsafe_code)]" in lib_text,
    "pass": not unsafe_hits and "#![forbid(unsafe_code)]" in lib_text,
})

with open(os.path.join(WS, "Cargo.lock"), encoding="utf-8") as fh:
    lock = fh.read()
external_names = sorted(set(re.findall(r'name = "([^"]+)"\nversion = "[^"]+"\nsource = "registry', lock)))
checks.append({
    "check": "external crates are the sha2 0.10 closure only",
    "external_crates": external_names,
    "pass": "sha2" in external_names and all(n in {"sha2", "digest", "block-buffer", "cfg-if", "cpufeatures",
                                                    "crypto-common", "generic-array", "libc", "typenum",
                                                    "version_check"} for n in external_names),
})

receipt = {
    "schema": "grimoire.gr00.v02.gate-e-checks.v01",
    "scope": "GR-00 SISA-K0 v02 development gate E checks; terminal gate is not run",
    "checks": checks,
    "all_pass": all(c["pass"] for c in checks),
}
with open(RECEIPT, "w", encoding="utf-8", newline="\n") as fh:
    json.dump(receipt, fh, indent=2)
    fh.write("\n")
for c in checks:
    print("%-6s %s" % ("PASS" if c["pass"] else "FAIL", c["check"]))
print("all_pass=%s" % receipt["all_pass"])
