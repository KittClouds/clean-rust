"""Bridge between the immutable Python Arc-Hybrid reference (15b-ext) and arc_hybrid_rs.dll (ctypes, in-process)."""
import ctypes, importlib.util, os, sys, time, zlib, json, hashlib
import numpy as np
sys.dont_write_bytecode = True
EXP = r"c:\code land\clean-rust\experiments"
REF = EXP + r"\orraenix-15b-ext\scripts\arc_hybrid.py"
DLL = EXP + r"\c15-amendment02-v01\arc_hybrid_rs\target\release\arc_hybrid_rs.dll"
OUT = EXP + r"\c15-amendment02-v01"
UPOS = sorted(["ADJ", "ADP", "ADV", "AUX", "CCONJ", "DET", "INTJ", "NOUN", "NUM", "PART", "PRON", "PROPN", "PUNCT", "SCONJ", "SYM", "VERB", "X", "ROOT"])
UID = {u: i for i, u in enumerate(UPOS)}
LA, RA, SH = 0, 1, 2

def load_ref():
    spec = importlib.util.spec_from_file_location("ah_ref_readonly", REF)
    m = importlib.util.module_from_spec(spec); sys.modules["ah_ref_readonly"] = m; spec.loader.exec_module(m)
    return m

def sha_file(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for b in iter(lambda: f.read(1 << 20), b""): h.update(b)
    return h.hexdigest()

def win_mem():
    class PMC(ctypes.Structure):
        _fields_ = [("cb", ctypes.c_ulong), ("PageFaultCount", ctypes.c_ulong), ("PeakWorkingSetSize", ctypes.c_size_t), ("WorkingSetSize", ctypes.c_size_t),
                    ("a", ctypes.c_size_t), ("b", ctypes.c_size_t), ("c", ctypes.c_size_t), ("d", ctypes.c_size_t), ("e", ctypes.c_size_t), ("PeakPagefileUsage", ctypes.c_size_t), ("PrivateUsage", ctypes.c_size_t)]
    class MSX(ctypes.Structure):
        _fields_ = [("l", ctypes.c_ulong), ("ml", ctypes.c_ulong), ("tp", ctypes.c_ulonglong), ("ap", ctypes.c_ulonglong), ("x1", ctypes.c_ulonglong), ("x2", ctypes.c_ulonglong), ("x3", ctypes.c_ulonglong), ("x4", ctypes.c_ulonglong), ("x5", ctypes.c_ulonglong)]
    k = ctypes.WinDLL("kernel32"); ps = ctypes.WinDLL("psapi")
    k.GetCurrentProcess.restype = ctypes.c_void_p
    ps.GetProcessMemoryInfo.argtypes = [ctypes.c_void_p, ctypes.POINTER(PMC), ctypes.c_ulong]
    k.GlobalMemoryStatusEx.argtypes = [ctypes.c_void_p]
    pm = PMC(); pm.cb = ctypes.sizeof(PMC); ps.GetProcessMemoryInfo(k.GetCurrentProcess(), ctypes.byref(pm), pm.cb)
    ms = MSX(); ms.l = ctypes.sizeof(MSX); k.GlobalMemoryStatusEx(ctypes.byref(ms))
    return int(pm.PeakWorkingSetSize), int(ms.ap)

class Enc:
    """Flat integer encoding of sentences. word id = crc32(form); upos/rel ids from fixed/sorted tables."""
    def __init__(self, sents, rel_ids):
        off = [0]; w = []; p = []; h = []; r = []
        for s in sents:
            w += [zlib.crc32(f.encode("utf-8")) for f in s.forms]
            p += [UID.get(t, UID["X"]) for t in s.upos]
            h += [x for x in s.heads]
            r += [rel_ids.get(x, 0) for x in s.rels]
            off.append(len(w))
        self.n = len(sents)
        self.off = np.array(off, dtype=np.uint32); self.w = np.array(w, dtype=np.uint32); self.p = np.array(p, dtype=np.uint16)
        self.h = np.array(h, dtype=np.int32); self.r = np.array(r, dtype=np.uint16)

def _ptr(a, t): return a.ctypes.data_as(ctypes.POINTER(t))

class Rust:
    def __init__(self, rel_list, bits=22):
        L = ctypes.CDLL(DLL); self.L = L
        L.ah_new.restype = ctypes.c_void_p; L.ah_new.argtypes = [ctypes.c_uint32, ctypes.c_uint32]
        L.ah_epoch.restype = ctypes.c_int64
        L.ah_log_len.restype = ctypes.c_size_t; L.ah_stat.restype = ctypes.c_uint64
        L.ah_epoch.argtypes = [ctypes.c_void_p] + [ctypes.c_void_p] * 6 + [ctypes.c_size_t]
        L.ah_parse.argtypes = [ctypes.c_void_p, ctypes.c_size_t] + [ctypes.c_void_p] * 3 + [ctypes.c_size_t] + [ctypes.c_void_p] * 4
        L.ah_pairs.argtypes = [ctypes.c_void_p, ctypes.c_size_t, ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
        L.ah_log.argtypes = [ctypes.c_void_p, ctypes.c_uint32]; L.ah_log_len.argtypes = [ctypes.c_void_p]; L.ah_log_get.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
        L.ah_finalize.argtypes = [ctypes.c_void_p]; L.ah_stat.argtypes = [ctypes.c_void_p, ctypes.c_uint32]; L.ah_free.argtypes = [ctypes.c_void_p]
        self.rels = list(rel_list); self.rid = {r: i for i, r in enumerate(self.rels)}
        self.m = L.ah_new(bits, len(self.rels))

    def set_pairs(self, rel_pair):
        keys = []; nl = []; labs = []
        for (hp, dp, kind), ls in rel_pair.items():
            keys += [UID.get(hp, UID["X"]), UID.get(dp, UID["X"]), 0 if kind == "LA" else 1]
            nl.append(len(ls)); labs += [self.rid[x] for x in ls] + [0] * (6 - len(ls))
        self._k = np.array(keys, dtype=np.uint32); self._n = np.array(nl, dtype=np.uint8); self._l = np.array(labs, dtype=np.uint16)
        self.L.ah_pairs(self.m, len(nl), self._k.ctypes.data, self._n.ctypes.data, self._l.ctypes.data)

    def epoch(self, e, order):
        o = np.array(order, dtype=np.uint32)
        return self.L.ah_epoch(self.m, e.off.ctypes.data, e.w.ctypes.data, e.p.ctypes.data, e.h.ctypes.data, e.r.ctypes.data, o.ctypes.data, len(o))

    def mode(self, q):
        self.L.ah_mode.argtypes = [ctypes.c_void_p, ctypes.c_uint32]; self.L.ah_mode(self.m, 1 if q else 0)
    def log(self, on): self.L.ah_log(self.m, 1 if on else 0)
    def get_log(self):
        n = self.L.ah_log_len(self.m); a = np.zeros(n, dtype=np.uint32); self.L.ah_log_get(self.m, a.ctypes.data); return a
    def finalize(self): self.L.ah_finalize(self.m)
    def stat(self, k): return int(self.L.ah_stat(self.m, k))

    def parse(self, e, beam=8):
        nt = len(e.w)
        oh = np.full(nt, -1, dtype=np.int32); orl = np.zeros(nt, dtype=np.uint16); orb = np.zeros(nt, dtype=np.uint8); meta = np.zeros(4 * e.n, dtype=np.float64)
        self.L.ah_parse(self.m, e.n, e.off.ctypes.data, e.w.ctypes.data, e.p.ctypes.data, beam, oh.ctypes.data, orl.ctypes.data, orb.ctypes.data, meta.ctypes.data)
        return oh, orl, orb, meta.reshape(-1, 4)

def read_conllu_text(path, ah):
    """Like the reference reader but also keeps '# text =' lines (same acceptance rules)."""
    out = []; forms = []; tags = []; heads = []; rels = []; text = [None]; cur = None
    def flush():
        if forms:
            out.append((ah.Sentence(("<ROOT>", *forms), ("ROOT", *tags), (0, *heads), ("root", *rels)), text[0]))
            forms.clear(); tags.clear(); heads.clear(); rels.clear(); text[0] = None
    with open(path, encoding="utf-8") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line: flush(); continue
            if line.startswith("#"):
                if line.startswith("# text = "): text[0] = line[9:]
                continue
            c = line.split("\t")
            if len(c) != 10 or "-" in c[0] or "." in c[0]: continue
            try: idx, hd = int(c[0]), int(c[6])
            except ValueError: continue
            if idx != len(forms) + 1: continue
            forms.append(c[1].lower()); tags.append(c[3] or "X"); heads.append(hd); rels.append(c[7].split(":", 1)[0] or "dep")
    flush()
    return out
