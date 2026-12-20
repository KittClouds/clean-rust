"""Read-only proposal and verification replay. Gold fields are never forwarded."""
import argparse
import ctypes
from hashlib import file_digest
import json
import os
from pathlib import Path
import subprocess
import time

from propose import Neural, digest, menu, propose


def write(path, value):
    with path.open("x", encoding="utf-8", newline="\n") as file:
        json.dump(value, file, indent=2, ensure_ascii=False, allow_nan=False)
        file.write("\n")


def memory():
    if os.name != "nt":
        return None
    from ctypes import wintypes

    class Counters(ctypes.Structure):
        _fields_ = [("size", wintypes.DWORD), ("faults", wintypes.DWORD)] + [
            (name, ctypes.c_size_t)
            for name in ("peak", "current", "quota_peak", "quota", "nonpaged_peak",
                         "nonpaged", "pagefile", "pagefile_peak")
        ]
    kernel = ctypes.WinDLL("kernel32").GetCurrentProcess
    kernel.restype = wintypes.HANDLE
    psapi = ctypes.WinDLL("psapi").GetProcessMemoryInfo
    psapi.argtypes = (wintypes.HANDLE, ctypes.POINTER(Counters), wintypes.DWORD)
    psapi.restype = wintypes.BOOL
    row = Counters()
    row.size = ctypes.sizeof(row)
    return row.peak if psapi(kernel(), ctypes.byref(row), row.size) else None


def operational_case(case, root):
    clean = {key: case[key] for key in ("question", "subject", "scope", "jurisdiction")}
    for side in ("before", "after"):
        pin = case[side]
        path = (root / pin["path"]).resolve()
        if not path.is_relative_to(root.resolve()) or not path.is_file():
            raise ValueError(f"source outside packet: {path}")
        clean[side] = {key:pin[key] for key in ("source_id","version_id","sha256")}
        clean[side]["path"] = str(path)
    for key in ("structured", "authority", "as_of"):
        if key in case:
            clean[key] = case[key]
    return clean


def freeze_check(freeze, binary, model):
    bound = json.loads(freeze.read_bytes())
    if digest(binary.read_bytes()) != bound["verifier_sha256"]:
        raise ValueError("frozen verifier digest mismatch")
    for name, h in bound["source"].items():
        if digest((Path(__file__).resolve().parent / name).read_bytes()) != h:
            raise ValueError(f"frozen experiment source drift: {name}")
    if model:
        for name, h in bound["model"].items():
            with (model / name).open("rb") as source:
                if file_digest(source,"sha256").hexdigest() != h:
                    raise ValueError(f"frozen model digest mismatch: {name}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("packet",type=Path)
    parser.add_argument("binary",type=Path)
    parser.add_argument("output",type=Path)
    parser.add_argument("--arm",choices=["lexical","neural","structured"],required=True)
    parser.add_argument("--model",type=Path)
    parser.add_argument("--freeze",type=Path)
    args = parser.parse_args()
    if bool(args.model) != (args.arm == "neural"):
        parser.error("the neural arm alone requires --model")
    if args.freeze:
        freeze_check(args.freeze,args.binary,args.model)
    corpus = json.loads(args.packet.read_bytes())
    root = args.packet.resolve().parent
    args.output.mkdir(parents=True,exist_ok=False)
    at = time.perf_counter_ns()
    model = Neural(args.model) if args.model else None
    model_init_ms = (time.perf_counter_ns() - at)/1e6
    summaries = {}
    for case in corpus["cases"]:
        start = time.perf_counter_ns()
        key = case["id"]
        clean = operational_case(case,root)
        unscored = []
        if args.arm != "structured":
            rows, deferred = menu(clean,root)
            candidates = propose(clean,rows,model,unscored)
            clean["proposals"] = [row["proposal"] for row in candidates]
        else:
            rows, deferred, candidates = [],[],[]
        request = args.output / f"{key}.request.json"
        write(request,clean)
        command = [str(args.binary.resolve()),"verify",str(request.resolve())]
        if "trust" in case:
            trust = case["trust"]
            path = (root / trust["path"]).resolve()
            if not path.is_relative_to(root) or digest(path.read_bytes()) != trust["sha256"]:
                raise ValueError("out-of-band trusted issuer registry pin")
            command.extend([str(path),trust["sha256"]])
        result = subprocess.check_output(command)
        runtime_ms = (time.perf_counter_ns() - start)/1e6
        parsed = json.loads(result)
        out = args.output / f"{key}.json"
        out.write_bytes(result)
        menu_receipt = {"candidate_menu":rows,"deferred":deferred,"ranked_proposals":candidates,
                        "neural_unscored":unscored}
        write(args.output/f"{key}.trace.json", menu_receipt)
        summaries[key] = {"runtime_ms":runtime_ms,"output_sha256":digest(result),
            "common_menu_sha256":digest(json.dumps(rows,sort_keys=True).encode()),
            "accepted":len(parsed["proposals"]),"rejected":len(parsed["rejected_proposals"]),
            "authority":parsed["governing"]["outcome"],
            "provenance_verified":sum(len(p["evidence"]) for p in parsed["proposals"])}
    write(args.output/"receipt.json",{"arm":args.arm,"source_packet_sha256":digest(args.packet.read_bytes()),
        "verifier_sha256":digest(args.binary.read_bytes()),"model_init_ms":model_init_ms,
        "process_peak_working_set_bytes":memory(),"cases":summaries})
    print(args.output/"receipt.json")


if __name__ == "__main__":
    main()
