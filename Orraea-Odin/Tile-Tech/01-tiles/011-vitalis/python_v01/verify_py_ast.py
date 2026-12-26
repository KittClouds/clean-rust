"""Strict zero-float / zero-ast.Div AST verifier for Vitalis Stage 1 Python."""
import ast
import sys
import pathlib


def check_file(path):
    src = pathlib.Path(path).read_text(encoding="utf-8")
    tree = ast.parse(src, filename=str(path))
    hits = []
    for node in ast.walk(tree):
        if isinstance(node, ast.Constant) and isinstance(node.value, float):
            hits.append((node.lineno, "float_const", repr(node.value)))
        elif isinstance(node, ast.Div):
            hits.append((node.lineno, "ast_div", "/"))
        elif isinstance(node, ast.Name) and node.id in ("float", "complex", "Decimal", "Fraction"):
            hits.append((node.lineno, "forbidden_type", node.id))
        elif isinstance(node, ast.Import):
            for a in node.names:
                if a.name in ("numpy", "scipy", "math", "statistics", "fractions", "decimal"):
                    hits.append((node.lineno, "forbidden_import", a.name))
        elif isinstance(node, ast.ImportFrom):
            if node.module in ("numpy", "scipy", "math", "statistics", "fractions", "decimal"):
                hits.append((node.lineno, "forbidden_import", node.module))
    return hits


def main():
    paths = sys.argv[1:]
    total = 0
    for p in paths:
        hits = check_file(p)
        print(f"AST_CHECK {pathlib.Path(p).name}: hits={len(hits)}")
        for ln, kind, val in hits[:20]:
            print(f"  line {ln}: {kind} {val}")
        total += len(hits)
    if total != 0:
        sys.exit(1)
    print("PY_AST_HYGIENE=PASS float_hits=0 div_hits=0")


if __name__ == "__main__":
    main()
