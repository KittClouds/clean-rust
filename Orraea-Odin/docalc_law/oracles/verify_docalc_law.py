"""Independent tuple semantics from the supplied Pass III instrument, with native receipt checks."""
import json,sys,hashlib,struct
from pathlib import Path
class DocalcLawPass3Kernels:
    """Pure Zero-Float, Zero-Division Pass III Cross-World Rewrite-Word Engine."""

    MASK64 = 0xFFFF_FFFF_FFFF_FFFF

    # AST tags
    N_UNIT = 0
    N_VAR  = 1
    N_INV  = 2
    N_OP   = 3

    # 11 Primitive Equational Rules (1..11); Macro words encoded as `100 + word_id`
    R1_ANTI_HOM_FWD = 1  # inv(a * b) -> inv(b) * inv(a)
    R2_ANTI_HOM_BWD = 2  # inv(b) * inv(a) -> inv(a * b)
    R3_INVOL_ELIM   = 3  # inv(inv(a)) -> a
    R4_ASSOC_R      = 4  # (a * b) * c -> a * (b * c)
    R5_ASSOC_L      = 5  # a * (b * c) -> (a * b) * c
    R6_UNIT_L_ELIM  = 6  # e * a -> a
    R7_UNIT_R_ELIM  = 7  # a * e -> a
    R8_INV_UNIT     = 8  # inv(e) -> e
    R9_CANCEL_L     = 9  # inv(a) * a -> e
    R10_CANCEL_R    = 10 # a * inv(a) -> e
    R11_COMM        = 11 # a * b -> b * a  (ABELIAN ONLY!)

    WORD_BASE_ID = 100

    # Seven Concrete Algebraic Worlds!
    WORLD_GROUP_SL2Z    = 0
    WORLD_LISTS         = 1
    WORLD_MAT2X2        = 2
    WORLD_BIJ8          = 3
    WORLD_XBAR_REV_PIPE = 4
    WORLD_ABELIAN_Z256  = 5
    WORLD_TRAP_NON_INV  = 6  # (Z, +, inv(x) = x + 1) -> NOT involutive! Must block W01!

    MASK_DIRECTED_FILTER = 0b111111111010  # All except R2 (directed simp push-down)
    MASK_ALL_11          = 0b111111111110  # R1..R11

    BELNAP_UNKNOWN   = 0
    BELNAP_TRUE      = 1
    BELNAP_FALSE     = 2
    BELNAP_CONTESTED = 3

    CERT_OK               = 0
    CERT_ERR_BAD_ACTION   = 1
    CERT_ERR_AXIOM_DENY   = 2
    CERT_ERR_REPLAY_FAIL  = 3
    CERT_ERR_RHS_MISMATCH = 4

    # --- Compact Term Constructors & Structural Metrics ---
    @staticmethod
    def unit() -> tuple: return (0,)
    @staticmethod
    def var(vid: int) -> tuple: return (1, vid)
    @staticmethod
    def inv(c: tuple) -> tuple: return (2, c)
    @staticmethod
    def op(l: tuple, r: tuple) -> tuple: return (3, l, r)

    @staticmethod
    def term_size(t: tuple) -> int:
        tag = t[0]
        if tag <= 1: return 1
        if tag == 2: return 1 + DocalcLawPass3Kernels.term_size(t[1])
        return 1 + DocalcLawPass3Kernels.term_size(t[1]) + DocalcLawPass3Kernels.term_size(t[2])

    @staticmethod
    def inv_depth_penalty(t: tuple) -> int:
        """Pure-integer heuristic: penalizes `INV` sitting above `OP` or another `INV`!"""
        K = DocalcLawPass3Kernels
        tag = t[0]
        if tag <= 1: return 0
        if tag == 2:
            c = t[1]
            pen = 3 if c[0] >= 2 else 1
            return pen + K.inv_depth_penalty(c)
        return K.inv_depth_penalty(t[1]) + K.inv_depth_penalty(t[2])

    @staticmethod
    def var_counts3(t: tuple) -> tuple[int, int, int]:
        K = DocalcLawPass3Kernels
        tag = t[0]
        if tag == 0: return (0, 0, 0)
        if tag == 1:
            v = t[1]
            return (1 if v == 0 else 0, 1 if v == 1 else 0, 1 if v == 2 else 0)
        if tag == 2:
            return K.var_counts3(t[1])
        l0, l1, l2 = K.var_counts3(t[1])
        r0, r1, r2 = K.var_counts3(t[2])
        return (l0 + r0, l1 + r1, l2 + r2)

    @staticmethod
    def iabs(v: int) -> int:
        return v if v >= 0 else -v

    @staticmethod
    def heuristic_dist(t: tuple, rhs: tuple, rhs_sz: int, rhs_vc: tuple[int, int, int]) -> int:
        """Pure-integer heuristic distance to `rhs` (zero floats, zero div!)."""
        K = DocalcLawPass3Kernels
        if t == rhs:
            return 0
        tsz = K.term_size(t)
        c0, c1, c2 = K.var_counts3(t)
        vm = K.iabs(c0 - rhs_vc[0]) + K.iabs(c1 - rhs_vc[1]) + K.iabs(c2 - rhs_vc[2])
        sdiff = K.iabs(tsz - rhs_sz)
        return (sdiff << 1) + (vm << 2) + K.inv_depth_penalty(t)

    # --- Binary Path Algebra & Mazurkiewicz Disjoint-Path Commutation ---
    @staticmethod
    def path_depth(path: int) -> int:
        return path.bit_length() - 1

    @staticmethod
    def is_ancestor_path(anc: int, desc: int) -> bool:
        """Exact O(1) bit-shift test: True iff `anc` is a prefix/ancestor of `desc` (incl. equality)!"""
        if anc <= 0 or desc < anc:
            return False
        shift = desc.bit_length() - anc.bit_length()
        return (desc >> shift) == anc

    @staticmethod
    def paths_disjoint(p1: int, p2: int) -> bool:
        K = DocalcLawPass3Kernels
        return (not K.is_ancestor_path(p1, p2)) and (not K.is_ancestor_path(p2, p1))

    @staticmethod
    def canonicalize_trace(trace: list[tuple[int, int]]) -> list[tuple[int, int]]:
        """
        Mazurkiewicz Trace Canonicalization (zero floats, zero div!):
        Repeatedly swaps adjacent steps `(a1, p1)` and `(a2, p2)` whenever their target paths
        are STRICTLY DISJOINT subtrees (`paths_disjoint(p1, p2)`) and `(p2, a2) < (p1, a1)`.
        Guarantees every permutation of independent subtree rewrites collapses to ONE canonical
        word (e.g. `[(R1,1),(R3,3),(R3,2)]` -> `[(R1,1),(R3,2),(R3,3)]`)!
        """
        K = DocalcLawPass3Kernels
        out = trace[:]
        n = len(out)
        changed = True
        while changed:
            changed = False
            for i in range(n - 1):
                a1, p1 = out[i]
                a2, p2 = out[i + 1]
                if K.paths_disjoint(p1, p2) and ((p2 < p1) or (p2 == p1 and a2 < a1)):
                    out[i], out[i + 1] = out[i + 1], out[i]
                    changed = True
        return out

    @staticmethod
    def compose_path(base_path: int, rel_path: int) -> int:
        rd = rel_path.bit_length() - 1
        if rd <= 0: return base_path
        return (base_path << rd) | (rel_path & ((1 << rd) - 1))

    @staticmethod
    def get_at_path(term: tuple, path: int) -> tuple | None:
        if path <= 0: return None
        depth = path.bit_length() - 1
        cur = term
        for shift in range(depth - 1, -1, -1):
            bit = (path >> shift) & 1
            tag = cur[0]
            if tag == 2:
                if bit != 0: return None
                cur = cur[1]
            elif tag == 3:
                cur = cur[1] if bit == 0 else cur[2]
            else:
                return None
        return cur

    @staticmethod
    def set_at_path(term: tuple, path: int, repl: tuple) -> tuple | None:
        if path == 1: return repl
        depth = path.bit_length() - 1
        top_bit = (path >> (depth - 1)) & 1
        sub_path = (1 << (depth - 1)) | (path & ((1 << (depth - 1)) - 1))
        tag = term[0]
        if tag == 2:
            if top_bit != 0: return None
            nc = DocalcLawPass3Kernels.set_at_path(term[1], sub_path, repl)
            return None if nc is None else (2, nc)
        if tag == 3:
            if top_bit == 0:
                nl = DocalcLawPass3Kernels.set_at_path(term[1], sub_path, repl)
                return None if nl is None else (3, nl, term[2])
            nr = DocalcLawPass3Kernels.set_at_path(term[2], sub_path, repl)
            return None if nr is None else (3, term[1], nr)
        return None

    @staticmethod
    def all_paths(term: tuple, cur_path: int = 1) -> list[int]:
        out = [cur_path]
        tag = term[0]
        if tag == 2:
            out.extend(DocalcLawPass3Kernels.all_paths(term[1], cur_path << 1))
        elif tag == 3:
            out.extend(DocalcLawPass3Kernels.all_paths(term[1], cur_path << 1))
            out.extend(DocalcLawPass3Kernels.all_paths(term[2], (cur_path << 1) | 1))
        return out

    # --- Primitive Rules (R1..R11) & Recursive Macro Expansion ---
    @staticmethod
    def apply_rule_root(term: tuple, rule: int) -> tuple | None:
        K = DocalcLawPass3Kernels
        tag = term[0]
        if rule == K.R1_ANTI_HOM_FWD:
            return (3, (2, term[1][2]), (2, term[1][1])) if (tag == 2 and term[1][0] == 3) else None
        if rule == K.R2_ANTI_HOM_BWD:
            return (2, (3, term[2][1], term[1][1])) if (tag == 3 and term[1][0] == 2 and term[2][0] == 2) else None
        if rule == K.R3_INVOL_ELIM:
            return term[1][1] if (tag == 2 and term[1][0] == 2) else None
        if rule == K.R4_ASSOC_R:
            return (3, term[1][1], (3, term[1][2], term[2])) if (tag == 3 and term[1][0] == 3) else None
        if rule == K.R5_ASSOC_L:
            return (3, (3, term[1], term[2][1]), term[2][2]) if (tag == 3 and term[2][0] == 3) else None
        if rule == K.R6_UNIT_L_ELIM:
            return term[2] if (tag == 3 and term[1][0] == 0) else None
        if rule == K.R7_UNIT_R_ELIM:
            return term[1] if (tag == 3 and term[2][0] == 0) else None
        if rule == K.R8_INV_UNIT:
            return (0,) if (tag == 2 and term[1][0] == 0) else None
        if rule == K.R9_CANCEL_L:
            return (0,) if (tag == 3 and term[1][0] == 2 and term[1][1] == term[2]) else None
        if rule == K.R10_CANCEL_R:
            return (0,) if (tag == 3 and term[2][0] == 2 and term[2][1] == term[1]) else None
        if rule == K.R11_COMM:
            return (3, term[2], term[1]) if tag == 3 else None
        return None

    @staticmethod
    def apply_prim_step(term: tuple, rule: int, path: int, wmask: int) -> tuple | None:
        K = DocalcLawPass3Kernels
        if rule < 1 or rule > 11 or ((wmask >> rule) & 1) == 0:
            return None
        sub = K.get_at_path(term, path)
        if sub is None:
            return None
        res = K.apply_rule_root(sub, rule)
        return None if res is None else K.set_at_path(term, path, res)

    @staticmethod
    def expand_action_to_prims(
        act_id: int,
        base_path: int,
        vocab: list[tuple[tuple[int, int], ...]],
        max_depth: int = 4,
    ) -> list[tuple[int, int]] | None:
        K = DocalcLawPass3Kernels
        if 1 <= act_id <= 11:
            return [(act_id, base_path)]
        if max_depth <= 0 or act_id < K.WORD_BASE_ID:
            return None
        wi = act_id - K.WORD_BASE_ID
        if wi >= len(vocab):
            return None
        out_prims: list[tuple[int, int]] = []
        for sub_act, rel_p in vocab[wi]:
            abs_p = K.compose_path(base_path, rel_p)
            sub_exp = K.expand_action_to_prims(sub_act, abs_p, vocab, max_depth - 1)
            if sub_exp is None:
                return None
            out_prims.extend(sub_exp)
        return out_prims

    @staticmethod
    def word_axiom_mask_rec(
        word_steps: tuple[tuple[int, int], ...],
        vocab: list[tuple[tuple[int, int], ...]],
    ) -> int:
        K = DocalcLawPass3Kernels
        mask = 0
        for act_id, rel_p in word_steps:
            prims = K.expand_action_to_prims(act_id, rel_p, vocab, 4)
            if prims is None:
                return -1
            for r, _ in prims:
                mask |= 1 << r
        return mask

    @staticmethod
    def apply_action(
        term: tuple, act_id: int, base_path: int,
        vocab: list[tuple[tuple[int, int], ...]], wmask: int,
    ) -> tuple | None:
        K = DocalcLawPass3Kernels
        prims = K.expand_action_to_prims(act_id, base_path, vocab, 4)
        if prims is None:
            return None
        cur = term
        for r, ap in prims:
            nxt = K.apply_prim_step(cur, r, ap, wmask)
            if nxt is None:
                return None
            cur = nxt
        return cur

    # --- Seven Concrete Exact-Integer Algebraic Worlds ---
    @staticmethod
    def mat2_mul(A: tuple[int, int, int, int], B: tuple[int, int, int, int]) -> tuple[int, int, int, int]:
        return (
            A[0] * B[0] + A[1] * B[2], A[0] * B[1] + A[1] * B[3],
            A[2] * B[0] + A[3] * B[2], A[2] * B[1] + A[3] * B[3],
        )

    @staticmethod
    def eval_xbar_rev_stage(stage_id: int, is_inv: bool, x_u8: int) -> int:
        x = x_u8 & 255
        if stage_id == 0:
            return ((((x * 5) + 17) & 255) ^ 0x5A) if not is_inv else (((((x ^ 0x5A) - 17) & 255) * 205) & 255)
        if stage_id == 1:
            if not is_inv:
                return ((((x << 3) | (x >> 5)) & 255) + 41) & 255
            u = (x - 41) & 255
            return ((u >> 3) | (u << 5)) & 255
        if not is_inv:
            ns = ((x >> 4) | ((x & 15) << 4)) & 255
            return ((ns * 3) + 11) & 255
        u = (((x - 11) & 255) * 171) & 255
        return ((u >> 4) | ((u & 15) << 4)) & 255

    @staticmethod
    def eval_xbar_pipe_on_byte(term: tuple, x_u8: int, flip_inv: bool = False) -> int:
        K = DocalcLawPass3Kernels
        tag = term[0]
        if tag == 0: return x_u8 & 255
        if tag == 1: return K.eval_xbar_rev_stage(term[1], flip_inv, x_u8)
        if tag == 2: return K.eval_xbar_pipe_on_byte(term[1], x_u8, not flip_inv)
        if not flip_inv:
            return K.eval_xbar_pipe_on_byte(term[1], K.eval_xbar_pipe_on_byte(term[2], x_u8, False), False)
        return K.eval_xbar_pipe_on_byte(term[2], K.eval_xbar_pipe_on_byte(term[1], x_u8, True), True)

    @staticmethod
    def eval_in_world(term: tuple, world_id: int, env: list) -> object:
        K = DocalcLawPass3Kernels
        if world_id == K.WORLD_XBAR_REV_PIPE:
            return tuple(K.eval_xbar_pipe_on_byte(term, b, False) for b in env[0])
        tag = term[0]
        if tag == 0:
            if world_id == K.WORLD_LISTS: return ()
            if world_id == K.WORLD_BIJ8: return (0, 1, 2, 3, 4, 5, 6, 7)
            if world_id in (K.WORLD_ABELIAN_Z256, K.WORLD_TRAP_NON_INV): return 0
            return (1, 0, 0, 1)
        if tag == 1:
            return env[term[1]]
        if tag == 2:
            v = K.eval_in_world(term[1], world_id, env)
            if world_id == K.WORLD_GROUP_SL2Z: return (v[3], -v[1], -v[2], v[0])
            if world_id == K.WORLD_LISTS: return v[::-1]
            if world_id == K.WORLD_MAT2X2: return (v[0], v[2], v[1], v[3])
            if world_id == K.WORLD_ABELIAN_Z256: return (-v) & 255
            if world_id == K.WORLD_TRAP_NON_INV: return (v + 1) & 255  # NON-INVOLUTIVE TRAP!
            inv_p = [0] * 8
            for i in range(8): inv_p[v[i]] = i
            return tuple(inv_p)
        lv = K.eval_in_world(term[1], world_id, env)
        rv = K.eval_in_world(term[2], world_id, env)
        if world_id == K.WORLD_LISTS: return lv + rv
        if world_id == K.WORLD_BIJ8: return tuple(lv[rv[i]] for i in range(8))
        if world_id in (K.WORLD_ABELIAN_Z256, K.WORLD_TRAP_NON_INV): return (lv + rv) & 255
        return K.mat2_mul(lv, rv)

    # --- Upgrade 2: Automatic Black-Box Axiom Prober (Zero Hardcoded World Masks!) ---
    @staticmethod
    def probe_world_axioms(world_id: int, env_list: list[list]) -> tuple[int, list[int]]:
        """
        Autonomously probes all 11 primitive rules (`R1..R11`) against black-box `world_id`
        over `env_list` to infer its EXACT legal axiom bitmask + Belnap tag per rule!
        Zero hardcoded world-to-axiom tables!
        """
        K = DocalcLawPass3Kernels
        x, y, z, e = K.var(0), K.var(1), K.var(2), K.unit()
        probes = (
            (K.R1_ANTI_HOM_FWD, K.inv(K.op(x, y))),
            (K.R2_ANTI_HOM_BWD, K.op(K.inv(y), K.inv(x))),
            (K.R3_INVOL_ELIM,   K.inv(K.inv(x))),
            (K.R4_ASSOC_R,      K.op(K.op(x, y), z)),
            (K.R5_ASSOC_L,      K.op(x, K.op(y, z))),
            (K.R6_UNIT_L_ELIM,  K.op(e, x)),
            (K.R7_UNIT_R_ELIM,  K.op(x, e)),
            (K.R8_INV_UNIT,     K.inv(e)),
            (K.R9_CANCEL_L,     K.op(K.inv(x), x)),
            (K.R10_CANCEL_R,    K.op(x, K.inv(x))),
            (K.R11_COMM,        K.op(x, y)),
        )
        inferred_mask = 0
        tags = [K.BELNAP_UNKNOWN] * 12
        for r, lhs in probes:
            rhs = K.apply_rule_root(lhs, r)
            if rhs is None:
                continue
            ok = True
            for env in env_list:
                if K.eval_in_world(lhs, world_id, env) != K.eval_in_world(rhs, world_id, env):
                    ok = False
                    break
            if ok:
                inferred_mask |= 1 << r
                tags[r] = K.BELNAP_TRUE
            else:
                tags[r] = K.BELNAP_FALSE
        return inferred_mask, tags
    # --- Independent Mini-Lean Certificate Checker (Takes Discovered World Mask!) ---
    @staticmethod
    def mix64(h: int, x: int) -> int:
        m = DocalcLawPass3Kernels.MASK64
        z = (h ^ ((x + 0x9E3779B97F4A7C15) & m)) & m
        z = ((z ^ (z >> 30)) * 0xBF58476D1CE4E5B9) & m
        z = ((z ^ (z >> 27)) * 0x94D049BB133111EB) & m
        return (z ^ (z >> 31)) & m

    @staticmethod
    def verify_certificate(
        lhs: tuple, rhs: tuple, world_id: int, wmask: int,
        cert_trace: list[tuple[int, int]],
        vocab: list[tuple[tuple[int, int], ...]],
        env_list: list[list],
    ) -> tuple[int, int, int, int]:
        K = DocalcLawPass3Kernels
        cur = lhs
        root = K.mix64(0xD0CA1C_0003_2026, world_id)
        prim_cnt = 0
        for act_id, base_p in cert_trace:
            prims = K.expand_action_to_prims(act_id, base_p, vocab, 4)
            if prims is None:
                return K.BELNAP_FALSE, K.CERT_ERR_BAD_ACTION, prim_cnt, 0
            for r, ap in prims:
                if r < 1 or r > 11:
                    return K.BELNAP_FALSE, K.CERT_ERR_BAD_ACTION, prim_cnt, 0
                if ((wmask >> r) & 1) == 0:
                    return K.BELNAP_FALSE, K.CERT_ERR_AXIOM_DENY, prim_cnt, 0
                nxt = K.apply_prim_step(cur, r, ap, wmask)
                if nxt is None:
                    return K.BELNAP_FALSE, K.CERT_ERR_REPLAY_FAIL, prim_cnt, 0
                cur = nxt
                prim_cnt += 1
                root = K.mix64(root, (r << 24) | ap)
        if cur != rhs:
            return K.BELNAP_FALSE, K.CERT_ERR_RHS_MISMATCH, prim_cnt, 0
        for env in env_list:
            if K.eval_in_world(lhs, world_id, env) != K.eval_in_world(rhs, world_id, env):
                return K.BELNAP_FALSE, K.CERT_ERR_RHS_MISMATCH, prim_cnt, 0
        return K.BELNAP_TRUE, K.CERT_OK, prim_cnt, root


def build_7world_envs() -> dict[int, list[list]]:
    K = DocalcLawPass3Kernels
    return {
        K.WORLD_GROUP_SL2Z:    [[(1, 1, 0, 1), (1, 0, 1, 1), (2, 1, 1, 1)], [(1, 2, 0, 1), (1, 0, -2, 1), (3, 2, 1, 1)]],
        K.WORLD_LISTS:         [[(1, 2), (3, 4, 5), (6,)], [(7,), (8, 9), (10, 11, 12)]],
        K.WORLD_MAT2X2:        [[(2, 1, 0, 3), (1, -2, 3, 1), (0, 2, -1, 4)], [(3, 2, 1, 1), (2, 0, 1, -1), (1, 3, 2, 0)]],
        K.WORLD_BIJ8:          [[(1, 2, 0, 4, 3, 6, 7, 5), (2, 0, 3, 1, 5, 4, 7, 6), (7, 6, 5, 4, 3, 2, 1, 0)]],
        K.WORLD_XBAR_REV_PIPE: [[tuple(range(256))]],
        K.WORLD_ABELIAN_Z256:  [[17, 43, 99], [201, 5, 88]],
        K.WORLD_TRAP_NON_INV:  [[17, 43, 99], [201, 5, 88]],
    }

def parse(s):
    digits=iter(map(int,s))
    def read():
        a=next(digits)
        if a>=4: return K.var(a-4)
        if a==0: return K.unit()
        if a==2: return K.inv(read())
        assert a==3
        return K.op(read(),read())
    t=read()
    assert next(digits,None) is None
    return t

def diff(a,b,w):
    def values(t):
        return [K.eval_in_world(t,w,e) for e in envs[w]]
    x,y=values(a),values(b)
    if w==4: x,y=x[0],y[0]
    return sum(i!=j for i,j in zip(x,y))

def mix(h,x):
    z=h^x
    return ((z<<23)|(z>>41))*0x9e3779b97f4a7c15 & ((1<<64)-1)

def th(t):
    if t[0]==0:return 1
    if t[0]==1:return 2+t[1]
    return mix(mix(t[0],th(t[1])),1 if t[0]==2 else th(t[2]))

assert __debug__
K=DocalcLawPass3Kernels
envs=build_7world_envs()
base=Path(sys.argv[1])
data=json.loads((base/'docalc_law_run_raw.json').read_bytes())
masks=[K.probe_world_axioms(i,envs[i])[0] for i in range(7)]
assert masks==data['masks']==[2046,510,510,2046,2046,4094,2288]
vocab=[list(map(tuple,w)) for w in data['vocab']]
assert vocab==[[(1,1),(3,2),(3,3)],[(4,1),(10,3),(7,1)],[(5,1),(9,2),(6,1)],[(100,3),(102,1)]]
assert data['shortcut']==[[2,2],[3,1]] and data['split_counts']==[0,4]
for tr in data['split']:assert K.canonicalize_trace(list(map(tuple,tr)))==vocab[0]
assert data['kept']==[0,2] and data['naive_top_freq']==20
assert data['search']==[[10,1070],[2,2],[0,1500],[18,119],[6,1264],[6,6],[3,3]]
assert data['warm_allocs']==0 and data['collisions']==17-len({max(0,2*v+4) for v in range(-8,9)})
x,y=K.var(0),K.var(1)
for w,bounds in enumerate(data['boundaries']):
    assert bounds==[diff(K.inv(K.op(x,y)),K.op(K.inv(x),K.inv(y)),w),diff(K.op(x,y),K.op(y,x),w)] and min(bounds)>0
blob=(base/'docalc_law_snapshot.bin').read_bytes()
assert hashlib.sha256(blob[:-32]).digest()==blob[-32:]
records=list(struct.iter_unpack('<8Q',blob[:-32]))
root=0
for i,row in enumerate(records):
    assert row[4]==i+1
    for j,x in enumerate(row):root=mix(root,0 if j==5 else x)
    assert row[5]==root
    if i<7:assert row[0]==masks[i]
assert root==data['root']
certs=data['certs'][1:]
assert len(certs)==63 and len(records)==len(certs)+7
for (w,s,t,f,n,err,tr),row in zip(certs,records[7:]):
    a,b=parse(s),parse(t)
    tag,code,_,_=K.verify_certificate(a,b,w,masks[w],tr,vocab,envs[w])
    assert code==f and tag==(2 if f else 1) and diff(a,b,w)==err
    assert row[6]&0xffffff==w+(tag<<8)+(f<<16)
    flat=[p for act,path in tr for p in K.expand_action_to_prims(act,path,vocab)]
    assert len(flat)==n==row[1]
    if not f:
        h=mix(th(a),th(b))
        for act,path in flat:
            nxt=K.apply_prim_step(a,act,path,masks[w])
            assert nxt and not diff(a,nxt,w)
            a=nxt
            h=mix(h,(path<<16)|act)
        assert a==b and h==row[0]
assert [c[3] for c in certs[-12:-8]]==[3,3,2,4]
print(json.dumps(dict(certificates=len(certs),records=len(records),worlds=7,mismatches=0)))


