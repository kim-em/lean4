import Lake
open System Lake DSL

/-
A package whose `extra.o` module facet compiles, for a module `M`, a C function `dep_extra_M`
that returns the length of `M`'s name. Through `dependentNativeFacets`, Lake links it for every
module of another package that imports `Dep`.
-/

-- Declared before the package, whose configuration refers to it.
module_facet extra.o (mod : Module) : FilePath := do
  let dir := mod.pkg.buildDir / "extra"
  let cFile := dir / s!"{mod.name}.c"
  let oFile := dir / s!"{mod.name}.o"
  let sym := "dep_extra_" ++ mod.name.toString.replace "." "_"
  let srcJob ← inputTextFile mod.leanFile
  srcJob.mapM fun _ => do
    IO.FS.createDirAll dir
    IO.FS.writeFile cFile <|
      s!"#include <stdint.h>\nuint32_t {sym}(void* unit) \{ return {mod.name.toString.length}; }\n"
    compileO oFile cFile #["-fPIC"]
    return oFile

package dep where
  dependentNativeFacets := fun _ => #[`module.extra.o]

lean_lib Dep
