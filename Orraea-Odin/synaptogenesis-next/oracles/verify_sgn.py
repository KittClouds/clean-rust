import json, os

res_path = r"C:\orraea-odin-target\synaptogenesis-next\PALINGENESIS-RESULTS.json"
cold_path = r"C:\orraea-odin-target\synaptogenesis-next\COLDH-CONTINUATION-RECEIPT.json"
with open(res_path, "r", encoding="utf-8") as f:
    r = json.load(f)
with open(cold_path, "r", encoding="utf-8") as f:
    c = json.load(f)

assert r["cryo_decay_drift_100"] > 0, "Catch-3 alpha<1 drift must be > 0"
assert r["cryo_pinned_drift_1000"] == 0, "Cryostasis pinned drift must be 0"
for arm in r["arms_confirm_64seed"]:
    assert arm["cap_drifts"] == 0, f"{arm['arm']} had CAP conservation drift!"
    assert arm["cyto_balanced"] is True, f"{arm['arm']} had unbalanced CYTOPLASMA ledger!"
    assert 0 <= arm["conf_overall_pm"] <= 1000
assert c["verified"] is True
assert c["reject_malformed"] is True and c["reject_bad_idx"] is True and c["reject_bad_cyto"] is True
assert c["restore_exact"] is True and c["resume_parity"] is True
print("SGN_NEXT_ORACLE_OK=True")
print(json.dumps({a["arm"]: a["conf_overall_pm"] for a in r["arms_confirm_64seed"]}))
