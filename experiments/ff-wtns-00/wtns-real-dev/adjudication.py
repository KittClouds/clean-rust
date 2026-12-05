"""Read and verify the committed WITNESS source review and original replays."""
from dataclasses import dataclass
from hashlib import sha256
import json
from pathlib import Path
import re
from zipfile import ZipFile

MANIFEST_SHA256 = "174cf8fbe872a3531784c6f788c5bc4c6bde8d94e95d76f69650c87928785e22"
ARCHIVE_SHA256 = {
    "review-inputs.zip": "0235a9f2a64183a2b27a0c8f6aeafe9ef3c716b010752396f81bc7b3008e0d23",
    "engineering-baseline.zip": "e9018e51fe634fcd484b6441439190478b69b01ada71590c39d252cdd9823cbf",
}


def digest(data):
    return sha256(data).hexdigest()


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read_json(path):
    return json.loads(path.read_bytes())


@dataclass(frozen=True)
class Excerpt:
    id: str
    side: str
    start: int
    end: int
    role: str
    raw: bytes


@dataclass
class Case:
    request: dict
    sources: dict
    excerpts: list
    atoms: list
    outputs: dict


def load(adjudication, freeze):
    manifest = adjudication / "adjudication-integrity-manifest.json"
    require(digest(manifest.read_bytes()) == MANIFEST_SHA256, "adjudication manifest mismatch")
    for row in read_json(manifest)["files_hashed"]:
        raw = (adjudication / row["path"]).read_bytes()
        require(len(raw) == row["bytes"] and digest(raw) == row["sha256"], row["path"])
    archives = {}
    for archive, expected in ARCHIVE_SHA256.items():
        path = freeze / archive
        require(digest(path.read_bytes()) == expected, archive)
        with ZipFile(path) as bundle:
            archives[archive] = {name: bundle.read(name) for name in bundle.namelist()}
    reviewer = archives["review-inputs.zip"]
    packet = adjudication / "source-packet"
    for name, raw in reviewer.items():
        require((packet / name).read_bytes() == raw, name)
    baseline = archives["engineering-baseline.zip"]
    receipt = json.loads(baseline["engineering/receipt.json"])
    for arm, binary in [("wtns01", "wtns-markdown.exe"), ("wtns002", "wtns-context.exe")]:
        require(digest(baseline[f"binaries/{binary}"]) == receipt["binary_sha256"][arm], binary)

    cases = {}
    for case, arms in receipt["results"].items():
        request = json.loads(reviewer[f"{case}/request.json"])
        sources = {}
        for side in ["before", "after"]:
            source = request[side]
            raw = reviewer[f"{case}/{source['path']}"]
            require(digest(raw) == source["sha256"], f"{case}/{side}")
            raw.decode("utf-8", errors="strict")
            sources[side] = raw
        report = adjudication / "adjudications" / f"{case}-adjudication.md"
        excerpts, atoms = parse_review(report.read_text(encoding="utf-8"), request, sources)
        outputs = {}
        for arm, result in arms.items():
            raw = baseline[f"engineering/{case}.{arm}.json"]
            require(digest(raw) == result["output_sha256"], f"{case}/{arm}")
            outputs[arm] = json.loads(raw)
        cases[case] = Case(request, sources, excerpts, atoms, outputs)
    excerpts = [excerpt for case in cases.values() for excerpt in case.excerpts]
    require(len(excerpts) == 37 and sum(x.id[-1].isdigit() for x in excerpts) == 35,
            "35 primary and two supplemental review excerpts expected")
    require(sum(len(c.atoms) for c in cases.values()) == 28, "review inventory count")
    return cases


EXCERPT = re.compile(
    r"^### \x60([A-Z]+-E[0-9a-z]+)\x60[^\n]*\n\n"
    r"- \*\*Source:\*\* \x60([^\x60]+)\x60, (?:version \x60([^\x60]+)\x60|same version)[^\n]*\n"
    r"- \*\*Span:\*\* \x60\[(\d+),(\d+)\)\x60\.\n"
    r"- \*\*Role:\*\* ([^\n]+)\n[^\n]+\n\n\x60\x60\x60text\n(.*?)\n\x60\x60\x60$",
    re.M | re.S,
)


def parse_review(text, request, sources):
    excerpts = []
    for match in EXCERPT.finditer(text):
        identifier, source, version, start, end, role, quote = match.groups()
        side = "before" if source in {"EP-BEFORE", "C-BEFORE", "B-BRIEF"} else "after"
        require(version is None or request[side]["version_id"] == version, identifier)
        start, end = int(start), int(end)
        raw = sources[side][start:end]
        require(0 <= start < end <= len(sources[side]) and raw == quote.encode("utf-8"), identifier)
        excerpts.append(Excerpt(identifier, side, start, end, role, raw))
    atom_rows = re.findall(r"^\| \x60([A-Z]+-\d+)\x60 \| (.*?) \|$", text, re.M)
    atoms = [{"id": identifier, "judgment": row.split(" | ")} for identifier, row in atom_rows]
    require(len({x.id for x in excerpts}) == len(excerpts), "duplicate excerpt id")
    return excerpts, atoms


def evidence_side(evidence, case):
    for side, raw in case.sources.items():
        pin = case.request[side]
        if (evidence["source_id"], evidence["version_id"], evidence["source_sha256"]) == (
            pin["source_id"], pin["version_id"], pin["sha256"],
        ):
            start, end = evidence["byte_start"], evidence["byte_end"]
            require(0 <= start <= end <= len(raw), "invalid span bounds")
            cut = raw[start:end]
            require(digest(cut) == evidence["span_sha256"], "invalid span digest")
            if "snippet" in evidence:
                require(cut.decode("utf-8") == evidence["snippet"], "invalid span snippet")
            return side
    raise ValueError("evidence does not bind to either pinned source")
