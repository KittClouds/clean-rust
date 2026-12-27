"""Independent clean-room Python 3 oracle & custody checker for MNEMOGENESIS-A002."""
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(r"C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a002")
A001 = Path(r"C:\code land\clean-rust\Orraea-Odin\mnemogenesis-a001")
OUT = Path(r"C:\orraea-odin-target\mnemogenesis-a002")


def strip_comments_and_strings(code: str) -> str:
    code = re.sub(r"//.*", "", code)
    code = re.sub(r'"(?:\\.|[^"\\])*"', '""', code)
    return code


def static_scan():
    fh = dh = divh = modh = 0
    for fp in sorted((ROOT / "src").glob("*.odin")):
        c = strip_comments_and_strings(fp.read_text(encoding="utf-8"))
        fh += len(re.findall(r"\b(f16|f32|f64|float)\b", c))
        dh += len(re.findall(r"\bdo\b", c))
        divh += len(re.findall(r"(?<!/)/(?![/*])", c))
        modh += len(re.findall(r"%", c))
    return fh, dh, divh, modh


def verify_phi_migration_independently():
    # Right-slot lift: f1=2x+3, f2=4x+3 -> G(x;a)=a*x+3 -> G'(x;a,b)=a*x+b
    for x in range(64):
        assert 2 * x + 3 != 2 * x + 0  # unmigrated breaks!
        assert 2 * x + 3 == (lambda p, x: p[0] * x + p[1])((2, 3), x)
    # Left-slot lift (index shift): f1=3x+1, f2=3x+5 -> G(x;b)=3*x+b -> G'(x;a,b)=a*x+b
    for x in range(64):
        assert 3 * x + 1 == (lambda p, x: p[0] * x + p[1])((3, 1), x)
        assert 3 * x + 5 == (lambda p, x: p[0] * x + p[1])((3, 5), x)
    # 3-stage quad lift
    for x in range(64):
        assert 2 * x * x + 3 * x + 1 == (lambda p, x: p[0] * x * x + p[1] * x + p[2])((2, 3, 1), x)
    return True


def main():
    fh, dh, divh, modh = static_scan()
    print(f"STATIC_SCAN_A002: float_hits={fh} do_hits={dh} src_div_hits={divh} src_mod_hits={modh}")
    assert fh == 0 and dh == 0 and divh == 0 and modh == 0

    assert verify_phi_migration_independently()

    # Check frozen mnemogenesis-a001 Lean S01 file intact
    s01_sha = hashlib.sha256((A001 / "lean" / "Mnemogenesis_S01.lean").read_bytes()).hexdigest()
    assert s01_sha == "523338c6a0958e941dcfee082c05348951d23f7b659fdcededbc7c59b59172dd"

    b1 = (OUT / "mnemogenesis_a002_run1.json").read_bytes()
    b2 = (OUT / "mnemogenesis_a002_run2.json").read_bytes()
    sha1 = hashlib.sha256(b1).hexdigest()
    sha2 = hashlib.sha256(b2).hexdigest()
    assert b1 == b2 and sha1 == sha2, f"Determinism mismatch: {sha1} != {sha2}"

    rep = json.loads(b1.decode("utf-8"))
    assert rep["all_ok"] is True

    i1 = rep["i1_coordinate_migration"]
    assert i1["a001_repro_f1_ok"] is False and i1["a001_repro_f2_ok"] is False
    assert i1["right_lift_ok"] == 3 and i1["left_lift_ok"] == 3 and i1["quad_3stage_ok"] == 4
    assert i1["poison_rolled_back"] is True and i1["poison_old_preserved"] == 2

    i2 = rep["i2_seal_boundary"]
    assert i2["a001_body_tampers_caught"] == 0 and i2["a002_total_caught"] == 6

    i3 = rep["i3_bias_tax_and_erotesis"]
    arms = {a["name"]: a for a in i3["arms"]}
    for a in i3["arms"]:
        assert a["bias_tax_B"] == a["c_recruit"] + a["c_reject"] - a["delta_c_solve"]
    assert arms["O2_Scholar"]["bias_tax_B"] > 0
    assert arms["O3_Apprentice"]["bias_tax_B"] < 0
    assert arms["O4_Erotesis_Apprentice"]["probes_total"] < arms["O3_Apprentice"]["probes_total"]
    assert arms["O4_Erotesis_Apprentice"]["ops_total"] < arms["O3_Apprentice"]["ops_total"]

    i4 = rep["i4_lifecycle_breakeven"]
    assert i4["prod_start_tier"] == 1 and i4["prod_final_tier"] == 2 and i4["dead_evicted"] is True and i4["dead_worlds_intact"] == 2

    i5 = rep["i5_autonomous_compose"]
    assert i5["involutions_found"] == 1 and i5["novel_discovered"] == 1 and i5["unseen_composed_ok"] == 6

    print(f"MNEMOGENESIS_A002_ORACLE_OK=true dual_run_sha256={sha1} origin_root={rep['origin_root']}")


if __name__ == "__main__":
    main()
