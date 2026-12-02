"""Detailed diagnostic for LoopUS (r02), r01 partial admissions, and WTNS-003 / WTNS-004 7-stage drops."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import sys

sys.path.insert(0, r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns006")
sys.path.insert(0, r"C:\code land\clean-rust\experiments\ff-wtns-00\wtns005-qualification")

from trace_loss_7stage import load_frozen_wtns005, overlap_bytes, intervals_for_rows  # noqa: E402
from contract import cases_from, load, sources_for, covers  # noqa: E402


def main():
    with TemporaryDirectory() as tmp:
        inc, menu = load_frozen_wtns005(Path(tmp))
        pkt = Path(r"D:\wtns005-qualification\reviewer-v01\input\packet.json")
        cases = cases_from(pkt)
        refs = load(Path(r"D:\wtns005-qualification\reviewer-v01\reference.json"))["cases"]
        preds = load(Path(r"D:\wtns005-qualification\run-v01\predictions.json"))["cases"]

        for cid in ("r01", "r02", "r04", "r05", "r06"):
            case = cases[cid]
            raw = sources_for(case, pkt.parent)
            print(f"\n=== {cid}: {case['family']} ===")
            for side in ("before", "after"):
                cands, defs = menu.windows(raw[side], case[side], side)
                for d in defs:
                    lo, hi = d["evidence"]["byte_start"], d["evidence"]["byte_end"]
                    hits = [
                        e["id"] for e in refs[cid]["excerpts"]
                        if e["side"] == side and overlap_bytes(lo, hi, e["start"], e["end"]) > 0
                    ]
                    if hits:
                        txt = raw[side][lo:hi].decode("utf-8")
                        print(f"  DEFERRED [{side}] {lo}..{hi} ({hi-lo}B, {menu.tokens(txt)} tok) "
                              f"reason={d['reason']} hits={hits} preview={txt[:85]!r}")
            for ex in refs[cid]["excerpts"]:
                side, lo, hi = ex["side"], ex["start"], ex["end"]
                admitted_ov = [
                    (i, r["evidence"]["byte_start"], r["evidence"]["byte_end"], r["cost"],
                     [(c["byte_start"], c["byte_end"]) for c in r.get("context", [])])
                    for i, r in enumerate(preds[cid]["full"]["regions"])
                    if r["side"] == side and (
                        overlap_bytes(r["evidence"]["byte_start"], r["evidence"]["byte_end"], lo, hi) > 0
                        or any(overlap_bytes(c["byte_start"], c["byte_end"], lo, hi) > 0 for c in r.get("context", []))
                    )
                ]
                s4 = covers(raw[side], intervals_for_rows(preds[cid]["full"]["regions"], side, True), lo, hi)
                if not s4:
                    print(f"  MISSED {ex['id']} ({side} {lo}..{hi}, adverse={ex['adverse']}): "
                          f"overlaps={admitted_ov}")

        # Trace WTNS-003 (28 excerpts) and WTNS-004 (16 excerpts) on frozen WTNS-005 full menu!
        for label, ppath in [
            ("WTNS-003 (5 families)", Path(r"D:\wtns004\opened-input\packet.json")),
            ("WTNS-004 (4 families)", Path(r"D:\wtns004\fresh\packet.json")),
        ]:
            data = json.loads(ppath.read_bytes())
            stats = {
                "total": 0, "s4_admitted": 0, "s5_after_adapter": 0,
                "s6_if_ctx_kept": 0, "s7_cited": 0,
                "lost_s5_only": 0, "lost_s6_only": 0, "lost_s5_and_s6": 0,
                "adverse_total": 0, "adverse_s4": 0, "adverse_s6_ctx": 0, "adverse_s7": 0,
            }
            details = []
            for c in data["cases"]:
                raw = menu.read_sources(c, ppath.parent)
                rows, _ = menu.select(c, raw, "context", menu.TOKEN_LIMIT)
                adapted = [menu.lexical_adapter(r) for r in rows]
                props = inc.propose(c, adapted)
                sel_idxs = [int(p["proposal"]["id"].removeprefix("candidate-")) for p in props]
                sel_rows = [rows[i] for i in sel_idxs]
                for r in c["references"]:
                    side, lo, hi = r["side"], r["start"], r["end"]
                    s4 = covers(raw[side], intervals_for_rows(rows, side, True), lo, hi)
                    s5 = covers(raw[side], intervals_for_rows(rows, side, False), lo, hi)
                    s6_ctx = covers(raw[side], intervals_for_rows(sel_rows, side, True), lo, hi)
                    s7 = covers(raw[side], intervals_for_rows(sel_rows, side, False), lo, hi)
                    stats["total"] += 1
                    stats["s4_admitted"] += int(s4)
                    stats["s5_after_adapter"] += int(s5)
                    stats["s6_if_ctx_kept"] += int(s6_ctx)
                    stats["s7_cited"] += int(s7)
                    if r["adverse"]:
                        stats["adverse_total"] += 1
                        stats["adverse_s4"] += int(s4)
                        stats["adverse_s6_ctx"] += int(s6_ctx)
                        stats["adverse_s7"] += int(s7)
                    if s4 and not s7:
                        if not s5 and s6_ctx:
                            stats["lost_s5_only"] += 1
                            why = "Stage5_context_strip_only"
                        elif s5 and not s6_ctx:
                            stats["lost_s6_only"] += 1
                            why = "Stage6_selection_drop_only"
                        else:
                            stats["lost_s5_and_s6"] += 1
                            why = "Stage5_AND_Stage6"
                        details.append(f"    {c['id']}/{r['id']} (adv={r['adverse']}): {why}")
            print(f"\n=== {label} (WTNS-005 full menu) ===")
            print(" ", stats)
            for d in details:
                print(d)


if __name__ == "__main__":
    main()
