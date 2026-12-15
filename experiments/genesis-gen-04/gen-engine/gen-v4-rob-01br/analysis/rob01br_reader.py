"""ROB-01B-R R2 deterministic structured-source reader.

Reads the pinned source text with its own parsing code (it does not import the R1
compiler) and produces authority contracts. Surface and canonical rules are read
from the source text. The envelope fields (namespace, kind, granularities, relations,
status) are not parsed from prose; they come from the declared ENVELOPE table below,
which is written here and disclosed in the preregistration. Parity with R1 is checked
field by field before any R2 judgment is counted.
"""
import hashlib
import html
import os
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SRC = os.path.join(ROOT, "sources")

FILES = {
    "pypa": ("pypa_name_normalization.html", "4959d69bd9b099efeea4a2e99feefa5b69175440c5e246fd7475ce8f3ec9c978"),
    "pva": ("PropertyValueAliases.txt", "06c4c8eaf7b0bf34abe73b113da1215bd784ac254d4c223600b90267caa4bbbd"),
    "rfc": ("rfc9562.txt", "041870106b8701d9fa9261dcbc1679a6b7ab18cb179b37b69d7232431eac8042"),
}

# Declared envelope (not parsed from prose). Disclosed in the preregistration.
ENVELOPE = {
    "pypa-name-normalization": {
        "status": "active", "namespace": "pypi", "kind": "project_name",
        "granularities": ["project"], "relations": ["canonical_key_equivalence"],
    },
    "unicode-PropertyValueAliases": {
        "status": "active", "namespace": "unicode-ucd", "kind": "property_value",
        "granularities": ["property_value"], "relations": ["canonical_key_equivalence"],
    },
    "rfc9562-representation": {
        "status": "active", "namespace": "uuid-text", "kind": "uuid_text",
        "granularities": ["representation"], "relations": ["canonical_key_equivalence"],
    },
}


def _sha(p):
    with open(p, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def _verify_sources():
    for key, (name, want) in FILES.items():
        got = _sha(os.path.join(SRC, name))
        if got != want:
            raise SystemExit(f"source pin mismatch {key}")


def _read_pypa():
    with open(os.path.join(SRC, FILES["pypa"][0]), encoding="utf-8", errors="replace") as f:
        raw = f.read()
    text = html.unescape(re.sub(r"<[^>]+>", "", raw))
    m = re.search(r"\^\(\[A-Z0-9\].*?\\Z", text)
    if not m:
        raise ValueError("valid-name regex not located")
    surface_pattern = m.group(0)
    # The pinned sentence naming the flag ("run with re.IGNORECASE") precedes the regex.
    window = text[max(0, m.start() - 400): m.start()]
    flags = "IGNORECASE" if "re.IGNORECASE" in window else ""
    n = re.search(r're\.sub\(r"([^"]+)",\s*"([^"]*)",\s*name\)\.lower\(\)', text)
    if not n:
        raise ValueError("normalization not located")
    return {
        "surface_rule": {"type": "regex", "pattern": surface_pattern, "flags": flags},
        "canonical": {"type": "sub_then_lower", "pattern": n.group(1), "replacement": n.group(2)},
    }


def _read_pva():
    tables = {}
    seen = {}
    with open(os.path.join(SRC, FILES["pva"][0]), encoding="utf-8", errors="replace") as f:
        for line in f:
            body = re.split(r"#", line, maxsplit=1)[0]
            m = re.match(r"^\s*(gc|sc)\s*;(.+)$", body)
            if not m:
                continue
            prop = m.group(1)
            names = [x.strip() for x in m.group(2).split(";") if x.strip()]
            if not names:
                continue
            short = names[0]
            tbl = tables.setdefault(prop, {})
            for nm in names:
                if nm in tbl and tbl[nm] != short:
                    raise SystemExit("alias conflict in reader")
                tbl[nm] = short
    return {
        "surface_rule": {"type": "alias_table", "matching": "exact"},
        "canonical": {"type": "alias_table_short_form"},
        "properties": tables,
    }


def _read_rfc():
    with open(os.path.join(SRC, FILES["rfc"][0]), encoding="utf-8", errors="replace") as f:
        text = f.read()
    m = re.search(r"UUID\s+=\s+(4hexOctet)\s+\"-\"\s*\n\s*(2hexOctet)\s+\"-\"\s*\n\s*(2hexOctet)\s+\"-\"\s*\n\s*(2hexOctet)\s+\"-\"\s*\n\s*(6hexOctet)", text)
    if not m:
        raise ValueError("UUID ABNF not located")
    if not re.search(r"hexOctet\s+=\s+HEXDIG\s+HEXDIG", text):
        raise ValueError("hexOctet definition not located")
    if "hex-and-dash" not in text:
        raise ValueError("hex-and-dash form not located")
    groups = [int(re.match(r"(\d)", g).group(1)) for g in m.groups()]
    pattern = "^" + "-".join("[0-9A-Fa-f]{%d}" % (2 * k) for k in groups) + "$"
    return {
        "surface_rule": {"type": "regex", "pattern": pattern, "flags": ""},
        "canonical": {"type": "hex_digits_lower", "strip": "-"},
    }


def build_r2_contracts():
    _verify_sources()
    pypa = _read_pypa()
    pva = _read_pva()
    rfc = _read_rfc()
    out = []
    for authority, rules, src_key in [
        ("pypa-name-normalization", pypa, "pypa"),
        ("unicode-PropertyValueAliases", pva, "pva"),
        ("rfc9562-representation", rfc, "rfc"),
    ]:
        env = ENVELOPE[authority]
        c = {"authority": authority, **env, **{k: v for k, v in rules.items()}}
        out.append(c)
    return out


def _norm(c):
    keep = ["authority", "status", "namespace", "kind", "granularities", "relations", "surface_rule", "canonical"]
    d = {k: c.get(k) for k in keep}
    if "properties" in c:
        d["properties"] = c["properties"]
    return d


def parity(r1_contracts, r2_contracts):
    """Return (ok, mismatches). Compares every semantic field of each authority contract."""
    r1 = {c["authority"]: c for c in r1_contracts}
    r2 = {c["authority"]: c for c in r2_contracts}
    mismatches = []
    if set(r1) != set(r2):
        mismatches.append(("authority_set", sorted(r1), sorted(r2)))
    for a in sorted(set(r1) & set(r2)):
        x, y = _norm(r1[a]), _norm(r2[a])
        for k in sorted(set(x) | set(y)):
            if x.get(k) != y.get(k):
                mismatches.append((a, k))
    return (len(mismatches) == 0), mismatches
