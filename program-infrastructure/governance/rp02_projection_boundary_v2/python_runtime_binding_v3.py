"""Python runtime closure with a non-directory bytecode cache sentinel."""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
import sys

EXPECTED_EXECUTABLE = Path(
    r"C:\code land\clean-rust\program-infrastructure\kammi-ledger\.venv\Scripts\python.exe"
)
EXPECTED_BASE = Path(r"C:\Users\shuga\AppData\Local\Programs\Python\Python313")
# Python joins cache paths beneath this existing regular file. It cannot be a
# cache directory; -B separately disables writes. The executable is locked by
# the OS while this process runs, so a preexisting or planted .pyc cannot fit.
EXPECTED_CACHE_PREFIX = EXPECTED_EXECUTABLE
CONTROL = Path(r"C:\code land\clean-rust\program-infrastructure\governance\rp02_projection_boundary_v2")
MANIFEST = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261021\rp02-projection-boundary-v2\PYTHON-RUNTIME-CLOSURE-v3.json")
RUNTIME_PLAN = Path(r"C:\code land\clean-rust\program-infrastructure\governance\inbox\20261020\rp02-projection-engineering-v1\RUNTIME-PLAN-v1.json")


def _no_reparse(path: Path) -> None:
    info = path.lstat()
    if path.is_symlink() or getattr(info, "st_file_attributes", 0) & 0x400:
        raise RuntimeError("PYTHON_RUNTIME_REPARSE")


def _file_id(path: Path) -> dict:
    original = path.absolute()
    _no_reparse(original)
    path = original.resolve(strict=True)
    if path != original:
        raise RuntimeError("PYTHON_RUNTIME_PATH_ALIAS")
    _no_reparse(path)
    with path.open("rb") as stream:
        sha = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path), "bytes": path.stat().st_size, "sha256": "sha256:" + sha}


def _tree_members(root: Path, *, excluded_directories: tuple[Path, ...] = ()) -> tuple[list[Path], list[Path]]:
    original_root = root.absolute()
    _no_reparse(original_root)
    root = original_root.resolve(strict=True)
    if root != original_root:
        raise RuntimeError("PYTHON_RUNTIME_ROOT_ALIAS")
    excluded = {os.path.abspath(str(path)).casefold() for path in excluded_directories}
    files = []
    member_directories = []
    for current, child_directories, names in os.walk(root, followlinks=False):
        current = Path(current)
        # Record every active search-root directory, including empty namespace
        # package directories; file-only closure would miss importable paths.
        yield_directory = current.resolve(strict=True)
        yield_directory_key = os.path.abspath(str(yield_directory)).casefold()
        if yield_directory_key not in excluded:
            _no_reparse(current)
            member_directories.append(yield_directory)
        kept = []
        for name in sorted(child_directories):
            path = current / name
            if os.path.abspath(str(path)).casefold() in excluded:
                continue
            _no_reparse(path)
            kept.append(name)
        child_directories[:] = kept
        for name in sorted(names):
            path = current / name
            _no_reparse(path)
            if not path.is_file():
                raise RuntimeError("PYTHON_RUNTIME_NONFILE")
            files.append(path.resolve(strict=True))
    return files, member_directories


def _expected_sys_path(base: Path) -> list[str]:
    version = f"python{sys.version_info.major}{sys.version_info.minor}"
    return [str(base / f"{version}.zip"), str(base / "DLLs"), str(base / "Lib"), str(base)]


def normalize_approved_import_paths(*, allowed_import_roots: tuple[Path, ...]) -> None:
    """Deduplicate only exact approved roots after pinned predecessor imports."""
    base = Path(sys.base_prefix).resolve(strict=True)
    standard = {item.casefold() for item in _expected_sys_path(base)}
    allowed = {str(path.resolve(strict=True)).casefold() for path in allowed_import_roots}
    permitted = standard | allowed
    normalized = []
    seen = set()
    for entry in sys.path:
        if type(entry) is not str or not entry:
            raise RuntimeError("PYTHON_RUNTIME_UNEXPECTED_IMPORT_PATH")
        resolved = str(Path(entry).resolve(strict=False))
        key = resolved.casefold()
        if key not in permitted:
            raise RuntimeError("PYTHON_RUNTIME_UNEXPECTED_IMPORT_PATH")
        if key not in seen:
            normalized.append(resolved)
            seen.add(key)
        elif key not in allowed:
            raise RuntimeError("PYTHON_RUNTIME_DUPLICATE_STANDARD_PATH")
    sys.path[:] = normalized


def _strict_load(path: Path) -> dict:
    def pairs(items):
        out = {}
        for key, value in items:
            if key in out:
                raise RuntimeError("PYTHON_RUNTIME_DUPLICATE_JSON_KEY")
            out[key] = value
        return out
    value = json.loads(path.read_bytes(), object_pairs_hook=pairs)
    if type(value) is not dict:
        raise RuntimeError("PYTHON_RUNTIME_JSON_OBJECT")
    return value


def current_manifest(*, allowed_import_roots: tuple[Path, ...] = ()) -> dict:
    if not (sys.flags.isolated == 1 and sys.flags.no_site == 1 and sys.flags.dont_write_bytecode == 1):
        raise RuntimeError("PYTHON_RUNTIME_FLAGS")
    if sys.pycache_prefix != str(EXPECTED_CACHE_PREFIX):
        raise RuntimeError("PYTHON_RUNTIME_PYCACHE_PREFIX")
    executable_raw = Path(sys.executable).absolute()
    base_raw = Path(sys.base_prefix).absolute()
    _no_reparse(executable_raw)
    _no_reparse(base_raw)
    executable = executable_raw.resolve(strict=True)
    base = base_raw.resolve(strict=True)
    if (executable != executable_raw or base != base_raw
            or executable != EXPECTED_EXECUTABLE.resolve(strict=True)
            or base != EXPECTED_BASE.resolve(strict=True)
            or EXPECTED_CACHE_PREFIX.resolve(strict=True) != executable
            or not EXPECTED_CACHE_PREFIX.is_file()):
        raise RuntimeError("PYTHON_RUNTIME_PATH")
    normalized_path = [str(Path(item).resolve(strict=False)) for item in sys.path]
    expected_path = _expected_sys_path(base)
    allowed = {str(path.resolve(strict=True)) for path in allowed_import_roots}
    extras = [item for item in normalized_path if item not in expected_path]
    if (len(normalized_path) != len(set(normalized_path)) or set(extras) != allowed
            or [item for item in normalized_path if item not in allowed] != expected_path):
        raise RuntimeError("PYTHON_RUNTIME_SEARCH_PATH")

    venv_cfg = executable.parent.parent / "pyvenv.cfg"
    required_files = [executable, venv_cfg, base / "python.exe", base / "python3.dll",
                      base / f"python{sys.version_info.major}{sys.version_info.minor}.dll"]
    files = {str(path.resolve(strict=True)).casefold(): path.resolve(strict=True) for path in required_files}
    excluded_site_packages = base / "Lib" / "site-packages"
    base_files, base_directories = _tree_members(
        base, excluded_directories=(excluded_site_packages,))
    for path in base_files:
        files[str(path).casefold()] = path

    system_root_raw = os.environ.get("SystemRoot")
    if not system_root_raw:
        raise RuntimeError("PYTHON_RUNTIME_SYSTEMROOT")
    system_root = Path(system_root_raw).resolve(strict=True)
    plan = _strict_load(RUNTIME_PLAN)
    if (set(plan) != {"schema", "images", "absent_optional_candidates"}
            or plan.get("schema") != "RP02_CHIEF_PROSPECTIVE_RUNTIME_PLAN_V1"):
        raise RuntimeError("PYTHON_RUNTIME_ROLE_PLAN")
    images = plan["images"]
    absent_system = plan["absent_optional_candidates"]
    if not isinstance(images, list) or not isinstance(absent_system, list):
        raise RuntimeError("PYTHON_RUNTIME_ROLE_PLAN_MEMBERSHIP")
    image_names = [Path(item["path"]).name.casefold() for item in images]
    absent_names = [Path(str(item)).name.casefold() for item in absent_system]
    if (len(image_names) != len(set(image_names))
            or len(absent_system) != len(set(absent_system))
            or len(absent_names) != len(set(absent_names)) or set(image_names) & set(absent_names)):
        raise RuntimeError("PYTHON_RUNTIME_ROLE_PLAN_MEMBERSHIP")
    system_files = []
    for record in images:
        if (type(record) is not dict or set(record) != {"path", "bytes", "sha256"}
                or type(record.get("path")) is not str
                or not Path(record["path"]).is_absolute()
                or type(record.get("bytes")) is not int or record["bytes"] < 0
                or type(record.get("sha256")) is not str):
            raise RuntimeError("PYTHON_RUNTIME_SYSTEM_IMAGE_SCHEMA")
        actual = _file_id(Path(record["path"]))
        if (os.path.normcase(actual["path"]) != os.path.normcase(record["path"])
                or actual["bytes"] != record["bytes"]
                or actual["sha256"] != record["sha256"]):
            raise RuntimeError("PYTHON_RUNTIME_SYSTEM_IMAGE_CHANGED")
        system_files.append(actual)
        files[actual["path"].casefold()] = Path(actual["path"])

    version = sys.getwindowsversion()
    records = [_file_id(path) for path in sorted(files.values(), key=lambda p: str(p).casefold())]
    names = [item["path"].casefold() for item in records]
    if len(names) != len(set(names)):
        raise RuntimeError("PYTHON_RUNTIME_DUPLICATE_FILE")
    zip_path = base / f"python{sys.version_info.major}{sys.version_info.minor}.zip"
    if zip_path.exists():
        raise RuntimeError("PYTHON_RUNTIME_UNEXPECTED_ZIP")
    return {
        "schema": "RP02_ISOLATED_PYTHON_RUNTIME_CLOSURE_V3",
        "executable": _file_id(executable),
        "venv_configuration": _file_id(venv_cfg),
        "base_prefix": str(base),
        "python_version": sys.version,
        "implementation": {"name": sys.implementation.name, "cache_tag": sys.implementation.cache_tag},
        "flags": {"isolated": sys.flags.isolated, "no_site": sys.flags.no_site,
                  "dont_write_bytecode": sys.flags.dont_write_bytecode,
                  "optimize": sys.flags.optimize},
        "pycache_prefix": str(EXPECTED_CACHE_PREFIX),
        "pycache_prefix_mode": "EXECUTABLE_FILE_NON_DIRECTORY_SENTINEL_V1",
        "sys_path": expected_path,
        "python_zip": {"path": str(zip_path), "expected_absent": True},
        "system_root": str(system_root),
        "windows_version": {"major": version.major, "minor": version.minor, "build": version.build,
                            "platform": version.platform, "service_pack": version.service_pack},
        "role_runtime_plan": _file_id(RUNTIME_PLAN),
        "system_dlls": system_files,
        "absent_optional_system_dlls": absent_system,
        "base_directories": sorted((str(path) for path in base_directories), key=str.casefold),
        "files": records,
        "excluded_unreachable_subtree": str(excluded_site_packages),
    }


def canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"),
                      allow_nan=False).encode("utf-8")


def ensure_manifest(*, create: bool = False, allowed_import_roots: tuple[Path, ...] = ()) -> dict:
    actual = current_manifest(allowed_import_roots=allowed_import_roots)
    if not MANIFEST.exists():
        if not create:
            raise RuntimeError("PYTHON_RUNTIME_MANIFEST_MISSING")
        MANIFEST.parent.mkdir(parents=True, exist_ok=True)
        with MANIFEST.open("xb") as stream:
            stream.write(canonical(actual))
            stream.flush()
            os.fsync(stream.fileno())
    expected = _strict_load(MANIFEST)
    if expected != actual:
        raise RuntimeError("PYTHON_RUNTIME_MANIFEST_MISMATCH")
    return _file_id(MANIFEST)


def verify_current_runtime(*, allowed_import_roots: tuple[Path, ...] = ()) -> dict:
    binding = ensure_manifest(create=False, allowed_import_roots=allowed_import_roots)
    return {"runtime_manifest": str(MANIFEST), "runtime_manifest_id": binding["sha256"],
            "runtime_files_checked": len(_strict_load(MANIFEST)["files"])}
