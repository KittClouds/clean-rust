"""Strict zero-float / zero-ast.Div AST verifier for attn_core.py."""
import ast
import pathlib
import sys


def main():
    total = 0
    for p in sys.argv[1:]:
        src = pathlib.Path(p).read_text(encoding="utf-8")
        tree = ast.parse(src, filename=p)
        hits = []
        for node in ast.walk(tree):
            if isinstance(node, ast.Constant) and type(node.value).__name__ == "float":
                hits.append((node.lineno, "float_const", repr(node.value)))
            elif isinstance(node, ast.Div):
                hits.append((node.lineno, "ast_div", "/"))
            elif isinstance(node, ast.Name) and node.id in ("float", "complex"):
                hits.append((node.lineno, "forbidden_type", node.id))
            elif isinstance(node, ast.Import):
                for a in node.names:
                    if a.name in ("math", "numpy", "scipy", "fractions", "decimal"):
                        hits.append((node.lineno, "forbidden_import", a.name))
            elif isinstance(node, ast.ImportFrom):
                if node.module in ("math", "numpy", "scipy", "fractions", "decimal"):
                    hits.append((node.lineno, "forbidden_import", node.module))
        print(f"AST_CHECK {pathlib.Path(p).name}: hits={len(hits)}")
        for ln, kind, val in hits[:20]:
            print(f"  line {ln}: {kind} {val}")
        total += len(hits)
    if total != 0:
        sys.exit(1)
    print("ATTN_CORE_AST_HYGIENE=PASS float_hits=0 div_hits=0")


if __name__ == "__main__":
    main()
