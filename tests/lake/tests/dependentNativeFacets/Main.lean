import App
import Plain
import Explicit

/-- The executable's root imports `Dep` (transitively), so it gets `extra.o` too. -/
@[extern "dep_extra_Main"] opaque mainExtra : Unit → UInt32

def main : IO Unit := do
  IO.println s!"App: {App.value}"
  IO.println s!"Explicit: {Explicit.extra ()}"
  IO.println s!"Main: {mainExtra ()}"
  IO.println Plain.msg
