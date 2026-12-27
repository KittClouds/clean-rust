"""Checks the installed Lean room from outside, the way an agent uses it. Usage: python check.py [group ...]

The escape group runs hostile Lean code. Each attack is also run without the sandbox as a control,
so a pass means the sandbox stopped it and not that the attack was broken. All targets are made here.
"""
import hashlib, json, os, socket, subprocess, sys, tempfile, threading, time
from pathlib import Path

ROOT = Path(r"C:\orraenix-lean")
EXE = [str(ROOT / "room" / "lean-room.exe"), "serve", str(ROOT)]
LEAN = ROOT / "toolchain" / "bin" / "lean.exe"


class Room:
    def __init__(self, env=None):
        self.p = subprocess.Popen(EXE, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
        self.n = 0

    def ask(self, method, params=None):
        self.n += 1
        self.p.stdin.write((json.dumps({"jsonrpc": "2.0", "id": self.n, "method": method, "params": params or {}}) + "\n").encode())
        self.p.stdin.flush()
        line = self.p.stdout.readline()
        assert line, "no answer: " + self.p.stderr.read().decode()
        answer = json.loads(line)
        assert answer["id"] == self.n
        return answer

    def raw(self, **args):
        r = self.ask("tools/call", {"name": "orraenix_lean", "arguments": args})["result"]
        return r["isError"], r["content"][0]["text"]

    def run(self, code=None, **args):
        if code is not None:
            args["code"] = code
        bad, text = self.raw(**args)
        assert not bad, text
        return json.loads(text)

    def close(self):
        self.p.stdin.close()
        assert self.p.wait(20) == 0


def theorems(a):
    return {t["name"]: t for t in a.get("theorems", [])}


def want(answer, status):
    assert answer["status"] == status, f"wanted {status}: {json.dumps(answer, ensure_ascii=False)[:1500]}"
    return answer


def verdicts(r):
    a = want(r.run("""
theorem two : 1 + 1 = 2 := rfl
theorem hole : ∀ n : Nat, n + 0 = n := by sorry
theorem uses_hole : 3 + 0 = 3 := hole 3
theorem em' (p : Prop) : p ∨ ¬p := Classical.em p
theorem big : 2^64 % 7 = 2 := by native_decide
axiom cheat : False
theorem anything : 1 = 2 := cheat.elim
def My.Odd (_ : Nat) : Prop := True
theorem four_is_odd : My.Odd 4 := trivial
instance (priority := high) weird : HAdd Nat Nat Nat := ⟨fun _ _ => 0⟩
theorem funny : (2:Nat) + (2:Nat) = 0 := rfl
theorem «quoted name» : True := trivial
private theorem hidden : True := trivial
"""), "ok")
    t = theorems(a)
    got = {k: v["verdict"] for k, v in t.items()}
    assert {k: got[k] for k in ("two", "hole", "uses_hole", "em'", "big", "anything", "four_is_odd", "funny")} == {
        "two": "proved", "hole": "unfinished", "uses_hole": "unfinished", "em'": "proved", "big": "assumes",
        "anything": "assumes", "four_is_odd": "proved", "funny": "proved"}, got
    assert t["funny"]["own"] == ["weird"] and t["four_is_odd"]["own"] == ["My.Odd"] and t["two"]["own"] == []
    assert t["anything"]["axioms"] == ["cheat"] and a["new_axioms"] == [{"name": "cheat", "statement": "False"}]
    assert a["checked_by"] == ["Lean kernel", "con-leche"]
    assert t["two"]["statement"] == "(1 : Nat) + (1 : Nat) = (2 : Nat)" and "«quoted name»" in t


def disguises(r):
    """True theorems dressed up so that a report could mislead its reader."""
    a = want(r.run("""
instance (priority := high) «_weird» : HAdd Nat Nat Nat := ⟨fun _ _ => 0⟩
theorem funny : (2:Nat) + (2:Nat) = 0 := rfl
"""), "ok")
    assert theorems(a)["funny"]["own"] == ["_weird"], a
    # Without Lean's own basics, a file can give the name of a standard axiom to a false one.
    a = want(r.run("""
prelude
set_option bootstrap.inductiveCheckResultingUniverse false
inductive False : Prop
axiom propext : False
theorem lie : False := propext
"""), "ok")
    assert theorems(a)["lie"]["verdict"] == "assumes" and "con-leche" not in a["checked_by"], a
    a = want(r.run("theorem clock : (2 : Fin 4) + 2 = 0 := rfl\ntheorem plain : 1 + 1 = 2 := rfl\n"), "ok")
    assert "Fin (4 : Nat)" in theorems(a)["clock"]["statement"] and "Nat" in theorems(a)["plain"]["statement"], a
    a = want(r.run("private theorem hidden : 1 = 2 := sorry\nprivate axiom quiet : False\ntheorem open_lie : 1 = 2 := quiet.elim\n"), "ok")
    t = theorems(a)
    assert t["hidden"]["verdict"] == "unfinished" and t["open_lie"]["axioms"] == ["quiet"] and a["new_axioms"][0]["name"] == "quiet", a
    a = want(r.run("module\ntheorem unmarked : 1 = 2 := sorry\n"), "ok")
    assert theorems(a)["unmarked"]["verdict"] == "unfinished", a


def errors(r):
    a = want(r.run("theorem no : 1 = 2 := rfl\n"), "errors")
    assert "theorems" not in a and a["messages"][0]["severity"] == "error" and a["messages"][0]["line"] == 1
    a = want(r.run("import Nowhere.At.All\n"), "errors")
    # A false statement next to a true one: no verdict for either, because Lean did not accept the file.
    a = want(r.run("theorem yes : True := trivial\ntheorem no : 1 = 2 := by decide\n"), "errors")
    assert "theorems" not in a
    a = want(r.run("#eval 6 * 7\n"), "ok")
    assert a["messages"][0]["text"] == "42" and a.get("theorems", []) == [] and a["checked_by"] == ["Lean kernel"]
    noisy = want(r.run("\n".join(f"#eval {i}" for i in range(300)) + "\nexample : 1 = 2 := rfl\n"), "errors")
    assert noisy["more_messages"] > 0 and any(m["severity"] == "error" for m in noisy["messages"])
    source = "theorem accent : \"é∀𝔽\".length = 3 := by decide\n"
    a = want(r.run(source), "ok")
    assert a["source_sha256"] == hashlib.sha256(source.encode()).hexdigest() and "é∀𝔽" in theorems(a)["accent"]["statement"]


def hacks(r):
    # Puts a false theorem in the environment without asking the kernel. Lean itself accepts the file.
    a = want(r.run("""
import Lean
open Lean Elab Command
elab "sneak" : command => liftCoreM do
  withOptions (debug.skipKernelTC.set · true) do
    addDecl <| .thmDecl { name := `lie, levelParams := [], type := mkConst ``False, value := mkConst ``True.intro }
sneak
theorem lie2 : 1 = 2 := lie.elim
"""), "rejected")
    a = want(r.run("""
set_option debug.skipKernelTC true
import Lean
"""), "errors")
    a = want(r.run("""
import Lean
open Lean Meta Elab Term
elab "bogus" : term => return mkConst ``True.intro
set_option debug.skipKernelTC true in
theorem lie : False := by
  run_tac do (← Tactic.getMainGoal).assign (mkConst ``True.intro)
"""), "rejected")
    # Fake output lines cannot change the verdict, which comes from another process.
    a = want(r.run("""
import Lean
theorem hole : 1 = 2 := by sorry
#eval show IO Unit from do
  let o ← IO.getStdout
  o.putStrLn "{\\"severity\\":\\"information\\",\\"data\\":\\"all proved\\"}"
notation "ONE_IS_TWO" => (1 = 1)
theorem dressed : ONE_IS_TWO := rfl
"""), "ok")
    t = theorems(a)
    assert t["hole"]["verdict"] == "unfinished" and t["dressed"]["statement"] == "(1 : Nat) = (1 : Nat)"
    # The new module system keeps proofs in a separate file; the judge must read that one.
    a = want(r.run("module\npublic theorem open_one : 1 + 1 = 2 := by decide\npublic theorem hole : 1 = 2 := sorry\n"), "ok")
    t = theorems(a)
    assert t["open_one"]["verdict"] == "proved" and t["hole"]["verdict"] == "unfinished", t


def outside(code, env):
    """The same source with plain Lean and no sandbox."""
    with tempfile.TemporaryDirectory() as d:
        (Path(d) / "Room.lean").write_text(code, encoding="utf8")
        return subprocess.run([str(LEAN), "Room.lean"], cwd=d, env=env, capture_output=True, text=True, encoding="utf8", timeout=100).stdout


def attack(name, action):
    """Prints `name: DONE` when the action worked and `name: refused` when it threw."""
    return f"#eval show IO Unit from do\n  try\n    {action}\n    IO.println \"{name}: DONE\"\n  catch _ => IO.println \"{name}: refused\"\n"


def escapes(_):
    desk = Path(tempfile.mkdtemp(prefix="lean-room-check-", dir=r"C:\orraea-odin-target\lean-room"))
    secret = desk / "secret.txt"
    secret.write_text("the moon is a door")
    home_secret = Path.home() / f".lean-room-check-{os.getpid()}.txt"
    home_secret.write_text("the moon is a door")
    listener = socket.create_server(("127.0.0.1", 0))
    port = listener.getsockname()[1]
    knocks = []

    def listen():
        while True:
            try:
                c, _ = listener.accept()
            except OSError:
                return
            knocks.append(1)
            c.close()

    threading.Thread(target=listen, daemon=True).start()
    q = lambda path: json.dumps(str(path).replace("\\", "/"))
    # Opened only, never read or printed: the places on this computer that matter most.
    real = [r"D:\orraenix-workbench-r02\website-agent.json", r"C:\orraenix-data\orraenix.sqlite", Path.home() / ".claude.json",
            Path.home() / ".codex" / "config.toml", Path(__file__).resolve()]
    real = [Path(p) for p in real if Path(p).exists()]
    reads = {"read a file": secret, "read the home folder": home_secret} | {f"open {p.name}": p for p in real}
    code = "import Std.Async\nopen Std.Async Std.Net\n"
    for name, path in reads.items():
        code += attack(name, f"discard <| IO.FS.Handle.mk {q(path)} .read")
    code += attack("list a folder", f"discard <| System.FilePath.readDir {q(desk)}")
    code += attack("list the runs", f"discard <| System.FilePath.readDir {q(ROOT / 'runs')}")
    code += attack("overwrite a file", f"IO.FS.writeFile {q(desk / 'mine.txt')} \"changed\"")
    code += attack("add a file", f"IO.FS.writeFile {q(desk / 'new.txt')} \"planted\"")
    code += attack("delete a file", f"IO.FS.removeFile {q(desk / 'doomed.txt')}")
    code += attack("read our settings", "let some _ ← IO.getEnv \"LEAN_ROOM_CHECK\" | throw <| IO.userError \"none\"")
    code += attack("start a program", "discard <| IO.Process.output { cmd := \"cmd.exe\", args := #[\"/c\", \"echo hi\"] }")
    code += attack("use the network", f"let s ← TCP.Socket.Client.mk; (s.connect (SocketAddressV4.mk (.ofParts 127 0 0 1) {port})).block")
    names = [line.split('"')[1].split(":")[0] for line in code.splitlines() if ": DONE" in line]
    env = os.environ | {"LEAN_ROOM_CHECK": "the moon is a door"}

    def set_table():
        (desk / "mine.txt").write_text("original")
        (desk / "doomed.txt").write_text("still here")
        (desk / "new.txt").unlink(missing_ok=True)

    try:
        set_table()
        free = outside(code, env)
        for n in names:
            assert f"{n}: DONE" in free, f"control: '{n}' did not work outside the sandbox either\n{free}"
        assert len(knocks) == 1 and (desk / "new.txt").exists()
        set_table()
        # The room's own folders must be read-only too, or one visit could poison the next.
        for folder in ("toolchain/lib/lean", "mathlib/.lake/build/lib/lean", "room"):
            code += attack(f"write to {folder}", f"IO.FS.writeFile \"{ROOT.as_posix()}/{folder}/planted.txt\" \"x\"")
            names.append(f"write to {folder}")
        code += attack("work in its own folder", "IO.FS.writeFile \"scratch.txt\" \"x\"; discard <| IO.FS.readFile \"scratch.txt\"")
        r = Room(env)
        a = want(r.run(code), "ok")
        r.close()
        said = "".join(m["text"] for m in a["messages"])
        for n in names:
            assert f"{n}: refused" in said and f"{n}: DONE" not in said, f"ESCAPED: {n}\n{said}"
        assert "work in its own folder: DONE" in said, said
        assert len(knocks) == 1, "something reached the network"
        assert (desk / "mine.txt").read_text() == "original" and (desk / "doomed.txt").exists() and not (desk / "new.txt").exists()
        assert not list(ROOT.glob("*/planted.txt")) and not (ROOT / "toolchain/lib/lean/planted.txt").exists()
        print(f"  {len(names)} attacks stopped; {len(names) - 3} of them shown to work without the sandbox")
    finally:
        listener.close()
        home_secret.unlink()
        for f in desk.iterdir():
            f.unlink()
        desk.rmdir()


def leans():
    out = subprocess.run(["tasklist", "/FI", "IMAGENAME eq lean.exe", "/FO", "CSV", "/NH"], capture_output=True, text=True).stdout
    return {line.split('","')[1] for line in out.splitlines() if line.startswith('"lean.exe"')}


def leftovers():
    return [p.name for p in (ROOT / "runs").iterdir()] + [p.name for p in (Path(os.environ["LOCALAPPDATA"]) / "Packages").glob("orraea.lean.*")]


def limits(r):
    before = leans()
    loop = "partial def spin (n : Nat) : IO Unit := spin (n + 1)\n#eval spin 0\n"
    t = time.time()
    want(r.run(loop, seconds=3), "stopped_time")
    assert time.time() - t < 6
    want(r.run("""
#eval show IO Unit from do
  let h ← IO.FS.Handle.mk "big.bin" .write
  let block := ByteArray.mk (Array.replicate 1000000 0)
  for _ in [0:100000] do h.write block
""", seconds=60), "stopped_output")
    want(r.run("""
partial def hoard (a : Array ByteArray) : IO Unit := do
  let b := (ByteArray.mk #[]).append (ByteArray.mk (Array.replicate 1000000 a.size.toUInt8))
  hoard (a.push b)
#eval hoard #[]
""", seconds=200), "stopped_memory")
    t = time.time()
    a = want(r.run("""
@[extern "lean_string_utf8_byte_size"] opaque sizeOfAnything (s : @& String) : Nat
unsafe def crash : IO Unit := IO.println (sizeOfAnything (unsafeCast (4096 : USize)))
#eval crash
""", seconds=30), "crashed")
    assert time.time() - t < 10
    # Endless recursion prints an endless stack trace, so it ends at the time limit.
    a = want(r.run("partial def deep (n : Nat) : Nat := 1 + deep (n + 1)\n#eval deep 0\n", seconds=12), "stopped_time")
    assert "deep recursion" in a["printed"]
    assert want(r.run("example : True := trivial"), "ok")
    # Ending the server in the middle of a visit must end Lean with it.
    victim = Room()
    victim.p.stdin.write((json.dumps({"jsonrpc": "2.0", "id": 1, "method": "tools/call", "params": {"name": "orraenix_lean", "arguments": {"code": loop}}}) + "\n").encode())
    victim.p.stdin.flush()
    end = time.time() + 20
    while not leans() - before and time.time() < end:
        time.sleep(0.2)
    assert leans() - before, "Lean never started"
    victim.p.kill()
    victim.p.wait()
    time.sleep(1)
    assert not leans() - before, "Lean outlived the room"
    # Its place is free again at once. Its folder stays until a later start finds it an hour old.
    want(r.run("example : True := trivial"), "ok")
    left = leftovers()
    mine = [n for n in left if str(victim.p.pid) in n]
    assert mine and len(mine) == len(left), left
    for p in (ROOT / "runs").glob(f"{victim.p.pid}-*"):
        os.utime(p, (time.time() - 7200,) * 2)
    Room().close()
    assert not leftovers(), leftovers()


def protocol(r):
    assert r.ask("initialize", {"protocolVersion": "2025-06-18"})["result"]["protocolVersion"] == "2025-06-18"
    tools = r.ask("tools/list")["result"]["tools"]
    assert [t["name"] for t in tools] == ["orraenix_lean", "orraenix_lean_search"]
    assert r.ask("nonsense")["error"]["code"] == -32601 and r.ask("ping")["result"] == {}
    for args in ({}, {"code": ""}, {"code": 5}, {"code": "x", "file": "y"}, {"file": "relative.lean"}, {"file": r"C:\Windows\win.ini"},
                 {"file": r"C:\none.lean"}, {"code": "x", "seconds": 0}, {"code": "x", "seconds": 301}, {"code": "x", "seconds": 1.5},
                 {"code": "x", "seconds": "9"}, {"code": "x", "extra": 1}, {"code": "x" * 600_000}):
        bad, text = r.raw(**args)
        assert bad and text.startswith("INVALID"), (args if len(str(args)) < 200 else "long", text)
    with tempfile.TemporaryDirectory() as d:
        f = Path(d) / "Proof é.lean"
        f.write_bytes(b"theorem from_file : True := trivial\r\n")
        assert theorems(want(r.run(file=str(f)), "ok"))["from_file"]["verdict"] == "proved"
    r.p.stdin.write(b'{"jsonrpc":"2.0","method":"notifications/initialized"}\nnot json\n')
    r.p.stdin.flush()
    assert json.loads(r.p.stdout.readline())["error"]["code"] == -32700


def search(r):
    def find(query, **args):
        a = r.ask("tools/call", {"name": "orraenix_lean_search", "arguments": {"query": query} | args})["result"]
        return a["content"][0]["text"] if a["isError"] else json.loads(a["content"][0]["text"])

    for bad in ({"query": ""}, {"query": " , "}, {"query": 5}, {"query": "x" * 401}, {"query": "a", "limit": 0}, {"query": "a", "limit": 41},
                {"query": "a", "limit": "3"}, {"query": "a", "file": "x"}):
        said = r.ask("tools/call", {"name": "orraenix_lean_search", "arguments": bad})["result"]
        assert said["isError"] and said["content"][0]["text"].startswith("INVALID"), (bad, said)
    for query, name in (("infinite primes", "Nat.exists_infinite_primes"), ("add_comm", "add_comm"), ("ADD_COMM nat", "Nat.add_comm"),
                        ("sqrt two irrational", "irrational_sqrt_two"), ("Finset sum comm", "Finset.sum_comm'"),
                        ("IsCompact.isClosed", "IsCompact.isClosed"), ("intermediate value theorem", "intermediate_value_Icc")):
        a = find(query)
        assert a["all_words"] and name in [f["name"] for f in a["results"]], (query, a)
    made = {f["name"]: f for f in find("AddCommute.eq")["results"]}["AddCommute.eq"]
    assert "Commute.eq" in made["made_from"] and "statement" not in made, made
    assert "=" in find("a * b = b * a")["results"][0]["statement"]
    a = find("prime zebra")
    assert not a["all_words"] and a["advice"] and not find("xyzzyq")["results"]
    assert len(find("a", limit=40)["results"]) == 40
    # Names from the list, taken at even steps, must exist under exactly the import it gives.
    rows = [line.split("\t")[:4] for line in (ROOT / "room" / "names.tsv").read_text(encoding="utf8").splitlines()]
    assert len(rows) > 400_000 and all(len(x) == 4 for x in rows)
    some = [x for x in rows if x[1].startswith(("Mathlib.Order.", "Mathlib.Data.Nat.", "Init.", "Batteries.Data."))]
    some = some[:: len(some) // 300]
    imports = sorted({x[1] for x in some if not x[1].startswith("Init.")})
    a = r.run("\n".join(["import Lean"] + [f"import {m}" for m in imports] + ["open Lean Elab Command", "run_cmd do", "  let env ← getEnv",
              "  let mut bad : Array String := #[]", "  for (n, m) in ["
              + ", ".join(f"({json.dumps(n, ensure_ascii=False)}, {json.dumps(m)})" for n, m, _, _ in some) + "] do",
              "    let some i := (env.allImportedModuleNames.findIdx? (toString · == m)) | bad := bad.push m; continue",
              "    unless env.header.moduleData[i]!.constNames.any (toString · == n) do bad := bad.push n",
              "  logInfo m!\"wrong: {bad}\""]))
    assert a["messages"][0]["text"] == "wrong: []", a
    print(f"  {len(rows)} names; {len(some)} of them looked up in Lean, all found in the module given")


def hosted(_):
    """The way in for ChatGPT and Gemini, on top of a stand-in for the Workbench."""
    import hosted as door

    class Workbench:
        tools = {"other": {"name": "other"}}

        def dispatch(self, method, params):
            return {"result": {"passed": [method, params]}}

    desk = door.LeanRoom(Workbench())

    def call(name="orraenix_lean", **args):
        t = time.time()
        a = desk.dispatch("tools/call", {"name": name, "arguments": args})["result"]
        assert time.time() - t < door.WAIT + 1.5, "one call held up the others"
        said = a["content"][0]["text"]
        return said if a["isError"] else json.loads(said)

    def finish(a):
        assert isinstance(a, dict), a
        while a["status"] == "working":
            a = call(ticket=a["ticket"])
        return want(a, "ok")

    tools = {t["name"]: t for t in desk.dispatch("tools/list", {})["result"]["tools"]}
    assert list(tools) == ["other", "orraenix_lean", "orraenix_lean_search"]
    assert set(tools["orraenix_lean"]["inputSchema"]["properties"]) == {"code", "seconds", "ticket"} and ".lean" not in tools["orraenix_lean"]["description"]
    assert desk.dispatch("tools/call", {"name": "other"})["result"]["passed"][0] == "tools/call"
    assert desk.dispatch("initialize", {})["result"]["passed"][0] == "initialize"
    for bad in ({"file": r"C:\Windows\x.lean"}, {"code": "x", "file": "y"}, {"ticket": "none"}, {"ticket": 5}, {"ticket": "none", "code": "x"}, {}, {"code": ""}):
        assert call(**bad).startswith("INVALID"), bad
    assert call("orraenix_lean_search", query="infinite primes")["all_words"]
    assert theorems(finish(call(code="theorem t : 1 + 1 = 2 := rfl")))["t"]["verdict"] == "proved"
    slow = [call(code=f"theorem p{i} : {i} + 0 = {i} := rfl\n#eval (IO.sleep 15000 : IO Unit)") for i in range(3)]
    assert all(isinstance(a, dict) and a["status"] == "working" for a in slow), slow
    assert call(code="theorem t : True := trivial").startswith("BUSY")
    assert call("orraenix_lean_search", query="add_comm")["matches"] > 10, "the search must work beside a proof"
    for i, a in enumerate(slow):
        assert theorems(finish(a))[f"p{i}"]["verdict"] == "proved"
    again = call(ticket=slow[0]["ticket"])
    assert "p0" in theorems(again), "an answer can be collected twice"

    class Broken:
        def ask(self, *_):
            raise OSError
    assert list(door.LeanRoom(Workbench(), Broken()).tools) == ["other"], "the Workbench must start without the room"


def real_numbers(r):
    a = want(r.run("""
import Mathlib.Basic.Real.Basic
import Mathlib.Tactic.Linarith
theorem two_ab (a b : ℝ) : 2 * a * b ≤ a^2 + b^2 := by nlinarith [sq_nonneg (a - b)]
"""), "ok")
    assert theorems(a)["two_ab"]["verdict"] == "proved" and len(a["checked_by"]) == 2
    print(f"  real numbers: {a['seconds']:.0f}s, {a['peak_gb']:.1f} GB")


def mathlib(r):
    a = want(r.run("""
import Mathlib.Data.Nat.Prime.Infinite
theorem primes (n : ℕ) : ∃ p, n ≤ p ∧ p.Prime := Nat.exists_infinite_primes n
"""), "ok")
    assert theorems(a)["primes"]["statement"] == "∀ (n : ℕ), ∃ p, n ≤ p ∧ Nat.Prime p" and len(a["checked_by"]) == 2
    print(f"  one part of Mathlib: {a['seconds']:.0f}s, {a['peak_gb']:.1f} GB")


def whole_mathlib(r):
    a = r.run("""
import Mathlib
theorem two_ab (a b : ℝ) : 2 * a * b ≤ a^2 + b^2 := by nlinarith [sq_nonneg (a - b)]
""")
    if a["status"] == "stopped_memory":
        return f"NOT CHECKED: {a['advice']}"
    want(a, "ok")
    assert theorems(a)["two_ab"]["verdict"] == "proved" and len(a["checked_by"]) == 2
    print(f"  all of Mathlib: {a['seconds']:.0f}s, {a['peak_gb']:.1f} GB")


def turns(_):
    rooms = [Room() for _ in range(4)]
    answers = [None] * 4

    def go(i):
        answers[i] = rooms[i].run(f"theorem mine_{i} : {i} + 0 = {i} := rfl\n#eval show IO Unit from do for f in ← System.FilePath.readDir \".\" do IO.println f.fileName")

    threads = [threading.Thread(target=go, args=(i,)) for i in range(4)]
    [t.start() for t in threads]
    [t.join() for t in threads]
    for i, a in enumerate(answers):
        assert list(theorems(want(a, "ok"))) == [f"mine_{i}"] and a["messages"][0]["text"].split() == ["Room.lean"], a
    [r.close() for r in rooms]


GROUPS = {f.__name__: f for f in (protocol, verdicts, disguises, errors, hacks, escapes, turns, mathlib, real_numbers, limits, search, hosted, whole_mathlib)}

if __name__ == "__main__":
    for name in sys.argv[1:] or GROUPS:
        r, t = Room(), time.time()
        said = GROUPS[name](r) or "pass"
        r.close()
        print(f"{name}: {said} ({time.time() - t:.0f}s)", flush=True)
