import Lake
open System Lake DSL

package test

require dep from "dep"

-- Imports `Dep`, so its modules get `extra.o` with no configuration.
lean_lib App

-- Does not import `Dep`, so its modules do not get `extra.o`.
lean_lib Plain

-- Lists `extra.o` itself, as a library had to before `dependentNativeFacets`;
-- the facet is linked once.
module_data extra.o : FilePath
lean_lib Explicit where
  nativeFacets := fun shouldExport =>
    #[if shouldExport then Module.oExportFacet else Module.oFacet, `module.extra.o]

-- Precompiled, so the shared library of `Pre` must include `extra.o` for `PreUse` to run it.
lean_lib Pre where
  precompileModules := true

lean_lib PreUse

lean_exe app where
  root := `Main
