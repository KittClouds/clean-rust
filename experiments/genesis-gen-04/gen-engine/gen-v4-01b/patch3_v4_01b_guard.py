"""GEN-V4-01B patch 3: subnormal fail-closed guard and minimum-positive-key audit field.

Rationale (V4_01B_EXECUTABLE_BOUND_PROOF_V02.md, section 6): the rounding model `fl(x) = x(1+d)` with
|d| <= 2^-24 is valid for normal-range results. A subnormal stored key would add an absolute rounding error
outside that model, so the competitive scheduler fails closed on any 0 < cs < f32::MIN_POSITIVE.

Usage: python -I patch3_v4_01b_guard.py <tree_root>
"""
import os
import sys


def load(path):
    with open(path, encoding="utf-8", newline="") as f:
        text = f.read()
    crlf = "\r\n" in text
    return text.replace("\r\n", "\n"), crlf


def save(path, text, crlf):
    if crlf:
        text = text.replace("\n", "\r\n")
    with open(path, "w", encoding="utf-8", newline="") as f:
        f.write(text)


def replace_once(text, old, new, label):
    n = text.count(old)
    assert n == 1, f"{label}: anchor count {n} != 1"
    return text.replace(old, new, 1)


def main(root):
    p = os.path.join(root, "src", "direct_runtime.rs")
    t, crlf = load(p)
    t = replace_once(
        t,
        "                if !(cs.is_finite() && cs >= 0.0 && cs <= f32::MAX / 4.0) {\n"
        "                    fallback = Some(\"NonFiniteOrOutOfRangeKey\");\n",
        "                if !(cs.is_finite() && cs >= 0.0 && cs <= f32::MAX / 4.0)\n"
        "                    || (cs > 0.0 && cs < f32::MIN_POSITIVE)\n"
        "                {\n"
        "                    fallback = Some(\"NonFiniteSubnormalOrOutOfRangeKey\");\n",
        "subnormal guard",
    )
    save(p, t, crlf)

    p = os.path.join(root, "src", "competitive.rs")
    t, crlf = load(p)
    t = replace_once(
        t,
        "    pub max_final_over_bound: f64,\n    pub min_slack: Option<f64>,\n}\n",
        "    pub max_final_over_bound: f64,\n    pub min_slack: Option<f64>,\n"
        "    /// Smallest strictly positive stored key observed by the audit (guard coverage evidence).\n"
        "    pub min_positive_key: Option<f32>,\n}\n",
        "audit struct",
    )
    t = replace_once(
        t,
        "        if key > 0.0 {\n            self.max_final_over_key",
        "        if key > 0.0 {\n            self.min_positive_key = Some(self.min_positive_key.map_or(key, |m| m.min(key)));\n"
        "            self.max_final_over_key",
        "audit record",
    )
    save(p, t, crlf)

    p = os.path.join(root, "src", "bin", "v4_01b_verify.rs")
    t, crlf = load(p)
    t = replace_once(
        t,
        "        \"min_slack\": a.min_slack,\n",
        "        \"min_slack\": a.min_slack,\n        \"min_positive_key\": a.min_positive_key,\n",
        "verify audit json",
    )
    save(p, t, crlf)
    print("patched guard", root)


if __name__ == "__main__":
    main(sys.argv[1])
