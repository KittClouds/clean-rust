/-
Reads a compiled proof and says what it really proves.

    judge Room.olean Room.ndjson

None of the author's own notation, tactics or settings are loaded here. The kernel checks every
new declaration again on top of the untouched libraries, and the statements are printed from the
checked declarations. The proved theorems, with all they rest on, are written to the second file
for a second checker. The last line of the output is one JSON object.
-/
import Lean
import LeanExport.Basic
open Lean

/-- Everything among the new declarations that `start` leans on, and the library names it touches. -/
partial def reach (new : Std.HashMap Name ConstantInfo) (start : Array Name) : NameSet × NameSet := Id.run do
  let mut own : NameSet := {}
  let mut library : NameSet := {}
  let mut todo := start
  while h : todo.size > 0 do
    let n := todo[todo.size - 1]
    todo := todo.pop
    if own.contains n || library.contains n then continue
    let some c := new[n]? | library := library.insert n; continue
    own := own.insert n
    todo := todo ++ c.type.getUsedConstants
    if let some v := c.value? (allowOpaque := true) then todo := todo ++ v.getUsedConstants
    if let .inductInfo i := c then todo := todo ++ i.ctors.toArray
  return (own, library)

/-- The name as the author wrote it. -/
def plain (n : Name) : String := toString (privateToUserName n)

def shorten (s : String) (n : Nat) : String :=
  if s.length ≤ n then s else (s.take n).toString ++ " …"

def inEnv (env : Environment) (x : MetaM α) : IO α := do
  -- Numbers and coercions show their types: `2 + 2 = 0` is true in clock arithmetic.
  let options := ({} : Options).setBool `pp.fullNames true |>.setBool `pp.numericTypes true |>.setBool `pp.coercions.types true
  let core : Core.Context := { fileName := "judge", fileMap := default, options, maxHeartbeats := 0 }
  let (a, _) ← x.run'.toIO core { env }
  return a

unsafe def judge (file out : System.FilePath) : IO Json := do
  initSearchPath (← findSysroot)
  enableInitializersExecution
  let mut files := #[file]
  for level in [OLeanLevel.server, OLeanLevel.private] do
    let f := level.adjustFileName file
    if ← f.pathExists then files := files.push f
  let parts ← readModuleDataParts files
  let some (head, _) := parts[0]? | throw <| IO.userError "no module data"
  let some (data, _) := parts.back? | throw <| IO.userError "no module data"
  let mut new : Std.HashMap Name ConstantInfo := {}
  for c in data.constants do new := new.insert c.name c
  let libraries ← importModules head.imports {} (loadExts := true)
  let env ←
    try pure <| Environment.ofKernelEnv (← libraries.toKernelEnv.replay new)
    catch e => return json% { rejected: $(toString e) }
  let mut theorems : Array Json := #[]
  let mut axioms : Array Json := #[]
  let mut proved : List Name := []
  let names := data.constNames.filter (fun n => !(privateToUserName n).isInternalDetail) |>.qsort Name.lt
  for n in names do
    let some c := new[n]? | continue
    let isTheorem := c matches .thmInfo _
    unless isTheorem || c matches .axiomInfo _ do continue
    let statement ← inEnv env do return shorten (toString (← Meta.ppExpr c.type)) 3000
    if !isTheorem then
      axioms := axioms.push <| json% { name: $(plain n), statement: $statement }
      continue
    let (own, library) := reach new #[n]
    let mut leans : NameSet := {}
    for m in own do if new[m]? matches some (.axiomInfo _) then leans := leans.insert m
    for m in library do
      for a in ← inEnv libraries (collectAxioms m) do leans := leans.insert a
    let (said, _) := reach new c.type.getUsedConstants
    -- An axiom made in this file is never a standard one, whatever it is called.
    let strange := leans.toArray.filter fun a => new.contains a || !#[``propext, ``Classical.choice, ``Quot.sound].contains a
    let verdict := if strange.contains ``sorryAx then "unfinished" else if strange.isEmpty then "proved" else "assumes"
    if verdict == "proved" then proved := n :: proved
    theorems := theorems.push <| json% {
      name: $(plain n), statement: $statement, verdict: $verdict,
      axioms: $(leans.toArray.map plain), own: $(said.toArray.map plain) }
  if !proved.isEmpty then
    let h ← IO.FS.Handle.mk out .write
    IO.withStdout (.ofHandle h) <| LeanExport.dumpEnv env proved
  return json% { theorems: $theorems, axioms: $axioms, declarations: $(data.constants.size) }

unsafe def main (args : List String) : IO UInt32 := do
  let [file, out] := args | IO.eprintln "usage: judge <file.olean> <export.ndjson>"; return 2
  try IO.println (← judge file out).compress; return 0
  catch e => IO.println (json% { failed: $(toString e) }).compress; return 1
