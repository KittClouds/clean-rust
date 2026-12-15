"""Exact Python codec for `AE_CAPSULE_V1` binary skill capsules (`contracts/AE-CAPSULE-V1-ABI.md`).

Enforces fail-closed validation (`AE-NC47..AE-NC51`) prior to any large buffer
allocation or capability activation:
- Exact 120-byte little-endian header + string table + EXECUTION + DEVELOPMENT + AUTHORITY + 64B trailer
- Bounded string lengths (`<= 256`) and section sizes (`exec <= 64 MiB`, `dev <= 64 MiB`, `auth <= 1 MiB`)
- Exact byte length check (rejects both truncated files and trailing garbage bytes)
- `SHA-256` + `HMAC-SHA256` constant-time digest verification before decoding payloads
- Finite check (`isfinite`) across all JSON floats and packed little-endian `f32` arrays
- Atomic restoration and cold subprocess verification helper
"""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import math
import os
import struct
import subprocess
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Dict, Iterable, Mapping, Optional, Tuple

import numpy as np
import torch

AE_CAPSULE_MAGIC = b"AECAPV01"
AE_CAPSULE_VERSION = 1
AE_SCOPE_RESEARCH_HOLD = 0

MAX_HEADER_STR_LEN = 256
MAX_EXEC_SEC_LEN = 64 * 1024 * 1024
MAX_DEV_SEC_LEN = 64 * 1024 * 1024
MAX_AUTH_SEC_LEN = 1 * 1024 * 1024

FIXED_HEADER_BYTES = 120
TRAILER_BYTES = 64
# 8 + 4 + 6*4 + 4 + 3*8 + 8 + 48 = 120 bytes
_HEADER_STRUCT = struct.Struct("<8sI6II3QQ48s")
assert _HEADER_STRUCT.size == FIXED_HEADER_BYTES

DEFAULT_SCHEMA_ID = "ae01.capsule.v1"
DEFAULT_DEV_HMAC_KEY = b"ae01-research-hold-dev-hmac-v001"


class CapsuleValidationError(ValueError):
    """Raised whenever an `AE_CAPSULE_V1` binary fails fail-closed validation."""


@dataclass(frozen=True)
class CapsuleHeader:
    capability_id: str
    parent_gen: str
    schema_id: str
    exec_op: str
    upd_op: str
    manifest_id: str
    verification_scope: int
    exec_sec_len: int
    dev_sec_len: int
    auth_sec_len: int


@dataclass
class DecodedCapsule:
    header: CapsuleHeader
    execution: Dict[str, Any]
    development: Dict[str, Any]
    authority: Dict[str, Any]
    payload_sha256: str


def _assert_all_finite_json(obj: Any, path: str = "root") -> None:
    """Recursively verify that no JSON numeric value is NaN or +/-Inf."""
    if isinstance(obj, float):
        if not math.isfinite(obj):
            raise CapsuleValidationError(f"Non-finite float at {path}: {obj!r}")
    elif isinstance(obj, dict):
        for k, v in obj.items():
            _assert_all_finite_json(v, f"{path}.{k}")
    elif isinstance(obj, list):
        for idx, v in enumerate(obj):
            _assert_all_finite_json(v, f"{path}[{idx}]")


def encode_tensor_map(tensors: Mapping[str, torch.Tensor]) -> Dict[str, Dict[str, Any]]:
    """Serialize a mapping of tensors into canonical finite little-endian `<f4` base64 blobs."""
    out: Dict[str, Dict[str, Any]] = {}
    for name in sorted(tensors.keys()):
        t = tensors[name].detach().to(device="cpu", dtype=torch.float32).contiguous()
        if not torch.isfinite(t).all():
            raise CapsuleValidationError(f"Refusing to serialize non-finite tensor {name!r}")
        arr = np.ascontiguousarray(t.numpy(), dtype="<f4")
        raw_bytes = arr.tobytes(order="C")
        out[name] = {
            "shape": list(t.shape),
            "dtype": "f32le",
            "b64": base64.b64encode(raw_bytes).decode("ascii"),
        }
    return out


def decode_tensor_map(
    encoded: Mapping[str, Mapping[str, Any]],
    *,
    device: Optional[torch.device | str] = None,
) -> Dict[str, torch.Tensor]:
    """Deserialize and finite-validate a `<f4` base64 tensor map."""
    out: Dict[str, torch.Tensor] = {}
    for name, spec in encoded.items():
        if not isinstance(spec, Mapping):
            raise CapsuleValidationError(f"Malformed tensor entry {name!r}")
        dtype = spec.get("dtype")
        if dtype != "f32le":
            raise CapsuleValidationError(f"Unsupported tensor dtype {dtype!r} for {name!r}")
        shape = spec.get("shape")
        if not isinstance(shape, list) or any((not isinstance(d, int) or d < 0) for d in shape):
            raise CapsuleValidationError(f"Invalid tensor shape {shape!r} for {name!r}")
        b64 = spec.get("b64")
        if not isinstance(b64, str):
            raise CapsuleValidationError(f"Missing base64 payload for tensor {name!r}")
        try:
            raw = base64.b64decode(b64.encode("ascii"), validate=True)
        except Exception as exc:
            raise CapsuleValidationError(f"Invalid base64 payload for tensor {name!r}: {exc}") from exc

        expected_elems = 1
        for d in shape:
            expected_elems *= d
        expected_bytes = expected_elems * 4
        if len(raw) != expected_bytes:
            raise CapsuleValidationError(
                f"Tensor {name!r} byte length mismatch: expected {expected_bytes}, got {len(raw)}"
            )
        arr = np.frombuffer(raw, dtype="<f4").reshape(shape).copy()
        if not np.isfinite(arr).all():
            raise CapsuleValidationError(f"Non-finite f32 value detected in tensor {name!r}")
        t = torch.from_numpy(arr)
        if device is not None:
            t = t.to(device=device)
        out[name] = t
    return out


def _canonical_json_bytes(obj: Mapping[str, Any]) -> bytes:
    _assert_all_finite_json(obj)
    try:
        text = json.dumps(obj, sort_keys=True, separators=(",", ":"), allow_nan=False, ensure_ascii=True)
    except (TypeError, ValueError) as exc:
        raise CapsuleValidationError(f"Failed canonical JSON encoding: {exc}") from exc
    return text.encode("utf-8")


def _parse_canonical_json(raw: bytes, section_name: str) -> Dict[str, Any]:
    try:
        text = raw.decode("utf-8")
        obj = json.loads(
            text,
            parse_constant=lambda c: (_ for _ in ()).throw(
                CapsuleValidationError(f"Disallowed JSON constant {c!r} in {section_name}")
            ),
        )
    except CapsuleValidationError:
        raise
    except Exception as exc:
        raise CapsuleValidationError(f"Invalid UTF-8/JSON in {section_name}: {exc}") from exc
    if not isinstance(obj, dict):
        raise CapsuleValidationError(f"{section_name} root must be a JSON object")
    _assert_all_finite_json(obj, section_name)
    return obj


def encode_capsule(
    *,
    capability_id: str,
    parent_gen: str,
    schema_id: str = DEFAULT_SCHEMA_ID,
    exec_op: str,
    upd_op: str,
    manifest_id: str,
    execution_payload: Mapping[str, Any],
    development_payload: Mapping[str, Any],
    authority_payload: Mapping[str, Any],
    hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    verification_scope: int = AE_SCOPE_RESEARCH_HOLD,
) -> bytes:
    """Pack an `AE_CAPSULE_V1` binary blob with canonical sections and 64-byte integrity trailer."""
    if verification_scope != AE_SCOPE_RESEARCH_HOLD:
        raise CapsuleValidationError(f"Invalid verification_scope={verification_scope}; only 0 allowed")

    str_fields = {
        "capability_id": capability_id,
        "parent_gen": parent_gen,
        "schema_id": schema_id,
        "exec_op": exec_op,
        "upd_op": upd_op,
        "manifest_id": manifest_id,
    }
    encoded_strs: Dict[str, bytes] = {}
    for k, val in str_fields.items():
        b = str(val).encode("utf-8")
        if len(b) > MAX_HEADER_STR_LEN:
            raise CapsuleValidationError(f"Header string {k!r} exceeds {MAX_HEADER_STR_LEN} bytes")
        encoded_strs[k] = b

    exec_bytes = _canonical_json_bytes(execution_payload)
    dev_bytes = _canonical_json_bytes(development_payload)
    auth_bytes = _canonical_json_bytes(authority_payload)

    if len(exec_bytes) > MAX_EXEC_SEC_LEN:
        raise CapsuleValidationError("EXECUTION section exceeds 64 MiB limit")
    if len(dev_bytes) > MAX_DEV_SEC_LEN:
        raise CapsuleValidationError("DEVELOPMENT section exceeds 64 MiB limit")
    if len(auth_bytes) > MAX_AUTH_SEC_LEN:
        raise CapsuleValidationError("AUTHORITY section exceeds 1 MiB limit")

    if authority_payload.get("generation_authority") != "PROPOSED_RESEARCH_HOLD":
        raise CapsuleValidationError("AUTHORITY generation_authority must be 'PROPOSED_RESEARCH_HOLD'")

    header_bytes = _HEADER_STRUCT.pack(
        AE_CAPSULE_MAGIC,
        AE_CAPSULE_VERSION,
        len(encoded_strs["capability_id"]),
        len(encoded_strs["parent_gen"]),
        len(encoded_strs["schema_id"]),
        len(encoded_strs["exec_op"]),
        len(encoded_strs["upd_op"]),
        len(encoded_strs["manifest_id"]),
        verification_scope,
        len(exec_bytes),
        len(dev_bytes),
        len(auth_bytes),
        0,
        b"\x00" * 48,
    )

    body = (
        header_bytes
        + encoded_strs["capability_id"]
        + encoded_strs["parent_gen"]
        + encoded_strs["schema_id"]
        + encoded_strs["exec_op"]
        + encoded_strs["upd_op"]
        + encoded_strs["manifest_id"]
        + exec_bytes
        + dev_bytes
        + auth_bytes
    )

    payload_sha256 = hashlib.sha256(body).digest()
    trusted_hmac = hmac.new(hmac_key, payload_sha256, hashlib.sha256).digest()
    return body + payload_sha256 + trusted_hmac


def decode_capsule(
    blob: bytes,
    *,
    hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    expected_parent_gen: Optional[str] = None,
    expected_schema_id: Optional[str] = DEFAULT_SCHEMA_ID,
    device: Optional[torch.device | str] = None,
) -> DecodedCapsule:
    """Fail-closed validation and decoding of an `AE_CAPSULE_V1` byte buffer."""
    total_len = len(blob)
    if total_len < FIXED_HEADER_BYTES + TRAILER_BYTES:
        raise CapsuleValidationError(
            f"Truncated capsule: {total_len} bytes < minimum {FIXED_HEADER_BYTES + TRAILER_BYTES}"
        )

    (
        magic,
        version,
        cap_len,
        par_len,
        sch_len,
        exec_op_len,
        upd_op_len,
        man_len,
        scope,
        exec_sec_len,
        dev_sec_len,
        auth_sec_len,
        pad_reserved,
        tail_reserved,
    ) = _HEADER_STRUCT.unpack_from(blob, 0)

    if magic != AE_CAPSULE_MAGIC:
        raise CapsuleValidationError(f"Bad capsule magic: {magic!r}")
    if version != AE_CAPSULE_VERSION:
        raise CapsuleValidationError(f"Unsupported format_version: {version}")
    if scope != AE_SCOPE_RESEARCH_HOLD:
        raise CapsuleValidationError(f"Invalid verification_scope: {scope}")
    if pad_reserved != 0 or tail_reserved != b"\x00" * 48:
        raise CapsuleValidationError("Non-zero reserved header padding")

    str_lens = (cap_len, par_len, sch_len, exec_op_len, upd_op_len, man_len)
    if any(n > MAX_HEADER_STR_LEN for n in str_lens):
        raise CapsuleValidationError(f"Header string length exceeds {MAX_HEADER_STR_LEN}: {str_lens}")

    if exec_sec_len > MAX_EXEC_SEC_LEN:
        raise CapsuleValidationError(f"EXECUTION section length {exec_sec_len} exceeds {MAX_EXEC_SEC_LEN}")
    if dev_sec_len > MAX_DEV_SEC_LEN:
        raise CapsuleValidationError(f"DEVELOPMENT section length {dev_sec_len} exceeds {MAX_DEV_SEC_LEN}")
    if auth_sec_len > MAX_AUTH_SEC_LEN:
        raise CapsuleValidationError(f"AUTHORITY section length {auth_sec_len} exceeds {MAX_AUTH_SEC_LEN}")

    expected_total = (
        FIXED_HEADER_BYTES
        + sum(str_lens)
        + exec_sec_len
        + dev_sec_len
        + auth_sec_len
        + TRAILER_BYTES
    )
    if total_len != expected_total:
        raise CapsuleValidationError(
            f"Capsule byte length mismatch (truncated or trailing bytes): got {total_len}, expected {expected_total}"
        )

    # Verify cryptographic integrity BEFORE parsing any sections
    body_end = total_len - TRAILER_BYTES
    body = memoryview(blob)[:body_end]
    stored_sha256 = blob[body_end : body_end + 32]
    stored_hmac = blob[body_end + 32 : total_len]

    computed_sha256 = hashlib.sha256(body).digest()
    if not hmac.compare_digest(computed_sha256, stored_sha256):
        raise CapsuleValidationError("payload_sha256 mismatch")

    computed_hmac = hmac.new(hmac_key, computed_sha256, hashlib.sha256).digest()
    if not hmac.compare_digest(computed_hmac, stored_hmac):
        raise CapsuleValidationError("trusted_hmac_sha256 mismatch")

    # Decode header string table
    cursor = FIXED_HEADER_BYTES
    decoded_strs = []
    for n in str_lens:
        raw_s = bytes(blob[cursor : cursor + n])
        cursor += n
        try:
            decoded_strs.append(raw_s.decode("utf-8"))
        except UnicodeDecodeError as exc:
            raise CapsuleValidationError(f"Invalid UTF-8 in header string table: {exc}") from exc

    header = CapsuleHeader(
        capability_id=decoded_strs[0],
        parent_gen=decoded_strs[1],
        schema_id=decoded_strs[2],
        exec_op=decoded_strs[3],
        upd_op=decoded_strs[4],
        manifest_id=decoded_strs[5],
        verification_scope=scope,
        exec_sec_len=exec_sec_len,
        dev_sec_len=dev_sec_len,
        auth_sec_len=auth_sec_len,
    )

    if expected_schema_id is not None and header.schema_id != expected_schema_id:
        raise CapsuleValidationError(
            f"Schema mismatch: expected {expected_schema_id!r}, got {header.schema_id!r}"
        )
    if expected_parent_gen is not None and header.parent_gen != expected_parent_gen:
        raise CapsuleValidationError(
            f"Parent generation mismatch: expected {expected_parent_gen!r}, got {header.parent_gen!r}"
        )

    exec_raw = bytes(blob[cursor : cursor + exec_sec_len])
    cursor += exec_sec_len
    dev_raw = bytes(blob[cursor : cursor + dev_sec_len])
    cursor += dev_sec_len
    auth_raw = bytes(blob[cursor : cursor + auth_sec_len])

    execution = _parse_canonical_json(exec_raw, "EXECUTION")
    development = _parse_canonical_json(dev_raw, "DEVELOPMENT")
    authority = _parse_canonical_json(auth_raw, "AUTHORITY")

    if authority.get("generation_authority") != "PROPOSED_RESEARCH_HOLD":
        raise CapsuleValidationError("Invalid AUTHORITY generation_authority")
    if expected_parent_gen is not None and authority.get("expected_parent_gen") != expected_parent_gen:
        raise CapsuleValidationError("AUTHORITY expected_parent_gen mismatch")

    # Validate & decode packed tensor maps to catch any non-finite f32 values early
    if "tensors" in execution:
        execution["tensors_decoded"] = decode_tensor_map(execution["tensors"], device=device)
    if "acquired_execution_state" in execution and isinstance(execution["acquired_execution_state"], Mapping):
        if "tensors" in execution["acquired_execution_state"]:
            execution["acquired_execution_state"]["tensors_decoded"] = decode_tensor_map(
                execution["acquired_execution_state"]["tensors"], device=device
            )
    if "developmental_state" in development and isinstance(development["developmental_state"], Mapping):
        if "tensors" in development["developmental_state"]:
            development["developmental_state"]["tensors_decoded"] = decode_tensor_map(
                development["developmental_state"]["tensors"], device=device
            )

    return DecodedCapsule(
        header=header,
        execution=execution,
        development=development,
        authority=authority,
        payload_sha256=computed_sha256.hex(),
    )


def write_capsule_file(path: str | Path, capsule_bytes: bytes) -> Path:
    """Write an `AE_CAPSULE_V1` blob atomically via temporary sibling + replace."""
    out_path = Path(path)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    tmp_path = out_path.with_suffix(out_path.suffix + ".tmp")
    with open(tmp_path, "wb") as f:
        f.write(capsule_bytes)
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp_path, out_path)
    return out_path


def read_capsule_file(
    path: str | Path,
    *,
    hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    expected_parent_gen: Optional[str] = None,
    expected_schema_id: Optional[str] = DEFAULT_SCHEMA_ID,
    device: Optional[torch.device | str] = None,
) -> DecodedCapsule:
    """Read and fail-closed validate an `AE_CAPSULE_V1` file from disk."""
    p = Path(path)
    max_file_size = (
        FIXED_HEADER_BYTES
        + 6 * MAX_HEADER_STR_LEN
        + MAX_EXEC_SEC_LEN
        + MAX_DEV_SEC_LEN
        + MAX_AUTH_SEC_LEN
        + TRAILER_BYTES
    )
    size = p.stat().st_size
    if size > max_file_size:
        raise CapsuleValidationError(f"Capsule file {p} exceeds maximum ABI size ({size} > {max_file_size})")
    blob = p.read_bytes()
    return decode_capsule(
        blob,
        hmac_key=hmac_key,
        expected_parent_gen=expected_parent_gen,
        expected_schema_id=expected_schema_id,
        device=device,
    )


def restore_capsule_from_path(
    path: str | Path,
    *,
    hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    expected_parent_gen: Optional[str] = None,
    expected_schema_id: Optional[str] = DEFAULT_SCHEMA_ID,
    device: Optional[torch.device | str] = None,
    restore_mode: str = "FULL",
):
    """Cold-instantiate a specimen directly from an `AE_CAPSULE_V1` capsule file."""
    from .specimens import SpecimenConfig, build_specimen

    decoded = read_capsule_file(
        path,
        hmac_key=hmac_key,
        expected_parent_gen=expected_parent_gen,
        expected_schema_id=expected_schema_id,
        device=device,
    )
    cfg_dict = decoded.execution.get("specimen_config")
    if not isinstance(cfg_dict, dict):
        raise CapsuleValidationError("Capsule EXECUTION section missing specimen_config")
    cfg = SpecimenConfig(**cfg_dict)
    specimen = build_specimen(cfg)
    if device is not None:
        specimen = specimen.to(device)
    specimen.restore_decoded_capsule(decoded, restore_mode=restore_mode)
    return specimen, decoded


def cold_restore_subprocess_check(
    capsule_path: str | Path,
    *,
    hmac_key: bytes = DEFAULT_DEV_HMAC_KEY,
    expected_parent_gen: Optional[str] = None,
    device: str = "cpu",
    restore_mode: str = "FULL",
) -> Dict[str, Any]:
    """Verify cold restoration in a fresh isolated Python subprocess."""
    pkg_parent = str(Path(__file__).resolve().parent.parent)
    code = (
        "import json, sys; "
        "from ae01.capsule_io import restore_capsule_from_path; "
        "p = sys.argv[1]; key = bytes.fromhex(sys.argv[2]); "
        "pg = None if sys.argv[3] == '__NONE__' else sys.argv[3]; "
        "dev = sys.argv[4]; mode = sys.argv[5]; "
        "spec, dec = restore_capsule_from_path(p, hmac_key=key, expected_parent_gen=pg, device=dev, restore_mode=mode); "
        "st = spec.inspect_state(); "
        "print(json.dumps({'ok': True, 'family': spec.config.family, 'control': spec.config.control, "
        "'payload_sha256': dec.payload_sha256, 'e_norm': st['e_norm'], 'd_norm': st['d_norm']}))"
    )
    env = dict(os.environ)
    prev_pp = env.get("PYTHONPATH", "")
    env["PYTHONPATH"] = f"{pkg_parent}{os.pathsep}{prev_pp}" if prev_pp else pkg_parent
    proc = subprocess.run(
        [
            sys.executable,
            "-c",
            code,
            str(capsule_path),
            hmac_key.hex(),
            "__NONE__" if expected_parent_gen is None else expected_parent_gen,
            device,
            restore_mode,
        ],
        capture_output=True,
        text=True,
        env=env,
        check=False,
    )
    if proc.returncode != 0:
        raise CapsuleValidationError(
            f"Cold subprocess restore failed (rc={proc.returncode}): {proc.stderr.strip()}"
        )
    return json.loads(proc.stdout.strip().splitlines()[-1])
