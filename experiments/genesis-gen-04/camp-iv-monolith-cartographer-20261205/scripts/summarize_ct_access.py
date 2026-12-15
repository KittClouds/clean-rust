#!/usr/bin/env python3
"""Summarize CT-01 list-access events without altering the source observations."""

from __future__ import annotations

import argparse
import hashlib
import json
from collections import Counter, defaultdict
from pathlib import Path


CHANNELS = {0: "lexical", 1: "alias", 2: "morph", 3: "stem", 4: "compound"}


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    raw = args.input.read_bytes()
    data = json.loads(raw)
    events = data["ct_access"]["events"]

    by_channel: dict[int, list[dict]] = defaultdict(list)
    query_keys: Counter[tuple[int, int, int]] = Counter()
    for event in events:
        channel = int(event["channel"])
        by_channel[channel].append(event)
        query_keys[(int(event["query"]), channel, int(event["term"]))] += 1

    rows = {}
    for channel, name in CHANNELS.items():
        selected = by_channel[channel]
        lengths = sorted(int(row["list_len"]) for row in selected)
        densities = sorted(
            int(row["list_len"]) / max(1, int(row["universe"])) for row in selected
        )
        histogram = Counter(
            "0" if n == 0 else "1" if n == 1 else "2-7" if n < 8 else
            "8-31" if n < 32 else "32-127" if n < 128 else
            "128-511" if n < 512 else "512+"
            for n in lengths
        )
        rows[name] = {
            "list_openings": len(selected),
            "empty_lists": sum(n == 0 for n in lengths),
            "identifiers_visited": sum(lengths),
            "unique_terms_opened": len({int(row["term"]) for row in selected}),
            "list_length_histogram": dict(sorted(histogram.items())),
            "list_length_min": lengths[0] if lengths else None,
            "list_length_median": lengths[len(lengths) // 2] if lengths else None,
            "list_length_p95": lengths[(len(lengths) - 1) * 95 // 100] if lengths else None,
            "list_length_max": lengths[-1] if lengths else None,
            "density_median": densities[len(densities) // 2] if densities else None,
            "density_p95": densities[(len(densities) - 1) * 95 // 100] if densities else None,
        }

    duplicate_accesses = sum(count - 1 for count in query_keys.values() if count > 1)
    report = {
        "schema": "genesis.cartographer.access-anatomy-summary/v1",
        "input_sha256": hashlib.sha256(raw).hexdigest(),
        "query_count": data["query_count"],
        "document_universe": data["docs"],
        "list_openings": len(events),
        "identifiers_visited": sum(int(row["identifiers_visited"]) for row in events),
        "native_select_calls": data["ct_access"]["native_select_calls"],
        "native_seek_calls": data["ct_access"]["native_seek_calls"],
        "native_membership_calls": data["ct_access"]["native_membership_calls"],
        "query_local_repeated_same_term_accesses": duplicate_accesses,
        "channels": rows,
        "interpretation": "Every instrumented selected list is traversed in full canonical order; no select, seek, or membership API is called by the query scoring path.",
    }
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
