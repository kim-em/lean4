import Dep

/-- Defined by the `extra.o` facet of `dep`, for this module. -/
@[extern "dep_extra_App"] opaque App.extra : Unit → UInt32

def App.value : UInt32 := Dep.base + App.extra ()
