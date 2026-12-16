"""Local tests for family_v.py. Run: python -B sidecar/tests/ad4_family_v_tests.py"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / "ad4"))
import family_v as V  # noqa: E402

sv = V.Solver()
a, _ = V.generate(sv, 30903, 12)
b, _ = V.generate(sv, 30903, 12)
assert [s["T2"] for s in a] == [s["T2"] for s in b], "generator is deterministic"
for s in a:
    for t in ("T2", "T3", "T3_bare", "decoy"):
        assert sv.nf(s[t], sv.census_idx) == s[t] and sv.local8(s[t]) is None
    n = sv.nf(s["T2"], sv.p_idx)
    assert V.size(n) < V.size(s["T2"]) and sv.local8(n) is not None
    for t in ("T3", "T3_bare", "decoy"):
        assert sv.nf(s[t], sv.p_idx) == s[t]
    assert V.S4.sound_on_all_worlds(*s["D0"])


def rejected(U, X):
    S = V.AND_(U, X)
    return sv.nf(S, sv.p_idx) != S or sv.local8(S) is None


p, q, r = V.A(0), V.A(1), V.A(2)
assert rejected(V.AND_(p, V.OR_(q, r)), V.AND_(q, V.OR_(p, r))), "old Family U descendant must fail G6"
print("family_v tests ok", len(a))
