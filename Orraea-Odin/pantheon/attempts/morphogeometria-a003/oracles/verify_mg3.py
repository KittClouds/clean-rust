import json

BASE = r"C:\orraea-odin-target\pantheon\runs\morphogeometria-a003"
with open(BASE + r"\PRINCIPAL-A003-RESULTS.json", "r", encoding="utf-8") as f:
    r = json.load(f)
with open(BASE + r"\COLDH-CONTINUATION-RECEIPT.json", "r", encoding="utf-8") as f:
    c = json.load(f)

n = r["sweeps"]
assert n > 0
assert r["R01_PW"]["err_tt_match"] == n
assert r["R03_JESTER"]["parity7_ok"] == n
assert r["R04_CAP"]["cap2_ok"] == n and r["R04_CAP"]["poly_ok"] == n and r["R04_CAP"]["exn_ok"] == n
assert r["R05_HOLO"]["exact_state_restore"] is False
assert r["ctrl_tau_blocked_motors"] == 0
assert r["infra_motors_A001"] > 0
assert c["verified"] is True and c["pred_parity"] is True and c["reject_malformed"] is True and c["reject_ledger"] is True
print("MORPHOGEOMETRIA_A003_ORACLE_OK=True")
print(json.dumps({"elapsed_ms": r["elapsed_ms"], "sweeps": n, "total_trials": r["total_trials"], "confirm_64": r["confirm_64"]}))
