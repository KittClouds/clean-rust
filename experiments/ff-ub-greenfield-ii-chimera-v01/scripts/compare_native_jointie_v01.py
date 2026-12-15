"""Compare native entity-only GLiNER spans with the saved JointIE surface.

This is a format/implementation comparison on the same input, not an accuracy
test. JointIE relation outputs are outside the native entity-only runner.
"""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from typing import Any


def _read(path: Path) -> Any:
    return json.loads(path.read_text(encoding="utf-8-sig"))


def _read_jsonl(path: Path) -> list[dict[str, Any]]:
    return [
        json.loads(line)
        for line in path.read_text(encoding="utf-8-sig").splitlines()
        if line.strip()
    ]


def _label(value: Any) -> str:
    return " ".join(str(value).casefold().split())


def _char_to_byte(text: str, offset: int) -> int:
    if offset < 0 or offset > len(text):
        raise ValueError(f"character offset {offset} is outside source text")
    return len(text[:offset].encode("utf-8"))


def _python_keys(result: dict[str, Any], text: str) -> set[tuple[str, int, int, str]]:
    keys = set()
    for entity in result.get("entities", []):
        start, end = int(entity["start"]), int(entity["end"])
        surface = str(entity["text"])
        if text[start:end] != surface:
            raise ValueError(f"JointIE span does not reproduce {surface!r}")
        keys.add(
            (
                surface,
                _char_to_byte(text, start),
                _char_to_byte(text, end),
                _label(entity["type"]),
            )
        )
    return keys


def _native_keys(rows: list[dict[str, Any]]) -> set[tuple[str, int, int, str]]:
    return {
        (
            str(row["surface"]),
            int(row["span"]["start"]),
            int(row["span"]["end"]),
            _label((row.get("type_hypotheses") or [{}])[0].get("label", "")),
        )
        for row in rows
    }


def _comparison(left: set[tuple[str, int, int, str]], right: set[tuple[str, int, int, str]]) -> dict[str, Any]:
    shared = sorted(left & right)
    left_only = sorted(left - right)
    right_only = sorted(right - left)
    return {
        "left_count": len(left),
        "right_count": len(right),
        "exact_matches": len(shared),
        "left_only": [list(row) for row in left_only],
        "right_only": [list(row) for row in right_only],
        "shared": [list(row) for row in shared],
        "exact_set_match": not left_only and not right_only,
    }


def compare(native_path: Path, python_path: Path, input_path: Path) -> dict[str, Any]:
    native = _read(native_path)
    python = _read(python_path)
    docs = {
        (str(row["source_id"]), str(row.get("revision", ""))): row
        for row in _read_jsonl(input_path)
    }
    native_docs = {
        (str(row["source_id"]), str(row.get("revision", ""))): row
        for row in native.get("documents", [])
    }
    python_docs = {
        (str(row["source_id"]), str(row.get("revision", ""))): row
        for row in python.get("jointie_document_outputs", [])
    }
    if set(native_docs) != set(docs) or set(python_docs) != set(docs):
        raise ValueError("native, JointIE, and input document identities do not match")

    document_reports = []
    for identity in sorted(docs):
        text = str(docs[identity]["text"])
        native_keys = _native_keys(native_docs[identity].get("occurrences", []))
        python_keys = _python_keys(python_docs[identity]["result"], text)
        document_reports.append(
            {
                "source_id": identity[0],
                "revision": identity[1],
                **_comparison(native_keys, python_keys),
            }
        )

    query = str(python.get("query", ""))
    native_query = _native_keys(native.get("query_occurrences", []))
    python_query = set()
    for row in python.get("query_entities", []):
        start, end = int(row["start"]), int(row["end"])
        surface = str(row["text"])
        if query[start:end] != surface:
            raise ValueError(f"query entity span does not reproduce {surface!r}")
        python_query.add(
            (surface, _char_to_byte(query, start), _char_to_byte(query, end), _label(row["label"]))
        )

    return {
        "format": "CHIMERA_NATIVE_JOINTIE_SURFACE_COMPARISON_V01",
        "status": "COMPARISON_COMPLETE",
        "classification": "same-input implementation/span comparison; not an accuracy evaluation",
        "native_model_revision": native.get("model_revision"),
        "python_model_revision": python.get("identity", {}).get("gliner_model"),
        "device": native.get("device"),
        "documents": document_reports,
        "query": _comparison(native_query, python_query),
        "relations_compared": False,
        "limitations": [
            "The native runner performs entity-only extraction; it does not emit JointIE relations.",
            "Exact span/type overlap does not establish that either extractor output is correct.",
            "Observer confidence values come from different execution heads and are not compared.",
            "This is one synthetic document and one query, not a generalization estimate.",
        ],
    }


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--native", type=Path, required=True)
    parser.add_argument("--python", type=Path, required=True)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = compare(args.native, args.python, args.input)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(result, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(json.dumps({"status": result["status"], "output": str(args.output)}))


if __name__ == "__main__":
    main()
