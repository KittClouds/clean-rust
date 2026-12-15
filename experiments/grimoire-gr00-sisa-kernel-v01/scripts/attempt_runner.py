#!/usr/bin/env python3
"""Immutable attempt runner for GR-00 SISA-K0 hardening (Python standard library only).

Usage: python -I attempt_runner.py <attempt-dir> <label> [--out NAME ...] -- <command> [args...]

- Refuses to run if <attempt-dir> already exists: attempts are never overwritten or reused.
- Captures stdout, stderr and the exit code to files inside the attempt directory.
- Records input identities: experiment HEAD commit, experiment tree id, toolchain versions and the
  command argv. Records SHA-256 for each --out file that exists after the command finishes.
- Machine identity is removed from captured text: the user home directory becomes <home> and the
  experiment root becomes <experiment>. Machine and user names are not recorded.
- Exposure status is recorded as an explicit declaration of what the attempt did and did not do.
"""
import datetime
import hashlib
import json
import os
import subprocess
import sys

EXPERIMENT = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
HOME = os.path.expanduser("~")
REPO = os.path.abspath(os.path.join(EXPERIMENT, "..", ".."))
EXPERIMENT_REL = os.path.relpath(EXPERIMENT, REPO).replace("\\", "/")


def sanitize(text):
    text = text.replace(EXPERIMENT, "<experiment>").replace(EXPERIMENT.replace("/", "\\"), "<experiment>")
    text = text.replace(HOME, "<home>").replace(HOME.replace("/", "\\"), "<home>")
    return text


def git(*args):
    p = subprocess.run(["git", "-C", REPO] + list(args), capture_output=True, text=True)
    return p.stdout.strip() if p.returncode == 0 else None


def tool(cmd):
    p = subprocess.run(cmd, capture_output=True, text=True)
    return (p.stdout or p.stderr).strip().splitlines()[0] if (p.stdout or p.stderr).strip() else None


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        h.update(fh.read())
    return h.hexdigest()


def main(argv):
    if "--" not in argv:
        sys.stderr.write("usage: attempt_runner.py <attempt-dir> <label> [--out NAME ...] -- <command> [args...]\n")
        return 2
    split = argv.index("--")
    head, command = argv[1:split], argv[split + 1:]
    if len(head) < 2 or not command:
        sys.stderr.write("missing attempt directory, label or command\n")
        return 2
    attempt_dir, label = os.path.abspath(head[0]), head[1]
    outs = []
    rest = head[2:]
    i = 0
    while i < len(rest):
        if rest[i] == "--out" and i + 1 < len(rest):
            outs.append(rest[i + 1])
            i += 2
        else:
            sys.stderr.write("unknown argument: %s\n" % rest[i])
            return 2
    if os.path.exists(attempt_dir):
        sys.stderr.write("refusing to reuse existing attempt directory: %s\n" % attempt_dir)
        return 3
    os.makedirs(attempt_dir)

    started = datetime.datetime.now(datetime.timezone.utc).isoformat()
    identity = {
        "experiment_path": EXPERIMENT_REL,
        "head_commit": git("rev-parse", "HEAD"),
        "experiment_tree": git("rev-parse", "HEAD:" + EXPERIMENT_REL),
        "dirty_experiment_paths": git("status", "--porcelain", "--", EXPERIMENT_REL),
        "python": tool([sys.executable, "-V"]),
        "rustc": tool(["rustc", "-V"]),
        "cargo": tool(["cargo", "-V"]),
    }
    env_target = os.environ.get("CARGO_TARGET_DIR")

    p = subprocess.run(command, capture_output=True, cwd=EXPERIMENT)
    ended = datetime.datetime.now(datetime.timezone.utc).isoformat()

    out_text = sanitize(p.stdout.decode("utf-8", "replace"))
    err_text = sanitize(p.stderr.decode("utf-8", "replace"))
    with open(os.path.join(attempt_dir, "stdout.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(out_text)
    with open(os.path.join(attempt_dir, "stderr.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write(err_text)
    with open(os.path.join(attempt_dir, "exit.txt"), "w", encoding="utf-8", newline="\n") as fh:
        fh.write("%d\n" % p.returncode)

    artifacts = []
    for rel in outs:
        full = os.path.join(EXPERIMENT, rel.replace("/", os.sep))
        if os.path.isfile(full):
            artifacts.append({"path": rel, "bytes": os.path.getsize(full), "sha256": sha256_file(full)})
        else:
            artifacts.append({"path": rel, "missing": True})

    record = {
        "schema": "grimoire.gr00.hardening.attempt.v01",
        "attempt_label": label,
        "attempt_directory": os.path.basename(attempt_dir),
        "command": [sanitize(c) for c in command],
        "started_utc": started,
        "ended_utc": ended,
        "exit_code": p.returncode,
        "stdout_sha256": hashlib.sha256(out_text.encode("utf-8")).hexdigest(),
        "stderr_sha256": hashlib.sha256(err_text.encode("utf-8")).hexdigest(),
        "identity": identity,
        "cargo_target_dir_env": env_target,
        "outputs": artifacts,
        "exposure": {
            "network": "not used by the command (cargo runs offline; no command in this runner opens sockets)",
            "credentials": "none read or written",
            "writes": "attempt directory and declared --out paths inside the experiment",
            "library": "none by this runner; registration is recorded separately",
        },
        "retry_of": None,
    }
    with open(os.path.join(attempt_dir, "attempt.json"), "w", encoding="utf-8", newline="\n") as fh:
        json.dump(record, fh, indent=2)
        fh.write("\n")
    print("attempt=%s exit=%d stdout_sha256=%s" % (label, p.returncode, record["stdout_sha256"]))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
