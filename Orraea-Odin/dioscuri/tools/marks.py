"""Holds a finished hunt against the marks in GATES.md. Usage: python -I -B marks.py BOXED.json RUN_DIR READ_BY_EYE.txt HOUSE
or: python -I -B marks.py --house BOXED.json HOUSE, which only looks whether the files of the tiles are as they were."""
import hashlib, json, sys
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import report as R

def house_as_it_was(boxed, house):
    files = {}
    for f in json.loads(Path(boxed).read_text(encoding="utf-8"))["functions"]: files[f["folder"] + "/" + f["file"].replace("\\", "/").split("/")[-1]] = f["sha"]
    changed = [n for n, sha in files.items() if not (Path(house) / n).exists() or hashlib.sha256((Path(house) / n).read_bytes()).hexdigest() != sha]
    print(f"FILES_OF_THE_TILES={len(files)} CHANGED={len(changed)}", *changed)
    return len(files), changed

def main():
    if sys.argv[1] == "--house": sys.exit(bool(house_as_it_was(*sys.argv[2:4])[1]))
    boxed, run, read, house = sys.argv[1:5]
    raw, by = R.load(boxed, run)
    m = R.marks(raw, by)
    full = R.groups_of(raw)
    tiles, texts = (lambda g: {f["family"] for f in g}), (lambda g: {f["text"] for f in g})
    seen = set(Path(read).read_text(encoding="utf-8").split()) if Path(read).exists() else set()
    claimed = [g for g in full if len(tiles(g)) > 1 and len(texts(g)) > 1]
    unread = sorted({f"{f['text']} {R.where(f)}" for g in claimed for f in g if f["text"] not in seen})
    poked, whole = sum(f["home"] >= 0 for f in raw["fn"]), sum(f["home"] == R.FULL for f in raw["fn"])
    files, changed = house_as_it_was(boxed, house)
    m.update(functions=len(raw["fn"]), folders=len({f["folder"] for f in raw["fn"]}), poked=poked, poked_with_all_their_types_hold=whole, groups=len(full), functions_in_groups=sum(map(len, full)),
        groups_with_another_handwriting=sum(len({R.hand(f) for f in g}) > 1 for g in full), groups_across_tiles=sum(len(tiles(g)) > 1 for g in full),
        across_tiles_in_another_handwriting=sum(len(tiles(g)) > 1 and len({R.hand(f) for f in g}) > 1 for g in full), every_input_tried=sum(g[0]["few"] > 0 for g in full),
        alike_only_as_far_as_tried=len(R.groups_of(raw, partly=True)), alike_across_types=sum(len(r) == 4 for r in raw["apart"]), part_later=sum(len(r) > 4 for r in raw["apart"]), near=len(raw["near"]),
        only_the_second_round_told_apart=raw["fell"], read_by_eye=len(claimed), not_read=unread, files_of_the_tiles=files)
    ok = {
        "D1 in boxes": len(raw["fn"]) >= 1900 and 100 * poked >= 97 * len(raw["fn"]) and 100 * whole >= 90 * len(raw["fn"]),
        "D2 rewritten found, decoys not": m["planted_known"] == m["planted_found"] == 15 and m["decoys"] == 4 and not m["decoys_taken_for_twins"],
        "D3 same text never split": m["same_text_split"] == 0 and m["paladin_exuvia"],
        "D4 Mimesis agrees": m["whole_masks"] >= 200 and not m["one_face_two_groups"] and not m["one_group_two_faces"],
        "D6 read by eye": not unread,
        "D9 tiles untouched": not changed,
    }
    m["marks"] = ok
    (Path(run) / "marks.json").write_text(json.dumps(m, indent=1) + "\n", encoding="utf-8", newline="\n")
    for k, v in ok.items(): print("PASS" if v else "FAIL", k)
    print(json.dumps({k: v for k, v in m.items() if k != "marks" and v not in ([], None)}))
    sys.exit(not all(ok.values()))
if __name__ == "__main__": main()
