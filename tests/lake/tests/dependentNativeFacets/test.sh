#!/usr/bin/env bash
source ../common.sh

./clean.sh

# Tests that a dependency's `dependentNativeFacets` are linked into the executables of a dependent
# that does not configure them: for its library modules that import the dependency, for its
# executable's root, and once for a library that also lists the facet in its `nativeFacets`
test_out "App: 103" exe app
test_out "Explicit: 8" exe app
test_out "Main: 4" exe app

# Tests that the facets are not built for modules that do not import the dependency,
# nor for the dependency's own modules
test_exp -f .lake/build/extra/App.o
test_exp ! -e .lake/build/extra/Plain.o
test_exp ! -e dep/.lake/build/extra/Dep.o

# Tests that the facets are part of the dependent's static library
test_run build App:static
test_cmd_out "App.o" ar t .lake/build/lib/libtest_App.a

# Tests that the facets are part of the shared library of a precompiled module,
# so the interpreter can run them
test_run build PreUse

# Tests that a dependent with a `lakefile.toml` (which cannot set `nativeFacets`) gets them too
test_out "TomlApp: 7" -d toml exe tomlApp
test_out "TomlMain: 8" -d toml exe tomlApp

# Cleanup
rm -f produced.out
