#!/usr/bin/env python3
"""Bag-of-words-preserving passage permutations (ROB-00A completion item 1).

For each passage, shuffle its whitespace-separated tokens with a deterministic seed. The multiset of
tokens (the bag) is unchanged; word order changes. Queries, world structure and passage ids are unchanged,
so gold labels carry over. Any observation field that changes under this transform depends on word
order (structural). A field that does not change is bag-invariant (acquisition-level).

Outputs: inputs/p2_perm_worlds.json, inputs/s01_perm_worlds.json
"""
import json
import os
import random
import sys

BASE = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SEED = 20261204


def permute_text(text, rng):
    toks = text.split(" ")
    shuffled = toks[:]
    rng.shuffle(shuffled)
    return " ".join(shuffled)


def make(src, dst):
    doc = json.load(open(src, encoding="utf-8"))
    for wi, w in enumerate(doc["worlds"]):
        for pi, p in enumerate(w["passages"]):
            rng = random.Random(f"{SEED}-{wi}-{pi}")
            p["text"] = permute_text(p["text"], rng)
    json.dump(doc, open(dst, "w", encoding="utf-8"), ensure_ascii=False)


if __name__ == "__main__":
    make(os.path.join(BASE, "inputs", "p2_worlds.json"), os.path.join(BASE, "inputs", "p2_perm_worlds.json"))
    make(os.path.join(BASE, "inputs", "s01_worlds.json"), os.path.join(BASE, "inputs", "s01_perm_worlds.json"))
    print("ok")
