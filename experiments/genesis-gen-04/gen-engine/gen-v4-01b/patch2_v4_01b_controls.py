"""GEN-V4-01B patch 2 (verification controls only), applied to the isolated tree after patch_v4_01b.py.

Adds an adversarial-envelope control hook: a verification-only multiplier override used to prove that
the bound audit and the scalar parity gate detect a deliberately invalid envelope. Default behaviour is
unchanged (k_override = None uses the proven multiplier).

Usage: python -I patch2_v4_01b_controls.py <tree_root>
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
        "    pub audit_on: bool,\n}\n",
        "    pub audit_on: bool,\n"
        "    /// Verification-only adversarial control: replaces the proven multiplier when set.\n"
        "    pub k_override: Option<f64>,\n"
        "}\n",
        "scratch field",
    )
    t = replace_once(
        t,
        "            audit_on: false,\n        }\n",
        "            audit_on: false,\n            k_override: None,\n        }\n",
        "scratch init",
    )
    t = replace_once(
        t,
        "        let mult = self.competitive_multiplier();\n        match scratch.competitive_k {\n",
        "        let mult = match scratch.k_override {\n"
        "            Some(k) => Ok(k),\n"
        "            None => self.competitive_multiplier(),\n"
        "        };\n"
        "        match scratch.competitive_k {\n",
        "dispatch multiplier",
    )
    save(p, t, crlf)

    p = os.path.join(root, "src", "pipeline.rs")
    t, crlf = load(p)
    t = replace_once(
        t,
        "    pub fn set_bound_audit(&mut self, on: bool) {\n",
        "    /// GEN-V4-01B verification control: replace the proven envelope multiplier (adversarial tests only).\n"
        "    pub fn set_k_override_control(&mut self, k: Option<f64>) {\n"
        "        self.scratch.k_override = k;\n"
        "    }\n\n"
        "    pub fn set_bound_audit(&mut self, on: bool) {\n",
        "pipeline setter",
    )
    save(p, t, crlf)
    print("patched controls", root)


if __name__ == "__main__":
    main(sys.argv[1])
