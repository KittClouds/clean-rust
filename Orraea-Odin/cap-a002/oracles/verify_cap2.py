import json, math, subprocess, sys

def mdl_bits_e(e_dict, n_dim):
    addr_b = (n_dim - 1).bit_length() * 2
    total = 0
    for v in e_dict.values():
        if v != 0:
            total += addr_b + abs(v).bit_length() + 2
    return total

def oracle_check_dim(n_dim):
    e = {}
    for a in range(8):
        for b in range(8):
            ua = 1 if (a & 1) == 0 else -1
            vb = 1 if b < 4 else -1
            e[(a, b)] = 10 * ua * vb
    before = mdl_bits_e(e, n_dim)
    # Perfect rank-1 absorption leaves E = 0
    addr_b = (n_dim - 1).bit_length()
    fac_bits = (8 + 8) * (addr_b + 1) + (10).bit_length() + 24
    saved = before - fac_bits
    assert saved > 0, f"dim={n_dim} expected positive MDL savings, got {saved}"
    return saved

out = subprocess.check_output([r"C:\orraea-odin-target\cap-a002\cap_a002.exe"], text=True)
print(out.strip())
for nd in (16, 32, 64):
    exp = oracle_check_dim(nd)
    tag = f"DIM={nd} accepted=true mdl_saved_bits={exp} res_e=0 active_f=1"
    assert tag in out, f"Oracle mismatch for {tag}"
print("CAP_A002_ORACLE_OK=True")
