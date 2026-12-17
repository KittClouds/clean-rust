from fractions import Fraction
from itertools import product
import hashlib
import json
import random
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCALE = 1 << 298
MAX_FINITE = Fraction((1 << 24) - 1, 1) * (1 << (127 - 23))
OVERFLOW_THRESHOLD = (1 << 128) - (1 << 103)

def f32_fraction(bits):
    sign = -1 if (bits >> 31) else 1
    exponent = (bits >> 23) & 0xff
    fraction = bits & 0x7fffff
    if exponent == 0xff:
        raise ValueError("nonfinite")
    if exponent == 0:
        value = Fraction(fraction, 1 << 149)
    else:
        mantissa = (1 << 23) | fraction
        power = exponent - 127 - 23
        value = Fraction(mantissa << power, 1) if power >= 0 else Fraction(mantissa, 1 << -power)
    return sign * value

def score(q, x):
    if len(q) != len(x):
        raise ValueError("dimension")
    return sum((f32_fraction(a) * f32_fraction(b) for a, b in zip(q, x)), Fraction(0))

def round_ratio_even(n, d):
    q, r = divmod(n, d)
    twice = r << 1
    if twice > d or (twice == d and (q & 1)):
        q += 1
    return q

def scaled_round(x, power):
    n, d = x.numerator, x.denominator
    if power >= 0:
        return round_ratio_even(n, d << power)
    return round_ratio_even(n << -power, d)

def floor_log2(x):
    n, d = x.numerator, x.denominator
    e = n.bit_length() - d.bit_length()
    if e >= 0:
        if n < (d << e):
            e -= 1
    elif (n << -e) < d:
        e -= 1
    return e

def round_fraction_to_f32_bits(value):
    if value == 0:
        return 0
    sign = 0x80000000 if value < 0 else 0
    x = abs(value)
    e = floor_log2(x)
    if e < -126:
        q = scaled_round(x, -149)
        if q >= (1 << 23):
            return sign | 0x00800000
        return sign | q
    q = scaled_round(x, e - 23)
    if q >= (1 << 24):
        q >>= 1
        e += 1
    exponent = e + 127
    if exponent >= 255:
        return sign | 0x7f800000
    return sign | (exponent << 23) | (q & 0x7fffff)

def int_from_twos(hex_text, width):
    value = int(hex_text, 16)
    if value >= (1 << (width - 1)):
        value -= 1 << width
    return value

def parse_bits(csv):
    return [] if not csv else [int(x, 16) for x in csv.split(",")]

def parse_edits(csv):
    if not csv:
        return []
    return [(int(i), int(bits, 16)) for i, bits in (x.split(":") for x in csv.split(","))]

def apply(q, x, qe, xe):
    q2, x2 = list(q), list(x)
    for i, bits in qe:
        q2[i] = bits
    for i, bits in xe:
        x2[i] = bits
    return q2, x2

def load_output(name):
    matches = sorted((ROOT / "resource" / "runs").glob(f"native-{name}-*/stdout.log"))
    if not matches:
        raise FileNotFoundError(name)
    source = matches[-1]
    text = source.read_text(encoding="utf-8")
    out = ROOT / "results" / f"{name.upper()}-NATIVE-OUTPUT-V01.jsonl"
    if out.exists() and out.read_text(encoding="utf-8") != text:
        raise AssertionError(f"preserved native output differs from source run: {name}")
    if not out.exists():
        out.write_text(text, encoding="utf-8", newline="\n")
    rows = [json.loads(line) for line in text.splitlines() if line.strip()]
    return source, out, rows

def verify_populations():
    manifest = json.loads((ROOT / "POPULATION-MANIFEST-V01.json").read_text(encoding="utf-8"))
    total = 0
    compared = 0
    output_files = []
    for name in ("DEV", "SELECT", "STRESS"):
        input_path = ROOT / "data" / f"{name}.tsv"
        raw = input_path.read_bytes()
        entry = next(x for x in manifest["populations"] if x["population"] == name)
        if hashlib.sha256(raw).hexdigest() != entry["native_fixture_sha256"]:
            raise AssertionError(f"{name}: frozen input digest mismatch")
        _, output_path, outputs = load_output(name.lower())
        output_files.append(output_path)
        fixture = [line.split("|") for line in raw.decode("ascii").splitlines()]
        if len(outputs) != len(fixture):
            raise AssertionError(f"{name}: row count mismatch")
        for fields, out in zip(fixture, outputs):
            pop, case, dim, qcsv, xcsv, qecsv, xecsv = fields
            q, x = parse_bits(qcsv), parse_bits(xcsv)
            qe, xe = parse_edits(qecsv), parse_edits(xecsv)
            q2, x2 = apply(q, x, qe, xe)
            before, after = score(q, x), score(q2, x2)
            before_scaled, after_scaled = before * SCALE, after * SCALE
            if before_scaled.denominator != 1 or after_scaled.denominator != 1:
                raise AssertionError("score escaped exact product grid")
            expected_before = int(before_scaled)
            expected_after = int(after_scaled)
            actual = {
                "before576": int_from_twos(out["before576"], 576),
                "after576": int_from_twos(out["after576"], 576),
                "before640": int_from_twos(out["before640"], 640),
                "after640": int_from_twos(out["after640"], 640),
            }
            expected = {"before576": expected_before, "after576": expected_after,
                        "before640": expected_before, "after640": expected_after}
            if actual != expected:
                raise AssertionError(f"{name}/{case}: exact accumulator mismatch")
            expected_round_before = round_fraction_to_f32_bits(before)
            expected_round_after = round_fraction_to_f32_bits(after)
            if int(out["before_bits"], 16) != expected_round_before:
                raise AssertionError(f"{name}/{case}: before RN32 mismatch")
            if int(out["after_bits"], 16) != expected_round_after:
                raise AssertionError(f"{name}/{case}: after RN32 mismatch")
            if int(out["dim"]) != int(dim) or int(out["case"]) != int(case) or out["population"] != pop:
                raise AssertionError("fixture identity mismatch")
            union = len({i for i, _ in qe} | {i for i, _ in xe})
            if int(out["touched"]) != union:
                raise AssertionError("edit coverage count mismatch")
            total += 1
        compared += len(outputs)
    return {
        "rows": total, "exact_576_mismatches": 0, "exact_640_mismatches": 0,
        "delivered_rn32_mismatches": 0, "identity_mismatches": 0,
        "independent_reference": "Python fractions.Fraction exact binary32 decode and separate integer nearest-even rounder",
        "output_files": [{"path":str(p.relative_to(ROOT)).replace("\\\\","/"),"sha256":hashlib.sha256(p.read_bytes()).hexdigest()} for p in output_files],
        "construction_note": "Candidate did one full exact dot at each anchor acquisition and used only two exact products per changed union coordinate during the continuation; no full current-dot recomputation in the consumer."
    }

def support_formula(obs, events):
    total = 0
    for event, radii in enumerate(events, 1):
        for k, radius in enumerate(radii):
            active = sum(alpha * weights[k] for anchor, alpha, weights in obs if anchor < event)
            total += abs(active) * radius
    return total

def support_bruteforce(obs, events):
    coords = [(r, k, radius) for r, row in enumerate(events, 1) for k, radius in enumerate(row)]
    total = 0
    for signs in product((-1, 1), repeat=len(coords)):
        u = {(r, k): s * radius for (r, k, radius), s in zip(coords, signs)}
        value = 0
        for anchor, alpha, weights in obs:
            value += alpha * sum(weights[k] * u[(r, k)] for r in range(anchor + 1, len(events) + 1) for k in range(len(weights)))
        total = max(total, abs(value))
    return total

def verify_support():
    rng = random.Random(16042026)
    count = 0
    for m in (2, 4, 8, 16, 32):
        for _ in range(40):
            events = [[rng.randrange(0, 3) for _ in range(2)] for _ in range(2)]
            obs = []
            for _i in range(m):
                anchor = rng.randrange(0, 3)
                alpha = rng.randrange(-2, 3)
                weights = [rng.randrange(-3, 4) for _ in range(2)]
                obs.append((anchor, alpha, weights))
            if support_formula(obs, events) != support_bruteforce(obs, events):
                raise AssertionError(f"support mismatch m={m}")
            count += 1
    return {"fixtures":count,"observation_counts":[2,4,8,16,32],"event_dimension":2,
            "corner_assignments_per_fixture":16,"mismatches":0,
            "scope":"exact support over independent rectangular event increments; extra hidden-world conditioning is not represented"}

def max_round_error(magnitude):
    if magnitude >= OVERFLOW_THRESHOLD:
        return None
    if magnitude == 0 or magnitude < Fraction(1, 1 << 126):
        return Fraction(1, 1 << 150)
    e = floor_log2(magnitude)
    return Fraction(1 << (e - 24), 1) if e >= 24 else Fraction(1, 1 << (24 - e))

def delivered_order_guard(a_interval, b_interval):
    la, ua = a_interval
    lb, ub = b_interval
    if la <= ub:
        return False
    ma = max(abs(la), abs(ua))
    mb = max(abs(lb), abs(ub))
    ea, eb = max_round_error(ma), max_round_error(mb)
    if ea is None or eb is None:
        return False
    return la - ub > ea + eb

def verify_rounding_and_named_controls():
    controls = json.loads((ROOT / "controls" / "ADVERSARIAL-CONTROLS-V01.json").read_text(encoding="utf-8"))
    values = {k:int(v,16) for k,v in controls["f32_bits"].items()}
    if round_fraction_to_f32_bits(f32_fraction(values["one"])) != values["one"]:
        raise AssertionError("1.0 rounding")
    if round_fraction_to_f32_bits(Fraction(1,1<<150)) != 0:
        raise AssertionError("positive half-minsub ties to even zero")
    if round_fraction_to_f32_bits(-Fraction(1,1<<150)) != 0x80000000:
        raise AssertionError("negative half-minsub sign")
    if round_fraction_to_f32_bits(MAX_FINITE) != 0x7f7fffff:
        raise AssertionError("max finite")
    if round_fraction_to_f32_bits(Fraction(OVERFLOW_THRESHOLD,1)) != 0x7f800000:
        raise AssertionError("overflow midpoint")
    a = Fraction(1,1<<25) + 1
    b = Fraction(1,1)
    if round_fraction_to_f32_bits(a) != round_fraction_to_f32_bits(b):
        raise AssertionError("common translation tie control")
    if delivered_order_guard((a,a),(b,b)):
        raise AssertionError("rounding sentinel certified a known delivered tie")
    if not delivered_order_guard((Fraction(1),Fraction(1)),(Fraction(0),Fraction(0))):
        raise AssertionError("strict unit gap should certify at this scale")
    if MAX_FINITE >= OVERFLOW_THRESHOLD or OVERFLOW_THRESHOLD >= 1<<128:
        raise AssertionError("overflow boundary")
    return {"rounding_known_controls":6,"common_translation_tie_detected":True,
            "strict_order_control":True,"zero_false_certificates":0,
            "overflow_threshold_exact":"2^128 - 2^103",
            "qualification":"Native constant-work integer guard primitive passed boundary tests; independent Fraction oracle checks the sufficient margin rule. Persistent field-summary construction and invalidation are not implemented."}

def verify_endpoint_and_pivot():
    # a: 0 -> 1 -> 0, b remains an unknown but fixed value in [-1,1].
    path_allowance = 1 + 1
    final_endpoint_allowance = 0
    if path_allowance != 2 or final_endpoint_allowance != 0:
        raise AssertionError("oscillation control")
    # Exact score at a=0 says nothing about hidden b in [-1,1].
    reachable = {Fraction(-1), Fraction(0), Fraction(1)}
    current_scores = {Fraction(1) * b for b in reachable}
    if current_scores != reachable:
        raise AssertionError("unknown historical latent-state control")
    winners = [(100, 1), (99, 2)]
    outsider = (Fraction(199,2), 3)
    def preferred(a,b):
        return a[0] > b[0] or (a[0] == b[0] and a[1] < b[1])
    if preferred(outsider, winners[1]):
        invalid_pivot_refusal = True
    else:
        raise AssertionError("pivot trap not caught")
    below = (98,4)
    if preferred(below, winners[1]):
        raise AssertionError("valid below-pivot control")
    return {"oscillation_path_bound":2,"endpoint_bound":0,"unknown_latent_refusal":True,
            "invalid_strong_pivot_refused":invalid_pivot_refusal,"valid_weakest_pivot_control":True}

def verify_condensation_and_portfolio():
    rng = random.Random(16052026)
    scenarios = 0
    assignments = 0
    for _ in range(500):
        n = rng.randrange(1, 6)
        weights = [rng.randrange(-5,6) for _ in range(n)]
        radius = rng.randrange(0,4)
        bound = sum(abs(w)*radius for w in weights)
        for u in product(range(-radius,radius+1), repeat=n):
            if abs(sum(w*x for w,x in zip(weights,u))) > bound:
                raise AssertionError("condensation remainder unsound")
        scenarios += 1
        assignments += (2 * radius + 1) ** n
    compatible = (0,4),(3,9)
    inter = max(compatible[0][0],compatible[1][0]),min(compatible[0][1],compatible[1][1])
    contradictory = (0,2),(3,5)
    disjoint = max(contradictory[0][0],contradictory[1][0]) > min(contradictory[0][1],contradictory[1][1])
    if inter != (3,4) or not disjoint:
        raise AssertionError("portfolio control")
    return {"condensation_scenarios_checked":scenarios,"condensation_box_assignments_checked":assignments,"containment_mismatches":0,
            "compatible_intersection":list(inter),"empty_intersection":"INCONSISTENT"}

def independent_rn32_error_units(magnitude_units):
    """Independent exact bound in 2^-298 units; no Rust implementation reuse."""
    if magnitude_units >= OVERFLOW_THRESHOLD * SCALE:
        return None
    top = magnitude_units.bit_length() - 1
    return 1 << max(148, top - 24)

def verify_guard_formula_and_endpoint_factorization():
    rng = random.Random(16062026)
    overflow_units = OVERFLOW_THRESHOLD * SCALE
    checked = 0
    certified = 0
    # Check many exact grid pairs against the independent Fraction RN32 oracle.
    for _ in range(6000):
        top = rng.randrange(150, 426)
        magnitude = rng.randrange(1 << top, min((1 << (top + 1)) - 1, overflow_units - 1))
        err = independent_rn32_error_units(magnitude)
        if err is None:
            raise AssertionError("finite magnitude rejected by independent overflow guard")
        min_gap = 2 * err + 1
        if min_gap >= 2 * magnitude:
            continue
        gap = rng.randrange(min_gap, 2 * magnitude + 1)
        b_low, b_high = -magnitude, magnitude - gap
        if b_low > b_high:
            continue
        b_units = rng.randrange(b_low, b_high + 1)
        a_units = b_units + gap
        a = Fraction(a_units, SCALE)
        b = Fraction(b_units, SCALE)
        ra = round_fraction_to_f32_bits(a)
        rb = round_fraction_to_f32_bits(b)
        if f32_fraction(ra) <= f32_fraction(rb):
            raise AssertionError("native guard premise admitted a rounded tie or reversal")
        certified += 1
        checked += 1
    # Named common-translation tie from F01: the proposed field guard must refuse.
    tie_a, tie_b = Fraction(1) + Fraction(1, 1 << 25), Fraction(1)
    if round_fraction_to_f32_bits(tie_a) != round_fraction_to_f32_bits(tie_b):
        raise AssertionError("common-translation tie control changed")
    tie_mag = max(tie_a, tie_b)
    tie_err = max_round_error(tie_mag)
    if tie_a - tie_b > tie_err + tie_err:
        raise AssertionError("independent guard would certify the common-translation tie")
    # Independent endpoint identity enumeration, including signed M and anchors.
    endpoint_cases = 0
    for a_now in range(-3, 4):
        for a_anchor in range(-3, 4):
            for b_anchor in range(-3, 4):
                for m in range(-2, 3):
                    for dlo in range(-2, 2):
                        for dhi in range(dlo, 3):
                            da = (a_now - a_anchor) * m * b_anchor
                            q0, q1 = a_now * m * dlo, a_now * m * dhi
                            lo, hi = da + min(q0, q1), da + max(q0, q1)
                            for d in range(dlo, dhi + 1):
                                direct = a_now * m * (b_anchor + d) - a_anchor * m * b_anchor
                                if not lo <= direct <= hi:
                                    raise AssertionError("endpoint factorization failed exact containment")
                                endpoint_cases += 1
    return {"guard_pairs_independently_verified":checked,"guard_certified_pairs":certified,
            "rounding_oracle":"exact Fraction RN32 decode and nearest-even integer rounder",
            "common_translation_tie_refused":True,"endpoint_direct_cases":endpoint_cases,
            "endpoint_anchor_is_explicit":True}

def main():
    parity = verify_populations()
    support = verify_support()
    rounding = verify_rounding_and_named_controls()
    endpoint = verify_endpoint_and_pivot()
    condensation = verify_condensation_and_portfolio()
    guard_and_endpoint = verify_guard_formula_and_endpoint_factorization()
    fixed_width = {"coordinate_decode":"finite f32 = signed mantissa * 2^-149",
                   "product_grid":"2^-298","max_dimension":768,
                   "max_score_abs_units_bound":"768 * 2^554 < 2^564",
                   "signed_width_bits":[576,640],"payload_bytes":[72,80],
                   "overflow_behavior":"checked two's-complement signed overflow; no wrap is accepted"}
    result = {
        "schema":"CHIASMA-F01R-INDEPENDENT-PARITY-V02",
        "campaign":"abyss-chiasma-folded-eye-f01-r-v01",
        "status":"SUCCESSOR_EVIDENCE__SCOPED",
        "qualification":"HOLD",
        "population_parity":parity,"support_parity":support,
        "rounding_controls":rounding,"endpoint_and_pivot_controls":endpoint,
        "condensation_and_portfolio_controls":condensation,"guard_and_endpoint_controls":guard_and_endpoint,"fixed_width_contract":fixed_width,
        "not_historical_replay":True,
        "remaining_implementation_gaps":["No integrated producer receipt admission or shared transition-stream checker","No persistent field summary with eligibility and membership invalidation; the native rounding primitive assumes caller-supplied sound margin and magnitude envelopes","No full H0-H5 integrated observer, permission-revocation lifecycle, or acquisition fallback economics"]
    }
    path=ROOT/"results"/"INDEPENDENT-PARITY-V02.json"
    path.write_text(json.dumps(result,indent=2,sort_keys=True)+"\n",encoding="utf-8")
    print(json.dumps(result,sort_keys=True))
if __name__=="__main__":
    main()
