"""Builds the map of twins from a finished hunt. Usage: python -I -B page.py BOXED.json RUN_DIR OUT.html"""
import json, re, sys
from collections import Counter, defaultdict
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parent))
import report as R

# What the groups are, in plain words; by the name of a member, with its folder where the name alone is not enough.
NAMES = {
    "ac_cbit": "One lamp of 64 for each pair of numbers", "ar_sm64": "The next random number (SplitMix)", "act_pop64": "How many bits are set?", "ab_iabs64": "Away with the minus sign",
    "act_law:mix64": "Stir a number well", "act_law:abs32": "Away with the minus sign, 32 bits", "anamnesis_kodi:mix": "Stir a word into a running mark", "ar1_mix64": "Stir a word in, the other recipe",
    "ae_rng_next": "The next random number (xorshift star)", "ferryman:lowest": "Where is the lowest set bit?", "cs_pop32": "How many of 32 bits are set?", "angelia:mix64": "Step forward, then stir",
    "bnd_abs_i32_exact": "Away with the minus sign, even at the very bottom", "cytocap-a001:eval_base4": "Four small rules for three bits", "cytocap-a001:exec_nemesis": "Runs a tiny program of six bits",
    "cap_rand_sign": "Toss a coin: plus or minus", "noe_fnv64_u64": "Stir a word in the FNV way", "noe_rng_range": "A random number below a limit", "apate:weight": "How many of 16 bits are set?",
    "cg_clamp_i": "Keep a number between two others", "cytocap-a001:branch_at": "Which way at the fork?", "act_round_rshift_sym": "Halve many times and round fairly", "act_law:popcount4": "How many of 8 bits are set?",
    "catbox:chain_mix": "The stir that seals receipts", "redteam_next": "The next random number (plain xorshift)", "mh2_eval_prog": "Runs a small program and counts the work", "bao_rotr32": "Turn 32 bits round to the right",
    "cw_get": "Read one of sixteen small knobs", "yggdrasil:bit_len": "How long is a number, in bits?", "mimesis:low_bits": "A row of n ones", "catbox:snapshot_bytes": "How large will the file be?",
    "cbwa-v2:sat_add_u64": "Add, but stop at the top", "symphonia:gcd": "The greatest common divisor", "pantheon:rotl64": "Turn 64 bits round to the left", "fg1_clamp_i64": "Keep a large number between two others",
    "graph-render-v2:align64": "Round up to the next 64", "ilog2_u32": "How long is a 32-bit number?", "ar1_isqrt_u64": "The whole part of a square root", "bionic-audio:align_up": "Round up to the next step",
    "fg1_isign": "Below, at or above zero?", "catbox:odd": "An odd number of bits?", "ascii_lower": "Make a letter small", "chrysalis-code:is_ascii_upper": "Is it a capital letter?", "credit_law:pop": "Count the bits of a signed number",
    "rotl8": "Turn 8 bits round to the left", "cytocap-a001:eval_prog": "Runs a small program", "pins6_to_anf": "Which switches must be on together? (Möbius)", "docalc_law:mix": "A quick stir: turn and multiply",
    "ml_set_knob": "Set one of sixteen small knobs", "ferryman:bit": "Light lamp number i", "upd_max_lerr": "Remember the largest error so far", "vt_pop16": "Count the lower 16 bits of a wider number",
    "rshift_sym_i32": "Halve many times and round fairly, 32 bits", "holotsugi-dyadic:mirror": "Look at the first w bits in a mirror", "active_sat_mul": "Multiply, but stop at the top", "ms_rand_sym": "A random step to either side",
    "ms_code_bits": "What does it cost to write this number down?", "checked_mul_u64": "Multiply, and say if it did not fit", "ph2_pop8": "Count the lower 8 bits of a wider number", "morph_udiv": "Divide without a division", "pow_mod_u64": "Raise to a power, keep the remainder", "ab_gcd": "The greatest common divisor, signs ignored",
    "ar1_gf257_red_i64": "The remainder by 257, signs allowed", "ar1_gf257_mul": "Multiply in the world of 257", "ar1_gf257_pow": "Powers in the world of 257", "bnd_gf512_mul": "Multiply in the field of 512",
    "bnd_gf512_trace": "The trace in the field of 512", "bm_clamp_stage": "Four stages of growing up, no more", "law_r_eff": "Join two masks", "cg_mod7_u8": "The remainder by 7", "cg_ht4_word": "Grow one byte into four rows of the healing sheet",
    "bch64_syndrome": "What is wrong with these 64 bits? (BCH code)", "frg_pow2_neg_q16": "Fade away by halves", "gw_ctz32": "Where is the lowest of 32 bits?", "sf_novel_code": "A table of eight rules never seen in training",
    "sf3_walsh_structured": "Is there a pattern in these errors?", "holotsugi-qst:word": "Four rows of the healing sheet from one byte", "kintsugi:rand": "A random number below n", "add_mod61": "Add in the world of 2^61 - 1",
    "graptor_ascii_word": "Does it belong to a word? (with the hyphen)", "nemesis:walsh16": "One of sixteen Walsh waves", "bm_witness_hash": "A witness mark that is never zero", "finite_f32_bits": "Is this a real number, or infinite?",
    "highest_bit_u64": "Where is the highest set bit?", "chance": "Happens so many times in a hundred", "walshveil:parity": "An odd number among 32 bits?", "t0_aff": "Read the topmost byte", "ph2_eval_slab": "A machine of rules, seven knobs", "canonical": "Is it the smallest among its turns?",
    "seekertype:is_word_byte": "Does it belong to a word? (with all other alphabets)", "sc_mix64": "Stir a word into the mark in place", "syve-resolve:fp_mix": "Stir a word into the mark in place",
}
# What I found when I read the almost-twins. Only those that the hunt still reports are shown.
STORIES = [
    ("arithmetica-a001/src", "ar1_isqrt_u64", "developmental-memory-observatory-v01/src", "isqrt_u64", "A square root with one hole", "Alike everywhere, except for the very largest 64-bit number: there the second one adds 1, falls over the edge and answers 0. This is a real fault, but a sleeping one: I found nothing that calls it.", "fault"),
    ("seekertype/core", "is_word_byte", "seekertype/library", "is_word_byte", "What belongs to a word?", "In SeekerType the editor keeps “seed_mix” together as one word; the search in the library takes it apart at the underscore, in the question as well as in the text. Each is right for its own job, but one name for two rules is a trap for whoever copies it.", "care"),
    ("aeon-c1/src", "ae_rng_next", "morphogenesis-a001/src", "morph_rng_next", "Dice that can fall asleep", "Started at 0, the first one answers 0 for ever. Morphogenesis has a guard against that. Whoever uses the first one must never start it at 0.", "care"),
    ("orraea-eyes/chiasma_core", "next_gate_u32", "reality-sigma/src", "sigma_rng_next", "Dice that can fall asleep, 32 bits", "The same story once more: started at 0 the first one stays there, the second one wakes itself up.", "care"),
    ("bolmo_zf/src", "blm_bit_length_u64", "orraea-eyes/horizon_ocellus/src", "ceil_log2_u64", "Off by one, on purpose", "How long is a number, and how many doublings reach it? The same answer, except exactly at 1, 2, 4, 8, 16 … Easy to mix up.", "care"),
    ("pantheon/attempts/zeta-a001/zeta_tile/src", "divmod_u64", "symphonia/src", "soft_divmod", "Divide by nothing", "Two ways to divide without a division. They only disagree about dividing by 0: one leaves remainder 0, the other hands the number back.", "care"),
    ("foundry-syntax/src", "is_ident_char", "looking-glass-db/src", "graptor_ascii_word", "The hyphen", "Both say what may stand in a name. For one of them the hyphen may, for the other not.", "meant"),
    ("cap-hildi-ex-nihilo-a001/src", "ex_coherence_gate_b", "cap-polygenesis-a001/src", "poly_coherence_gate_b", "A gate opened a little wider", "The younger tile asks for a little less proof: 15 instead of 16, 11 cases instead of 12. That was meant.", "meant"),
    ("boundary/src", "bnd_nucleus_reached_exact", "boundary/src", "bnd_nucleus_reached_legacy_rounded", "The old mistake, kept as a witness", "The second one rounds and is sometimes wrong. Its author keeps it on purpose, to show the difference.", "meant"),
    ("physis-a002/src", "ph2_eval_slab", "proteus-a001/src", "pr_eval_slab", "A child with two more tricks", "The younger machine knows two more sources and two more finishes. Where the older one knows the rule too, they agree.", "meant"),
    ("ntt/src", "p1_add", "ntt/src", "p2_add", "The same thought in two worlds", "Adding with a different prime number. Small sums are the same in both.", "meant"),
]

def tile(f): return f["family"]
def number(v, type): # what an i64 in the raw list was, as text: a web page would round the large ones
    return str(v if type.lstrip("^")[0] == "i" else v & (1 << 64) - 1)
def answers(f, vs): return ", ".join(number(v, t) for v, t in zip(vs, [*f["ret"], *(a for a in f["args"] if a[0] == "^")]))
def tidy(body): # the code as it can be shown: without empty lines, not too deep
    lines = [l.replace("\t", "  ").rstrip() for l in body.strip().split("\n") if l.strip()]
    return "\n".join(lines[:26] + (["  …"] if len(lines) > 26 else []))
def head(f): return f"{f['name']} :: {f['signature']}"
def title(g):
    for f in g:
        top = f["folder"].split("/")[0]
        for key in (f"{top}:{f['name']}", f["name"]):
            if key in NAMES: return NAMES[key]
    return None

def main():
    raw, by = R.load(*sys.argv[1:3])
    twins, untitled = [], []
    full = R.groups_of(raw)
    for g in full:
        tiles, hands = Counter(map(tile, g)), {}
        for f in g: hands.setdefault(R.hand(f), f)
        if len(tiles) < 2 or len({f["text"] for f in g}) < 2: continue
        name = title(g)
        if not name: untitled.append((g[0]["folder"], g[0]["name"]))
        first = by[g[0]["group"]]
        m = first["mask"]
        twins.append(dict(t=name or first["name"], n=len(g), k=len(hands), w=sorted(tiles), a=first["args"], every=first["few"] > 0,
            mask=[m[3], m[2]] if m[0] == R.FULL else None, show=[s for s in first["show"][:5]],
            c=[[f"{f['folder']}/{f['file'].split('/')[-1]}:{f['line']}", head(f), tidy(f["body"])] for f in list(hands.values())[:6]]))
    twins.sort(key=lambda t: (-len(t["w"]), t["t"]))
    at = {(f["folder"], f["name"]): f["id"] for f in raw["fn"]}
    near = {(n[0], n[1]): n for n in raw["near"]}
    stories = []
    for fa, na, fb, nb, name, text, kind in STORIES:
        a, b = at.get((fa, na)), at.get((fb, nb))
        n = near.get((a, b)) or near.get((b, a))
        if not n: print("no longer reported:", na, nb); continue
        if n[0] != a: n = [n[1], n[0], *n[2:7], n[7][::-1]]
        stories.append(dict(t=name, s=text, kind=kind, a=[tile(by[a]), na], b=[tile(by[b]), nb], at=", ".join(number(v, t) for v, t in zip(n[6], by[a]["args"])), out=[answers(by[a], n[7][0]), answers(by[b], n[7][1])]))
    # Not an almost-twin: the survey found it, because it did not come back. The numbers are from trials/slow_division.py.
    stories.insert(2, dict(t="A division that counts on its fingers", kind="fault", s="For large numbers its first guess is far off, and then it walks to the answer one step at a time: 2.8 million steps for 2^40 / 3, nearly twelve trillion for 2^62 / 3. At the very top of 64 bits it walks past the answer and never stops. With 32-bit numbers, which its remainder helper gives it, it is right and walks a few dozen steps, or thousands if it divides by something tiny.", note="ophidian-articulus-v exact_floor_div_u64"))
    # One name, several functions
    names = defaultdict(lambda: defaultdict(list))
    for f in raw["fn"]:
        if f["tells"] and f["home"] == R.FULL and not f["planted"]:
            names[re.sub(r"^[a-z]{1,4}\d?_(?=\w{3})", "", f["name"]), tuple(f["args"])][f["group"]].append(f)
    several = [dict(name=k[0], args=list(k[1]), sets=sorted(([len(g), sorted({tile(f) for f in g})] for g in v.values()), key=lambda s: -s[0])) for k, v in names.items() if len(v) > 1 and len({tile(f) for g in v.values() for f in g}) > 2]
    several.sort(key=lambda s: -sum(n for n, _ in s["sets"]))
    print("without a title:", untitled)
    house = [f for f in raw["fn"] if not f["planted"]]
    data = dict(twins=twins, stories=stories, several=several[:6], functions=len(house), folders=len({f["folder"] for f in house}), full=sum(f["home"] == R.FULL for f in house),
        wrote=sum(t["k"] > 1 for t in twins), groups=len(full), inside=sum(map(len, full)), across=sum(len({tile(f) for f in g}) > 1 for g in full))
    template = (Path(__file__).resolve().parent / "page.html").read_text(encoding="utf-8")
    Path(sys.argv[3]).write_text(template.replace("/*DATA*/null", json.dumps(data, ensure_ascii=False, separators=(",", ":")).replace("</", "<\\/")), encoding="utf-8", newline="\n")
    print("TWINS_ON_THE_PAGE", len(twins), "STORIES", len(stories), "NAMES_WITH_SEVERAL_FUNCTIONS", len(several))
if __name__ == "__main__": main()
