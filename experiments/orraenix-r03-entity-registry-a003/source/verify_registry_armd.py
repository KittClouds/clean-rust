"""Live frozen-Arm-D check against the admitted Phoenix entity registry.

The generated probe text is ephemeral and contains registered labels only. It is
never written to the receipt. The receipt records hashes, counts and IDs.
"""

import hashlib
import json
from pathlib import Path

from live_instruments import FrozenNer


PHOENIX = Path(r"C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\FREEZE-01-SMALL-HYBRID-ARMD")
ASSET_MANIFEST_SHA256 = "8a336417009d02f701e3e2ad7cbfc1b610b5366f3d5ea773a08c326f0f3c324b"
EXPECTED_REGISTRY_SHA256 = "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7"


def main():
    root = Path(__file__).resolve().parent
    registry = json.loads((root / "entity-registry-admission.json").read_bytes())
    if registry["sha256"] != EXPECTED_REGISTRY_SHA256 or registry["revision"] != 2:
        raise SystemExit("unexpected entity-registry identity")
    ner = FrozenNer(PHOENIX, ASSET_MANIFEST_SHA256, registry)
    expected_ids = {
        "Ryan": "18168781270491801398",
        "Quicksave": "17946469585019512273",
    }
    for label, entity_id in expected_ids.items():
        if ner.registry_winners.get(label, {}).get("id") != int(entity_id):
            raise SystemExit("registry canonical ID differs from expected R06 winner")

    labels = sorted(ner.registry_winners)
    text = "\n".join(f"Registry probe {i + 1}: {label}." for i, label in enumerate(labels))
    source = text.encode("utf-8")
    result = ner.extract(source, 0, "foxglove")
    mentions = []
    for mention in result["mentions"]:
        start, end = mention["start_byte"], mention["end_byte"]
        surface = source[start:end].decode("utf-8")
        if mention["provenance"] == "deterministic_registry":
            if mention["entity_id"] != str(ner.registry_winners[surface]["id"]):
                raise SystemExit("Arm D rescue returned a wrong canonical entity ID")
            mentions.append({"surface": surface, "entity_id": mention["entity_id"],
                             "provenance": mention["provenance"]})
    if result["deterministic_rescued"] < 1 or not mentions:
        raise SystemExit("Arm D did not exercise deterministic registry rescue")

    label_results = {}
    for label, expected in expected_ids.items():
        found = [m for m in result["mentions"]
                 if source[m["start_byte"]:m["end_byte"]].decode("utf-8") == label]
        if not found or any(m["entity_id"] != expected for m in found):
            raise SystemExit(f"canonical identity resolution failed for {label}")
        label_results[label] = {
            "entity_id": expected,
            "provenance": found[0]["provenance"],
            "identity_resolution": found[0]["identity_resolution"],
        }

    denied_domain = ner.extract(source, 0, "library")
    if (denied_domain["registry_entries"] != 0 or denied_domain["registry_surfaces"] != 0
            or denied_domain["deterministic_rescued"] != 0
            or any(m["entity_id"] is not None for m in denied_domain["mentions"])):
        raise SystemExit("entity registry escaped its Foxglove domain admission")

    receipt = {
        "schema": "orraenix.r03.entity_registry_armd_check/v1",
        "status": "pass",
        "arm": "FREEZE-01-SMALL-HYBRID-ARMD",
        "registry_format": registry["format"],
        "registry_revision": result["registry_revision"],
        "registry_sha256": result["registry_sha256"],
        "registry_entities": result["registry_entries"],
        "registry_surfaces": result["registry_surfaces"],
        "probe_sha256": hashlib.sha256(source).hexdigest(),
        "probe_bytes": len(source),
        "neural_windows": result["neural_windows"],
        "deterministic_rescued": result["deterministic_rescued"],
        "rescued_surfaces": mentions,
        "known_registry_label_ids": label_results,
        "non_permitted_domain_registry_empty": True,
        "raw_probe_text_retained": False,
        "source_binding": "synthetic label-only capability probe; not a source-bound manuscript result",
    }
    (root.parent / "ENTITY-REGISTRY-ARMD-LIVE-TEST-V01.json").write_text(
        json.dumps(receipt, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(json.dumps(receipt, ensure_ascii=False, indent=2))


if __name__ == "__main__":
    main()
