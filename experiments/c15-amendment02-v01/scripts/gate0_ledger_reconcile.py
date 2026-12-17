"""Gate 0 / 15-Ledger-Reconcile (Owner GO Amendment 02). Reads receipts only; writes new files only."""
import hashlib, json, os, sys, time, datetime
T0 = time.process_time(); W0 = time.time()
EXP = r"c:\code land\clean-rust\experiments"
OUT = os.path.join(EXP, "c15-amendment02-v01")
os.makedirs(os.path.join(OUT, "results"), exist_ok=True)

def jl(p):
    with open(os.path.join(EXP, p), encoding="utf-8") as f:
        return json.load(f)

def sha(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""):
            h.update(b)
    return h.hexdigest()

# ---- measured / bounded CPU entries (seconds) ----
v02 = jl(r"omega-book-v02\run-15a-v02-a003\results\15A-V02-ATTEMPT-LEDGER-V01.json")
v03a1 = jl(r"omega-book-v03\run-15a-v03-a001\BUILD-FAILURE-RECEIPT-V01.json")
v03a2 = jl(r"omega-book-v03\run-15a-v03-a002\15A-V03-PRESEAL-RECEIPT-V01.json")
ext_res = jl(r"orraenix-15b-ext\runs\15B-EXT-EVAL-A001\15B-EXT-RESULTS-A001.json")
ext_int = jl(r"orraenix-15b-ext\results\15B-EXT-LIGHTWEIGHT-CONTINUATION-INTERRUPTED-A001.json")

entries = [
    {"id": "15A-v02 a001+a002+a003", "cpu_seconds": v02["cumulative_cpu_seconds_upper_bound"],
     "basis": "receipt upper bound (a003 uses max of receipt 7.1875 and external 7.328125)", "kind": "measured_upper_bound"},
    {"id": "15A-v03-a001", "cpu_seconds": v03a1["cpu_seconds"], "basis": "failure receipt", "kind": "measured"},
    {"id": "15A-v03-a002", "cpu_seconds": v03a2["resource"]["cpu_seconds"], "basis": "preseal receipt resource block", "kind": "measured"},
    {"id": "15B-ext-eval-a001 main", "cpu_seconds": 350.0,
     "basis": "main-run guard value (script never wrote terminal resource receipt); fit stage alone measured %.5f s, load %.5f s; charged at the guard as conservative bound" % (ext_res["stages"]["fit"]["cpu_seconds"], ext_res["dataset_census"]["load_cpu_seconds"]),
     "kind": "conservative_bound_not_measured"},
    {"id": "15B-ext-eval-a001 continuation-01", "cpu_seconds": ext_int["observed_process_cpu_seconds_at_interrupt"], "basis": "interruption receipt", "kind": "observed"},
]
total_s = sum(e["cpu_seconds"] for e in entries)
unmeasured = ["15B-EXT acquisition attempts A001-A006 (network, no CPU receipts)", "15B-EXT parser smoke A001 (20 sentences)", "15B-EXT cage smoke A001 (10,000 synthetic schedules x2)", "15A-v01 / 15A-v02-diag (inherited earlier; not in amendment scope)"]

BASE_CUM_H = 2.431721   # LG-C01 cumulative through a082 (C14-RESOURCE-LEDGER.json)
FLOOR_H = 1.079353
CEILING_H = 4.0
BUDGET_H = 0.105
c15_h = total_s / 3600.0
cum_before_h = BASE_CUM_H + c15_h
reserve_h = CEILING_H - cum_before_h
headroom_h = reserve_h - FLOOR_H

# ---- custody baseline (hash only, no modification) ----
roots = ["omega-book-v01", "omega-book-v02", "omega-book-v02-diag", "omega-book-v03",
         "orraenix-agent-frozen-clone-v01", "orraenix-agent-frozen-clone-v02",
         r"orraenix-15b-ext\runs", r"orraenix-15b-ext\results", r"orraenix-15b-ext\scripts",
         "lg-c01-intervention-observatory-v01"]
cust = {}
for r in roots:
    base = os.path.join(EXP, r)
    for dp, dn, fn in os.walk(base):
        dn[:] = [d for d in dn if d != "__pycache__"]
        for n in sorted(fn):
            if n.endswith(".pyc"):
                continue
            p = os.path.join(dp, n)
            cust[os.path.relpath(p, EXP).replace("\\", "/")] = {"bytes": os.path.getsize(p), "sha256": sha(p)}
with open(os.path.join(OUT, "results", "CUSTODY-BASELINE-V01.json"), "w", encoding="utf-8") as f:
    json.dump({"schema": "C15-A02-CUSTODY-BASELINE-v1", "created_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
               "file_count": len(cust), "files": cust}, f, indent=1, sort_keys=True)
cb_sha = sha(os.path.join(OUT, "results", "CUSTODY-BASELINE-V01.json"))

try:
    import ctypes
    class MS(ctypes.Structure):
        _fields_ = [("l", ctypes.c_ulong), ("ml", ctypes.c_ulong), ("tp", ctypes.c_ulonglong), ("ap", ctypes.c_ulonglong),
                    ("tpf", ctypes.c_ulonglong), ("apf", ctypes.c_ulonglong), ("tv", ctypes.c_ulonglong), ("av", ctypes.c_ulonglong), ("ae", ctypes.c_ulonglong)]
    m = MS(); m.l = ctypes.sizeof(MS); ctypes.windll.kernel32.GlobalMemoryStatusEx(ctypes.byref(m)); free_gib = m.ap / 2**30
except Exception:
    free_gib = None

gate0_cpu = time.process_time() - T0
ok = (headroom_h >= BUDGET_H) and (gate0_cpu <= 18.0) and (free_gib is None or free_gib >= 4.0)
rec = {
    "schema": "C15-RESOURCE-LEDGER-RECONCILED-v1", "campaign": "LG-C01 / C15 Amendment 02", "scientific_qualification": "HOLD",
    "entries": entries, "c15_pre_amendment_cpu_seconds_upper_bound": total_s, "c15_pre_amendment_core_hours_upper_bound": round(c15_h, 6),
    "unmeasured_or_unrecorded": unmeasured,
    "assumption": "C15 spend is charged to the LG-C01 ledger on top of the C14 closing cumulative of 2.431721 h (C14-RESOURCE-LEDGER.json).",
    "lg_c01_cumulative_through_a082_h": BASE_CUM_H, "cumulative_before_amendment02_h": round(cum_before_h, 6),
    "ceiling_h": CEILING_H, "reserve_before_amendment02_h": round(reserve_h, 6), "protected_floor_h": FLOOR_H,
    "unprotected_headroom_h": round(headroom_h, 6), "amendment_budget_h": BUDGET_H, "amendment_budget_seconds": BUDGET_H * 3600,
    "headroom_covers_budget": headroom_h >= BUDGET_H,
    "gate0_cpu_seconds": round(gate0_cpu, 4), "gate0_wall_seconds": round(time.time() - W0, 3), "gate0_cap_seconds": 18.0,
    "host_free_ram_gib": free_gib, "custody_baseline": {"path": "results/CUSTODY-BASELINE-V01.json", "sha256": cb_sha, "files": len(cust)},
    "verdict": "GATE0_GREEN" if ok else "GATE0_FAIL_CLOSED",
}
with open(os.path.join(OUT, "results", "C15-RESOURCE-LEDGER-RECONCILED-V01.json"), "w", encoding="utf-8") as f:
    json.dump(rec, f, indent=1)
print(json.dumps({k: rec[k] for k in ["c15_pre_amendment_cpu_seconds_upper_bound", "c15_pre_amendment_core_hours_upper_bound", "cumulative_before_amendment02_h", "reserve_before_amendment02_h", "unprotected_headroom_h", "gate0_cpu_seconds", "host_free_ram_gib", "verdict"]}, indent=1))
print("custody files", len(cust), "baseline sha", cb_sha)
sys.exit(0 if ok else 2)
