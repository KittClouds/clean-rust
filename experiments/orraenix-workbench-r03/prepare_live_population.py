"""Prepare current shared exact-title/ID references and a bounded vector population."""

import argparse
from collections import defaultdict
import hashlib
import json
from pathlib import Path
import sqlite3


def encoded(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")).encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


def ref(domain, local_id, revision_id):
    return {"key": {"domain_id": domain, "local_id": local_id}, "revision_id": revision_id}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    host = json.loads(args.host.read_bytes())
    configured = set(host["domains"])
    # Resolve the normal drive path for SQLite's read-only URI.
    database = Path(host["database"].removeprefix("\\\\?\\")).resolve()
    conn = sqlite3.connect(database.as_uri() + "?mode=ro", uri=True)
    requested_caps = {"library": 512, "notebook": 512, "foxglove": 128, "agent": 128}
    refs = defaultdict(lambda: defaultdict(list))
    selected = defaultdict(list)
    sources = []
    with conn:
        conn.execute("BEGIN")
        for domain in sorted(configured):
            rows = conn.execute(
                """
                SELECT t.local_id, t.revision_id, t.title, p.byte_length, hex(p.digest), v.format_id
                FROM typed_record t
                JOIN resource r ON r.resource_id=t.resource_id AND r.current_revision_id=t.revision_id
                JOIN revision v ON v.revision_id=t.revision_id AND v.resource_id=t.resource_id
                JOIN payload p ON p.payload_id=v.payload_id
                WHERE t.domain_id=? AND t.access_tier='domain_shared'
                    AND t.lifecycle IN ('working', 'proposed', 'accepted', 'verified', 'governing')
                    AND (t.branch_id IS NULL OR t.branch_id='main')
                ORDER BY v.created_unix_ms DESC, t.local_id
                """,
                (domain,),
            )
            for local_id, revision, title, size, sha, format_id in rows:
                if not 1 <= len(local_id.encode()) <= 256 or not 1 <= len(revision.encode()) <= 256:
                    continue
                reference = ref(domain, local_id, revision)
                sources.append([domain, local_id, revision, sha.lower(), size])
                for key in dict.fromkeys((local_id, title)):
                    if 1 <= len(key.encode()) <= 256:
                        refs[domain][key].append(reference)
                if (format_id.startswith("text/") and 1 <= size <= 4096
                        and len(selected[domain]) < requested_caps[domain]):
                    selected[domain].append(reference)
    conn.close()
    # A key over the admitted posting cap is intentionally outside this exact snapshot.
    oversized = {d: [k for k, v in table.items() if len(v) > 32] for d, table in refs.items()}
    domains = {d: {k: v for k, v in table.items() if len(v) <= 32} for d, table in refs.items()}
    domain_counts = {d: len(table) for d, table in domains.items()}
    population = encoded({"schema": "orraenix.r03.shared-sources/v1", "sources": sorted(sources)})
    source_sha = digest(population)
    snapshot = {
        "schema": "orraenix.chrysalis/v1",
        "generation_id": "chrysalis:shared-current:" + source_sha,
        "revision_id": "r1",
        "source_manifest_sha256": source_sha,
        "producer": "incremental-fst/0.1.0",
        "permitted_domains": sorted(domains),
        "domains": domains,
    }
    data = encoded(snapshot)
    if len(data) > 32 * 1024 * 1024 or sum(domain_counts.values()) > 200_000:
        raise SystemExit("Chrysalis snapshot exceeds its admitted envelope")
    args.output.mkdir(exist_ok=True)
    path = args.output / "chrysalis-snapshot.json"
    path.write_bytes(data)
    (args.output / "source-manifest.json").write_bytes(population)
    (args.output / "vector-selection.json").write_bytes(encoded({"domains": dict(selected)}))
    (args.output / "chrysalis-host.json").write_bytes(encoded({
        "path": str(path.resolve()),
        "sha256": digest(data),
        **{k: snapshot[k] for k in ("generation_id", "revision_id", "source_manifest_sha256")},
    }))
    print(json.dumps({
        "source_rows": len(sources),
        "exact_id_and_title_keys": domain_counts,
        "omitted_overfull_keys": {d: len(keys) for d, keys in oversized.items()},
        "vector_rows": {d: len(items) for d, items in selected.items()},
    }))


if __name__ == "__main__":
    main()
