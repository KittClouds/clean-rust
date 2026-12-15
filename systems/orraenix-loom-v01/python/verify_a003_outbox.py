"""LOOM a003: Real offline outbox persistence, restart, competing concurrent drains, crash replay & independent Library readback."""
import concurrent.futures
import hashlib
import json
import os
import shutil
import sqlite3
import subprocess
import sys
import time
from pathlib import Path

ROOT = Path(r"C:\code land\orraenix-loom-v01")
LAB = Path(r"D:\loom-v01-lab-a003\outbox-fixture")
EV07 = ROOT / "evidence" / "07" / "a003"
EV07.mkdir(parents=True, exist_ok=True)

if LAB.exists():
    shutil.rmtree(LAB, ignore_errors=True)
LAB.mkdir(parents=True, exist_ok=True)

sys.path.insert(0, r"C:\code land\clean-rust\program-infrastructure\orraenix-library-v01")
from governed import Governed, REGISTRATION_NAME  # noqa: E402
from verify import decoded, invoke, registration  # noqa: E402

EXE = Path(r"D:\orraenix-r01-workspace-target\release\orraenix-workspace.exe")
OLD_FIXTURE = Path(r"D:\orraenix-library-r01\fixture-a001")
CORPUS_UNENROLLED = Path(r"D:\loom-v01-lab\loom01-corpus\orraenix.sqlite")

# 1. Verify bare unenrolled DB denial explicitly (zero synthetic verified flags!)
un_dir = LAB / "unenrolled"
un_dir.mkdir(parents=True, exist_ok=True)
un_db = un_dir / "orraenix.sqlite"
shutil.copy2(CORPUS_UNENROLLED, un_db)
un_host = un_dir / "host.json"
un_host.write_text(json.dumps({
    "allow_functional_execution": False,
    "database": str(un_db),
    "domains": ["library", "notebook", "foxglove", "agent"],
    "principal": "fixture-scientist",
    "writable": ["notebook"],
}))
manifest = json.loads((ROOT / "evidence" / "01" / "a001" / "corpus-manifest.json").read_text(encoding="utf-8"))
un_sub = registration({"local_id": "liber-computationis-ch01", "revision_id": manifest["liber_chapters"]["ch01"]}, "a003-unenrolled")
un_sub["library_registration"] = True
un_rep = invoke(EXE, un_host, [("document_publish", un_sub)])[0]
assert un_rep["result"]["isError"] is True and un_rep["result"]["content"][0]["text"] == "RESOURCE_UNAVAILABLE_OR_DENIED"

# 2. Real native SQLite outbox test on isolated backup of registrar-enrolled fixture DB!
run_dir = LAB / "enrolled-outbox"
run_dir.mkdir(parents=True, exist_ok=True)
host = run_dir / "agent.json"
db = run_dir / "offline.sqlite"

cfg = json.loads((OLD_FIXTURE / "scientist-host.json").read_bytes())
cfg["database"] = str(db)
host.write_text(json.dumps(cfg))
# Enable native outbox cleanly with exact SHA-256 profile pin!
host.with_suffix(".outbox.pin").write_text(hashlib.sha256(host.read_bytes()).hexdigest())
queue_db = host.with_suffix(".outbox.sqlite")

first = decoded(invoke(EXE, OLD_FIXTURE / "scientist-host.json", [("record_current", {"domain": "notebook", "local_id": "fixture-note"})])[0])
pin = {"local_id": "fixture-note", "revision_id": first["current_revision_id"]}
op_id = "loom-a003-outbox-op"
sub = registration(pin, op_id)


class NativeDocClient:
    def dispatch(self, method, params):
        return invoke(EXE, host, [("document_publish", params["arguments"])])[0]


req_args = json.loads(sub["text"])
req_args["operation_id"] = op_id

# Step A: Database is OFFLINE (`not db.exists()`) -> persists genuine `pending` job in `.outbox.sqlite`!
r_queued = decoded(Governed(NativeDocClient()).dispatch("tools/call", {"name": REGISTRATION_NAME, "arguments": req_args}))
assert r_queued["state"] == "queued" and r_queued["verified"] is False and not db.exists()
# Replay identical request while still offline -> same queued receipt, conflict rejected!
assert decoded(invoke(EXE, host, [("document_publish", dict(sub, library_registration=True))])[0]) == r_queued
conflict_rep = invoke(EXE, host, [("document_publish", dict(sub, library_registration=True, text=sub["text"].replace("completed", "failed")))])[0]
assert "IDEMPOTENCY_CONFLICT" in str(conflict_rep)

with sqlite3.connect(queue_db) as qcon:
    q_state, q_body, q_receipt = qcon.execute("SELECT state, body, receipt FROM jobs WHERE op = ?", (op_id,)).fetchone()
assert q_state == "pending" and q_body is not None

# Step B: Simulate host recovery / restart: bring isolated SQLite backup online, wait for backoff window (`due`),
# and spawn TWO COMPETING CONCURRENT `orraenix-workspace.exe drain` processes!
with sqlite3.connect((OLD_FIXTURE / "orraenix.sqlite").as_uri() + "?mode=ro", uri=True) as src, sqlite3.connect(db) as dst:
    src.backup(dst)
# Reset `due = 0` to simulate restart elapsed retry window immediately without burning wall clock
with sqlite3.connect(queue_db) as qcon:
    qcon.execute("UPDATE jobs SET due = 0 WHERE op = ?", (op_id,))
    qcon.commit()


def run_drain(_idx):
    p = subprocess.run([str(EXE), "drain", str(host)], capture_output=True, text=True, timeout=30)
    return p.returncode


with concurrent.futures.ThreadPoolExecutor(2) as pool:
    drain_rcs = list(pool.map(run_drain, [0, 1]))
assert all(rc == 0 for rc in drain_rcs), f"competing drains failed: {drain_rcs}"

with sqlite3.connect(queue_db) as qcon:
    st_after, body_after, commit_id = qcon.execute("SELECT state, body, receipt FROM jobs WHERE op = ?", (op_id,)).fetchone()
assert st_after == "verified" and body_after is None and commit_id

# Step C: Simulate post-commit crash window (re-arm pending intent) -> next drain reconciles idempotently with exact same commit_id!
with sqlite3.connect(queue_db) as qcon:
    qcon.execute("UPDATE jobs SET body = ?, state = 'pending', receipt = NULL, due = 0 WHERE op = ?", (q_body, op_id))
    qcon.commit()
assert run_drain(2) == 0
with sqlite3.connect(queue_db) as qcon:
    assert qcon.execute("SELECT state, body, receipt FROM jobs WHERE op = ?", (op_id,)).fetchone() == ("verified", None, commit_id)

# Step D: Replay through Governed returns `verified: true, replayed: true` + INDEPENDENT readback of EVERY returned Library record & SHA-256!
r_replayed = decoded(Governed(NativeDocClient()).dispatch("tools/call", {"name": REGISTRATION_NAME, "arguments": req_args}))
assert r_replayed["verified"] is True and r_replayed["replayed"] is True and r_replayed["commit_id"] == commit_id
assert len(r_replayed["records"]) == 2

independent_readbacks = []
for idx, rec in enumerate(r_replayed["records"]):
    lid = rec["key"]["local_id"]
    expected_rev = rec["revision_id"]
    expected_sha = r_replayed["sha256"][idx]
    cur_meta = decoded(invoke(EXE, host, [("record_current", {"domain": "library", "local_id": lid})])[0])
    assert cur_meta["current_revision_id"] == expected_rev
    assert cur_meta["created_commit_id"] == commit_id
    assert cur_meta["payload_digest"] == expected_sha
    src_slice = decoded(invoke(EXE, host, [("source_read", {
        "domain": "library",
        "reference": {"key": {"domain_id": "library", "local_id": lid}, "revision_id": expected_rev},
        "offset": 0,
        "length": cur_meta["payload_length"],
    })])[0])
    actual_sha = hashlib.sha256(src_slice["data"].encode("utf-8")).hexdigest()
    assert actual_sha == expected_sha, f"independent readback SHA mismatch for {lid}"
    independent_readbacks.append({
        "local_id": lid,
        "revision_id": expected_rev,
        "commit_id": commit_id,
        "payload_bytes": cur_meta["payload_length"],
        "sha256_verified": actual_sha,
    })

# Step E: Profile pin tamper check (`drain` MUST reject tampered host profile!)
host.write_text(json.dumps(dict(cfg, principal="tampered-agent")))
tamper_rc = subprocess.run([str(EXE), "drain", str(host)], capture_output=True, timeout=30).returncode
assert tamper_rc != 0
host.write_text(json.dumps(cfg))

report = {
    "phase": "LOOM-07-OFFLINE-OUTBOX",
    "attempt": "a003",
    "status": "PASSED",
    "unenrolled_disposable_db_denied": True,
    "offline_persisted_pending_before_db_online": True,
    "idempotency_conflict_rejected": True,
    "competing_concurrent_drains_count": 2,
    "competing_drain_exit_codes": drain_rcs,
    "crash_window_replayed_same_commit": True,
    "profile_pin_tamper_rejected": True,
    "verified_commit_id": commit_id,
    "independent_library_readbacks": independent_readbacks,
}
(EV07 / "outbox-a003.json").write_text(json.dumps(report, indent=2, sort_keys=True), encoding="utf-8")
print("LOOM-07 (a003) real offline outbox, restart, competing drains & independent Library SHA-256 readback PASSED!")
