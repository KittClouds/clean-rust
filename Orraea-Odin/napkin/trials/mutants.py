"""Plants one fault at a time in a copy of the shaders; the comparison with the processor has to notice every one."""
import pathlib, shutil, subprocess, sys
from concurrent.futures import ThreadPoolExecutor
here, out = pathlib.Path(__file__).resolve().parent.parent, pathlib.Path(sys.argv[1])
# A fault must still let every loop end: one that did not hung the driver for all programs on the card.
FAULTS = [
    ("common.glsl", "a & (b | c)", "a & (b ^ c)"), ("common.glsl", "z >> 27", "z >> 28"), ("common.glsl", "good && !covered", "good && covered"),
    ("wiring.comp", "if (score > best) { best = score; table = tab; chosen = (1u << p) | (1u << q); }", "if (score >= best) { best = score; table = tab; chosen = (1u << p) | (1u << q); }"),
    ("wiring.comp", "2u * ones > all", "2u * ones >= all"), ("wiring.comp", "chosen == want && table == right", "chosen == want"),
    ("wiring.comp", "yb - yab, yab)", "yb - yab, ya)"), ("echo.comp", "b < a", "b > a"), ("echo.comp", "14u, 16u", "14u, 17u"),
    ("heal.comp", "!tie && ", ""), ("heal.comp", "6u, 4u), Q", "6u, 5u), Q"), ("heal.comp", "min(factor(3), 7u - factor(2))", "min(factor(3), 6u - factor(2))"),
    ("liar.comp", "known ? 3u : 4u", "known ? 4u : 4u"), ("liar.comp", "size / 4u", "size / 4u - 1u"), ("liar.comp", "ties = 1u", "ties = 2u"),
]

def one(job):
    i, (name, old, new) = job
    d = out / f"m{i:02}"
    shutil.copytree(here / "shaders", d / "shaders", dirs_exist_ok=True)
    f = d / "shaders" / name
    text = f.read_text()
    assert old in text, (name, old)
    f.write_text(text.replace(old, new, 1))
    (d / "spv").mkdir(exist_ok=True)
    for c in (d / "shaders").glob("*.comp"):
        subprocess.run(["glslc", "--target-env=vulkan1.3", "-O", str(c), "-o", str(d / "spv" / (c.stem + ".spv"))], check=True)
    r = subprocess.run([sys.argv[2], "parity", "64", str(d / "spv"), str(d / "rows.tsv")], capture_output=True, text=True)
    return name, old, new, r.returncode, [x for x in r.stdout.splitlines() if x.startswith("PARITY")]

with ThreadPoolExecutor(3) as p:
    done = list(p.map(one, enumerate(FAULTS)))
for r in done:
    print("NOTICED" if r[3] == 1 and r[4] else "MISSED ", *r)
missed = sum(not (r[3] == 1 and r[4]) for r in done)
print(f"FAULTS {len(done)} MISSED {missed}")
sys.exit(missed > 0)
