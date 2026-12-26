import csv
import os
import sys

def read_lines(path):
    with open(path, "r", encoding="utf-8", newline="") as f:
        return [line.rstrip("\r\n") for line in f if line.strip()]

def compare(name, cpp_path, odin_path):
    cpp = read_lines(cpp_path)
    odin = read_lines(odin_path)
    print(f"=== {name}: cpp_lines={len(cpp)} odin_lines={len(odin)} ===")
    if len(cpp) != len(odin):
        print(f"  COUNT_MISMATCH: cpp={len(cpp)} odin={len(odin)}")
    mismatches = 0
    for i, (cl, ol) in enumerate(zip(cpp, odin), start=1):
        if cl != ol:
            mismatches += 1
            if mismatches <= 30:
                print(f"  DIFF line {i}:")
                print(f"    CPP : {cl}")
                print(f"    ODIN: {ol}")
    print(f"  EXACT_MATCH={min(len(cpp), len(odin)) - mismatches}/{max(len(cpp), len(odin))} MISMATCHES={mismatches}")
    return mismatches

def main():
    repo = r"C:\code land\clean-rust"
    v3_cpp = os.path.join(repo, r"experiments\glasswing-v3-simultaneous-tempest-v01\results_v3_iter2.csv")
    v4_cpp = os.path.join(repo, r"experiments\glasswing-v4-tempest-beyond-v01\results_v4_iter3.csv")
    v3_odin = os.path.join(repo, r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-V3.csv")
    v4_odin = os.path.join(repo, r"Orraea-Odin\glasswing-tempest\attempts\a001\GLASSWING-TEMPEST-A001-V4.csv")
    m3 = compare("V3", v3_cpp, v3_odin)
    m4 = compare("V4", v4_cpp, v4_odin)
    sys.exit(0 if (m3 == 0 and m4 == 0) else 1)

if __name__ == "__main__":
    main()
