"""T00 census + read-only extraction of admitted First Breath populations.

Opens every pinned First Breath store read-only (sqlite mode=ro), parses the PHXEM001 exact page,
verifies the passport's vector-values digest, the population payload digest and unit-L2 contract,
and writes per-population float32 arrays + identity tables to an out-of-repo data directory.

Usage: python -I -B t00_extract.py <data_dir> <census_json_out>
"""
import hashlib
import json
import sqlite3
import struct
import sys
from pathlib import Path

import numpy as np

HALL = Path(r"D:\orraenix-hall-v01")
LIVE = Path(r"D:\orraenix-workbench-r03-live-20261211-a002\stores-a002")
STORES = [(f"foxglove-{b}", HALL / f"book-{b}" / "first-breath-foxglove.sqlite") for b in "ABCDEFGH"]
STORES += [("library", LIVE / "first-breath-library.sqlite"),
           ("notebook", LIVE / "first-breath-notebook.sqlite"),
           ("foxglove-r03-live", LIVE / "first-breath-foxglove.sqlite")]

HDR = struct.Struct("<8sIIIHHII6Q" + "32s" * 8 + "4Q")
ROW = struct.Struct("<QQ32sQIIIIHHI2Q")


def sha(b):
    return hashlib.sha256(b).hexdigest()


def payload(c, like):
    rows = c.execute("select r.revision_id, r.format_id, p.bytes, p.digest from revision r join payload p "
                     "on p.payload_id=r.payload_id where r.format_id like ?", (f"%{like}%",)).fetchall()
    if len(rows) != 1:
        raise ValueError(f"expected one {like} payload, got {len(rows)}")
    return rows[0]


def parse_page(b):
    h = HDR.unpack_from(b, 0)
    (magic, ver, hsize, flags, sfmt, _r, dim, rsize, total, roff, rlen, voff, vlen, n) = h[:14]
    hashes = h[14:22]
    assert magic == b"PHXEM001" and ver == 1 and sfmt == 1 and total == len(b), "bad PHXEM001 header"
    assert rsize == ROW.size and rlen == n * rsize and vlen == n * dim * 4
    vec = np.frombuffer(b, dtype="<f4", count=n * dim, offset=voff).reshape(n, dim).copy()
    rows = [ROW.unpack_from(b, roff + i * rsize) for i in range(n)]
    for i, r in enumerate(rows):
        assert r[6] == i and r[7] == dim, "row ordinal/dimension mismatch"
        assert r[3] == i * dim, "vector_start mismatch"
    return dict(dim=dim, rows=n, flags=flags, normalized_rows=sum(1 for r in rows if r[10] & 1),
                model_identity_hash=hashes[2].hex(), model_asset_hash=hashes[3].hex(),
                config_hash=hashes[4].hex(), vectors_hash_blake3=hashes[6].hex(),
                header_bytes=hsize, total_len=total), vec, b[voff:voff + vlen]


def main():
    out = Path(sys.argv[1])
    out.mkdir(parents=True, exist_ok=True)
    census = []
    for name, path in STORES:
        c = sqlite3.connect(f"file:{path.as_posix()}?mode=ro", uri=True)
        _, _, pb, _ = payload(c, "generation-passport")
        passport = json.loads(pb)
        _, _, popb, popd = payload(c, "vector-population")
        population = json.loads(popb)
        _, _, eb, _ = payload(c, "phxem001")
        _, _, qb, _ = payload(c, "phxtq001")
        meta, vec, raw = parse_page(eb)
        checks = {
            "vector_values_sha256_matches_passport": sha(raw) == passport["vector_values_sha256"],
            "population_payload_sha256_matches_passport": sha(popb) == passport["population_payload_sha256"],
            "rows_match": meta["rows"] == passport["rows"] == len(population["entries"]),
            "dimension_match": meta["dim"] == passport["dimension"] == passport["space"]["dimension"],
            "space_match": population["space_id"] == passport["space_id"],
            "finite": bool(np.isfinite(vec).all()),
        }
        norms = np.linalg.norm(vec.astype(np.float64), axis=1)
        sources = {(e["source"]["resource_id"], e["source"]["revision_id"]) for e in population["entries"]}
        rec = dict(population=name, store=str(path), store_sha256=sha(path.read_bytes()),
                   generation_id=passport["generation_id"], label=passport.get("label"),
                   space_id=passport["space_id"], space=passport["space"], bits=passport["bits"],
                   retention=passport["retention"], rows=meta["rows"], dimension=meta["dim"],
                   distinct_sources=len(sources), exact_page=meta, exact_page_bytes=len(eb),
                   turboquant_payload_bytes=len(qb), turboquant_payload_sha256=sha(qb),
                   norm_min=float(norms.min()), norm_max=float(norms.max()),
                   max_abs_sq_norm_dev=float(np.abs(norms ** 2 - 1).max()),
                   interval_bytes_min=min(e["end"] - e["start"] for e in population["entries"]),
                   interval_bytes_max=max(e["end"] - e["start"] for e in population["entries"]),
                   checks=checks, admitted=all(checks.values()))
        census.append(rec)
        if rec["admitted"]:
            np.save(out / f"{name}.vectors.npy", vec)
            ids = [{"ordinal": e["ordinal"], "occurrence_id": e["occurrence_id"],
                    "resource_id": e["source"]["resource_id"], "revision_id": e["source"]["revision_id"],
                    "start": e["start"], "end": e["end"]} for e in population["entries"]]
            (out / f"{name}.identity.json").write_text(json.dumps(ids), encoding="utf-8")
        print(name, rec["rows"], rec["dimension"], rec["admitted"], checks)
    Path(sys.argv[2]).write_text(json.dumps(census, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
