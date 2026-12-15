"""Synthetic four-candidate donor join guard, source-only candidate."""
from __future__ import annotations

import instrument as ins


def replace_candidates(recipient, donor, basis, indices, donor_keys, recipient_keys):
    if recipient.shape != donor.shape or recipient.ndim != 3 or recipient.shape[1:] != (4, 128):
        raise ValueError("requires matched [batch, four candidates, 128] tensors")
    if recipient.shape[0] != 1 or len(donor_keys) != 4 or len(recipient_keys) != 4:
        raise ValueError("synthetic fixture requires exactly four ordered keys")
    if len(set(donor_keys)) != 4 or len(set(recipient_keys)) != 4:
        raise ValueError("duplicate candidate identity")
    contexts = {(k.history, k.neighborhood, k.view) for k in recipient_keys}
    if len(contexts) != 1 or len({k.candidate for k in recipient_keys}) != 4:
        raise ValueError("inconsistent recipient context or candidate identity")
    for donor_key, recipient_key in zip(donor_keys, recipient_keys, strict=True):
        ins.require_matched(donor_key, recipient_key)
    return ins.replace(recipient, donor, basis, indices, donor_keys[0], recipient_keys[0])


