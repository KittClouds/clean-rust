"""Exercise the R08 stdio bridge on a disposable local fixture only."""

from __future__ import annotations

import hashlib
import json
import shutil
import sqlite3
import subprocess
from pathlib import Path


SOURCE_DB = Path(r"D:\phoenix-r08-fixtures\foxglove_chronicles.sqlite")
FIXTURE_DIR = Path(r"D:\phoenix-r08-fixtures\bridge-smoke-r08-a001")
BRIDGE = Path(r"D:\phoenix-target-overgraph-r08-a001\debug\phoenix_hall_store.exe")
REQUEST_SCHEMA = "phoenix.hall.request/v1"


def digest(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def hash_file(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1024 * 1024), b""):
            hasher.update(block)
    return hasher.hexdigest()


def make_backup() -> Path:
    if not SOURCE_DB.is_file():
        raise SystemExit("authorized source fixture is unavailable")
    if FIXTURE_DIR.exists():
        raise SystemExit("refusing to overwrite the existing bridge smoke fixture")
    FIXTURE_DIR.mkdir(parents=True)
    target = FIXTURE_DIR / "foxglove_chronicles.sqlite"
    with sqlite3.connect(SOURCE_DB) as source, sqlite3.connect(target) as dest:
        source.backup(dest)
    return target


def start_bridge() -> subprocess.Popen[str]:
    return subprocess.Popen(
        [str(BRIDGE), "--fixture-data-dir", str(FIXTURE_DIR)],
        stdin=subprocess.PIPE,
        stdout=subprocess.PIPE,
        stderr=subprocess.DEVNULL,
        text=True,
        encoding="utf-8",
        bufsize=1,
    )


def request(proc: subprocess.Popen[str], args: dict[str, object]) -> dict[str, object]:
    assert proc.stdin is not None and proc.stdout is not None
    proc.stdin.write(json.dumps({"schema": REQUEST_SCHEMA, "request": args}, ensure_ascii=False) + "\n")
    proc.stdin.flush()
    response = json.loads(proc.stdout.readline())
    if not response.get("ok"):
        raise RuntimeError(response.get("error", "bridge request failed"))
    return response["result"]


def select_chapter(catalog: dict[str, object]) -> tuple[dict[str, object], dict[str, object], dict[str, object]]:
    for series in catalog["series"]:
        for book in series["books"]:
            for chapter in book["chapters"]:
                variants = chapter["variants"]
                if variants:
                    return book, chapter, variants[0]
    raise RuntimeError("fixture contains no openable Hall variant")


def open_chapter(proc: subprocess.Popen[str], book: dict[str, object], chapter: dict[str, object], variant: dict[str, object], revision: int) -> dict[str, object]:
    return request(
        proc,
        {
            "action": "open",
            "book_note_id": book["note_id"],
            "book_revision": revision,
            "chapter_key": chapter["key"],
            "variant_index": variant["index"],
            "require_current": True,
        },
    )


def commit(proc: subprocess.Popen[str], book: dict[str, object], chapter: dict[str, object], variant: dict[str, object], revision: int, expected_sha: str, text: str, operation_id: str) -> dict[str, object]:
    return request(
        proc,
        {
            "action": "commit",
            "operation_id": operation_id,
            "book_note_id": book["note_id"],
            "expected_book_revision": revision,
            "chapter_key": chapter["key"],
            "variant_index": variant["index"],
            "expected_sha256": expected_sha,
            "title": variant["title"],
            "text": text,
        },
    )


def main() -> None:
    fixture_db = make_backup()
    before_hash = hash_file(fixture_db)
    proc = start_bridge()
    try:
        catalog = request(proc, {"action": "catalog"})
        book, chapter, variant = select_chapter(catalog)
        original = open_chapter(proc, book, chapter, variant, book["revision"])
        original_text = original["text"]
        original_sha = digest(original_text.encode("utf-8"))
        if original_sha != original["sha256"]:
            raise RuntimeError("opened chapter digest mismatch")

        edited_text = original_text + "\r\n[R08 bridge smoke · café]\r\n"
        saved = commit(proc, book, chapter, variant, book["revision"], original_sha, edited_text, "r08-bridge-save-001")
        replay = commit(proc, book, chapter, variant, book["revision"], original_sha, edited_text, "r08-bridge-save-001")
        if not replay.get("idempotent_replay"):
            raise RuntimeError("operation retry was not idempotent")

        try:
            commit(proc, book, chapter, variant, book["revision"], original_sha, original_text, "r08-bridge-stale-001")
        except RuntimeError as error:
            if "revision conflict" not in str(error).lower():
                raise
        else:
            raise RuntimeError("stale source revision was accepted")

        history = request(
            proc,
            {
                "action": "history",
                "book_note_id": book["note_id"],
                "chapter_key": chapter["key"],
                "variant_index": variant["index"],
            },
        )
        if not any(row["book_revision"] == saved["book_revision"] for row in history["revisions"]):
            raise RuntimeError("saved book revision is absent from Hall history")
        restored = commit(
            proc,
            book,
            chapter,
            variant,
            saved["book_revision"],
            saved["sha256"],
            original_text,
            "r08-bridge-restore-001",
        )
        check = open_chapter(proc, book, chapter, variant, restored["book_revision"])
        if digest(check["text"].encode("utf-8")) != original_sha:
            raise RuntimeError("restored chapter does not match its original digest")
        proc.stdin.close()
        if proc.wait(timeout=5) != 0:
            raise RuntimeError("bridge did not exit cleanly")
        after_hash = hash_file(fixture_db)
        print(
            json.dumps(
                {
                    "status": "passed",
                    "series_count": len(catalog["series"]),
                    "book_count": sum(len(series["books"]) for series in catalog["series"]),
                    "opened_byte_len": original["byte_len"],
                    "history_rows": len(history["revisions"]),
                    "idempotent_replay": True,
                    "stale_revision_rejected": True,
                    "restored_original_digest": digest(check["text"].encode("utf-8")) == original_sha,
                    "fixture_hash_before": before_hash,
                    "fixture_hash_after": after_hash,
                    "source_text_emitted": False,
                },
                sort_keys=True,
            )
        )
    finally:
        if proc.poll() is None:
            proc.kill()
            proc.wait()


if __name__ == "__main__":
    main()
