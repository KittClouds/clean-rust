/-
Lists every public declaration of Lean's basics, Batteries and Mathlib, for the room's search.

    index <install folder> <out file> <part> <parts>

Names and places come from the compiled libraries, so each name exists and each import is right.
The statement and its comment are read from the source at that place. One line per declaration:
name, module, line, flags, statement, comment, separated by tabs. Flags: d deprecated, g generated
(the text is what it was made from, for example the multiplicative form of an additive theorem).
-/
import Lean
open Lean System

/-- One line of text, without tabs, cut at `n` bytes or so. -/
def flat (s : String) (n : Nat) : String := Id.run do
  let mut out := ""
  let mut space := false
  for c in s do
    if c.isWhitespace then space := !out.isEmpty; continue
    if out.utf8ByteSize > n then return out ++ " …"
    if space then out := out.push ' '; space := false
    out := out.push c
  return out

/-- The end of a declaration's statement: `:=`, `where` or a first `|`, outside every bracket. -/
def statementOf (s : String) : String := Id.run do
  let mut out := ""
  let mut depth := 0
  let mut lineStart := false
  for c in s do
    if "([{⟨⦃".contains c then depth := depth + 1
    if ")]}⟩⦄".contains c then depth := depth - 1
    if depth == 0 then
      if c == '=' && out.endsWith ":" then return (out.dropEnd 1).toString
      if c == '|' && lineStart then return out
      if c.isWhitespace && (out.endsWith " where" || out.endsWith "\nwhere") then return (out.dropEnd 5).toString
    if c == '\n' then lineStart := true else if !c.isWhitespace then lineStart := false
    out := out.push c
  return out

/-- Splits a declaration's source into its comment, its attributes and the rest. -/
partial def peel (s : String) (doc attrs : String) : String × String × String := Id.run do
  let s := s.trimAsciiStart.toString
  if s.startsWith "/--" then
    let parts := (s.drop 3).toString.splitOn "-/"
    return peel ("-/".intercalate parts.tail) parts.head! attrs
  if s.startsWith "--" then
    return peel ("\n".intercalate (s.splitOn "\n").tail) doc attrs
  if s.startsWith "@[" then
    let mut depth := 0
    let mut a := ""
    for c in (s.drop 1).toString do
      a := a.push c
      if c == '[' then depth := depth + 1
      if c == ']' then
        depth := depth - 1
        if depth == 0 then break
    return peel (s.drop (1 + a.length)).toString doc (attrs ++ a)
  return (doc, attrs, s)

def introducers : List String := ["theorem", "lemma", "def", "abbrev", "instance", "structure", "class", "inductive",
  "opaque", "axiom", "alias"]

/-- Whether this source writes down `name` itself. If not, Lean generated the name from it. -/
def writes (text name short : String) : Bool := Id.run do
  let words := text.splitToList Char.isWhitespace |>.filter (!·.isEmpty)
  let some i := words.findIdx? (introducers.contains ·) | return (text.splitOn short).length > 1
  let rest := (words.drop (i + 1)).dropWhile (introducers.contains ·)
  if words[i]! == "alias" then return (text.splitOn short).length > 1
  let some written := rest.head? | return false
  let written := (written.takeWhile (fun (c : Char) => !"({[:⦃".contains c)).toString
  let written := if written.endsWith "." then (written.dropEnd 1).toString else written
  let written := if written.startsWith "_root_." then (written.drop 7).toString else written
  return !written.isEmpty && ("." ++ name).endsWith ("." ++ written)

/-- One module. The answer holds nothing from the compiled files, so the caller can let them go. -/
@[noinline] unsafe def one (compiled source : FilePath) (module : String) (out : IO.FS.Handle) : IO (Nat × Array CompactedRegion) := do
  let mut files := #[compiled]
  let server := OLeanLevel.server.adjustFileName compiled
  if ← server.pathExists then files := files.push server
  let parts ← readModuleDataParts files
  let lines := ((← IO.FS.readFile source).splitOn "\n").toArray
  let mut places : Std.HashMap String (Nat × Nat) := {}
  for (data, _) in parts do
    for (ext, entries) in data.entries do
      if ext == declRangeExt.toPersistentEnvExtension.name then
        for e in entries do
          let (n, r) : Name × DeclarationRanges := unsafeCast e
          places := places.insert (toString n) (r.range.pos.line, r.range.endPos.line)
  let spans := places.valuesArray
  let mut count := 0
  let some (visible, _) := parts[0]? | return (0, #[])
  for n in visible.constNames do
    if isPrivateName n || n.isInternalDetail then continue
    let name := toString n
    let some (first, last) := places[name]? | continue
    let short := match n with | .str _ s => s | _ => name
    -- A generated declaration points at the attribute that made it: show the declaration around it.
    let (first, last) := Id.run do
      let mut wide := (first, last)
      let written := "\n".intercalate (lines.extract (first - 1) last).toList
      if (written.splitOn short).length > 1 && last > first then return wide
      for (a, b) in spans do
        if a ≤ wide.1 && wide.2 ≤ b && b - a < 400 then wide := (a, b)
      return wide
    let text := "\n".intercalate (lines.extract (first - 1) last).toList
    let (doc, attrs, rest) := peel text "" ""
    let mut flags := ""
    if (attrs.splitOn "deprecated").length > 1 then flags := flags ++ "d"
    let statement := if rest.startsWith "alias" then rest else statementOf rest
    if !writes rest name short then flags := flags ++ "g"
    out.putStrLn s!"{name}\t{module}\t{first}\t{flags}\t{flat statement 700}\t{flat doc 300}"
    count := count + 1
  return (count, parts.map (·.2))

unsafe def main (args : List String) : IO UInt32 := do
  let [root, file, part, parts] := args | IO.eprintln "usage: index <install folder> <out file> <part> <parts>"; return 2
  let (some part, some parts) := (part.toNat?, parts.toNat?) | return 2
  let lean := FilePath.mk root / "toolchain"
  let mathlib := FilePath.mk root / "mathlib"
  let batteries := mathlib / ".lake" / "packages" / "batteries"
  let out ← IO.FS.Handle.mk file .write
  let mut total := 0
  let mut turn := 0
  for (library, compiled, source) in #[
      ("Init", lean / "lib" / "lean", lean / "src" / "lean"),
      ("Std", lean / "lib" / "lean", lean / "src" / "lean"),
      ("Batteries", batteries / ".lake" / "build" / "lib" / "lean", batteries),
      ("Mathlib", mathlib / ".lake" / "build" / "lib" / "lean", mathlib)] do
    let mut count := 0
    let mut modules := 0
    for f in (← (source / library).walkDir).qsort (·.toString < ·.toString) do
      unless f.extension == some "lean" do continue
      turn := turn + 1
      unless turn % parts == part do continue
      let path := f.components.drop source.components.length
      let module := ((".".intercalate path).dropEnd 5).toString
      let olean := (path.foldl (· / ·) compiled).withExtension "olean"
      unless ← olean.pathExists do continue
      let (n, regions) ← one olean f module out
      for r in regions.reverse do r.free
      count := count + n
      modules := modules + 1
    IO.println s!"{library}: {count} declarations in {modules} modules"
    total := total + count
  return if total > 0 then 0 else 1
