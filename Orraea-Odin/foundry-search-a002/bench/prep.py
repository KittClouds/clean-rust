"""Make a throwaway source tree for the Foundry benchmark.

python prep.py <out_dir> <count> : copies <count> .odin/.rs/.py files picked by path hash, so the smaller
sets are subsets of the larger ones. Docs, fixtures, evidence, corpora and anything named like story text are
left out. Paths are shortened: the repository's own exceed the Windows limit.
"""
import hashlib, os, re, shutil, subprocess, sys

out, count = os.path.abspath(sys.argv[1]), int(sys.argv[2])
if "foundry-target" not in out.replace("\\", "/").lower():
    sys.exit("the output must be under C:\\foundry-target")
here = os.path.dirname(os.path.abspath(__file__))
root = subprocess.check_output(["git", "-C", here, "rev-parse", "--show-toplevel"], text=True).strip()
names = subprocess.check_output(["git", "-C", root, "ls-files", "-z", "--", "*.odin", "*.rs", "*.py"]).decode("utf8").split("\0")
skip = re.compile(r"(^|/)(docs|fixtures|testdata|corpus|corpora|hall|evidence|vendor)(/|$)|chapter|story", re.I)
picked = sorted((hashlib.blake2b(n.encode(), digest_size=8).hexdigest(), n) for n in names if n and not skip.search(n))
shutil.rmtree(out, ignore_errors=True)
os.makedirs(os.path.join(out, ".git", "refs", "heads"))
open(os.path.join(out, ".git", "HEAD"), "w").write("ref: refs/heads/bench\n")
open(os.path.join(out, ".git", "refs", "heads", "bench"), "w").write("0" * 40 + "\n")
done = size = 0
for h, n in picked:
    if done == count:
        break
    src = "\\\\?\\" + os.path.join(root, n).replace("/", "\\")
    try:
        data = open(src, "rb").read()
    except OSError:
        continue
    if not data or len(data) > 1 << 20:
        continue
    d = os.path.join(out, "d%03d" % (done // 60))
    os.makedirs(d, exist_ok=True)
    stem, ext = os.path.splitext(os.path.basename(n))
    open(os.path.join(d, stem[:40] + "_" + h[:6] + ext), "wb").write(data)
    done += 1
    size += len(data)
print("%d files, %.1f MB in %s" % (done, size / 1e6, out))
