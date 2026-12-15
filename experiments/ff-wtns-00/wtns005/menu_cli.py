"""Select contextual evidence for a pinned source pair in a local JSON request."""
import argparse
import json
from pathlib import Path

from evidence_menu import TOKEN_LIMIT, lexical_adapter, read_sources, select
from incumbent_propose import propose


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("request", type=Path)
    parser.add_argument("--tokens", type=int, default=TOKEN_LIMIT)
    parser.add_argument("--proposals", action="store_true")
    args = parser.parse_args()
    case = json.loads(args.request.read_bytes())
    regions, trace = select(case, read_sources(case, args.request.parent), token_limit=args.tokens)
    result = {"schema": "wtns005.development.evidence-menu.v1", "regions": regions, "trace": trace}
    if args.proposals:
        result["unverified_proposals"] = propose(case, [lexical_adapter(row) for row in regions])
    print(json.dumps(result, ensure_ascii=True, indent=2))


if __name__ == "__main__":
    main()
