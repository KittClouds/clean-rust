"""Verify the Living Eye I inheritance archive and replay its four scripts, each alone in a new directory.

usage: python -I -B replay_archive.py <archive.zip> <new work dir> <out json>
Downloaded code: the four scripts were read first (standard library only, one JSON written beside the script).
"""
import hashlib, json, platform, subprocess, sys, zipfile
from pathlib import Path

ZIP, WORK, OUT = map(Path, sys.argv[1:4])
EXPECT_ZIP = "96d315406ee80c3c6ab3994efb27815c33bc6e91a8f00ecbe4a95208c9b4fa9f"  # pinned in the R02 receipt note
sha = lambda b: hashlib.sha256(b).hexdigest()
raw = ZIP.read_bytes()
assert sha(raw) == EXPECT_ZIP and len(raw) == 22412, "archive identity"
z = zipfile.ZipFile(ZIP)
assert z.testzip() is None
member = {Path(n).name: z.read(n) for n in z.namelist()}
manifest = json.loads(member["SHA256-MANIFEST.json"])
bad = [n for n, m in manifest.items() if sha(member[n]) != m["sha256"] or len(member[n]) != m["bytes"]]
runs = []
for script, expected, writes in (
        ("abyss_living_eye_pass_i.py", "abyss_living_eye_pass_i_results.json", "abyss_living_eye_pass_i_results.json"),
        ("abyss_living_eye_pass_ii.py", "abyss_living_eye_pass_ii_results.json", "abyss_living_eye_pass_ii_results.json"),
        ("abyss_living_eye_pass_ii_a001.py", "abyss_living_eye_pass_ii_a001_results.json", "abyss_living_eye_pass_ii_results.json"),
        ("abyss_living_eye_pass_iii.py", "abyss_living_eye_pass_iii_results.json", "abyss_living_eye_pass_iii_results.json")):
    d = WORK / script[:-3]
    d.mkdir(parents=True, exist_ok=False)
    (d / script).write_bytes(member[script])
    p = subprocess.run([sys.executable, "-I", "-B", str(d / script)], capture_output=True, cwd=WORK, timeout=3600)
    got = (d / writes).read_bytes() if (d / writes).exists() else b""
    runs.append(dict(script=script, script_sha256=sha(member[script]), exit_code=p.returncode, bytes_identical=got == member[expected],
                     identical_after_crlf_to_lf=got.replace(b"\r\n", b"\n") == member[expected],
                     output_sha256=sha(got), lf_output_sha256=sha(got.replace(b"\r\n", b"\n")), expected_sha256=sha(member[expected])))
res = dict(archive_sha256=sha(raw), archive_bytes=len(raw), members=len(member), manifest_entries=len(manifest), manifest_failures=bad,
           python=platform.python_version(), os=platform.system(), runs=runs)
OUT.write_text(json.dumps(res, indent=1), encoding="utf-8")
print(json.dumps(res, indent=1))
