"""Independent NumPy/Python audit for frozen GF-04 inputs and Rust receipts."""
from __future__ import annotations
import hashlib
import json
import math
import re
from fractions import Fraction
from array import array
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
RUN = ROOT / "results" / "gf04-v03"
POP = ROOT / "POPULATION-MANIFEST-GF04-V01.json"
RAW = RUN / "GF04-RUST-RAW-V01.tsv"
TOPS = RUN / "GF04-RUST-TOPK-V01.tsv"
ROLE_NAMES = ["DEV", "SELECT", "STRESS", "SCALE-4096"]
FAMILY_NAMES = ["isotropic", "lowrank", "shifted_energy", "shared_center",
                "ties_duplicates", "zero_query", "heterogeneous_residual"]


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def aux_map(text: str) -> dict[str, str]:
    out = {}
    for field in text.split(";"):
        if "=" in field:
            key, value = field.split("=", 1)
            out[key] = value
    return out


def first_int(text: str) -> int:
    match = re.match(r"-?\d+", text)
    if not match:
        raise ValueError(f"not an integer: {text}")
    return int(match.group())


def interval_certificate(low: np.ndarray, high: np.ndarray, k: int) -> tuple[bool, bool, list[int]]:
    ids = np.arange(len(low), dtype=np.int64)
    order = np.lexsort((ids, -low))
    threshold = int(order[k - 1])
    outsiders = order[k:]
    member = bool(np.all((high[outsiders] < low[threshold]) |
                         ((high[outsiders] == low[threshold]) & (outsiders > threshold))))
    ranked = order[:k]
    ordered = True
    for a, b in zip(ranked[:-1], ranked[1:]):
        if not (low[a] > high[b] or (low[a] == high[b] and a < b)):
            ordered = False
            break
    return member, ordered, ranked.astype(int).tolist()


def ceil_sqrt(value: int) -> int:
    root = math.isqrt(value)
    return root if root * root == value else root + 1


def independent_topk(matrix: np.ndarray, query: np.ndarray, k: int = 10) -> tuple[list[int], list[int]]:
    scores = matrix.astype(np.int64) @ query.astype(np.int64)
    ids = np.arange(matrix.shape[0], dtype=np.int64)
    order = np.lexsort((ids, -scores))[:k]
    return order.astype(int).tolist(), scores[order].astype(int).tolist()


def audit_source_manifest() -> int:
    manifest = json.loads((ROOT / "SOURCE-MANIFEST-GF04-V01.json").read_text(encoding="utf-8"))
    for record in manifest["pinned_notebook_sources"]:
        payload = (ROOT / record["path"]).read_bytes()
        if len(payload) != record["bytes"] or hashlib.sha256(payload).hexdigest() != record["sha256"]:
            raise AssertionError(f"pinned source mismatch: {record['key']}")
    for record in manifest["inherited_atlases"]:
        if sha256(ROOT / record["artifact"]) != record["sha256"]:
            raise AssertionError(f"inherited atlas mismatch: {record['artifact']}")
    return len(manifest["pinned_notebook_sources"]) + len(manifest["inherited_atlases"])


def audit_block_certificates(entries: list[dict], raw_rows: list[list[str]],
                             block_ids: dict[tuple[str, int, str], list[int]],
                             population_data: dict[str, tuple[np.ndarray, np.ndarray]]) -> tuple[int, int]:
    tested = 0
    total_saved = 0
    rows = [r for r in raw_rows if r[0] == "block"]
    if len(rows) != 168:
        raise AssertionError(f"expected 168 block policy receipts, got {len(rows)}")
    entry_by_generation = {}
    for entry in entries:
        generation = f"gf04-r{ROLE_NAMES.index(entry['role'])}-f{FAMILY_NAMES.index(entry['family'])}-s{entry['seed']}"
        entry_by_generation[generation] = entry
    for row in rows:
        _, role, family, generation, qid_s, policy_name, coords_s, aux_s = row
        qid = int(qid_s)
        entry = entry_by_generation[generation]
        matrix, queries = population_data[generation]
        query = queries[qid].astype(np.int64)
        n, d = matrix.shape
        blocks = d // 8
        qnorm = np.sum(query.reshape(blocks, 8) ** 2, axis=1, dtype=np.int64)
        xnorm = np.sum(matrix.reshape(n, blocks, 8).astype(np.int64) ** 2, axis=2, dtype=np.int64)
        aux = aux_map(aux_s)
        rounds = int(aux["rounds"])
        acquired: list[int] = []
        if policy_name == "fixed_coordinates":
            order = list(range(blocks))
        elif policy_name == "query_energy_coordinates":
            order = sorted(range(blocks), key=lambda b: (-int(qnorm[b]), b))
        elif policy_name == "decision_coordinates":
            order = sorted(range(blocks), key=lambda b: (
                -max(ceil_sqrt(int(qnorm[b]) * int(xnorm[i, b])) for i in range(n)), b))
        else:
            raise AssertionError(f"unknown acquisition schedule {policy_name}")
        acquired = order[:rounds]
        policy_key = policy_name.removesuffix("_coordinates")
        partial = np.zeros(n, dtype=np.int64)
        first_member = None; first_order = None; cert_ids = None
        for stage in range(rounds + 1):
            radius = np.zeros(n, dtype=np.int64)
            for b in range(blocks):
                if b not in acquired[:stage]:
                    radius += np.fromiter((ceil_sqrt(int(qnorm[b]) * int(xnorm[i, b])) for i in range(n)),
                                           dtype=np.int64, count=n)
            low, high = partial - radius, partial + radius
            member, ordered, ids = interval_certificate(low, high, 10)
            if member and first_member is None: first_member = stage
            if ordered and first_order is None: first_order = stage
            if member and ordered:
                cert_ids = ids
                break
            if stage < rounds:
                b = acquired[stage]
                partial += matrix[:, b * 8:(b + 1) * 8].astype(np.int64) @ query[b * 8:(b + 1) * 8]
        if cert_ids is None or stage != rounds or first_member is None or first_order is None:
            raise AssertionError(f"independent interval stop gate failed: {generation} {qid} {policy_name}")
        if cert_ids != block_ids[(generation, qid, policy_key)]:
            raise AssertionError(f"block certificate IDs differ from independent lower-key order: {generation} {qid} {policy_name}")
        for field, expected in (("membership_round", first_member), ("ordering_round", first_order)):
            match = re.fullmatch(r"Some\((\d+)\)", aux[field])
            if not match or int(match.group(1)) != expected:
                raise AssertionError(f"task stopping stage mismatch: {generation} {qid} {policy_name} {field}")
        exact_ids, _ = independent_topk(matrix, queries[qid])
        if cert_ids != exact_ids:
            raise AssertionError(f"block certificate differs from exact oracle: {generation} {qid} {policy_name}")
        expected_coords = n * 8 * rounds
        if int(coords_s) != expected_coords or int(aux["logical_bytes"]) != expected_coords * 4:
            raise AssertionError(f"logical acquisition accounting mismatch: {generation} {qid} {policy_name}")
        expected_index = n * blocks * 8
        if int(aux["shared_index_coordinates"]) != n * d or int(aux["shared_index_bytes"]) != expected_index:
            raise AssertionError(f"shared block index economics mismatch: {generation}")
        acquired_dims = np.array([b * 8 + j for b in acquired for j in range(8)], dtype=np.int64)
        if len(acquired_dims):
            row_ids = np.arange(n, dtype=np.int64).reshape(n, 1)
            pages = np.unique((64 + (row_ids * d + acquired_dims.reshape(1, -1)) * 4) // 4096)
        else:
            pages = np.array([], dtype=np.int64)
        if len(pages) != int(aux["pages"]):
            raise AssertionError(f"mapped page footprint mismatch: {generation} {qid} {policy_name}")
        if aux.get("certified") != "true":
            raise AssertionError("Rust did not mark a complete ordering certificate")
        total_saved += n * d - expected_coords
        tested += 1
    return tested, total_saved


def audit_box_coverage(entries: list[dict], raw_rows: list[list[str]],
                       population_data: dict[str, tuple[np.ndarray, np.ndarray]],
                       top_rows: dict) -> int:
    rows = [r for r in raw_rows if r[0] == "coverage"]
    if len(rows) != 28:
        raise AssertionError(f"expected 28 coverage receipts, got {len(rows)}")
    for row in rows:
        _, role, family, generation, qid_s, _, refined_s, aux_s = row
        qid = int(qid_s)
        matrix, queries = population_data[generation]
        q = queries[qid].astype(np.int64)
        n, d = matrix.shape
        chunk = 256
        boxes = []
        for start in range(0, n, chunk):
            part = matrix[start:min(n, start + chunk)]
            lo = part.min(axis=0).astype(np.int64)
            hi = part.max(axis=0).astype(np.int64)
            box_lo = int(np.where(q >= 0, lo * q, hi * q).sum(dtype=np.int64))
            box_hi = int(np.where(q >= 0, hi * q, lo * q).sum(dtype=np.int64))
            boxes.append((start, min(n, start + chunk), box_lo, box_hi))
        scores = matrix.astype(np.int64) @ q
        refined = set()
        exact = []
        while True:
            remaining = [i for i in range(len(boxes)) if i not in refined]
            if len(exact) >= 10:
                winners = sorted(exact, key=lambda x: (-x[0], x[1]))
                threshold_score, threshold_id = winners[9]
                can_stop = all((boxes[i][3] < threshold_score) or
                               (boxes[i][3] == threshold_score and boxes[i][0] > threshold_id)
                               for i in remaining)
                if can_stop:
                    break
            if not remaining:
                break
            chosen = min(remaining, key=lambda i: (-boxes[i][3], boxes[i][0]))
            start, end, _, _ = boxes[chosen]
            refined.add(chosen)
            exact.extend((int(scores[i]), i) for i in range(start, end))
        expected_ids = [i for _, i in sorted(exact, key=lambda x: (-x[0], x[1]))[:10]]
        delivered = top_rows.get(("coverage", generation, qid), [])
        if [i for i, _ in delivered] != expected_ids:
            raise AssertionError(f"coverage-pruned exact membership mismatch: {generation}")
        aux = aux_map(aux_s)
        if len(refined) != int(refined_s) or len(boxes) - len(refined) != int(aux["eliminated_boxes"]):
            raise AssertionError(f"box-refinement counts mismatch: {generation}")
        if int(aux["covered_candidates"]) != n or aux.get("generation_bound") != "true" or aux.get("source_bound") != "true":
            raise AssertionError(f"coverage scope missing or incomplete: {generation}")
    return len(rows)


def audit_bitplanes(entries: list[dict], raw_rows: list[list[str]], top_rows: dict,
                    population_data: dict[str, tuple[np.ndarray, np.ndarray]]) -> tuple[int, int]:
    rows = [r for r in raw_rows if r[0] == "bitplane"]
    if len(rows) != 28:
        raise AssertionError(f"expected 28 bitplane records, got {len(rows)}")
    intervals = 0
    intersections = 0
    entry_by_generation = {}
    for entry in entries:
        generation = f"gf04-r{ROLE_NAMES.index(entry['role'])}-f{FAMILY_NAMES.index(entry['family'])}-s{entry['seed']}"
        entry_by_generation[generation] = entry
    for row in rows:
        _, role, family, generation, qid_s, _, cert_s, aux_s = row
        qid = int(qid_s); planes = int(cert_s); entry = entry_by_generation[generation]
        matrix, queries = population_data[generation]
        n, d = matrix.shape; count = n * d
        aux = aux_map(aux_s)
        blob = (RUN / "bitplanes" / aux["codec_file"]).read_bytes()
        if len(blob) != (count * 13 + 7) // 8 or len(blob) != int(aux["storage_bytes"]):
            raise AssertionError(f"bitplane storage length mismatch: {generation}")
        flat = matrix.reshape(-1).astype(np.int64)
        actual_codes = (flat & 0x1fff).astype(np.uint16)
        packed = np.frombuffer(blob, dtype=np.uint8)
        positions = np.arange(count, dtype=np.int64)
        decoded = np.zeros(count, dtype=np.uint16)
        for plane in range(13):
            bit_positions = plane * count + positions
            got = (packed[bit_positions >> 3] >> (7 - (bit_positions & 7))) & 1
            expected = (actual_codes >> (12 - plane)) & 1
            if not np.array_equal(got.astype(np.uint16), expected):
                raise AssertionError(f"bitplane source-bit mismatch: {generation} plane={plane}")
            decoded = (decoded << 1) | got.astype(np.uint16)
        if not np.array_equal(decoded, actual_codes):
            raise AssertionError(f"full bitplane decode mismatch: {generation}")
        if count * 13 % 8:
            pad = 8 - (count * 13 % 8)
            if packed[-1] & ((1 << pad) - 1):
                raise AssertionError(f"nonzero bitplane padding: {generation}")
        for p in range(14):
            if p == 0:
                lo = np.full(count, -4096, dtype=np.int64)
                hi = np.full(count, 4095, dtype=np.int64)
            else:
                shift = 13 - p
                code_lo = (decoded.astype(np.int64) >> shift) << shift
                code_hi = code_lo + ((1 << shift) - 1)
                lo = np.where(code_lo & 4096, code_lo - 8192, code_lo)
                hi = np.where(code_hi & 4096, code_hi - 8192, code_hi)
            if not np.all((lo <= flat) & (flat <= hi)):
                raise AssertionError(f"coordinate interval failed at plane {p}: {generation}")
            intervals += count
        q = queries[qid].astype(np.int64)
        ids = np.arange(n, dtype=np.int64)
        first_membership = None; first_order = None; first_both = None
        bitplane_low_at_stop = None; bitplane_high_at_stop = None
        for p in range(14):
            if p == 0:
                lo_m = np.full((n, d), -4096, dtype=np.int64)
                hi_m = np.full((n, d), 4095, dtype=np.int64)
            else:
                shift = 13 - p
                code_lo = (decoded.astype(np.int64) >> shift) << shift
                code_hi = code_lo + ((1 << shift) - 1)
                lo_m = np.where(code_lo & 4096, code_lo - 8192, code_lo).reshape(n, d)
                hi_m = np.where(code_hi & 4096, code_hi - 8192, code_hi).reshape(n, d)
            qrow = q.reshape(1, d)
            low_scores = np.where(qrow >= 0, lo_m * qrow, hi_m * qrow).sum(axis=1, dtype=np.int64)
            high_scores = np.where(qrow >= 0, hi_m * qrow, lo_m * qrow).sum(axis=1, dtype=np.int64)
            truth = matrix.astype(np.int64) @ q
            if not np.all((low_scores <= truth) & (truth <= high_scores)):
                raise AssertionError(f"score interval failed at plane {p}: {generation}")
            if p == planes:
                bitplane_low_at_stop = low_scores.copy()
                bitplane_high_at_stop = high_scores.copy()
            mem, order, _ = interval_certificate(low_scores, high_scores, 10)
            if mem and first_membership is None: first_membership = p
            if order and first_order is None: first_order = p
            if mem and order and first_both is None: first_both = p
        if first_both != planes or first_membership != int(aux["membership_plane"]) or first_order != int(aux["ordering_plane"]):
            raise AssertionError(f"reported stopping plane mismatch: {generation}")
        qnorm = np.sum(q.reshape(d // 8, 8) ** 2, axis=1, dtype=np.int64)
        xnorm = np.sum(matrix.reshape(n, d // 8, 8).astype(np.int64) ** 2, axis=2, dtype=np.int64)
        radius = np.zeros(n, dtype=np.int64)
        for b in range(d // 8):
            product = qnorm[b] * xnorm[:, b]
            roots = np.floor(np.sqrt(product.astype(np.float64))).astype(np.int64)
            roots += (roots * roots < product).astype(np.int64)
            radius += roots
        block_low, block_high = -radius, radius
        intersect_low = np.maximum(block_low, bitplane_low_at_stop)
        intersect_high = np.minimum(block_high, bitplane_high_at_stop)
        exact_scores = matrix.astype(np.int64) @ q
        if np.any(intersect_low > intersect_high) or not np.all((intersect_low <= exact_scores) & (exact_scores <= intersect_high)):
            raise AssertionError(f"compatible block/bitplane intersection excluded an exact score: {generation}")
        row = next(r for r in raw_rows if r[0] == "intersection_population" and r[3] == generation)
        if int(row[6]) != n or "invalid=0" not in row[7]:
            raise AssertionError(f"live compatible intersection receipt missing: {generation}")
        intersections += n
        exact_ids, exact_scores = independent_topk(matrix, q)
        compressed = top_rows[("compressed", generation, qid)]
        if compressed != list(zip(exact_ids, exact_scores)):
            raise AssertionError(f"direct compressed exact parity failed: {generation}")
    return len(rows), intervals, intersections


def main() -> None:
    source_checks = audit_source_manifest()
    population_manifest = json.loads(POP.read_text(encoding="utf-8"))
    raw_rows = [line.rstrip("\n").split("\t") for line in RAW.read_text(encoding="utf-8").splitlines()[1:]]
    top_rows: dict[tuple[str, str, int], list[tuple[int, int]]] = {}
    for line in TOPS.read_text(encoding="utf-8").splitlines()[1:]:
        kind, generation, qid_s, rank_s, id_s, score_s = line.split("\t")
        key = (kind, generation, int(qid_s))
        top_rows.setdefault(key, []).append((int(id_s), int(score_s)))
    block_ids = {}
    for row in raw_rows:
        if row[0] == "block_ids":
            block_ids[(row[3], int(row[4]), row[5])] = [int(x) for x in row[6].split(",")]

    population_data = {}
    total_objects = 0; total_dimensions = 0; exact_sets = 0
    for entry in population_manifest["entries"]:
        path = ROOT / entry["path"]
        payload = path.read_bytes()
        if len(payload) != entry["bytes"] or hashlib.sha256(payload).hexdigest() != entry["sha256"]:
            raise AssertionError(f"frozen population digest mismatch: {path.name}")
        header = payload[:64].split(b"\n", 1)[0].decode("ascii")
        fields = header.split("|")
        n, d, qn = int(fields[4][1:]), int(fields[5][1:]), int(fields[6][1:])
        values = np.frombuffer(payload, dtype="<i4", offset=64)
        if values.size != (n + qn) * d:
            raise AssertionError(f"payload shape mismatch: {path.name}")
        generation = f"gf04-r{ROLE_NAMES.index(entry['role'])}-f{FAMILY_NAMES.index(entry['family'])}-s{entry['seed']}"
        matrix = values[:n * d].reshape(n, d)
        queries = values[n * d:].reshape(qn, d)
        population_data[generation] = (matrix, queries)
        total_objects += n; total_dimensions += n * d
        rust_pop = next(r for r in raw_rows if r[0] == "population" and r[3] == generation)
        pop_aux = aux_map(rust_pop[7])
        if pop_aux["sha256"] != entry["sha256"] or int(rust_pop[6]) != n:
            raise AssertionError(f"Rust source identity does not match frozen manifest: {generation}")
        for qid in {0, qn - 1}:
            exact_ids, exact_scores = independent_topk(matrix, queries[qid])
            rust = top_rows[("exact", generation, qid)]
            if rust != list(zip(exact_ids, exact_scores)):
                raise AssertionError(f"exact Rust/Python score-order parity failed: {generation} q{qid}")
            exact_sets += 1
            for kind in ("tie_control", "compressed", "differential", "coverage"):
                key = (kind, generation, qid)
                if key in top_rows and top_rows[key] != list(zip(exact_ids, exact_scores)):
                    raise AssertionError(f"{kind} parity failed: {generation} q{qid}")
    block_count, saved = audit_block_certificates(population_manifest["entries"], raw_rows, block_ids, population_data)
    box_count = audit_box_coverage(population_manifest["entries"], raw_rows, population_data, top_rows)
    bitplane_count, interval_count, intersections = audit_bitplanes(population_manifest["entries"], raw_rows, top_rows, population_data)

    simd_rows = [r for r in raw_rows if r[0] == "kernel"]
    if len(simd_rows) != 28 or any("simd_mismatches=0" not in r[7] for r in simd_rows):
        raise AssertionError("bounded SIMD exact-integer parity missing")
    decoder_rows = [r for r in raw_rows if r[0] == "decoder"]
    if len(decoder_rows) < 4 or any(r[6] != "true" for r in decoder_rows if r[5] in {"exact_dyadic_score_in_interval", "qdotx_in_interval", "old_bound_falsified"}):
        raise AssertionError("decoder or orthogonality counterexample receipt failed")
    expected_scores = {"orthogonal_bound_contains": Fraction(1),
                       "exact_dyadic_score_in_interval": Fraction(-7),
                       "qdotx_in_interval": Fraction(1)}
    for row in decoder_rows:
        if row[5] in expected_scores:
            aux = aux_map(row[7])
            target = expected_scores[row[5]]
            if not (Fraction.from_float(float(aux["low"])) <= target <= Fraction.from_float(float(aux["high"]))):
                raise AssertionError(f"exact decoder score escaped interval: {row[4]}")
    counter = next(r for r in decoder_rows if r[5] == "old_bound_falsified")
    counter_aux = aux_map(counter[7])
    if not (float(counter_aux["actual_error"]) > float(counter_aux["old_bound"]) and
            float(counter_aux["gram_correction"]) == 0.1875):
        raise AssertionError("nonorthogonal decoder counterexample did not falsify the old bound")
    arithmetic = [r for r in raw_rows if r[0] == "arithmetic" and r[5] == "exact_dyadic_vs_binary64_left_fold"]
    if len(arithmetic) != 1 or arithmetic[0][6] != "true" or aux_map(arithmetic[0][7])["left_fold"] != "0":
        raise AssertionError("exact dyadic versus binary64 cancellation control mismatch")
    fallback_rows = [r for r in raw_rows if r[0] == "fallback"]
    if len(fallback_rows) != 28 or any("exact_fallback_parity=true" not in r[7] for r in fallback_rows):
        raise AssertionError("fallback evidence incomplete")

    receipt = {
        "schema": "abyss.gf04.independent-parity-receipt.v1",
        "method": "separate NumPy int64 score oracle; Python arbitrary-precision bound and ranking checks; independent packed-bit decoder",
        "source_records_verified": source_checks,
        "population_fixtures_verified": len(population_manifest["entries"]),
        "objects_total_with_repeated_roles": total_objects,
        "candidate_coordinate_values": total_dimensions,
        "exact_topk_query_sets": exact_sets,
        "block_interval_certificates_independently_recomputed": block_count,
        "block_logical_coordinates_not_acquired": saved,
        "population_coverage_pruning_certificates_recomputed": box_count,
        "bitplane_codecs_independently_decoded": bitplane_count,
        "coordinate_interval_containment_checks": interval_count,
        "live_compatible_bound_intersections": intersections,
        "wide_simd_exact_bounded_domain_mismatch_count": 0,
        "decoder_exact_fraction_containment_checks": len(expected_scores),
        "nonorthogonal_old_bound_falsification": True,
        "exact_dyadic_binary64_cancellation_control": "exact=1;left_fold=0",
        "invalid_or_mismatched_delivered_evidence": 0,
        "status": "PASS_WITH_DECLARED_SYNTHETIC_AND_RESOURCE_LIMITS",
    }
    target = RUN / "GF04-INDEPENDENT-PARITY-RECEIPT-V01.json"
    target.write_text(json.dumps(receipt, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, indent=2))


if __name__ == "__main__":
    main()
