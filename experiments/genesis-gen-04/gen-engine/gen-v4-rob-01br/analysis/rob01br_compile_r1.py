"""ROB-01B-R R1 contract compiler.

Writes inputs/rob01br_contracts_R1.json from the three pinned sources.
PyPA and RFC 9562 rules are transcribed from the pinned text (locators recorded).
The Unicode PropertyValueAliases alias tables are extracted from the pinned file.
This compiler does not run any decision. The validator reads only its output.
"""
import hashlib
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(ROOT, "sources")
OUT = os.path.join(ROOT, "inputs", "rob01br_contracts_R1.json")

PINS = {
    "pypa": ("pypa_name_normalization.html", "4959d69bd9b099efeea4a2e99feefa5b69175440c5e246fd7475ce8f3ec9c978"),
    "pva": ("PropertyValueAliases.txt", "06c4c8eaf7b0bf34abe73b113da1215bd784ac254d4c223600b90267caa4bbbd"),
    "rfc": ("rfc9562.txt", "041870106b8701d9fa9261dcbc1679a6b7ab18cb179b37b69d7232431eac8042"),
}


def sha256_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 16), b""):
            h.update(chunk)
    return h.hexdigest()


def check_pins():
    for key, (name, want) in PINS.items():
        p = os.path.join(SRC, name)
        got = sha256_file(p)
        if got != want:
            raise SystemExit(f"pin mismatch for {key}: {got} != {want}")


def pva_tables():
    path = os.path.join(SRC, PINS["pva"][0])
    tables = {"gc": {}, "sc": {}}
    with open(path, encoding="utf-8", errors="replace") as f:
        for raw in f:
            line = raw.split("#", 1)[0].strip()
            if not line or ";" not in line:
                continue
            fields = [x.strip() for x in line.split(";")]
            prop = fields[0]
            if prop not in tables:
                continue
            aliases = [a for a in fields[1:] if a]
            short = aliases[0]
            for a in aliases:
                prev = tables[prop].get(a)
                if prev is not None and prev != short:
                    raise SystemExit(f"alias conflict {prop} {a}: {prev} vs {short}")
                tables[prop][a] = short
    return tables


def build():
    check_pins()
    tables = pva_tables()
    contracts = [
        {
            "authority": "pypa-name-normalization",
            "status": "active",
            "source": {"file": "sources/" + PINS["pypa"][0], "sha256": PINS["pypa"][1],
                       "locators": ["Name format section: valid-name regex", "Name normalization section: re.sub and lower"]},
            "namespace": "pypi",
            "kind": "project_name",
            "granularities": ["project"],
            "relations": ["canonical_key_equivalence"],
            "surface_rule": {"type": "regex", "pattern": r"^([A-Z0-9]|[A-Z0-9][A-Z0-9._-]*[A-Z0-9])\Z",
                             "flags": "IGNORECASE"},
            "canonical": {"type": "sub_then_lower", "pattern": r"[-_.]+", "replacement": "-"},
        },
        {
            "authority": "unicode-PropertyValueAliases",
            "status": "active",
            "source": {"file": "sources/" + PINS["pva"][0], "sha256": PINS["pva"][1],
                       "locators": ["gc lines", "sc lines"]},
            "namespace": "unicode-ucd",
            "kind": "property_value",
            "granularities": ["property_value"],
            "relations": ["canonical_key_equivalence"],
            "surface_rule": {"type": "alias_table", "matching": "exact"},
            "properties": {"gc": tables["gc"], "sc": tables["sc"]},
            "canonical": {"type": "alias_table_short_form"},
        },
        {
            "authority": "rfc9562-representation",
            "status": "active",
            "source": {"file": "sources/" + PINS["rfc"][0], "sha256": PINS["rfc"][1],
                       "locators": ["Section 4 textual form: UUID ABNF", "Section 4: upper/lower/mixed case"]},
            "namespace": "uuid-text",
            "kind": "uuid_text",
            "granularities": ["representation"],
            "relations": ["canonical_key_equivalence"],
            "surface_rule": {"type": "regex",
                             "pattern": r"^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$",
                             "flags": ""},
            "canonical": {"type": "hex_digits_lower", "strip": "-"},
        },
    ]
    doc = {
        "schema": "rob01br.contracts_r1/v1",
        "compiled_by": "analysis/rob01br_compile_r1.py",
        "note": "Compiled from pinned sources. Contains no decision and no verdict.",
        "contracts": contracts,
    }
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(doc, f, indent=1, ensure_ascii=False, sort_keys=False)
        f.write("\n")
    print("wrote", OUT, sha256_file(OUT))
    print("gc aliases:", len(tables["gc"]), "sc aliases:", len(tables["sc"]))


if __name__ == "__main__":
    build()
