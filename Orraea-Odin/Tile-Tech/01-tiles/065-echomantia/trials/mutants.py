"""Breaks one line at a time in a private copy, rebuilds, and checks that the gates, the tamper sweep, the unit tests or
the independent checker notice. A fault that does not compile does not count as noticed.
Usage: python -I -B mutants.py WORK_DIR ODIN_EXE"""
import concurrent.futures, pathlib, shutil, subprocess, sys

PKG = pathlib.Path(__file__).resolve().parent.parent
WORK, ODIN = pathlib.Path(sys.argv[1]), sys.argv[2]
SIGNAL, SPECTRAL, APERTURE, CHART, TYPES, STORE = ("src/echo_signal.odin", "src/echo_spectral.odin", "src/echo_aperture.odin",
    "src/echo_chart.odin", "src/echo_types.odin", "cold/echo_store.odin")
# The first round (34 of 36) held two changes that turned out to be harmless and were replaced:
# "<=" for "<" in the half-space test (the two ends of an edge are never equally far in a two-colourable graph), and
# leaving the mean in the Fiedler vector (a common offset does not change the order of the ports).
FAULTS = [
    ("split_step_not_halved", SIGNAL, "return sum >> 1", "return sum"),
    ("wave_forgets_previous", SIGNAL, "return sum - prev", "return sum + prev"),
    ("damping_rounds_down", SIGNAL, "bias := i32(1) << (shift - 1)", "bias := i32(0) << (shift - 1)"),
    ("range_not_halved", SIGNAL, "r.est_lag_or_rad = res.tick >> 1", "r.est_lag_or_rad = res.tick"),
    ("wrong_shift_register_tap", SIGNAL, "(state >> 2)", "(state >> 1)"),
    ("matched_filter_sign", SIGNAL, "(window[i] ~ m) - m", "(window[i] ~ m) + m"),
    ("butterfly_swapped", SIGNAL, "a + high[i], a - high[i]", "a - high[i], a + high[i]"),
    ("saturation_not_reported", SIGNAL, "return 32767, true", "return 32767, false"),
    ("mod257_fold", SPECTRAL, "+ i32(x >> 16)", "- i32(x >> 16)"),
    ("barrett_no_correction", SPECTRAL, "if r >= 263 {", "if r > 263 {"),
    ("inverse_table_entry", SPECTRAL, "0, 1, 129,", "0, 1, 128,"),
    ("recurrence_growth_rule", SPECTRAL, "grow := order << 1 <= n", "grow := order << 1 < n"),
    ("certificate_too_eager", SPECTRAL, "(res.order << 1) + 1 <= len(s) &&", "(res.order << 1) <= len(s) &&"),
    ("drift_called_short", SPECTRAL, "len(s) >= (order_bound << 1) + 1", "len(s) >= (order_bound << 2) + 1"),
    ("silence_certified", SPECTRAL, "case res.order == 0:", "case res.order < 0:"),
    ("rollout_sign", SPECTRAL, "ahead[t] = u16(257 - r) if r != 0 else 0", "ahead[t] = u16(r)"),
    ("squared_aperture_is_linear", APERTURE, "Drive_Law.SQUARED if", "Drive_Law.LINEAR if"),
    ("trace_skips_a_neighbour", APERTURE, "for rest := lit; rest != 0;", "for rest := lit & (lit - 1); rest != 0;"),
    ("pulse_probe_not_billed", APERTURE, "\t\tbilled^ += 1\n\t\tmass,", "\t\tmass,"),
    ("flash_not_billed", APERTURE, "\tbilled^ += 1\n\tlit, ok =", "\tlit, ok ="),
    ("sameness_claimed_unproved", APERTURE, "r.flags |= ECHO_FLAG_ISO_REFUSED", "r.flags |= ECHO_FLAG_SAT_HIT"),
    ("odd_cycle_ignored", CHART, "if dist[0][u] == dist[0][lowest_port(rest)] {", "if dist[0][u] + 9 == dist[0][lowest_port(rest)] {"),
    ("isometry_not_checked", CHART, "!= dist[u][v] {", "> 64 + dist[u][v] {"),
    ("cut_classes_merged", CHART, "if c == far {", "if c & far == far {"),
    ("greedy_accepts_sideways", CHART, "if d < left {", "if d <= left + 1 {"),
    ("fiedler_sign", CHART, "sum += v[lowest_port(rest)]", "sum -= v[lowest_port(rest)]"),
    ("cut_compared_backwards", CHART, "cut * best.bal < best.cut * bal", "cut * best.bal > best.cut * bal"),
    ("audible_shell_too_near", CHART, "shell := (t_diff - 1) >> 1", "shell := (t_diff - 2) >> 1"),
    ("audible_shell_too_far", CHART, "shell := (t_diff - 1) >> 1", "shell := (t_diff + 1) >> 1"),
    ("one_sided_repair", CHART, "work.adj[lowest_port(rest)] ~= u64(1) << u", "work.adj[lowest_port(rest)] ~= 0"),
    ("stops_after_one_repair", CHART, "\t\tif !found {\n\t\t\treturn .REFUSED_NON_LINEAR_DRIFT", "\t\tif found {\n\t\t\treturn status\n\t\t}\n\t\tif !found {\n\t\t\treturn .REFUSED_NON_LINEAR_DRIFT"),
    ("stale_labels_kept", CHART, "\t\twork.coords = {}\n", "\t\twork.coords[0] = 0\n"),
    ("seal_skips_a_word", TYPES, "if i != 2 {", "if i != 2 && i != 5 {"),
    ("file_seal_ignored", STORE, "string(seal[:]) != string(data[len(data) - SEAL:])", "string(seal[:]) == string(data[:SEAL])"),
    ("chain_not_checked", STORE, "|| r.origin_root != echo.receipt_root(thread.root, &r)", ""),
    ("chart_digest_not_checked", STORE, "|| chart.last.aux_digest != echo.chart_digest(chart)", ""),
]
VET = ["-vet", "-vet-nil-deref", "-vet-uninitialized", "-warnings-as-errors"]


def run(*command):
    try:
        return subprocess.run(command, capture_output=True, text=True, timeout=120).returncode
    except subprocess.TimeoutExpired:
        return "timeout"


def attempt(fault):
    name, path, old, new = fault
    home = WORK / name
    shutil.rmtree(home, ignore_errors=True)
    for part in ("src", "cold", "cli", "world", "gates", "tests"):
        shutil.copytree(PKG / part, home / part)
    if path:
        text = (home / path).read_text(encoding="utf8")
        if text.count(old) != 1:
            return name, f"the line to break was found {text.count(old)} times", False
        (home / path).write_text(text.replace(old, new), encoding="utf8", newline="\n")
    exe = str(home / "echo.exe")
    if run(ODIN, "build", str(home / "cli"), "-o:speed", *VET, "-out:" + exe) != 0:
        return name, "does not compile", False
    out = str(home / "out")
    if run(exe, "--out-dir", out) != 0:
        return name, "gates", True
    if run(sys.executable, "-I", "-B", str(PKG / "oracles/verify_echo.py"), out) != 0:
        return name, "independent checker", True
    if run(exe, "--out-dir", out, "--tamper-sweep") != 0:
        return name, "tamper sweep", True
    tests = str(home / "tests.exe")
    if run(ODIN, "build", str(home / "tests"), "-build-mode:test", *VET, "-out:" + tests) != 0:
        return name, "tests do not compile", False
    if run(tests) != 0:
        return name, "unit tests", True
    return name, "nothing", False


with concurrent.futures.ThreadPoolExecutor(8) as pool:
    results = list(pool.map(attempt, [("clean_control", None, None, None)] + FAULTS))
control, faults = results[0], results[1:]
for name, by, caught in faults:
    print(f"{'CAUGHT' if caught else 'MISSED'} {name}: {by}")
clean = control[1] == "nothing"
print(f"CLEAN_CONTROL={'PASS' if clean else 'FAIL ' + control[1]} FAULTS_CAUGHT={sum(c for _, _, c in faults)}/{len(faults)}")
shutil.rmtree(WORK, ignore_errors=True)
sys.exit(0 if clean and all(c for _, _, c in faults) else 1)
