from fractions import Fraction
from pathlib import Path
import json
import struct

def f32(value: float) -> float:
    return struct.unpack("<f", struct.pack("<f", value))[0]

def bits(value: float) -> str:
    return struct.pack("<f", value).hex()

old = f32(1.0)
requested_input = 9e-8
requested_stored = f32(requested_input)
new = f32(old + requested_stored)
requested_exact = Fraction.from_float(requested_stored)
realized_exact = Fraction.from_float(new) - Fraction.from_float(old)
assert realized_exact > requested_exact

q = f32(1.0)
score_change_exact = Fraction.from_float(q) * realized_exact
requested_bound_exact = abs(Fraction.from_float(q)) * requested_exact
assert score_change_exact > requested_bound_exact

small_request = f32(1e-8)
small_new = f32(old + small_request)
assert small_new == old

result = {
    "check": "BCI-00 scalar f32 storage-rounding counterexample",
    "method": "Python binary32 pack/unpack plus exact Fraction arithmetic over the stored binary32 values",
    "old_f32": old,
    "old_bits_le_hex": bits(old),
    "requested_delta_input_decimal": "9e-8",
    "requested_delta_after_f32_storage": requested_stored,
    "requested_delta_bits_le_hex": bits(requested_stored),
    "new_stored_f32": new,
    "new_bits_le_hex": bits(new),
    "realized_change_exact_fraction": f"{realized_exact.numerator}/{realized_exact.denominator}",
    "realized_change_decimal": float(realized_exact),
    "requested_change_exact_fraction": f"{requested_exact.numerator}/{requested_exact.denominator}",
    "requested_change_decimal": float(requested_exact),
    "realized_exceeds_requested": True,
    "q_f32": q,
    "q_times_realized_change_exact_fraction": f"{score_change_exact.numerator}/{score_change_exact.denominator}",
    "requested_delta_score_bound_exact_fraction": f"{requested_bound_exact.numerator}/{requested_bound_exact.denominator}",
    "score_change_exceeds_requested_bound": True,
    "small_delta_control": {
        "requested_delta_input_decimal": "1e-8",
        "stored_delta_f32": small_request,
        "old_f32": old,
        "new_stored_f32": small_new,
        "realized_change_is_zero": True
    },
    "disposition": "The shipped requested-delta allowance is not generally sound. The receipt must bind a conservative bound on the actual post-store change (new stored value minus prior stored value) for each changed coordinate. This arithmetic control does not establish that any V02 implementation satisfies that contract."
}
out = Path(__file__).with_name("STORED-F32-BOUND-CONTROL-V01.json")
out.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")
print(json.dumps(result, indent=2))
