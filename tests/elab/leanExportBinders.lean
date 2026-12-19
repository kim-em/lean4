import LeanExport.Basic
import LeanExport.Parse

/-!
Tests that the `LeanExport` writer keeps expressions apart that are alpha-equivalent but differ
in binder names or binder info. `Expr`'s `BEq` ignores both, so keying the expression caches by
it exported the second conjunct below with the first one's binder info.
-/

open Lean

/-- A type whose two conjuncts differ only in binder info (`{a}` vs `(a)`). -/
theorem mixedBinders : (∀ {a : Prop}, a → a) ∧ (∀ (a : Prop), a → a) :=
  ⟨fun h => h, fun _ h => h⟩

/-- A type whose two conjuncts differ only in binder names. -/
theorem mixedNames : (∀ (a : Prop), a → a) ∧ (∀ (b : Prop), b → b) :=
  ⟨fun _ h => h, fun _ h => h⟩

/-- Exports `c` with its dependencies, reads the export back and compares `c`'s type. -/
def roundTrip (c : Name) : CoreM Unit := do
  let env ← getEnv
  let buf ← IO.mkRef ({} : IO.FS.Stream.Buffer)
  let _ ← IO.FS.withIsolatedStreams (isolateStderr := false) do
    let old ← IO.setStdout (.ofBuffer buf)
    try LeanExport.dumpEnv env (some [c]) finally discard <| IO.setStdout old
  let exported ← LeanExport.parseStream (.ofBuffer (← IO.mkRef { data := (← buf.get).data }))
  let some ci := env.find? c | throwError "{c} not found"
  let some ci' := exported.constMap[c]? | throwError "{c} not exported"
  IO.println s!"{c}: {ci.type.equal ci'.type}"

/-- info: mixedBinders: true -/
#guard_msgs in
#eval roundTrip ``mixedBinders

/-- info: mixedNames: true -/
#guard_msgs in
#eval roundTrip ``mixedNames
