"""Trusted Chief SOURCE-ONLY stage harness V2: resolve|build|functional OUTPUT_ROOT.

Each invocation requires a separately registered exact local-gateway grant. Authoring this
file grants no execution. It reads public compiler/dependency sources and synthetic files
only, never credentials or historical material. stdout/stderr contain fixed status codes;
compiler diagnostics stay in the separately controlled evidence root.

V1's refusal remains preserved. V2 isolates Cargo's current working directory and uses
an explicit manifest path. Cargo discovers configuration from cwd ancestors and CARGO_HOME:
https://doc.rust-lang.org/cargo/reference/config.html#hierarchical-structure
Manifest selection is separate:
https://doc.rust-lang.org/cargo/commands/cargo-build.html#manifest-options
"""
from __future__ import annotations

import ctypes
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

sys.dont_write_bytecode = True  # importing the reviewed helper must not write live-tree pyc

REPO = Path(r"C:\code land\clean-rust")
CRATE = REPO / "program-infrastructure/kammi-ledger-rs/engineering/rp02-projection-v1"
TOOLCHAIN = Path(r"C:\Users\shuga\.rustup\toolchains\1.98.1-x86_64-pc-windows-msvc")
CARGO = TOOLCHAIN / "bin/cargo.exe"
RUSTC = TOOLCHAIN / "bin/rustc.exe"
RUSTDOC = TOOLCHAIN / "bin/rustdoc.exe"
CARGO_HOME = Path(r"C:\rp02-cargo-home-20261020-v1")
PUBLIC_REGISTRY = Path(r"C:\Users\shuga\.cargo\registry")
TARGET = Path(r"D:\codex-runs\rp02-projection-20261020-v1-target")
RESOLVE_ROOT = Path(r"C:\rp02-resolve-evidence-20261020-v2")
BUILD_ROOT = Path(r"C:\rp02-build-evidence-20261020-v1")
FIXTURES = Path(r"C:\rp02-fixtures-20261020-v1")
SCRATCH = Path(r"C:\rp02-build-scratch-20261020-v2")
MSVC = Path(r"C:\Program Files\Microsoft Visual Studio\18\Community\VC\Tools\MSVC\14.52.36328")
SDK = Path(r"C:\Program Files (x86)\Windows Kits\10")
SDK_VERSION = "10.0.28000.0"
JOB_HELPER = REPO / "program-infrastructure/kammi-ledger/ledgerd/windows_job.py"
BIN_NAMES = ("collector", "verifier", "signer", "synthetic-fixtures", "boundary", "consumer-probe")
FEATURES = "synthetic-signing,synthetic-fixtures"
MAX_OUTPUT = 128 * 1024 * 1024
MAX_LOG = 16 * 1024 * 1024
MAX_JSON = 96 * 1024 * 1024
JOB_HANDLE = None
ACTIVE_CWD: Path | None = None


class Refusal(Exception):
    """Only fixed authored codes are used as exception arguments."""


def require(condition: bool, code: str) -> None:
    if not condition:
        raise Refusal(code)


def digest_file(path: Path) -> dict:
    with path.open("rb") as stream:
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
    return {"path": str(path.resolve(strict=True)), "bytes": path.stat().st_size,
            "sha256": "sha256:" + digest}


def save(path: Path, value: object) -> None:
    raw = json.dumps(value, sort_keys=True, separators=(",", ":"), ensure_ascii=False).encode("utf-8")
    require(len(raw) <= MAX_JSON, "EVIDENCE_LIMIT")
    with path.open("xb") as stream:
        stream.write(raw)


def load(path: Path) -> dict:
    def pairs(items):
        result = {}
        for key, value in items:
            require(key not in result, "DUPLICATE_EVIDENCE_KEY")
            result[key] = value
        return result
    require(path.stat().st_size <= MAX_JSON, "EVIDENCE_LIMIT")
    value = json.loads(path.read_bytes(), object_pairs_hook=pairs)
    require(type(value) is dict, "MALFORMED_EVIDENCE")
    return value


def no_reparse(path: Path) -> None:
    metadata = path.lstat()
    require(not path.is_symlink() and not (getattr(metadata, "st_file_attributes", 0) & 0x400),
            "REPARSE_REFUSED")


def checked_parent(path: Path) -> None:
    require(path.is_absolute() and path.drive.upper() == "C:" and ".." not in path.parts,
            "OUTPUT_ROOT_REFUSED")
    for parent in path.parent.parents:
        no_reparse(parent)
    no_reparse(path.parent)


def home_policy() -> None:
    no_reparse(CARGO_HOME)
    allowed = {"registry", ".global-cache", ".global-cache-journal", ".global-cache-wal",
               ".global-cache-shm", ".package-cache", ".package-cache-mutate"}
    for entry in CARGO_HOME.iterdir():
        require(entry.name in allowed, "CARGO_HOME_INJECTION")
        if entry.name != "registry":
            no_reparse(entry)
            require(entry.is_file(), "CARGO_HOME_INJECTION")
    registry = CARGO_HOME / "registry"
    require(registry.is_dir() and registry.resolve(strict=True) == PUBLIC_REGISTRY.resolve(strict=True),
            "REGISTRY_BINDING_MISMATCH")


def config_slots() -> list[Path]:
    require(ACTIVE_CWD is not None, "ISOLATED_CWD_MISSING")
    roots = [ACTIVE_CWD, *ACTIVE_CWD.parents]
    return sorted({root / ".cargo" / name for root in roots for name in ("config", "config.toml")}
                  | {CARGO_HOME / "config", CARGO_HOME / "config.toml"}, key=str)


def configs() -> list[dict]:
    result = []
    for path in config_slots():
        # No ambient Cargo wrappers/runners/credential providers are accepted by this grant.
        # Slots are recorded, including absence, so later injection fails closure verification.
        require(not path.exists() and not path.is_symlink(), "UNAPPROVED_CARGO_CONFIG")
        result.append({"path": str(path), "exists": False})
    return result


def environment(root: Path, mode: str) -> dict[str, str]:
    global ACTIVE_CWD
    if not SCRATCH.exists():
        checked_parent(SCRATCH)
        SCRATCH.mkdir(exist_ok=False)
    no_reparse(SCRATCH)
    temporary = SCRATCH / mode
    temporary.mkdir(exist_ok=False)
    ACTIVE_CWD = temporary
    return {
        "SystemRoot": r"C:\Windows", "WINDIR": r"C:\Windows", "COMSPEC": r"C:\Windows\System32\cmd.exe",
        "PATH": os.pathsep.join(map(str, (TOOLCHAIN / "bin", MSVC / "bin/Hostx64/x64",
                                          Path(r"C:\Windows\System32"), Path(r"C:\Windows")))),
        "TEMP": str(temporary), "TMP": str(temporary), "USERPROFILE": str(CARGO_HOME),
        "HOME": str(CARGO_HOME), "CARGO_HOME": str(CARGO_HOME), "RUSTUP_HOME": str(temporary / "no-rustup"),
        "CARGO_NET_OFFLINE": "true", "CARGO_BUILD_JOBS": "2", "CARGO_TARGET_DIR": str(TARGET),
        "RUSTC": str(RUSTC), "RUSTDOC": str(RUSTDOC), "RUSTC_WRAPPER": "", "RUSTC_WORKSPACE_WRAPPER": "",
        "CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER": str(MSVC / "bin/Hostx64/x64/link.exe"),
        "CARGO_INCREMENTAL": "0", "CARGO_TERM_COLOR": "never", "RUST_BACKTRACE": "0",
        "RUST_TEST_THREADS": "2",
        "LIB": os.pathsep.join(map(str, (MSVC / "lib/x64", SDK / "Lib" / SDK_VERSION / "ucrt/x64",
                                         SDK / "Lib" / SDK_VERSION / "um/x64"))),
        "INCLUDE": os.pathsep.join(map(str, (MSVC / "include", SDK / "Include" / SDK_VERSION / "ucrt",
                                             SDK / "Include" / SDK_VERSION / "shared",
                                             SDK / "Include" / SDK_VERSION / "um",
                                             SDK / "Include" / SDK_VERSION / "winrt"))),
        "VCToolsInstallDir": str(MSVC) + "\\", "WindowsSdkDir": str(SDK) + "\\",
        "WindowsSDKVersion": SDK_VERSION + "\\", "VSLANG": "1033", "NUMBER_OF_PROCESSORS": "2",
    }


def attach_job() -> None:
    global JOB_HANDLE
    require(os.name == "nt", "WINDOWS_REQUIRED")
    spec = importlib.util.spec_from_file_location("rp02_reviewed_windows_job", JOB_HELPER)
    require(spec is not None and spec.loader is not None, "JOB_HELPER_UNAVAILABLE")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    JOB_HANDLE = module.attach_kill_on_close()
    require(bool(JOB_HANDLE), "JOB_ATTACH_FAILED")
    from ctypes import wintypes

    class IoCounters(ctypes.Structure):
        _fields_ = [(name, ctypes.c_ulonglong) for name in (
            "read_ops", "write_ops", "other_ops", "read_bytes", "write_bytes", "other_bytes")]

    class Basic(ctypes.Structure):
        _fields_ = [("process_time", ctypes.c_longlong), ("job_time", ctypes.c_longlong),
                    ("flags", wintypes.DWORD), ("min_working", ctypes.c_size_t),
                    ("max_working", ctypes.c_size_t), ("active", wintypes.DWORD),
                    ("affinity", ctypes.c_size_t), ("priority", wintypes.DWORD), ("scheduling", wintypes.DWORD)]

    class Extended(ctypes.Structure):
        _fields_ = [("basic", Basic), ("io", IoCounters), ("process_memory", ctypes.c_size_t),
                    ("job_memory", ctypes.c_size_t), ("peak_process", ctypes.c_size_t), ("peak_job", ctypes.c_size_t)]

    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.QueryInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p,
                                                wintypes.DWORD, ctypes.c_void_p]
    kernel.QueryInformationJobObject.restype = wintypes.BOOL
    kernel.SetInformationJobObject.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD]
    kernel.SetInformationJobObject.restype = wintypes.BOOL
    limits = Extended()
    require(bool(kernel.QueryInformationJobObject(JOB_HANDLE, 9, ctypes.byref(limits), ctypes.sizeof(limits), None)),
            "JOB_QUERY_FAILED")
    limits.basic.flags |= 0x2000 | 0x200 | 0x8  # kill-on-close, hard job memory, process count
    limits.basic.active = 16
    limits.job_memory = 8 * 1024 * 1024 * 1024
    require(bool(kernel.SetInformationJobObject(JOB_HANDLE, 9, ctypes.byref(limits), ctypes.sizeof(limits))),
            "JOB_LIMIT_FAILED")


def tree_files(root: Path, excluded: set[Path]) -> list[Path]:
    root = root.resolve(strict=True)
    result = []
    for current, directories, names in os.walk(root, followlinks=False):
        current = Path(current)
        kept = []
        for name in sorted(directories):
            path = current / name
            if name in {"target", ".git", "__pycache__"} or path.resolve() in excluded:
                continue
            no_reparse(path)
            kept.append(name)
        directories[:] = kept
        for name in sorted(names):
            path = current / name
            no_reparse(path)
            require(path.is_file(), "NON_FILE_SOURCE")
            result.append(path)
    return result


def output_size(root: Path) -> int:
    return sum(path.stat().st_size for path in root.rglob("*") if path.is_file())


def run(root: Path, env: dict, steps: list, name: str, argv: list[str]) -> None:
    stdout = root / (name + ".stdout.txt")
    stderr = root / (name + ".stderr.txt")
    start = time.monotonic_ns()
    require(ACTIVE_CWD is not None, "ISOLATED_CWD_MISSING")
    record = {"name": name, "argv": argv, "cwd": str(ACTIVE_CWD), "status": "STARTED"}
    steps.append(record)
    with stdout.open("xb") as out, stderr.open("xb") as err:
        child = subprocess.Popen(argv, cwd=ACTIVE_CWD, env=env, stdin=subprocess.DEVNULL,
                                 stdout=out, stderr=err, creationflags=subprocess.CREATE_NO_WINDOW,
                                 close_fds=True)
        while child.poll() is None:
            if stdout.stat().st_size > MAX_LOG or stderr.stat().st_size > MAX_LOG or output_size(root) > MAX_OUTPUT:
                child.kill()
                child.wait()
                record["status"] = "OUTPUT_LIMIT"
                raise Refusal("OUTPUT_LIMIT")
            time.sleep(0.25)
        record.update(returncode=child.returncode, elapsed_ms=(time.monotonic_ns() - start) // 1_000_000,
                      status="COMPLETE" if child.returncode == 0 else "FAILED")
    require(stdout.stat().st_size <= MAX_LOG and stderr.stat().st_size <= MAX_LOG
            and output_size(root) <= MAX_OUTPUT, "OUTPUT_LIMIT")
    require(child.returncode == 0, "SUBPROCESS_FAILED")


def package_roots(metadata: dict) -> tuple[list[Path], list[dict]]:
    roots, packages = [], []
    for package in metadata["packages"]:
        source = package.get("source")
        require(source is None or source.startswith("registry+"), "GIT_OR_EXTERNAL_DEPENDENCY_REFUSED")
        root = Path(package["manifest_path"]).resolve(strict=True).parent
        if source is not None:
            require(root.is_relative_to(PUBLIC_REGISTRY.resolve(strict=True) / "src"), "REGISTRY_SOURCE_ESCAPE")
        else:
            allowed = {CRATE.resolve(strict=True), (REPO / "program-infrastructure/kammi-ledger-rs/crates/kammi-jcs").resolve(strict=True)}
            require(root in allowed, "UNAPPROVED_PATH_DEPENDENCY")
        roots.append(root)
        packages.append({"id": package["id"], "name": package["name"], "version": package["version"],
                         "source": source, "root": str(root)})
    require(bool(roots) and any(Path(p["root"]) == CRATE.resolve() for p in packages), "ROOT_PACKAGE_MISSING")
    return sorted(set(roots), key=str), sorted(packages, key=lambda p: p["id"])


def tool_roots() -> list[Path]:
    return [TOOLCHAIN / "bin", TOOLCHAIN / "lib", MSVC / "bin/Hostx64/x64", MSVC / "lib/x64", MSVC / "include",
            SDK / "Include" / SDK_VERSION, SDK / "Lib" / SDK_VERSION / "ucrt/x64",
            SDK / "Lib" / SDK_VERSION / "um/x64"]


def source_closure(root: Path, metadata: dict) -> dict:
    packages, descriptors = package_roots(metadata)
    # Resolver binds root manifests/lock only. The separate build grant must bind the
    # complete current root source-file membership; root .rs may still be authored now.
    roots = [package for package in packages if package != CRATE.resolve(strict=True)] + tool_roots()
    excluded = {TARGET.resolve(), root.resolve(), RESOLVE_ROOT.resolve(), FIXTURES.resolve()}
    files = {path.resolve() for source in roots for path in tree_files(source, excluded)}
    files.update({Path(__file__).resolve(), JOB_HELPER.resolve(), Path(sys.executable).resolve(),
                  (CRATE / "Cargo.toml").resolve(), (CRATE / "Cargo.lock").resolve()})
    python_root = Path(sys.executable).parent
    files.update(path.resolve() for pattern in ("*.dll", "*.pyd", "python*.zip") for path in python_root.glob(pattern))
    return {"schema": "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1", "synthetic_only": True,
            "historical_access": False, "crate": str(CRATE), "cargo_home": str(CARGO_HOME),
            "target_dir": str(TARGET), "packages": descriptors, "roots": [str(p.resolve()) for p in roots],
            "root_implementation_binding": "SEPARATE_COMPLETE_BUILD_STAGE_SOURCE_FILES",
            "root_resolver_files": [str(CRATE / "Cargo.toml"), str(CRATE / "Cargo.lock")],
            "files": [digest_file(path) for path in sorted(files, key=str)], "config_slots": configs(),
            "config_probe_policy": "ISOLATED_CARGO_CWD_ANCESTORS_AND_ISOLATED_CARGO_HOME_ONLY",
            "resolver_cwd": str(ACTIVE_CWD),
            "lock": digest_file(CRATE / "Cargo.lock"), "python": str(Path(sys.executable).resolve()),
            "resource_limits": {"job_memory_bytes": 8 * 1024**3, "active_processes": 16, "cargo_jobs": 2},
            "environment_keys": sorted(environment_template_keys())}


def environment_template_keys() -> list[str]:
    # Names only: the exact sanitized environment itself is saved in RUN-RECEIPT.json.
    return ["SystemRoot", "WINDIR", "COMSPEC", "PATH", "TEMP", "TMP", "USERPROFILE", "HOME",
            "CARGO_HOME", "RUSTUP_HOME", "CARGO_NET_OFFLINE", "CARGO_BUILD_JOBS", "CARGO_TARGET_DIR",
            "RUSTC", "RUSTDOC", "RUSTC_WRAPPER", "RUSTC_WORKSPACE_WRAPPER",
            "CARGO_TARGET_X86_64_PC_WINDOWS_MSVC_LINKER", "CARGO_INCREMENTAL", "CARGO_TERM_COLOR",
            "RUST_BACKTRACE", "RUST_TEST_THREADS", "LIB", "INCLUDE", "VCToolsInstallDir", "WindowsSdkDir", "WindowsSDKVersion",
            "VSLANG", "NUMBER_OF_PROCESSORS"]


def verify_closure() -> dict:
    closure = load(RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json")
    require(closure.get("schema") == "RP02_SYNTHETIC_DEPENDENCY_CLOSURE_V1"
            and closure.get("synthetic_only") is True and closure.get("historical_access") is False,
            "CLOSURE_SCOPE_MISMATCH")
    require(closure["crate"] == str(CRATE) and closure["cargo_home"] == str(CARGO_HOME)
            and closure["target_dir"] == str(TARGET) and closure["python"] == str(Path(sys.executable).resolve()),
            "CLOSURE_TOOL_BINDING_MISMATCH")
    require(closure.get("root_implementation_binding") == "SEPARATE_COMPLETE_BUILD_STAGE_SOURCE_FILES",
            "ROOT_BUILD_SCOPE_BINDING_MISSING")
    require(closure.get("config_probe_policy") == "ISOLATED_CARGO_CWD_ANCESTORS_AND_ISOLATED_CARGO_HOME_ONLY",
            "CONFIG_PROBE_POLICY_MISMATCH")
    configs()  # Validate actual current mode's isolated cwd ancestry and Cargo home.
    for slot in closure["config_slots"]:
        path = Path(slot["path"])
        require(slot.get("exists") is False and not path.exists() and not path.is_symlink(),
                "CONFIG_CLOSURE_CHANGED")
    files = closure["files"]
    require(len({record["path"] for record in files}) == len(files), "DUPLICATE_CLOSURE_FILE")
    for record in files:
        path = Path(record["path"])
        no_reparse(path)
        require(digest_file(path) == record, "SOURCE_CLOSURE_CHANGED")
    expected = {record["path"] for record in files}
    for source in map(Path, closure["roots"]):
        for path in tree_files(source, {TARGET.resolve(), RESOLVE_ROOT.resolve(), FIXTURES.resolve()}):
            require(str(path.resolve()) in expected, "SOURCE_CLOSURE_ADDITION")
    require(digest_file(CRATE / "Cargo.lock") == closure["lock"], "LOCK_CHANGED")
    return closure


def prepare_home(root: Path, env: dict, steps: list) -> None:
    if not CARGO_HOME.exists():
        CARGO_HOME.mkdir(exist_ok=False)
        run(root, env, steps, "registry-junction", [r"C:\Windows\System32\cmd.exe", "/d", "/c", "mklink", "/J",
                                                   str(CARGO_HOME / "registry"), str(PUBLIC_REGISTRY)])
    else:
        for suffix in ("stdout", "stderr"):
            (root / ("registry-junction." + suffix + ".txt")).write_bytes(b"PREEXISTING_HOME_VALIDATED\n")
        steps.append({"name": "registry-junction", "argv": [], "status": "PREEXISTING_HOME_VALIDATED"})
    home_policy()


def resolve(root: Path, env: dict, steps: list) -> None:
    home_policy()
    configs()
    run(root, env, steps, "resolve-lock", [str(CARGO), "generate-lockfile", "--offline", "--manifest-path", str(CRATE / "Cargo.toml")])
    run(root, env, steps, "resolve-metadata", [str(CARGO), "metadata", "--offline", "--locked", "--format-version", "1",
                                             "--manifest-path", str(CRATE / "Cargo.toml")])
    metadata = load(root / "resolve-metadata.stdout.txt")
    closure = source_closure(root, metadata)
    with (root / "Cargo.lock").open("xb") as stream:
        stream.write((CRATE / "Cargo.lock").read_bytes())
    save(root / "DEPENDENCY-CLOSURE.json", closure)
    home_policy()


def build(root: Path, env: dict, steps: list) -> None:
    home_policy()
    verify_closure()
    run(root, env, steps, "cargo-build", [str(CARGO), "build", "--offline", "--frozen", "--bins",
                                        "--features", FEATURES, "-j2", "--manifest-path", str(CRATE / "Cargo.toml")])
    (root / "bins").mkdir(exist_ok=False)
    records = []
    for name in BIN_NAMES:
        source = TARGET / "debug" / (name + ".exe")
        no_reparse(source)
        destination = root / "bins" / source.name
        with source.open("rb") as src, destination.open("xb") as dst:
            shutil.copyfileobj(src, dst, 1024 * 1024)
        records.append(digest_file(destination))
    save(root / "BINARY-MANIFEST.json", {"schema": "RP02_SYNTHETIC_BINARIES_V1", "binaries": records,
                                        "dependency_closure": digest_file(RESOLVE_ROOT / "DEPENDENCY-CLOSURE.json")})
    verify_closure()
    home_policy()


def functional(root: Path, env: dict, steps: list) -> None:
    home_policy()
    verify_closure()
    require(not FIXTURES.exists(), "FIXTURE_SLOT_ALREADY_EXISTS")
    run(root, env, steps, "cargo-test", [str(CARGO), "test", "--offline", "--frozen", "--lib", "--test", "synthetic",
                                       "--features", FEATURES, "-j2", "--manifest-path", str(CRATE / "Cargo.toml")])
    generator = TARGET / "debug/synthetic-fixtures.exe"
    no_reparse(generator)
    built = load(BUILD_ROOT / "BINARY-MANIFEST.json")
    require(built.get("schema") == "RP02_SYNTHETIC_BINARIES_V1", "BUILD_MANIFEST_MISMATCH")
    records = [record for record in built["binaries"] if Path(record["path"]).name == generator.name]
    require(len(records) == 1, "GENERATOR_BUILD_BINDING_MISSING")
    staged = records[0]
    require(digest_file(Path(staged["path"])) == staged, "STAGED_GENERATOR_CHANGED")
    actual = digest_file(generator)
    require(actual["bytes"] == staged["bytes"] and actual["sha256"] == staged["sha256"], "GENERATOR_CHANGED")
    save(root / "GENERATOR-IDENTITY.json", actual)
    run(root, env, steps, "fixture-generator", [str(generator), str(FIXTURES)])
    records = [digest_file(path) for path in tree_files(FIXTURES, set())]
    save(root / "FIXTURE-MANIFEST.json", {"schema": "RP02_SYNTHETIC_FIXTURE_INVENTORY_V1", "root": str(FIXTURES), "files": records})
    verify_closure()
    home_policy()


def main() -> int:
    require(len(sys.argv) == 3 and sys.argv[1] in {"resolve", "build", "functional"}, "ARGUMENT_REFUSED")
    mode, root = sys.argv[1], Path(sys.argv[2])
    checked_parent(root)
    require(not root.exists(), "OUTPUT_SLOT_ALREADY_EXISTS")
    root.mkdir(exist_ok=False)
    no_reparse(root)
    steps, env, code = [], {}, "STAGE_FAILED"
    started = time.time_ns() // 1_000_000
    try:
        (root / "README.txt").write_text(
            "Chief-controlled synthetic engineering evidence. This root is create-only.\n"
            "Compiler/test logs are private diagnostic evidence, never a public projection.\n"
            "Resolve: Cargo.lock, DEPENDENCY-CLOSURE.json, resolve-lock/resolve-metadata/registry-junction logs.\n"
            "Build: bins/{collector,verifier,signer,synthetic-fixtures,boundary,consumer-probe}.exe, BINARY-MANIFEST.json, cargo-build logs.\n"
            "Functional: GENERATOR-IDENTITY.json, FIXTURE-MANIFEST.json, cargo-test/fixture-generator logs; fixed fresh external fixture root.\n"
            "Common: tool-cargo/tool-rustc logs, STEP-RECEIPTS.json, RUN-RECEIPT.json, FILE-INVENTORY.json.\n"
            "Scratch is separately preserved at C:\\rp02-build-scratch-20261020-v2\\MODE.\n"
            "Resolver binds root Cargo.toml/Cargo.lock only; build grant separately binds complete current root source membership.\n"
            "V2 runs Cargo from isolated MODE scratch cwd with explicit --manifest-path; parent crate configs are outside discovery.\n"
            "No historical/scientific authority.\n", encoding="utf-8")
        attach_job()
        env = environment(root, mode)
        configs()
        if mode == "resolve":
            prepare_home(root, env, steps)
        else:
            home_policy()
        run(root, env, steps, "tool-cargo", [str(CARGO), "--version", "--verbose"])
        run(root, env, steps, "tool-rustc", [str(RUSTC), "--version", "--verbose"])
        {"resolve": resolve, "build": build, "functional": functional}[mode](root, env, steps)
        require(output_size(root) <= MAX_OUTPUT, "OUTPUT_LIMIT")
        code = "STAGE_COMPLETE"
    except Refusal as error:
        code = str(error)
    except BaseException:
        # Never serialize/print exception text, traceback, environment or input bytes.
        code = "INTERNAL_STAGE_FAILURE"
    finally:
        save(root / "STEP-RECEIPTS.json", {"schema": "RP02_CHIEF_BUILD_STEPS_V1", "steps": steps})
        save(root / "RUN-RECEIPT.json", {"schema": "RP02_CHIEF_BUILD_STAGE_V1", "mode": mode,
             "status": "COMPLETE" if code == "STAGE_COMPLETE" else "REFUSED_OR_FAILED", "code": code,
             "synthetic_only": True, "historical_access": False, "started_unix_ms": started,
             "finished_unix_ms": time.time_ns() // 1_000_000, "environment": env, "cwd": str(ACTIVE_CWD),
             "config_probe_policy": "ISOLATED_CARGO_CWD_ANCESTORS_AND_ISOLATED_CARGO_HOME_ONLY",
             "limits": {"memory_bytes": 8 * 1024**3, "processes": 16, "cargo_jobs": 2,
                        "evidence_bytes": MAX_OUTPUT, "outer_timeout": "EXACT_GATEWAY_GRANT"}})
        inventory = [digest_file(path) for path in sorted(root.rglob("*"), key=str) if path.is_file()]
        save(root / "FILE-INVENTORY.json", {"schema": "RP02_CHIEF_BUILD_INVENTORY_V1", "files": inventory,
             "inventory_excludes_itself": True, "scratch_directory": str(SCRATCH / mode)})
    sys.stdout.write("STAGE_COMPLETE\n" if code == "STAGE_COMPLETE" else "STAGE_REFUSED_OR_FAILED\n")
    return 0 if code == "STAGE_COMPLETE" else 2


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except Refusal:
        sys.stderr.write("STAGE_REFUSED_OR_FAILED\n")
        raise SystemExit(2)
    except Exception:
        sys.stderr.write("INTERNAL_STAGE_FAILURE\n")
        raise SystemExit(2)
