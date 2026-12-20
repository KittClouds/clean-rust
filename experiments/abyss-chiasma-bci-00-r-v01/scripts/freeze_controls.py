from __future__ import annotations

import hashlib
import json
import random
import struct
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "data" / "frozen-fixtures-v01.tsv"
MANIFEST = ROOT / "data" / "FIXTURE-MANIFEST-V01.json"
SEED = 20261214

def f32(value: float) -> float:
    return struct.unpack("<f", struct.pack("<f", value))[0]

def bits(value: float) -> int:
    return struct.unpack("<I", struct.pack("<f", value))[0]

def f32_hex(values: list[int]) -> str:
    return ",".join(f"{value:08x}" for value in values)

def pack_case(name: str, old: list[int], new: list[int], query: list[int], requested: list[int] | None) -> str:
    assert len(old) == len(new) == len(query)
    req = "-" if requested is None else f32_hex(requested)
    return "\t".join([
        name, "42" * 32, "41", "42", "0",
        f32_hex(old), f32_hex(new), f32_hex(query), req
    ])

one = bits(1.0)
qone = bits(1.0)
req_up = bits(f32(9e-8))
req_tiny = bits(f32(1e-8))
req_down = bits(f32(-9e-8))
new_up = bits(f32(f32(1.0) + f32(9e-8)))
new_tiny = bits(f32(f32(1.0) + f32(1e-8)))
new_down = bits(f32(f32(1.0) + f32(-9e-8)))
assert one == 0x3F800000 and new_up == 0x3F800001 and new_tiny == one
cases = [
    pack_case("round-up-underbound", [one], [new_up], [qone], [req_up]),
    pack_case("round-to-zero", [one], [new_tiny], [qone], [req_tiny]),
    pack_case("negative-rounding", [one], [new_down], [qone], [req_down]),
    pack_case("canceling-score", [one, bits(-1.0)], [new_up, bits(f32(-1.0) + f32(-9e-8))],
              [qone, qone], [req_up, req_down]),
    pack_case("minimum-subnormal", [0], [1], [qone], None),
    pack_case("finite-extremes", [bits(f32(3.4028234663852886e38))],
              [bits(f32(-3.4028234663852886e38))],
              [bits(f32(3.4028234663852886e38))], None),
    pack_case("zero-query", [bits(2.0)], [bits(f32(2.0) + f32(1e-6))], [0], None),
]

rng = random.Random(SEED)
def random_finite_bits() -> int:
    value = rng.getrandbits(32)
    if ((value >> 23) & 0xFF) == 0xFF:
        value = (value & 0x807FFFFF) | (0xFE << 23)
    return value

for i in range(4096):
    dimensions = 1 + rng.randrange(8)
    old = [random_finite_bits() for _ in range(dimensions)]
    new = [random_finite_bits() for _ in range(dimensions)]
    query = [random_finite_bits() for _ in range(dimensions)]
    cases.append(pack_case(f"dyadic-sweep-{i:04d}", old, new, query, None))

payload = ("# BCI-00-R frozen synthetic controls; source-bound change examples; TSV fields are documented in README.\n"
           + "\n".join(cases) + "\n").encode("utf-8")
OUT.write_bytes(payload)
manifest = {
    "schema": "CHIASMA-BCI00R-FIXTURE-MANIFEST-V01",
    "campaign": "abyss-chiasma-bci-00-r-v01",
    "seed": SEED,
    "fixed_controls": 7,
    "deterministic_dyadic_sweep_cases": 4096,
    "total_cases": len(cases),
    "file": OUT.name,
    "bytes": len(payload),
    "sha256": hashlib.sha256(payload).hexdigest(),
    "selection_timing": "Frozen before Rust candidate implementation."
}
MANIFEST.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
print(json.dumps(manifest, indent=2))
