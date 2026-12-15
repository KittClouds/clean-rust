#!/usr/bin/env python3
"""Differential comparison of kernel and reference outputs, with metamorphic checks.

Usage: python -I scripts/compare.py <rust-output> <reference-output> <receipt-json>
Exit 0 only if the outputs are byte-identical and no metamorphic pair is violated.
"""
import hashlib
import json
import sys

PAIR_PREFIXES = ('mdn', 'mdm', 'mdq')


def sha256_bytes(data):
    return hashlib.sha256(data).hexdigest()


def parse_rows(lines):
    rows = {}
    counts = {'RESULT': 0, 'ERROR': 0, 'OP_ERROR': 0}
    for line in lines:
        parts = line.split('\t')
        tag = parts[2]
        counts[tag] = counts.get(tag, 0) + 1
        if tag == 'RESULT':
            rows[(parts[0], parts[1])] = ('RESULT', parts[3])
        elif tag == 'ERROR':
            rows[(parts[0], parts[1])] = ('ERROR', parts[3])
    return rows, counts


def metamorphic(rows):
    checked = 0
    violations = []
    for (fid, qid) in sorted(rows):
        prefix = qid[:-1]
        if qid[-1:] != '1' or prefix not in PAIR_PREFIXES:
            continue
        other = (fid, prefix + '2')
        checked += 1
        left = rows.get((fid, qid))
        right = rows.get(other)
        if left is None or right is None or left[0] != 'RESULT' or right[0] != 'RESULT' or left[1] != right[1]:
            violations.append('%s/%s' % (fid, qid))
    return checked, violations


def main(argv):
    if len(argv) != 4:
        sys.stderr.write('usage: compare.py <rust-output> <reference-output> <receipt-json>\n')
        return 2
    with open(argv[1], 'rb') as fh:
        rust_bytes = fh.read()
    with open(argv[2], 'rb') as fh:
        ref_bytes = fh.read()
    rust_lines = rust_bytes.decode('utf-8').split('\n')
    ref_lines = ref_bytes.decode('utf-8').split('\n')
    if rust_lines and rust_lines[-1] == '':
        rust_lines.pop()
    if ref_lines and ref_lines[-1] == '':
        ref_lines.pop()

    mismatches = []
    for i in range(max(len(rust_lines), len(ref_lines))):
        a = rust_lines[i] if i < len(rust_lines) else None
        b = ref_lines[i] if i < len(ref_lines) else None
        if a != b:
            mismatches.append({'index': i + 1, 'rust': a, 'reference': b})

    rust_rows, rust_counts = parse_rows(rust_lines)
    ref_rows, ref_counts = parse_rows(ref_lines)
    rust_checked, rust_violations = metamorphic(rust_rows)
    ref_checked, ref_violations = metamorphic(ref_rows)

    identical = bytes(rust_bytes) == bytes(ref_bytes)
    passed = identical and not mismatches and not rust_violations and not ref_violations
    receipt = {
        'campaign': 'grimoire-gr00-sisa-kernel-v01',
        'population': 'development (not sealed, not terminal)',
        'rust_output_sha256': sha256_bytes(rust_bytes),
        'reference_output_sha256': sha256_bytes(ref_bytes),
        'rust_line_count': len(rust_lines),
        'reference_line_count': len(ref_lines),
        'byte_identical': identical,
        'line_mismatches': len(mismatches),
        'first_mismatches': mismatches[:20],
        'record_counts_rust': rust_counts,
        'record_counts_reference': ref_counts,
        'metamorphic_pairs_checked_rust': rust_checked,
        'metamorphic_violations_rust': rust_violations,
        'metamorphic_pairs_checked_reference': ref_checked,
        'metamorphic_violations_reference': ref_violations,
        'gate_result': 'PASS' if passed else 'FAIL',
    }
    with open(argv[3], 'w', encoding='utf-8', newline='\n') as fh:
        json.dump(receipt, fh, indent=2)
        fh.write('\n')
    print('gate_result=' + receipt['gate_result'])
    print('byte_identical=%s line_mismatches=%d' % (identical, len(mismatches)))
    print('metamorphic rust checked=%d violations=%d; reference checked=%d violations=%d' % (
        rust_checked, len(rust_violations), ref_checked, len(ref_violations)))
    return 0 if passed else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv))
