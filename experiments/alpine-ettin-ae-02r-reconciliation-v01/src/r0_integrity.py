"""AE-02R R0: predecessor integrity, information-authority audit, population history.

Read-only against AE-01, AE-02A and AE-02. Never opens anything under
confirm_custody. Writes only into the AE-02R workspace.
"""
from __future__ import annotations

import ast
import collections
import hashlib
import json
import math
import os
import sys
from pathlib import Path

EXP = Path(__file__).resolve().parents[2]
AE02 = EXP / "alpine-ettin-ae-02-geometry-of-meaning-v01"
AE02A = EXP / "alpine-ettin-ae-02a-reconciliation-v01"
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02")
OUT = EXP / "alpine-ettin-ae-02r-reconciliation-v01" / "receipts"

# evidence_sha256 values read from the live Library records of the AE-02 run.
REGISTERED = {
    "manifests/CONFIRMATION-AUTHORITY-RECEIPT.json": "1b72e9d69ab885033695edbe26732ce13a05292fb7f8ad46f071df44ce977702",
    "manifests/LACEY-COUNTEREXAMPLE-PACKET-MANIFEST.json": "28a00c41dfd61c48923b6f0e61eb34ff823493cd4afbf8c316e8a861243bda7d",
    "manifests/INDEPENDENT-VERIFICATION-RECEIPT.json": "79f4919609dc0a7de54da6a62ebe6d042e5bb0b810b395eb61c6a91579d4e6b8",
    "manifests/COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json": "5c7ec42170368e7a07af6c8e2321314d9c9de96422c4659f3855d755269f1ef8",
    "manifests/NONLINEAR-HOSTS-RAW-OBSERVATIONS.json": "a4bd2bb2c69c85082ae86cc276010e98dc069a11da4c5393149079422da8efc9",
    "manifests/CONTINUITY-AND-D-NECESSITY-REPORT.json": "ebc7b10824b2d8e5b5735eb68963999623cfc01f4045736ec6df814712d01a3f",
    "manifests/SOURCE-MAP-EXECUTION-AND-COMPOSITION-RECEIPT.json": "3204ff61ee80c2850bc81277760100161c0d49c473cb8db0bc0684f0f0eb8d34",
    "manifests/INDEPENDENT-POSTERIOR-VERIFICATION.json": "70903d59b3b2b8d9859acb38db4fc91e49cbdc21711f1fc06533259ddb847ec3",
    "manifests/GATE-II-COMPOSITION-DISPOSITION.json": "ee4295dea18f17364ffd04846b6edca021dcddbba2990b661e01127e94115e77",
    "manifests/GATE-I-CORRESPONDENCE-DISPOSITION.json": "564809e11d01c3511cdf85cfa94ff8d4f52415beee69f03c5e441b6d0b4a8670",
    "manifests/HYPOTHESIS-DISPOSITION.json": "ade71d3b81bbd3cf42cc699583681e0dd103681f1ebf20c87c15c216719fc0ed",
    "manifests/GATE-DISPOSITION.json": "827230db90063436dacf99a3960ba0765131d8d4dc964b8105d725d519acd675",
    "docs/NEGATIVE-DATA-LEDGER.md": "e15e8efe9f40b078b200e8ad08af713d2274ba64a81e52c19918c1367f8615ea",
    "docs/AE03-ARCHITECTURAL-RECOMMENDATION.md": "b0e56e42db522575f84f7cfe816cd22b83ddc419ba33aac8675bd90fa42d9c9a",
    "docs/SCIENTIST-HANDOFF.md": "f02f3d1b7e05c6d863dc7f44c98530e7dc8de00ffd3b4538527bbd8683e742d0",
}


def sha(p: Path) -> str:
    norm = str(p).replace("\\", "/").lower()
    # AE-02 confirmation is sealed. AE-01's confirm file is a different, already
    # exposed regression set (AE-02A reclassification) and may be hashed.
    if "research-banks/ae-02/confirm_custody" in norm or "ae02_confirm" in norm:
        raise PermissionError("AE-02 confirmation custody is sealed")
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for c in iter(lambda: f.read(1 << 20), b""):
            h.update(c)
    return h.hexdigest()


def verify_attestation(path: Path) -> dict:
    doc = json.loads(path.read_text(encoding="utf-8"))
    entries = doc.get("entries") or doc.get("ae02a_entries") or []
    bad = []
    for e in entries:
        p = Path(e["path"])
        if not p.is_file() or sha(p) != e["sha256"]:
            bad.append(str(p))
    return {"attestation": str(path.relative_to(EXP)), "entries": len(entries), "mismatches": bad}


def snapshot() -> dict:
    files = {}
    for root, dirs, names in os.walk(AE02):
        dirs[:] = [d for d in dirs if d not in ("target", "__pycache__")]
        for n in names:
            p = Path(root) / n
            files[str(p.relative_to(AE02)).replace("\\", "/")] = sha(p)
    bank = {}
    for sub in ("checkpoints", "open_populations", "capsules", "regression_exposed"):
        base = BANK / sub
        for root, _dirs, names in os.walk(base):
            for n in names:
                p = Path(root) / n
                bank[str(p.relative_to(BANK)).replace("\\", "/")] = sha(p)
    return {"source_tree": files, "bank": bank}


def leakage_static() -> dict:
    """Which functions touch evaluator truth, and does any model path read a target?"""
    findings = []
    for path in sorted((AE02 / "python" / "ae02").glob("*.py")):
        tree = ast.parse(path.read_text(encoding="utf-8"))
        for fn in [n for n in ast.walk(tree) if isinstance(n, (ast.FunctionDef,))]:
            keys = set()
            for node in ast.walk(fn):
                if isinstance(node, ast.Subscript) and isinstance(node.slice, ast.Constant) and isinstance(node.slice.value, str):
                    keys.add(node.slice.value)
                if isinstance(node, ast.Call) and getattr(node.func, "attr", "") == "get" and node.args:
                    a = node.args[0]
                    if isinstance(a, ast.Constant) and isinstance(a.value, str):
                        keys.add(a.value)
            hot = sorted(k for k in keys if k == "evaluator_only" or k.startswith("target_") or k.startswith("parsed_hint"))
            if hot:
                findings.append({"file": path.name, "function": fn.name, "line": fn.lineno, "keys": hot})
    model_methods = {"forward", "acquire_representation", "retrieve_for_verb", "step_experience", "encode_support_edges"}
    model_violations = [f for f in findings if f["function"] in model_methods]
    return {"functions_touching_truth_or_hints": findings, "model_method_violations": model_violations}


def chi2_p(table: dict) -> tuple:
    rows = sorted({r for r, _ in table})
    cols = sorted({c for _, c in table})
    n = sum(table.values())
    rs = {r: sum(table.get((r, c), 0) for c in cols) for r in rows}
    cs = {c: sum(table.get((r, c), 0) for r in rows) for c in cols}
    x2 = 0.0
    for r in rows:
        for c in cols:
            e = rs[r] * cs[c] / n
            if e > 0:
                x2 += (table.get((r, c), 0) - e) ** 2 / e
    df = (len(rows) - 1) * (len(cols) - 1)
    # Wilson-Hilferty normal approximation of the chi-square tail.
    if df == 0:
        return x2, df, 1.0
    z = ((x2 / df) ** (1 / 3) - (1 - 2 / (9 * df))) / math.sqrt(2 / (9 * df))
    return x2, df, 0.5 * math.erfc(z / math.sqrt(2))


def populations() -> dict:
    sys.path.insert(0, str(AE02 / "python"))
    from ae02.encoding import AE02Vocabulary  # read-only import; bytecode disabled

    vocab = AE02Vocabulary()
    pops = {}
    for name in ("train", "dev", "select", "stress"):
        with open(BANK / "open_populations" / f"ae02_{name}.jsonl", encoding="utf-8") as f:
            pops[name] = [json.loads(l) for l in f if l.strip()]
    overlap = {}
    sets = {
        "skeleton_id": {k: {e["skeleton_id"] for e in v} for k, v in pops.items()},
        "vocab_signature": {k: {e["vocab_signature"] for e in v} for k, v in pops.items()},
        "nonce_verb": {k: {w for e in v for w in e["nonce_verbs"]} for k, v in pops.items()},
        "episode_id": {k: {e["episode_id"] for e in v} for k, v in pops.items()},
    }
    for dim, s in sets.items():
        overlap[dim] = {
            f"train_vs_{k}": {"shared": len(s["train"] & s[k]), "of_eval": len(s[k])}
            for k in ("dev", "select", "stress")
        }
    # Indirect leakage: does the episode-local verb index predict the verb's operator?
    indirect = {}
    for name, eps in pops.items():
        table = collections.Counter()
        for e in eps:
            ev = e.get("evaluator_only", {})
            hm = ev.get("hidden_mapping") or {}
            if not isinstance(hm, dict):
                continue
            v_map, _ = vocab.build_episode_lexical_maps(e)
            for verb, prog in hm.items():
                if verb in v_map:
                    table[(v_map[verb], json.dumps(prog, sort_keys=True)[:60])] += 1
        if table:
            x2, df, p = chi2_p(table)
            indirect[name] = {"pairs": sum(table.values()), "chi2": round(x2, 2), "df": df, "p_approx": p}
    keys = sorted({k for e in pops["select"][:50] for k in e.get("evaluator_only", {})})
    return {
        "counts": {k: len(v) for k, v in pops.items()},
        "levels": {k: dict(collections.Counter(e["level"] for e in v)) for k, v in pops.items()},
        "overlap": overlap,
        "verb_index_vs_hidden_operator": indirect,
        "evaluator_only_keys": keys,
    }


def denominators() -> dict:
    raw = json.loads((AE02 / "manifests" / "FUNCTIONAL-FACTORIAL-RAW-OBSERVATIONS.json").read_text(encoding="utf-8"))
    out = {}
    for row in raw["rows"]:
        out.setdefault(row["cell"], []).append(
            {"seed": row["seed"], **{k: row["ft"].get(k) for k in ("FT01_select_l0", "FT02_select_l1_seq_comp", "FT03_select_l2_conditional", "FT03b_select_l2_all_incl_withheld")}}
        )
    return out


def main() -> None:
    OUT.mkdir(parents=True, exist_ok=True)
    attest = [
        verify_attestation(AE02A / "manifests" / "AE01-IMMUTABILITY-ATTESTATION.json"),
        verify_attestation(AE02 / "contracts" / "PREDECESSOR-INTEGRITY-MANIFEST.json"),
    ]
    registered = {rel: (sha(AE02 / rel) == h) for rel, h in REGISTERED.items()}
    snap = snapshot()
    snap_path = OUT / "AE02-IMMUTABILITY-SNAPSHOT.json"
    if snap_path.exists():
        prior = json.loads(snap_path.read_text(encoding="utf-8"))
        drift = [k for part in ("source_tree", "bank") for k in set(prior[part]) | set(snap[part]) if prior[part].get(k) != snap[part].get(k)]
    else:
        snap_path.write_text(json.dumps(snap, indent=1), encoding="utf-8")
        drift = []
    report = {
        "schema": "ae02r.r0_integrity/1",
        "attestations": attest,
        "library_registered_hash_matches": registered,
        "library_registered_all_match": all(registered.values()),
        "ae02_snapshot_files": {k: len(v) for k, v in snap.items()},
        "ae02_snapshot_drift": drift,
        "notebook_locator_correction": {"wrong": "note_fb61480fd6a94d5d", "correct": "note_fb61480fd6a945d5", "verified_by": "direct read-only retrieval of the correct id"},
        "information_authority_static": leakage_static(),
        "populations": populations(),
        "factorial_denominators": denominators(),
        "confirm_custody": "not opened, not hashed, not read by AE-02R",
    }
    (OUT / "R0-INTEGRITY-RECEIPT.json").write_text(json.dumps(report, indent=1), encoding="utf-8")
    print("attestations", [(a["entries"], len(a["mismatches"])) for a in attest])
    print("registered all match", report["library_registered_all_match"], sum(registered.values()), "/", len(registered))
    print("snapshot", report["ae02_snapshot_files"], "drift", len(drift))
    print("model violations", report["information_authority_static"]["model_method_violations"])
    for f in report["information_authority_static"]["functions_touching_truth_or_hints"]:
        print("  ", f["file"], f["function"], f["keys"])
    print(json.dumps(report["populations"], indent=1)[:2600])
    for cell, rows in report["factorial_denominators"].items():
        if cell in ("FX0_EXACT_EXACT", "FX1_EQUIV_EXACT_EXEC"):
            print(cell, json.dumps(rows[0]))


if __name__ == "__main__":
    main()
