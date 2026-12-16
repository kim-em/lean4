import TomlApp

@[extern "dep_extra_TomlMain"] opaque mainExtra : Unit → UInt32

def main : IO Unit := do
  IO.println s!"TomlApp: {TomlApp.extra ()}"
  IO.println s!"TomlMain: {mainExtra ()}"
