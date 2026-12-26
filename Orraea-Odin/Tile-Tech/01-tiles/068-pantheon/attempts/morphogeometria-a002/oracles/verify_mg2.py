import csv, json

BASE = r"C:\orraea-odin-target\pantheon\runs\morphogeometria-a002"
with open(BASE + r"\COLDH-CONTINUATION-RECEIPT.json", "r", encoding="utf-8") as f:
    c = json.load(f)
assert c["verified"] is True and c["pred_parity"] is True and c["reject_malformed"] is True and c["reject_ledger"] is True

with open(BASE + r"\TERRITORY-21-SWEEP.csv", "r", encoding="utf-8") as f:
    trows = list(csv.DictReader(f))
assert len(trows) == 21
fano_exact = sum(1 for r in trows if int(r["fano_pm"]) == 1000)
assert fano_exact == 21, f"Expected FANO_7 to solve all 21 byte pairs, got {fano_exact}"

with open(BASE + r"\INFRASTRUCTURE-FACTORIAL-A002.csv", "r", encoding="utf-8") as f:
    irows = list(csv.DictReader(f))
# Verify exact label bit-order (fixes a001 bug!) + causal negative controls!
for r in irows:
    assert r["ledger_balanced"] == "true"
    if r["id"].startswith("A") and len(r["id"]) == 4:
        exp_a = "true" if r["id"][1] == "1" else "false"
        exp_d = "true" if r["id"][2] == "1" else "false"
        exp_t = "true" if r["id"][3] == "1" else "false"
        assert r["axon"] == exp_a and r["dendrite"] == exp_d and r["tubulina"] == exp_t, f"Label mismatch in {r}"
by_id = {r["id"]: r for r in irows}
assert int(by_id["CTRL_AXON_BLOCKED"]["events_blocked"]) == 1024
assert int(by_id["CTRL_DEND_PRUNED"]["pruned_links"]) == 1
assert int(by_id["CTRL_TUB_BLOCKED"]["credits_denied"]) == 1024 and int(by_id["CTRL_TUB_BLOCKED"]["real_acc_pm"]) == 0

with open(BASE + r"\PRIMARY-REACTIONS-A002.csv", "r", encoding="utf-8") as f:
    prows = {r["reaction"]: r for r in csv.DictReader(f)}
assert int(prows["R02_CS_to_GW"]["primary_pm"]) == 1000
assert int(prows["R03_BLIND_JESTER_to_GW"]["primary_pm"]) == 1000
assert int(prows["R04_SHARED_CAP_F_plus_E"]["aux_metric"]) == 0

print("MORPHOGEOMETRIA_A002_ORACLE_OK=True")
print(json.dumps({"fano_21": fano_exact, "R01_w6": prows["R01_GW_x_PW_w6"], "R01_w16": prows["R01_GW_x_PW_w16_div"], "R02": prows["R02_CS_to_GW"], "R03": prows["R03_BLIND_JESTER_to_GW"], "R05": prows["R05_GW_HOLO_REGEN"]}))
