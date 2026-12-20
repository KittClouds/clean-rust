"""Prepare compact adjudication input from immutable frozen predictions."""
import argparse
import json
from pathlib import Path

from propose import digest
from run import write


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("packet",type=Path)
    parser.add_argument("arm_a",type=Path)
    parser.add_argument("arm_b",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    packet=args.packet.read_bytes()
    cohort=json.loads(packet)
    cases={}
    for label,run in (("A",args.arm_a),("B",args.arm_b)):
        receipt=json.loads((run/"receipt.json").read_bytes())
        if receipt["source_packet_sha256"]!=digest(packet):
            raise ValueError("packet commitment mismatch")
        for case in cohort["cases"]:
            key=case["id"]
            raw=(run/f"{key}.json").read_bytes()
            if digest(raw)!=receipt["cases"][key]["output_sha256"]:
                raise ValueError("prediction digest mismatch")
            result=json.loads(raw)
            predictions=[]
            for row in result["proposals"]:
                p=row["proposal"]
                sources=[]
                for e in p["evidence"]:
                    side=next(side for side in ("before","after") if (
                        case[side]["source_id"],case[side]["version_id"],case[side]["sha256"]
                    )==(e["source_id"],e["version_id"],e["source_sha256"]))
                    sources.append([side,e["byte_start"],e["byte_end"]])
                predictions.append({k:p[k] for k in ("id","facet","role","polarity","proposition","scope")}
                                   | {"source_ranges":sources})
            cases.setdefault(key,{})[label]={"proposed":predictions,"documentary":result["documentary"],
                                             "governing":result["governing"]}
    write(args.output,{"cases":cases,"packet_sha256":digest(packet)})


if __name__=="__main__":
    main()
