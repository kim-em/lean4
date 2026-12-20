/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Sebastian Ullrich
-/
module

prelude
public import Init.Data.Nat.Big.Ntt
import all Init.Data.ByteArray.Extra

/-!
# Big natural numbers: multiplication

Schoolbook, Karatsuba, Toom-3 and Toom-4 multiplication of `BigNat`s, multiplication by
number-theoretic transforms from `Init.Data.Nat.Big.Ntt` for large operands, and powers.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

public theorem BigNat.usize_add_toNat (a b : BigNat) (h : (a.n + b.n) * 8 ≤ maxBytes) :
    (a.usize + b.usize).toNat = a.n + b.n := by
  have := maxBytes_lt
  rw [toNat_add_of_lt_size (by rw [usize_toNat, usize_toNat]; omega), usize_toNat, usize_toNat]

/-! ## Digit slices -/

public theorem n_normalize_le (a : BigNat) : a.normalize.n ≤ a.n := by
  have := a.topNonzero_le a.usize a.usize_le
  simp only [normalize, n_take]
  rw [a.usize_toNat] at this
  exact this

public theorem n_outOfMemory (u : Unit) : (outOfMemory u).n = 0 := by
  simp [outOfMemory, empty, BigNat.n, size_replicate]

public theorem not_le_toNat {i n : USize} (h : ¬ i ≤ n) : n.toNat < i.toNat := by
  have : ¬ i.toNat ≤ n.toNat := fun h' => h (USize.le_iff_toNat_le.mpr h')
  omega

@[simp] public theorem n_addTail (a la i hla k c hc hi) : (addTail a la i hla k c hc hi).n = c.n := by
  fun_induction addTail a la i hla k c hc hi <;> simp_all

@[simp] public theorem n_addLoop (a b la lb i hla hlb hab k c hc hi) :
    (addLoop a b la lb i hla hlb hab k c hc hi).n = c.n := by
  fun_induction addLoop a b la lb i hla hlb hab k c hc hi <;> simp_all

public theorem n_addCore (a b hab h) : (addCore a b hab h).n = a.n + 1 := by
  simp only [addCore, n_addLoop, n_zeros, usize_succ_toNat]

public theorem n_add_le (a b : BigNat) : (add a b).get.n ≤ max a.n b.n + 1 := by
  unfold add
  split
  · split
    · have := n_normalize_le (addCore a b ‹_› ‹_›); rw [n_addCore] at this
      simp only [Res.pure_get]; omega
    · simp [n_outOfMemory]
  · split
    · have := n_normalize_le (addCore b a (by omega) ‹_›); rw [n_addCore] at this
      simp only [Res.pure_get]; omega
    · simp [n_outOfMemory]

/-- Digits `[lo, hi)` of `a` for `lo ≤ hi ≤ a.n`. -/
@[inline, expose] public def extractDigits (a : BigNat) (lo hi : USize) (h1 : lo.toNat ≤ hi.toNat) (h2 : hi.toNat ≤ a.n) :
    BigNat where
  bytes := a.bytes.extract (lo <<< 3).toNat (hi <<< 3).toNat
  size_mod := by
    have := maxBytes_lt; have := a.n_le; have := a.n_mul_eight_le
    rw [ByteArray.size_extract, shiftLeft_toNat lo (by omega), shiftLeft_toNat hi (by omega)]
    omega
  size_le := by
    have := a.size_le
    rw [ByteArray.size_extract]
    omega

@[simp] public theorem n_extractDigits (a : BigNat) (lo hi h1 h2) :
    (extractDigits a lo hi h1 h2).n = hi.toNat - lo.toNat := by
  have := maxBytes_lt; have := a.n_le; have := a.n_mul_eight_le
  have hs : (extractDigits a lo hi h1 h2).bytes.size = min (hi.toNat * 8) a.bytes.size - lo.toNat * 8 := by
    simp only [extractDigits, ByteArray.size_extract, shiftLeft_toNat lo (by omega),
      shiftLeft_toNat hi (by omega)]
  show (extractDigits a lo hi h1 h2).bytes.size / 8 = _
  omega

/-- `min hi a.usize`. -/
@[inline, expose] public def clampHi (a : BigNat) (hi : USize) : {h : USize // h.toNat = min hi.toNat a.n} :=
  if h : hi ≤ a.usize then
    ⟨hi, by have := USize.le_iff_toNat_le.mp h; rw [a.usize_toNat] at this; omega⟩
  else ⟨a.usize, by have := not_le_toNat h; rw [a.usize_toNat] at this ⊢; omega⟩

/-- Digits `[lo, min hi a.n)` of `a`, normalized. -/
@[expose] public def slice (a : BigNat) (lo hi : USize) : BigNat :=
  let hi' := clampHi a hi
  if h : hi'.1 ≤ lo then empty
  else (extractDigits a lo hi'.1 (by have := not_le_toNat h; omega) (by rw [hi'.2]; omega)).normalize

public theorem n_slice_le (a : BigNat) (lo hi : USize) :
    (slice a lo hi).n ≤ hi.toNat - lo.toNat ∧ (slice a lo hi).n ≤ a.n - lo.toNat := by
  have hc := (clampHi a hi).2
  unfold slice
  dsimp only
  split
  · have : (empty : BigNat).n = 0 := rfl
    omega
  · next h =>
    have h1 := n_normalize_le (extractDigits a lo (clampHi a hi).1 (by have := not_le_toNat h; omega)
      (by rw [hc]; omega))
    rw [n_extractDigits] at h1
    omega

/-- `a * 2^(64 k)`; aborts if the result would exceed `maxBytes`. -/
@[inline, expose] public def shiftDigits (a : BigNat) (k : USize) : Res BigNat :=
  if a.usize == 0 then pure a else
  if h : (a.n + k.toNat) * 8 ≤ maxBytes then
    have hk : (a.usize + k).toNat = a.n + k.toNat := by
      rw [toNat_add_of_lt_size (by have := maxBytes_lt; rw [a.usize_toNat]; omega), a.usize_toNat]
    let c := zeros (a.usize + k) (by rw [hk]; exact h)
    pure
      { bytes := a.bytes.copySlice 0 c.bytes (k <<< 3).toNat (a.usize <<< 3).toNat
        size_mod := by
          have := maxBytes_lt
          rw [ByteArray.copySlice_eq_append]
          simp only [ByteArray.size_append, ByteArray.size_extract, c, zeros, ByteArray.shrink,
            size_replicate,
            shiftLeft_toNat k (by omega), shiftLeft_toNat a.usize (by rw [a.usize_toNat]; omega), hk,
            a.usize_toNat, ByteArray.size_data]
          have := a.n_mul_eight_le
          omega
        size_le := by
          have := maxBytes_lt
          rw [ByteArray.copySlice_eq_append]
          simp only [ByteArray.size_append, ByteArray.size_extract, c, zeros, ByteArray.shrink,
            size_replicate,
            shiftLeft_toNat k (by omega), shiftLeft_toNat a.usize (by rw [a.usize_toNat]; omega), hk,
            a.usize_toNat, ByteArray.size_data]
          have := a.n_mul_eight_le
          omega }
  else Res.oom ()

/-! ## Digit windows

The multiplication works on windows of digits: `a[ao, ao + n)` is the number with the digits
`a[ao + i]`, `i < n`. A product is written into a window `c[co, co + na + nb)` of a buffer `c`, in
place when `c` is not shared; the other digits of `c` are left unchanged.
-/

public theorem BigNat.n_small (c : BigNat) :
    c.n * 128 ≤ USize.size ∧ 4294967296 ≤ USize.size ∧ USize.size = 2 ^ System.Platform.numBits := by
  have := c.n_le
  have : USize.size = 2 ^ System.Platform.numBits := rfl
  refine ⟨?_, ?_, rfl⟩ <;> rcases System.Platform.numBits_eq with h | h <;> simp_all [maxBytes] <;> omega

public theorem BigNat.add_toNat {c : BigNat} {x y : USize} (h : x.toNat + y.toNat ≤ c.n) :
    (x + y).toNat = x.toNat + y.toNat :=
  toNat_add_of_lt_size (by have := c.n_small; omega)

public theorem BigNat.add_toNat' {c : BigNat} {x y : USize} (h : x.toNat + y.toNat < c.n) :
    (x + y).toNat = x.toNat + y.toNat :=
  toNat_add_of_lt_size (by have := c.n_small; omega)

public theorem usize_lit_toNat (k : Nat) (hk : k < 4294967296) : (USize.ofNat k).toNat = k := by
  rcases System.Platform.numBits_eq with h | h <;> (simp [h]; try omega)

/-- `c[co + i] := a[ao + i] * v + k` for `i < n` (with carries), then `c[co + n] := carry`. -/
@[expose] public def mul1Loop (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n) (v : UInt64)
    (c : BigNat) (co : USize) (hc : co.toNat + n.toNat < c.n) (i : USize) (_hi : i.toNat ≤ n.toNat)
    (k : UInt64) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e1 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e2 : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let p := mulAdd (a.get (ao + i) (by omega)) v 0 k
    mul1Loop a ao n ha v (c.set (co + i) (by omega) p.1) co (by simp only [n_set]; omega) (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) p.2
  else
    have e : (co + n).toNat = co.toNat + n.toNat := c.add_toNat' hc
    c.set (co + n) (by omega) k
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- `c[co + i] += a[ao + i] * v + k` for `i < n` (with carries), then `c[co + n] := carry`. -/
@[expose] public def addmul1Loop (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n)
    (v : UInt64) (c : BigNat) (co : USize) (hc : co.toNat + n.toNat < c.n) (i : USize)
    (_hi : i.toNat ≤ n.toNat) (k : UInt64) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e1 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e2 : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let p := mulAdd (a.get (ao + i) (by omega)) v (c.get (co + i) (by omega)) k
    addmul1Loop a ao n ha v (c.set (co + i) (by omega) p.1) co (by simp only [n_set]; omega) (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) p.2
  else
    have e : (co + n).toNat = co.toNat + n.toNat := c.add_toNat' hc
    c.set (co + n) (by omega) k
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/--
`c[co + i, …) += a[ao + i, ao + n) * (v0 + v1 * 2^64) + c0 + c1 * 2^64`, writing the final two digits
to `c[co + n]` and `c[co + n + 1]`: two rows of the schoolbook product in one pass. The carry chains
are written so that the compiler emits add-with-carry (as `mulInner2` on `fast-nat-div-dc`).
-/
@[expose] public def addmul2Loop (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n)
    (v0 v1 : UInt64) (c : BigNat) (co : USize) (hc : co.toNat + n.toNat + 1 < c.n) (i : USize)
    (_hi : i.toNat ≤ n.toNat) (c0 c1 : UInt64) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e1 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e2 : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let x := a.get (ao + i) (by omega)
    let z := c.get (co + i) (by omega)
    let lo0 := x * v0
    let lo1 := x * v1
    let d := z + lo0
    let e := x.mulHi v0 + (if d < lo0 then 1 else 0)
    let f := e + lo1
    let d2 := d + c0
    let b : UInt64 := if d2 < d then 1 else 0
    let g := f + c1
    let k := g + b
    addmul2Loop a ao n ha v0 v1 (c.set (co + i) (by omega) d2) co (by simp only [n_set]; omega) (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) k
      (x.mulHi v1 + (if f < lo1 then 1 else 0) + (if g < c1 then 1 else 0) + (if k < b then 1 else 0))
  else
    have e : (co + n).toNat = co.toNat + n.toNat := c.add_toNat' (by omega)
    have e' : (co + n + 1).toNat = co.toNat + n.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := c.n_small; omega), e]
    (c.set (co + n) (by omega) c0).set (co + n + 1) (by rw [n_set]; omega) c1
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_mul1Loop (a ao n ha v c co hc i hi k) :
    (mul1Loop a ao n ha v c co hc i hi k).n = c.n := by
  fun_induction mul1Loop a ao n ha v c co hc i hi k <;> simp_all

@[simp] public theorem n_addmul1Loop (a ao n ha v c co hc i hi k) :
    (addmul1Loop a ao n ha v c co hc i hi k).n = c.n := by
  fun_induction addmul1Loop a ao n ha v c co hc i hi k <;> simp_all

@[simp] public theorem n_addmul2Loop (a ao n ha v0 v1 c co hc i hi c0 c1) :
    (addmul2Loop a ao n ha v0 v1 c co hc i hi c0 c1).n = c.n := by
  fun_induction addmul2Loop a ao n ha v0 v1 c co hc i hi c0 c1 <;> simp_all

/-- Rows `j, j + 1, …` of the schoolbook product `a[ao, ao + na) * b[bo, bo + nb)` into `c[co, …)`,
two at a time. -/
@[expose] public def mulRows (a : BigNat) (ao na : USize) (ha : ao.toNat + na.toNat ≤ a.n)
    (b : BigNat) (bo nb : USize) (hb : bo.toNat + nb.toNat ≤ b.n) (c : BigNat) (co : USize)
    (hc : co.toNat + na.toNat + nb.toNat ≤ c.n) (j : USize) (hj : j.toNat ≤ nb.toNat) : BigNat :=
  have hj1 : (j + 1).toNat = j.toNat + 1 :=
    toNat_succ_of_lt_size (by have := b.n_small; omega)
  if h : j + 1 < nb then
    have h' := USize.lt_iff_toNat_lt.mp h
    have e1 : (bo + j).toNat = bo.toNat + j.toNat := b.add_toNat (by omega)
    have e2 : (bo + j + 1).toNat = bo.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := b.n_small; omega), e1]
    have e3 : (co + j).toNat = co.toNat + j.toNat := c.add_toNat (by omega)
    have hj2 : (j + 2).toNat = j.toNat + 2 :=
      (toNat_add_of_lt_size (by have := b.n_small; rw [two_usize_toNat]; omega)).trans
        (by rw [two_usize_toNat])
    mulRows a ao na ha b bo nb hb
      (addmul2Loop a ao na ha (b.get (bo + j) (by omega)) (b.get (bo + j + 1) (by omega)) c
        (co + j) (by omega) 0 (by simp) 0 0)
      co (by simp only [n_addmul2Loop]; omega) (j + 2) (by omega)
  else if h2 : j < nb then
    have h' := USize.lt_iff_toNat_lt.mp h2
    have e1 : (bo + j).toNat = bo.toNat + j.toNat := b.add_toNat (by omega)
    have e3 : (co + j).toNat = co.toNat + j.toNat := c.add_toNat (by omega)
    addmul1Loop a ao na ha (b.get (bo + j) (by omega)) c (co + j) (by omega) 0 (by simp) 0
  else c
termination_by nb.toNat - j.toNat
decreasing_by
  have := USize.lt_iff_toNat_lt.mp h
  rw [hj2]; omega

@[simp] public theorem n_mulRows (a ao na ha b bo nb hb c co hc j hj) :
    (mulRows a ao na ha b bo nb hb c co hc j hj).n = c.n := by
  fun_induction mulRows a ao na ha b bo nb hb c co hc j hj <;> simp_all

/-- `c[co, co + na + nb) := a[ao, ao + na) * b[bo, bo + nb)` by schoolbook, for `0 < nb`. -/
@[expose] public def mulBaseInto (a : BigNat) (ao na : USize) (ha : ao.toNat + na.toNat ≤ a.n)
    (b : BigNat) (bo nb : USize) (hb : bo.toNat + nb.toNat ≤ b.n) (hnb : 0 < nb.toNat)
    (c : BigNat) (co : USize) (hc : co.toNat + na.toNat + nb.toNat ≤ c.n) : BigNat :=
  have h1 : (1 : USize).toNat = 1 := by simp
  mulRows a ao na ha b bo nb hb
    (mul1Loop a ao na ha (b.get bo (by omega)) c co (by omega) 0 (by simp) 0)
    co (by simp only [n_mul1Loop]; omega) 1 (by omega)

@[simp] public theorem n_mulBaseInto (a ao na ha b bo nb hb hnb c co hc) :
    (mulBaseInto a ao na ha b bo nb hb hnb c co hc).n = c.n := by
  simp [mulBaseInto]

/-! ## Window addition and subtraction -/

/-- `c[co + i, co + len) += k` for a carry `k`, modulo `2^(64 (len - i))`. -/
@[expose] public def incrLoop (c : BigNat) (co len : USize) (hc : co.toNat + len.toNat ≤ c.n)
    (i : USize) (_hi : i.toNat ≤ len.toNat) (k : UInt64) : BigNat :=
  if k = 0 then c else
  if h : i < len then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let x := c.get (co + i) (by omega) + k
    incrLoop (c.set (co + i) (by omega) x) co len (by simp only [n_set]; omega) (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) (if x = 0 then 1 else 0)
  else c
termination_by len.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- `c[co + i, co + len) -= k` for a borrow `k`, modulo `2^(64 (len - i))`. -/
@[expose] public def decrLoop (c : BigNat) (co len : USize) (hc : co.toNat + len.toNat ≤ c.n)
    (i : USize) (_hi : i.toNat ≤ len.toNat) (k : UInt64) : BigNat :=
  if k = 0 then c else
  if h : i < len then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let x := c.get (co + i) (by omega)
    decrLoop (c.set (co + i) (by omega) (x - k)) co len (by simp only [n_set]; omega) (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) (if x = 0 then 1 else 0)
  else c
termination_by len.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- `c[co, co + len) += s[so, so + n) + k` modulo `2^(64 len)`, for `n ≤ len`. -/
@[expose] public def addWin (c : BigNat) (co len : USize) (hc : co.toNat + len.toNat ≤ c.n)
    (s : BigNat) (so n : USize) (hs : so.toNat + n.toNat ≤ s.n) (hn : n.toNat ≤ len.toNat)
    (i : USize) (_hi : i.toNat ≤ n.toNat) (k : UInt64) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e1 : (so + i).toNat = so.toNat + i.toNat := s.add_toNat (by omega)
    have e2 : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let p := addc (c.get (co + i) (by omega)) (s.get (so + i) (by omega)) k
    addWin (c.set (co + i) (by omega) p.1) co len (by simp only [n_set]; omega) s so n hs hn (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) p.2
  else incrLoop c co len hc i (by omega) k
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- `c[co, co + len) -= s[so, so + n) + k` modulo `2^(64 len)`, for `n ≤ len`. -/
@[expose] public def subWin (c : BigNat) (co len : USize) (hc : co.toNat + len.toNat ≤ c.n)
    (s : BigNat) (so n : USize) (hs : so.toNat + n.toNat ≤ s.n) (hn : n.toNat ≤ len.toNat)
    (i : USize) (_hi : i.toNat ≤ n.toNat) (k : UInt64) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have e1 : (so + i).toNat = so.toNat + i.toNat := s.add_toNat (by omega)
    have e2 : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    let p := subb (c.get (co + i) (by omega)) (s.get (so + i) (by omega)) k
    subWin (c.set (co + i) (by omega) p.1) co len (by simp only [n_set]; omega) s so n hs hn (i + 1)
      (by rw [toNat_succ_of_lt h]; omega) p.2
  else decrLoop c co len hc i (by omega) k
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_incrLoop (c co len hc i hi k) : (incrLoop c co len hc i hi k).n = c.n := by
  fun_induction incrLoop c co len hc i hi k <;> simp_all

@[simp] public theorem n_decrLoop (c co len hc i hi k) : (decrLoop c co len hc i hi k).n = c.n := by
  fun_induction decrLoop c co len hc i hi k <;> simp_all

@[simp] public theorem n_addWin (c co len hc s so n hs hn i hi k) :
    (addWin c co len hc s so n hs hn i hi k).n = c.n := by
  fun_induction addWin c co len hc s so n hs hn i hi k <;> simp_all

@[simp] public theorem n_subWin (c co len hc s so n hs hn i hi k) :
    (subWin c co len hc s so n hs hn i hi k).n = c.n := by
  fun_induction subWin c co len hc s so n hs hn i hi k <;> simp_all

/-- `c[co, co + n) := s[so, so + n)`. -/
@[inline, expose] public def copyWin (c : BigNat) (co : USize) (s : BigNat) (so n : USize)
    (hs : so.toNat + n.toNat ≤ s.n) (hc : co.toNat + n.toNat ≤ c.n) : BigNat where
  bytes := s.bytes.copySlice (so <<< 3).toNat c.bytes (co <<< 3).toNat (n <<< 3).toNat
  size_mod := by
    have := maxBytes_lt; have := s.n_le; have := c.n_le; have := s.n_mul_eight_le
    have := c.n_mul_eight_le; have := c.size_le_n_mul_eight; have := c.size_mod
    rw [ByteArray.copySlice_eq_append]
    simp only [ByteArray.size_append, ByteArray.size_extract, ByteArray.size_data,
      shiftLeft_toNat so (by omega), shiftLeft_toNat co (by omega), shiftLeft_toNat n (by omega)]
    omega
  size_le := by
    have := maxBytes_lt; have := s.n_le; have := c.n_le; have := s.n_mul_eight_le
    have := c.n_mul_eight_le; have := c.size_le
    rw [ByteArray.copySlice_eq_append]
    simp only [ByteArray.size_append, ByteArray.size_extract, ByteArray.size_data,
      shiftLeft_toNat so (by omega), shiftLeft_toNat co (by omega), shiftLeft_toNat n (by omega)]
    omega

public theorem size_copyWin (c : BigNat) (co : USize) (s : BigNat) (so n : USize) (hs hc) :
    (copyWin c co s so n hs hc).bytes.size = c.bytes.size := by
  have := maxBytes_lt; have := s.n_le; have := c.n_le; have := s.n_mul_eight_le
  have := c.n_mul_eight_le
  simp only [copyWin]
  rw [ByteArray.copySlice_eq_append]
  simp only [ByteArray.size_append, ByteArray.size_extract, ByteArray.size_data,
    shiftLeft_toNat so (by omega), shiftLeft_toNat co (by omega), shiftLeft_toNat n (by omega)]
  omega

@[simp] public theorem n_copyWin (c co s so n hs hc) : (copyWin c co s so n hs hc).n = c.n := by
  simp only [BigNat.n, size_copyWin]

/-- `c[co, co + n) := 0`. -/
@[inline, expose] public def zeroWin (c : BigNat) (co n : USize) (hc : co.toNat + n.toNat ≤ c.n) :
    BigNat :=
  copyWin c co (zeros n (by have := c.n_le; omega)) 0 n (by simp) hc

@[simp] public theorem n_zeroWin (c co n hc) : (zeroWin c co n hc).n = c.n := by
  simp [zeroWin]

/-- Whether `x[xo, xo + i) < y[yo, yo + i)`. -/
@[expose] public def ltWin (x : BigNat) (xo : USize) (y : BigNat) (yo i : USize)
    (hx : xo.toNat + i.toNat ≤ x.n) (hy : yo.toNat + i.toNat ≤ y.n) : Bool :=
  if h : 0 < i.toNat then
    have hp := toNat_pred h
    have e1 : (xo + (i - 1)).toNat = xo.toNat + (i.toNat - 1) := by
      rw [x.add_toNat (by omega), hp]
    have e2 : (yo + (i - 1)).toNat = yo.toNat + (i.toNat - 1) := by
      rw [y.add_toNat (by omega), hp]
    let u := x.get (xo + (i - 1)) (by omega)
    let v := y.get (yo + (i - 1)) (by omega)
    if u = v then ltWin x xo y yo (i - 1) (by omega) (by omega) else u < v
  else false
termination_by i.toNat
decreasing_by rw [toNat_pred h]; omega

/--
Whether `a[ao, ao + m) < a[ao + m, ao + m + h)`, for `h ≤ m ≤ h + 1`: the comparison of the halves of
a Karatsuba operand.
-/
@[inline, expose] public def ltHalves (a : BigNat) (ao m h : USize)
    (ha : ao.toNat + m.toNat + h.toNat ≤ a.n) (hm : h.toNat ≤ m.toNat ∧ m.toNat ≤ h.toNat + 1) :
    Bool :=
  have e1 : (ao + m).toNat = ao.toNat + m.toNat := a.add_toNat (by omega)
  if hmh : m = h then ltWin a ao a (ao + m) m (by omega) (by rw [e1]; subst hmh; omega)
  else
    have hmh' : m.toNat = h.toNat + 1 := by
      have : m.toNat ≠ h.toNat := fun e => hmh (USize.toNat_inj.mp e)
      omega
    have e2 : (ao + h).toNat = ao.toNat + h.toNat := a.add_toNat (by omega)
    a.get (ao + h) (by omega) = 0 && ltWin a ao a (ao + m) h (by omega) (by omega)

/--
`|a[ao, ao + m) - a[ao + m, ao + m + h)|` as an `m`-digit buffer, where `lt` says whether the first
half is the smaller one.
-/
@[inline, expose] public def absDiffHalves (a : BigNat) (ao m h : USize)
    (ha : ao.toNat + m.toNat + h.toNat ≤ a.n) (hm : h.toNat ≤ m.toNat) (lt : Bool) : BigNat :=
  have e1 : (ao + m).toNat = ao.toNat + m.toNat := a.add_toNat (by omega)
  have hz : m.toNat * 8 ≤ maxBytes := by have := a.n_le; omega
  if lt then
    subWin (copyWin (zeros m hz) 0 a (ao + m) h (by omega) (by simp only [USize.toNat_zero, n_zeros]; omega)) 0 m (by simp)
      a ao m (by omega) (by omega) 0 (by simp) 0
  else
    subWin (copyWin (zeros m hz) 0 a ao m (by omega) (by simp)) 0 m (by simp)
      a (ao + m) h (by omega) hm 0 (by simp) 0

@[simp] public theorem n_absDiffHalves (a ao m h ha hm lt) :
    (absDiffHalves a ao m h ha hm lt).n = m.toNat := by
  unfold absDiffHalves; split <;> simp

/-! ## Squaring by schoolbook -/

/--
Rows `i, i + 1, …` of the products of distinct digits of `a[ao, ao + n)`, where row `i` adds
`a[ao + i + 1, ao + n) * a[ao + i]` at `c[co + 2 i + 1, …)`. Rows `i` and `i + 1` are added in one
pass: `a[ao + i] * a[ao + i + 1]` at digit `2 i + 1`, then
`a[ao + i + 2, ao + n) * (a[ao + i] + a[ao + i + 1] * 2^64)` at digit `2 i + 2` by `addmul2Loop`.
-/
@[expose] public def sqrRows (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n)
    (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) (i : USize)
    (hi : i.toNat ≤ n.toNat) : BigNat :=
  have hi1 : (i + 1).toNat = i.toNat + 1 :=
    toNat_succ_of_lt_size (by have := a.n_small; omega)
  have hi2 : (i + 2).toNat = i.toNat + 2 :=
    (toNat_add_of_lt_size (by have := a.n_small; rw [two_usize_toNat]; omega)).trans
      (by rw [two_usize_toNat])
  if h : i + 2 < n then
    have h' := USize.lt_iff_toNat_lt.mp h
    have e1 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e2 : (ao + i + 1).toNat = ao.toNat + i.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := a.n_small; omega), e1]
    have e3 : (ao + i + 2).toNat = ao.toNat + i.toNat + 2 := by
      rw [toNat_add_of_lt_size (by have := a.n_small; rw [e1, two_usize_toNat]; omega), e1,
        two_usize_toNat]
    have e4 : (n - i - 2).toNat = n.toNat - i.toNat - 2 := by
      rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by
          rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega)), two_usize_toNat]
          omega)),
        USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega)), two_usize_toNat]
    have e5a : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    have e5b : (co + i + i).toNat = co.toNat + 2 * i.toNat := by
      rw [c.add_toNat (by rw [e5a]; omega), e5a]; omega
    have e5 : (co + i + i + 1).toNat = co.toNat + 2 * i.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := c.n_small; omega), e5b]
    have e6 : (co + i + i + 2).toNat = co.toNat + 2 * i.toNat + 2 := by
      rw [toNat_add_of_lt_size (by have := c.n_small; rw [e5b, two_usize_toNat]; omega), e5b,
        two_usize_toNat]
    -- no `let`s, which `fun_induction` would keep in the cases
    sqrRows a ao n ha
      (addmul2Loop a (ao + i + 2) (n - i - 2) (by omega) (a.get (ao + i) (by omega))
        (a.get (ao + i + 1) (by omega))
        (c.set (co + i + i + 1) (by omega) (mulAdd (a.get (ao + i) (by omega))
          (a.get (ao + i + 1) (by omega)) (c.get (co + i + i + 1) (by omega)) 0).1)
        (co + i + i + 2) (by simp only [n_set]; omega) 0 (by simp)
        (mulAdd (a.get (ao + i) (by omega)) (a.get (ao + i + 1) (by omega))
          (c.get (co + i + i + 1) (by omega)) 0).2 0)
      co (by simp only [n_addmul2Loop, n_set]; omega) (i + 2) (by omega)
  else if h2 : i + 1 < n then
    have h' := USize.lt_iff_toNat_lt.mp h2
    have e1 : (ao + i + 1).toNat = ao.toNat + i.toNat + 1 := by
      rw [USize.add_assoc, a.add_toNat (by omega), hi1]; omega
    have e2 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e3 : (n - i - 1).toNat = n.toNat - i.toNat - 1 := by
      have e5 : (n - i).toNat = n.toNat - i.toNat :=
        USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega))
      rw [toNat_pred (by omega), e5]
    have e4a : (co + i).toNat = co.toNat + i.toNat := c.add_toNat (by omega)
    have e4b : (co + i + i).toNat = co.toNat + 2 * i.toNat := by
      rw [c.add_toNat (by rw [e4a]; omega), e4a]; omega
    have e4 : (co + i + i + 1).toNat = co.toNat + 2 * i.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := c.n_small; omega), e4b]
    addmul1Loop a (ao + i + 1) (n - i - 1) (by omega) (a.get (ao + i) (by omega)) c
      (co + i + i + 1) (by omega) 0 (by simp) 0
  else c
termination_by n.toNat - i.toNat
decreasing_by have := USize.lt_iff_toNat_lt.mp h; rw [hi2]; omega

@[simp] public theorem n_sqrRows (a ao n ha c co hc i hi) :
    (sqrRows a ao n ha c co hc i hi).n = c.n := by
  fun_induction sqrRows a ao n ha c co hc i hi <;> simp_all

/--
`c[co + 2 i, co + 2 n) := 2 * c[co + 2 i, co + 2 n) + top + Σ_{j ≥ i} a[ao + j]^2 * 2^(128 (j - i)) + k`
modulo `2^(128 (n - i))`: the doubling of the products of distinct digits and the addition of the
squares of the digits.
-/
@[expose] public def sqrDiag (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n)
    (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) (i : USize)
    (_hi : i.toNat ≤ n.toNat) (top k : UInt64) : BigNat :=
  if h : i < n then
    have h' := USize.lt_iff_toNat_lt.mp h
    have e1 : (ao + i).toNat = ao.toNat + i.toNat := a.add_toNat (by omega)
    have e2 : (co + i + i).toNat = co.toNat + 2 * i.toNat := by
      rw [c.add_toNat (by rw [c.add_toNat (by omega)]; omega), c.add_toNat (by omega)]; omega
    have e3 : (co + i + i + 1).toNat = co.toNat + 2 * i.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := c.n_small; omega), e2]
    let x := a.get (ao + i) (by omega)
    let c0 := c.get (co + i + i) (by omega)
    let c1 := c.get (co + i + i + 1) (by omega)
    let p := addc ((c0 <<< 1) ||| top) (x * x) k
    let q := addc ((c1 <<< 1) ||| (c0 >>> 63)) (x.mulHi x) p.2
    sqrDiag a ao n ha ((c.set (co + i + i) (by omega) p.1).set (co + i + i + 1) (by simp only [n_set]; omega) q.1)
      co (by simp only [n_set]; omega) (i + 1) (by rw [toNat_succ_of_lt h]; omega) (c1 >>> 63) q.2
  else c
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_sqrDiag (a ao n ha c co hc i hi top k) :
    (sqrDiag a ao n ha c co hc i hi top k).n = c.n := by
  fun_induction sqrDiag a ao n ha c co hc i hi top k <;> simp_all

/-- `c[co, co + 2 n) := a[ao, ao + n) ^ 2` by schoolbook, for `0 < n`. -/
@[expose] public def sqrBaseInto (a : BigNat) (ao n : USize) (ha : ao.toNat + n.toNat ≤ a.n)
    (hn : 0 < n.toNat) (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) : BigNat :=
  have en : (n + n).toNat = 2 * n.toNat := (c.add_toNat (by omega)).trans (by omega)
  have en1 : (n + n - 1).toNat = 2 * n.toNat - 1 := by rw [toNat_pred (by omega), en]
  have e0 : (co + (n + n - 1)).toNat = co.toNat + 2 * n.toNat - 1 := by
    rw [c.add_toNat (by rw [en1]; omega), en1]; omega
  let c1 := (c.set co (by omega) 0).set (co + (n + n - 1)) (by rw [n_set]; omega) 0
  have hc1 : co.toNat + 2 * n.toNat ≤ c1.n := by simp only [c1, n_set]; omega
  let c2 :=
    if h1 : 1 < n then
      have h1' : 1 < n.toNat := by have := USize.lt_iff_toNat_lt.mp h1; simpa using this
      have e1 : (ao + 1).toNat = ao.toNat + 1 :=
        toNat_succ_of_lt_size (by have := a.n_small; omega)
      have e2 : (n - 1).toNat = n.toNat - 1 := toNat_pred hn
      have e3 : (co + 1).toNat = co.toNat + 1 :=
        toNat_succ_of_lt_size (by have := c1.n_small; omega)
      have one : (1 : USize).toNat = 1 := by simp
      sqrRows a ao n ha
        (mul1Loop a (ao + 1) (n - 1) (by omega) (a.get ao (by omega)) c1 (co + 1)
          (by omega) 0 (by simp) 0)
        co (by rw [n_mul1Loop]; omega) 1 (by omega)
    else c1
  have hc2 : co.toNat + 2 * n.toNat ≤ c2.n := by
    simp only [c2]; split
    · rw [n_sqrRows, n_mul1Loop]; omega
    · omega
  sqrDiag a ao n ha c2 co hc2 0 (by simp) 0 0

@[simp] public theorem n_sqrBaseInto (a ao n ha hn c co hc) :
    (sqrBaseInto a ao n ha hn c co hc).n = c.n := by
  simp only [sqrBaseInto]; split <;> simp

/-! ## Toom-3 evaluation and interpolation -/

public theorem n_subTail' (a la i hla k c hc hi) : (subTail a la i hla k c hc hi).n = c.n := by
  fun_induction subTail a la i hla k c hc hi <;> simp_all

public theorem n_subLoop' (a b la lb i hla hlb hab k c hc hi) :
    (subLoop a b la lb i hla hlb hab k c hc hi).n = c.n := by
  fun_induction subLoop a b la lb i hla hlb hab k c hc hi <;> simp_all [n_subTail']

public theorem n_sub_le (a b : BigNat) : (sub a b).n ≤ a.n := by
  have h0 : (empty : BigNat).n = 0 := by simp [empty, BigNat.n, size_replicate]
  unfold sub
  split
  · omega
  · split
    · have := n_normalize_le (subCore a b ‹_›)
      have e : (subCore a b ‹_›).n = a.n := by
        simp only [subCore, n_subLoop', n_zeros, usize_toNat]
      omega
    · omega

public theorem n_get_add_le (a b : BigNat) {k : Nat} (ha : a.n ≤ k) (hb : b.n ≤ k) :
    (add a b).get.n ≤ k + 1 := by
  have := n_add_le a b; omega

/--
The values at `1`, `-1` (magnitude and whether it is negative) and `2` of `x0 + x1 X + x2 X^2`.
-/
@[inline, expose] public def toom3Eval (x0 x1 x2 : BigNat) : BigNat × BigNat × Bool × BigNat :=
  let s := (add x0 x2).get
  let p1 := (add s x1).get
  let neg := cmp s x1 == .lt
  let pm := if neg then sub x1 s else sub s x1
  let t := (add x2 x2).get
  let t := (add t x1).get
  let t := (add t t).get
  let p2 := (add t x0).get
  (p1, pm, neg, p2)

public theorem n_toom3Eval (x0 x1 x2 : BigNat) {k : Nat} (h0 : x0.n ≤ k) (h1 : x1.n ≤ k)
    (h2 : x2.n ≤ k) :
    (toom3Eval x0 x1 x2).1.n ≤ k + 4 ∧ (toom3Eval x0 x1 x2).2.1.n ≤ k + 4 ∧
      (toom3Eval x0 x1 x2).2.2.2.n ≤ k + 4 := by
  simp only [toom3Eval]
  have hs := n_get_add_le x0 x2 h0 h2
  have hp1 := n_get_add_le (add x0 x2).get x1 (k := k + 1) hs (by omega)
  have ht1 := n_get_add_le x2 x2 h2 h2
  have ht2 := n_get_add_le (add x2 x2).get x1 (k := k + 1) ht1 (by omega)
  have ht3 := n_get_add_le (add (add x2 x2).get x1).get (add (add x2 x2).get x1).get ht2 ht2
  have hp2 := n_get_add_le (add (add (add x2 x2).get x1).get (add (add x2 x2).get x1).get).get x0
    (k := k + 3) ht3 (by omega)
  refine ⟨by omega, ?_, by omega⟩
  split
  · have := n_sub_le x1 (add x0 x2).get; omega
  · have := n_sub_le (add x0 x2).get x1; omega

/--
The coefficients `c1, c2, c3` of the product `c0 + c1 X + c2 X^2 + c3 X^3 + c4 X^4` from its values
`r0 = c0`, `r1` at `1`, `rm` at `-1` (`-rm` if `neg`), `r2` at `2` and `ri = c4`.
-/
@[inline, expose] public def toom3Interp (r0 r1 rm : BigNat) (neg : Bool) (r2 ri : BigNat) :
    BigNat × BigNat × BigNat :=
  let s := (add r1 rm).get
  let d := sub r1 rm
  let t1 := shiftRight (if neg then d else s) 1
  let t2 := shiftRight (if neg then s else d) 1
  let e2 := sub (sub t1 r0) ri
  let u := shiftRight (sub (sub (sub r2 r0) (shiftLeft ri 4).get) (shiftLeft e2 2).get) 1
  let e3 := divExact (sub u t2) 3 12297829382473034411
  (sub t2 e3, e2, e3)

/-- `c[co, co + len) += s` modulo `2^(64 len)`, adding at most `len` digits of `s`. -/
@[inline, expose] public def addClamp (c : BigNat) (co len : USize) (hc : co.toNat + len.toNat ≤ c.n)
    (s : BigNat) : BigNat :=
  if h : s.usize ≤ len then
    addWin c co len hc s 0 s.usize (by rw [usize_toNat]; simp) (USize.le_iff_toNat_le.mp h) 0
      (by simp) 0
  else
    have := not_le_toNat h
    addWin c co len hc s 0 len (by rw [usize_toNat] at this; simp; omega) (by omega) 0 (by simp) 0

@[simp] public theorem n_addClamp (c co len hc s) : (addClamp c co len hc s).n = c.n := by
  unfold addClamp; split <;> simp

/--
`c[co, co + 2 n) := r0 + c1 X + c2 X^2 + c3 X^3 + ri X^4` for `X = 2^(64 k)`, where `r0` and `ri`
have at most `2 k` and `2 n - 4 k` digits.
-/
@[inline, expose] public def toom3Compose (c : BigNat) (co n k : USize)
    (hc : co.toNat + 2 * n.toNat ≤ c.n) (hk : 4 * k.toNat ≤ 2 * n.toNat) (r0 e1 e2 e3 ri : BigNat)
    (h0 : r0.n ≤ 2 * k.toNat) (hi : ri.n + 4 * k.toNat ≤ 2 * n.toNat) : BigNat :=
  have en : (n + n).toNat = 2 * n.toNat := (c.add_toNat (by omega)).trans (by omega)
  have e2k : (k + k).toNat = 2 * k.toNat := (c.add_toNat (by omega)).trans (by omega)
  have e3k : (k + k + k).toNat = 3 * k.toNat := by rw [c.add_toNat (by rw [e2k]; omega), e2k]; omega
  have e4k : (k + k + k + k).toNat = 4 * k.toNat := by
    rw [c.add_toNat (by rw [e3k]; omega), e3k]; omega
  have l1 : (n + n - k).toNat = 2 * n.toNat - k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en]; omega)), en]
  have l2 : (n + n - (k + k)).toNat = 2 * n.toNat - 2 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, e2k]; omega)), en, e2k]
  have l3 : (n + n - (k + k + k)).toNat = 2 * n.toNat - 3 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, e3k]; omega)), en, e3k]
  have ec1 : (co + k).toNat = co.toNat + k.toNat := c.add_toNat (by omega)
  have ec2 : (co + (k + k)).toNat = co.toNat + 2 * k.toNat := by
    rw [c.add_toNat (by rw [e2k]; omega), e2k]
  have ec3 : (co + (k + k + k)).toNat = co.toNat + 3 * k.toNat := by
    rw [c.add_toNat (by rw [e3k]; omega), e3k]
  have ec4 : (co + (k + k + k + k)).toNat = co.toNat + 4 * k.toNat := by
    rw [c.add_toNat (by rw [e4k]; omega), e4k]
  let c1 := zeroWin c co (n + n) (by rw [en]; omega)
  have h1 : c1.n = c.n := by simp [c1]
  let c2 := copyWin c1 co r0 0 r0.usize (by rw [usize_toNat]; simp) (by rw [usize_toNat]; omega)
  have h2 : c2.n = c.n := by simp [c2, h1]
  let c3 := copyWin c2 (co + (k + k + k + k)) ri 0 ri.usize (by rw [usize_toNat]; simp)
    (by rw [usize_toNat, ec4]; omega)
  have h3 : c3.n = c.n := by simp [c3, h2]
  let c4 := addClamp c3 (co + k) (n + n - k) (by rw [ec1, l1]; omega) e1
  have h4 : c4.n = c.n := by simp [c4, h3]
  let c5 := addClamp c4 (co + (k + k)) (n + n - (k + k)) (by rw [ec2, l2]; omega) e2
  have h5 : c5.n = c.n := by simp [c5, h4]
  addClamp c5 (co + (k + k + k)) (n + n - (k + k + k)) (by rw [ec3, l3]; omega) e3

@[simp] public theorem n_toom3Compose (c co n k hc hk r0 e1 e2 e3 ri h0 hi) :
    (toom3Compose c co n k hc hk r0 e1 e2 e3 ri h0 hi).n = c.n := by
  simp [toom3Compose]

/-! ## Toom-4 evaluation and interpolation -/

/-- `|x - y|` and whether `x < y`. -/
@[inline, expose] public def absSub (x y : BigNat) : BigNat × Bool :=
  if cmp x y == .lt then (sub y x, true) else (sub x y, false)

public theorem n_absSub_le (x y : BigNat) {k : Nat} (hx : x.n ≤ k) (hy : y.n ≤ k) :
    (absSub x y).1.n ≤ k := by
  unfold absSub; split
  · have := n_sub_le y x; simp only; omega
  · have := n_sub_le x y; simp only; omega

/-- `x * 2^s` for a small shift. -/
@[inline, expose] public def shl (x : BigNat) (s : USize) : BigNat := (shiftLeft x s).get

/--
The values at `1`, `-1`, `2`, `-2` and `8` times the value at `1/2` of `x0 + x1 X + x2 X^2 + x3 X^3`,
the values at negative points as magnitude and whether they are negative.
-/
@[inline, expose] public def toom4Eval (x0 x1 x2 x3 : BigNat) :
    BigNat × (BigNat × Bool) × BigNat × (BigNat × Bool) × BigNat :=
  let e := (add x0 x2).get
  let o := (add x1 x3).get
  let e2 := (add x0 (shl x2 2)).get
  let o2 := (add (shl x1 1) (shl x3 3)).get
  ((add e o).get, absSub e o, (add e2 o2).get, absSub e2 o2,
    (add (add (shl x0 3) (shl x1 2)).get (add (shl x2 1) x3).get).get)

public theorem shiftRight_six_toNat (n : USize) : (n >>> 6).toNat = n.toNat / 64 := by
  have : (6 : USize).toNat % System.Platform.numBits = 6 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  rw [USize.toNat_shiftRight, this, Nat.shiftRight_eq_div_pow]

public theorem n_shiftLeft_le (a : BigNat) (sh : USize) :
    (shiftLeft a sh).get.n ≤ a.n + sh.toNat / 64 + 1 := by
  have hq := shiftRight_six_toNat sh
  unfold shiftLeft
  dsimp only
  split
  · next h =>
    rw [Res.pure_get]
    refine Nat.le_trans (n_normalize_le _) ?_
    have := maxBytes_lt
    have h1 : (a.usize + sh >>> 6).toNat = a.n + (sh >>> 6).toNat := by
      rw [toNat_add_of_lt_size (by rw [usize_toNat]; omega), usize_toNat]
    have h2 : (a.usize + sh >>> 6 + 1).toNat = a.n + (sh >>> 6).toNat + 1 := by
      rw [toNat_succ_of_lt_size (by rw [h1]; omega), h1]
    split <;> simp only [n_copyLoop, n_shlLoop, n_zeros, h2, hq] <;> omega
  · simp only [Res.oom, n_outOfMemory]; omega

public theorem n_shl_le (x : BigNat) (s : USize) (hs : s.toNat < 64) {k : Nat} (hx : x.n ≤ k) :
    (shl x s).n ≤ k + 1 := by
  have := n_shiftLeft_le x s
  have : s.toNat / 64 = 0 := Nat.div_eq_of_lt hs
  simp only [shl]; omega

public theorem n_toom4Eval (x0 x1 x2 x3 : BigNat) {k : Nat} (h0 : x0.n ≤ k) (h1 : x1.n ≤ k)
    (h2 : x2.n ≤ k) (h3 : x3.n ≤ k) :
    (toom4Eval x0 x1 x2 x3).1.n ≤ k + 6 ∧ (toom4Eval x0 x1 x2 x3).2.1.1.n ≤ k + 6 ∧
      (toom4Eval x0 x1 x2 x3).2.2.1.n ≤ k + 6 ∧ (toom4Eval x0 x1 x2 x3).2.2.2.1.1.n ≤ k + 6 ∧
      (toom4Eval x0 x1 x2 x3).2.2.2.2.n ≤ k + 6 := by
  have s0 := n_shl_le x0 3 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h0
  have s1 := n_shl_le x1 1 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h1
  have s1' := n_shl_le x1 2 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h1
  have s2 := n_shl_le x2 2 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h2
  have s2' := n_shl_le x2 1 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h2
  have s3 := n_shl_le x3 3 (Nat.lt_of_le_of_lt (Nat.le_of_eq (usize_lit_toNat _ (by decide))) (by decide)) h3
  have he := n_get_add_le x0 x2 h0 h2
  have ho := n_get_add_le x1 x3 h1 h3
  have he2 := n_get_add_le x0 (shl x2 2) (k := k + 1) (by omega) s2
  have ho2 := n_get_add_le (shl x1 1) (shl x3 3) s1 s3
  have hp1 := n_get_add_le (add x0 x2).get (add x1 x3).get he ho
  have hp2 := n_get_add_le (add x0 (shl x2 2)).get (add (shl x1 1) (shl x3 3)).get he2 ho2
  have hm1 := n_absSub_le (add x0 x2).get (add x1 x3).get he ho
  have hm2 := n_absSub_le (add x0 (shl x2 2)).get (add (shl x1 1) (shl x3 3)).get he2 ho2
  have hh1 := n_get_add_le (shl x0 3) (shl x1 2) s0 s1'
  have hh2 := n_get_add_le (shl x2 1) x3 (k := k + 1) s2' (by omega)
  have hh := n_get_add_le (add (shl x0 3) (shl x1 2)).get (add (shl x2 1) x3).get hh1 hh2
  simp only [toom4Eval]
  omega

/--
The coefficients `c1, …, c5` of `c0 + c1 X + … + c6 X^6` from its values `r0 = c0`, `r1` at `1`, `rm1`
at `-1` (`-rm1` if `neg1`), `r2` at `2`, `rm2` at `-2` (`-rm2` if `neg2`), `rh = 64 P(1/2)` and
`ri = c6`.
-/
@[inline, expose] public def toom4Interp (r0 r1 rm1 : BigNat) (neg1 : Bool) (r2 rm2 : BigNat)
    (neg2 : Bool) (rh ri : BigNat) : BigNat × BigNat × BigNat × BigNat × BigNat :=
  let s1 := (add r1 rm1).get
  let d1 := sub r1 rm1
  let s2 := (add r2 rm2).get
  let d2 := sub r2 rm2
  let ev1 := if neg1 then d1 else s1
  let od1 := if neg1 then s1 else d1
  let ev2 := if neg2 then d2 else s2
  let od2 := if neg2 then s2 else d2
  let e1 := sub (sub (shiftRight ev1 1) r0) ri
  let e2 := sub (sub (shiftRight ev2 1) r0) (shl ri 6)
  let c4 := divExact (shiftRight (sub e2 (shl e1 2)) 2) 3 12297829382473034411
  let c2 := sub e1 c4
  let o1 := shiftRight od1 1
  let o2 := shiftRight od2 2
  let hh := shiftRight (sub (sub (sub (sub rh (shl r0 6)) (shl c2 4)) (shl c4 2)) ri) 1
  let u := divExact (sub o2 o1) 3 12297829382473034411
  let v := sub (shl o1 4) hh
  let c5 := divExact (sub (add (shl u 3) (shl u 2)).get v) 45 5738987045154082725
  let c3 := sub u (add (shl c5 2) c5).get
  (sub (sub o1 c3) c5, c2, c3, c4, c5)

/--
`c[co, co + 2 n) := r0 + c1 X + … + c5 X^5 + ri X^6` for `X = 2^(64 k)`, where `r0` and `ri` have at
most `2 k` and `2 n - 6 k` digits.
-/
@[inline, expose] public def toom4Compose (c : BigNat) (co n k : USize)
    (hc : co.toNat + 2 * n.toNat ≤ c.n) (hk : 6 * k.toNat ≤ 2 * n.toNat)
    (r0 e1 e2 e3 e4 e5 ri : BigNat) (h0 : r0.n ≤ 2 * k.toNat)
    (hi : ri.n + 6 * k.toNat ≤ 2 * n.toNat) : BigNat :=
  have en : (n + n).toNat = 2 * n.toNat := (c.add_toNat (by omega)).trans (by omega)
  have ek1 : (k * 1).toNat = 1 * k.toNat := by
    have e : (1 : USize).toNat = 1 := usize_lit_toNat 1 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec1 : (co + k * 1).toNat = co.toNat + 1 * k.toNat := by
    rw [c.add_toNat (by rw [ek1]; omega), ek1]
  have el1 : (n + n - k * 1).toNat = 2 * n.toNat - 1 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek1]; omega)), en, ek1]
  have ek2 : (k * 2).toNat = 2 * k.toNat := by
    have e : (2 : USize).toNat = 2 := usize_lit_toNat 2 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec2 : (co + k * 2).toNat = co.toNat + 2 * k.toNat := by
    rw [c.add_toNat (by rw [ek2]; omega), ek2]
  have el2 : (n + n - k * 2).toNat = 2 * n.toNat - 2 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek2]; omega)), en, ek2]
  have ek3 : (k * 3).toNat = 3 * k.toNat := by
    have e : (3 : USize).toNat = 3 := usize_lit_toNat 3 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec3 : (co + k * 3).toNat = co.toNat + 3 * k.toNat := by
    rw [c.add_toNat (by rw [ek3]; omega), ek3]
  have el3 : (n + n - k * 3).toNat = 2 * n.toNat - 3 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek3]; omega)), en, ek3]
  have ek4 : (k * 4).toNat = 4 * k.toNat := by
    have e : (4 : USize).toNat = 4 := usize_lit_toNat 4 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec4 : (co + k * 4).toNat = co.toNat + 4 * k.toNat := by
    rw [c.add_toNat (by rw [ek4]; omega), ek4]
  have el4 : (n + n - k * 4).toNat = 2 * n.toNat - 4 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek4]; omega)), en, ek4]
  have ek5 : (k * 5).toNat = 5 * k.toNat := by
    have e : (5 : USize).toNat = 5 := usize_lit_toNat 5 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec5 : (co + k * 5).toNat = co.toNat + 5 * k.toNat := by
    rw [c.add_toNat (by rw [ek5]; omega), ek5]
  have el5 : (n + n - k * 5).toNat = 2 * n.toNat - 5 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek5]; omega)), en, ek5]
  have ek6 : (k * 6).toNat = 6 * k.toNat := by
    have e : (6 : USize).toNat = 6 := usize_lit_toNat 6 (by decide)
    rw [USize.toNat_mul, e, Nat.mod_eq_of_lt (by
      have := c.n_small; omega), Nat.mul_comm]
  have ec6 : (co + k * 6).toNat = co.toNat + 6 * k.toNat := by
    rw [c.add_toNat (by rw [ek6]; omega), ek6]
  have el6 : (n + n - k * 6).toNat = 2 * n.toNat - 6 * k.toNat := by
    rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [en, ek6]; omega)), en, ek6]
  let c1 := zeroWin c co (n + n) (by rw [en]; omega)
  have h1 : c1.n = c.n := by simp [c1]
  let c2 := copyWin c1 co r0 0 r0.usize (by rw [usize_toNat]; simp) (by rw [usize_toNat]; omega)
  have h2 : c2.n = c.n := by simp [c2, h1]
  let c3 := copyWin c2 (co + k * 6) ri 0 ri.usize (by rw [usize_toNat]; simp)
    (by rw [usize_toNat, ec6]; omega)
  have h3 : c3.n = c.n := by simp [c3, h2]
  let c4 := addClamp c3 (co + k * 1) (n + n - k * 1) (by rw [ec1, el1]; omega) e1
  have h4 : c4.n = c.n := by simp [c4, h3]
  let c5 := addClamp c4 (co + k * 2) (n + n - k * 2) (by rw [ec2, el2]; omega) e2
  have h5 : c5.n = c.n := by simp [c5, h4]
  let c6 := addClamp c5 (co + k * 3) (n + n - k * 3) (by rw [ec3, el3]; omega) e3
  have h6 : c6.n = c.n := by simp [c6, h5]
  let c7 := addClamp c6 (co + k * 4) (n + n - k * 4) (by rw [ec4, el4]; omega) e4
  have h7 : c7.n = c.n := by simp [c7, h6]
  addClamp c7 (co + k * 5) (n + n - k * 5) (by rw [ec5, el5]; omega) e5

@[simp] public theorem n_toom4Compose (c co n k hc hk r0 e1 e2 e3 e4 e5 ri h0 hi) :
    (toom4Compose c co n k hc hk r0 e1 e2 e3 e4 e5 ri h0 hi).n = c.n := by
  simp [toom4Compose]

/-! ## Multiplication -/

/-- A zero buffer for the product of `x` and `y`. -/
@[inline, expose] public def prodBuf (x y : BigNat) (h : (x.n + y.n) * 8 ≤ maxBytes) : BigNat :=
  zeros (x.usize + y.usize) (by rw [usize_add_toNat x y h]; exact h)

@[simp] public theorem n_prodBuf (x y h) : (prodBuf x y h).n = x.n + y.n := by
  simp [prodBuf, usize_add_toNat x y h]

/-- The size from which `mulInto` multiplies balanced operands by Karatsuba. -/
@[inline, expose] public def karatsubaThreshold : USize := 32
/-- The size from which `mulInto` multiplies balanced operands by Toom-3. -/
@[inline, expose] public def toom3Threshold : USize := 250
/-- The size from which `mulInto` multiplies balanced operands by Toom-4. -/
@[inline, expose] public def toom4Threshold : USize := 600
/-- The size from which `mulInto` squares by Toom-4. -/
@[inline, expose] public def sqrToom4Threshold : USize := 700
/-- The size from which `mulInto` squares by Karatsuba. -/
@[inline, expose] public def sqrKaratsubaThreshold : USize := 80
/-- The size from which `mulInto` squares by Toom-3. -/
@[inline, expose] public def sqrToom3Threshold : USize := 450

/-- Products with both operands of at least this many digits use the transforms. -/
@[inline, expose] public def nttThreshold : USize := 1500
/-- Squares of at least this many digits use the transforms. -/
@[inline, expose] public def sqrNttThreshold : USize := 1200

public theorem karatsubaThreshold_toNat : karatsubaThreshold.toNat = 32 := usize_lit_toNat 32 (by decide)
public theorem toom3Threshold_toNat : toom3Threshold.toNat = 250 := usize_lit_toNat 250 (by decide)
public theorem sqrKaratsubaThreshold_toNat : sqrKaratsubaThreshold.toNat = 80 :=
  usize_lit_toNat 80 (by decide)
public theorem toom4Threshold_toNat : toom4Threshold.toNat = 600 := usize_lit_toNat 600 (by decide)
public theorem sqrToom4Threshold_toNat : sqrToom4Threshold.toNat = 700 := usize_lit_toNat 700 (by decide)
public theorem sqrToom3Threshold_toNat : sqrToom3Threshold.toNat = 450 := usize_lit_toNat 450 (by decide)

public theorem shiftRight_one_toNat (n : USize) : (n >>> 1).toNat = n.toNat / 2 := by
  have : (1 : USize).toNat % System.Platform.numBits = 1 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  rw [USize.toNat_shiftRight, this, Nat.shiftRight_eq_div_pow]

public theorem three_usize_toNat : (3 : USize).toNat = 3 := usize_lit_toNat 3 (by decide)

/-- The Karatsuba split `n = m + h` with `h = ⌊n / 2⌋`. -/
public theorem kara_split (n : USize) :
    (n >>> 1).toNat = n.toNat / 2 ∧ (n - (n >>> 1)).toNat = n.toNat - n.toNat / 2 := by
  have e := shiftRight_one_toNat n
  exact ⟨e, by rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega)), e]⟩

/-- The Toom-3 split `n = 2 k + l` with `k = ⌈n / 3⌉`. -/
public theorem toom3_split (n : USize) (c : BigNat) (hn : n.toNat ≤ c.n) :
    ((n + 2) / 3).toNat = (n.toNat + 2) / 3 := by
  rw [USize.toNat_div, three_usize_toNat, toNat_add_of_lt_size (by
    have := c.n_small; rw [two_usize_toNat]; omega), two_usize_toNat]

/--
A multiplication into a window, for operands of fewer than `N` digits in total: the recursive calls
of `mulInto`.
-/
public abbrev MulRec (N : Nat) : Type :=
  (x : BigNat) → (xo nx : USize) → xo.toNat + nx.toNat ≤ x.n → (y : BigNat) → (yo ny : USize) →
    yo.toNat + ny.toNat ≤ y.n → (c : BigNat) → (co : USize) →
    co.toNat + nx.toNat + ny.toNat ≤ c.n → nx.toNat + ny.toNat < N → {c' : BigNat // c'.n = c.n}

/-- `rec x y` into a fresh buffer, normalized. -/
@[inline, expose] public def MulRec.full {N : Nat} (rec : MulRec N) (x y : BigNat)
    (h : (x.n + y.n) * 8 ≤ maxBytes) (hN : x.n + y.n < N) : BigNat :=
  (rec x 0 x.usize (by simp [usize_toNat]) y 0 y.usize (by simp [usize_toNat]) (prodBuf x y h) 0
    (by simp [usize_toNat]) (by simp [usize_toNat]; omega)).1.normalize

public theorem MulRec.n_full_le {N : Nat} (rec : MulRec N) (x y h hN) :
    (rec.full x y h hN).n ≤ x.n + y.n := by
  have h1 := n_normalize_le (rec x 0 x.usize (by simp [usize_toNat]) y 0 y.usize
    (by simp [usize_toNat]) (prodBuf x y h) 0 (by simp [usize_toNat]) (by simp [usize_toNat]; omega)).1
  have h2 := (rec x 0 x.usize (by simp [usize_toNat]) y 0 y.usize
    (by simp [usize_toNat]) (prodBuf x y h) 0 (by simp [usize_toNat]) (by simp [usize_toNat]; omega)).2
  have h3 := n_prodBuf x y h
  simp only [MulRec.full]; omega

set_option maxHeartbeats 1000000 in
/--
Karatsuba multiplication of `a[ao, ao + n)` and `b[bo, bo + n)` into `c[co, co + 2 n)`:
`a * b = z0 + (z0 + z2 - (a0 - a1) (b0 - b1)) X + z2 X^2`.
-/
@[inline, expose] public def karaInto {n : USize} (rec : MulRec (2 * n.toNat)) (a : BigNat) (ao : USize)
    (ha : ao.toNat + n.toNat ≤ a.n) (b : BigNat) (bo : USize) (hb : bo.toNat + n.toNat ≤ b.n)
    (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) (hn : 4 ≤ n.toNat) :
    {c' : BigNat // c'.n = c.n} :=
  have hh : {x : USize // x.toNat = n.toNat / 2} := ⟨n >>> 1, (kara_split n).1⟩
  have hm : {x : USize // x.toNat = n.toNat - n.toNat / 2} := ⟨n - (n >>> 1), (kara_split n).2⟩
  let h := hh.1
  let m := hm.1
  have eh : h.toNat = n.toNat / 2 := hh.2
  have em : m.toNat = n.toNat - n.toNat / 2 := hm.2
  have ham : ao.toNat + m.toNat + h.toNat ≤ a.n := by omega
  have hbm : bo.toNat + m.toNat + h.toNat ≤ b.n := by omega
  have hmh : h.toNat ≤ m.toNat ∧ m.toNat ≤ h.toNat + 1 := by omega
  have eam : (ao + m).toNat = ao.toNat + m.toNat := a.add_toNat (by omega)
  have ebm : (bo + m).toNat = bo.toNat + m.toNat := b.add_toNat (by omega)
  have ecm : (co + m).toNat = co.toNat + m.toNat := c.add_toNat (by omega)
  have e2m : (m + m).toNat = 2 * m.toNat := (c.add_toNat (by omega)).trans (by omega)
  have e2m1 : (m + m + 1).toNat = 2 * m.toNat + 1 := by
    rw [toNat_succ_of_lt_size (by have := c.n_small; omega), e2m]
  have ecmm : (co + m + m).toNat = co.toNat + 2 * m.toNat := by
    rw [c.add_toNat (by rw [ecm]; omega), ecm]; omega
  have e2h : (h + h).toNat = 2 * h.toNat := (c.add_toNat (by omega)).trans (by omega)
  have enh : (n + h).toNat = n.toNat + h.toNat := c.add_toNat (by omega)
  let sa := ltHalves a ao m h ham hmh
  let sb := ltHalves b bo m h hbm hmh
  let da := absDiffHalves a ao m h ham hmh.1 sa
  let db := absDiffHalves b bo m h hbm hmh.1 sb
  let c1 := rec a ao m (by omega) b bo m (by omega) c co (by omega) (by omega)
  let c2 := rec a (ao + m) h (by omega) b (bo + m) h (by omega) c1.1 (co + m + m)
    (by rw [ecmm, c1.2]; omega) (by omega)
  have hz : (m + m).toNat * 8 ≤ maxBytes := by have := c.n_le; omega
  let t := rec da 0 m (by rw [n_absDiffHalves, USize.toNat_zero]; omega) db 0 m (by rw [n_absDiffHalves, USize.toNat_zero]; omega) (zeros (m + m) hz) 0
    (by rw [n_zeros, e2m, USize.toNat_zero]; omega) (by omega)
  have hz1 : (m + m + 1).toNat * 8 ≤ maxBytes := by have := c.n_le; omega
  let w0 := copyWin (zeros (m + m + 1) hz1) 0 c2.1 co (m + m) (by rw [c2.2, c1.2]; omega)
    (by rw [n_zeros, e2m1, e2m, USize.toNat_zero]; omega)
  have hw0 : w0.n = 2 * m.toNat + 1 := by simp only [w0, n_copyWin, n_zeros, e2m1]
  let w1 := addWin w0 0 (m + m + 1) (by rw [hw0, e2m1, USize.toNat_zero]; omega) c2.1 (co + m + m) (h + h)
    (by rw [c2.2, c1.2, ecmm, e2h]; omega) (by rw [e2h, e2m1]; omega) 0 (by simp) 0
  have hw1 : w1.n = 2 * m.toNat + 1 := by simp only [w1, n_addWin, hw0]
  let w2 :=
    if sa = sb then
      subWin w1 0 (m + m + 1) (by rw [hw1, e2m1, USize.toNat_zero]; omega) t.1 0 (m + m) (by rw [t.2, n_zeros, e2m, USize.toNat_zero]; omega)
        (by rw [e2m, e2m1]; omega) 0 (by simp) 0
    else
      addWin w1 0 (m + m + 1) (by rw [hw1, e2m1, USize.toNat_zero]; omega) t.1 0 (m + m) (by rw [t.2, n_zeros, e2m, USize.toNat_zero]; omega)
        (by rw [e2m, e2m1]; omega) 0 (by simp) 0
  have hw2 : w2.n = 2 * m.toNat + 1 := by simp only [w2]; split <;> simp only [n_addWin, n_subWin, hw1]
  ⟨addWin c2.1 (co + m) (n + h) (by rw [c2.2, c1.2, ecm, enh]; omega) w2 0 (m + m + 1)
    (by rw [hw2, e2m1, USize.toNat_zero]; omega) (by rw [e2m1, enh]; omega) 0 (by simp) 0, by rw [n_addWin, c2.2, c1.2]⟩

set_option maxHeartbeats 1000000 in
/-- Toom-3 multiplication of `a[ao, ao + n)` and `b[bo, bo + n)` into `c[co, co + 2 n)`, with the
evaluation points `0, 1, -1, 2, ∞`. -/
@[inline, expose] public def toom3Into {n : USize} (rec : MulRec (2 * n.toNat)) (a : BigNat) (ao : USize)
    (ha : ao.toNat + n.toNat ≤ a.n) (b : BigNat) (bo : USize) (hb : bo.toNat + n.toNat ≤ b.n)
    (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) (hn : 16 ≤ n.toNat) :
    {c' : BigNat // c'.n = c.n} :=
  have hk : {x : USize // x.toNat = (n.toNat + 2) / 3} := ⟨(n + 2) / 3, toom3_split n c (by omega)⟩
  let k := hk.1
  have ek : k.toNat = (n.toNat + 2) / 3 := hk.2
  have e2k : (k + k).toNat = 2 * k.toNat := (c.add_toNat (by omega)).trans (by omega)
  have eak : (ao + k).toNat = ao.toNat + k.toNat := a.add_toNat (by omega)
  have eak2 : (ao + (k + k)).toNat = ao.toNat + 2 * k.toNat := by
    rw [a.add_toNat (by rw [e2k]; omega), e2k]
  have ean : (ao + n).toNat = ao.toNat + n.toNat := a.add_toNat (by omega)
  have ebk : (bo + k).toNat = bo.toNat + k.toNat := b.add_toNat (by omega)
  have ebk2 : (bo + (k + k)).toNat = bo.toNat + 2 * k.toNat := by
    rw [b.add_toNat (by rw [e2k]; omega), e2k]
  have ebn : (bo + n).toNat = bo.toNat + n.toNat := b.add_toNat (by omega)
  let a0 := slice a ao (ao + k)
  let a1 := slice a (ao + k) (ao + (k + k))
  let a2 := slice a (ao + (k + k)) (ao + n)
  let b0 := slice b bo (bo + k)
  let b1 := slice b (bo + k) (bo + (k + k))
  let b2 := slice b (bo + (k + k)) (bo + n)
  have sa0 : a0.n ≤ k.toNat := by
    have : a0.n ≤ (ao + k).toNat - ao.toNat := (n_slice_le a ao (ao + k)).1; omega
  have sa1 : a1.n ≤ k.toNat := by
    have : a1.n ≤ (ao + (k + k)).toNat - (ao + k).toNat := (n_slice_le a _ _).1; omega
  have sa2 : a2.n ≤ n.toNat - 2 * k.toNat := by
    have : a2.n ≤ (ao + n).toNat - (ao + (k + k)).toNat := (n_slice_le a _ _).1; omega
  have sb0 : b0.n ≤ k.toNat := by
    have : b0.n ≤ (bo + k).toNat - bo.toNat := (n_slice_le b bo (bo + k)).1; omega
  have sb1 : b1.n ≤ k.toNat := by
    have : b1.n ≤ (bo + (k + k)).toNat - (bo + k).toNat := (n_slice_le b _ _).1; omega
  have sb2 : b2.n ≤ n.toNat - 2 * k.toNat := by
    have : b2.n ≤ (bo + n).toNat - (bo + (k + k)).toNat := (n_slice_le b _ _).1; omega
  let pa := toom3Eval a0 a1 a2
  let pb := toom3Eval b0 b1 b2
  have hpa : pa.1.n ≤ k.toNat + 4 ∧ pa.2.1.n ≤ k.toNat + 4 ∧ pa.2.2.2.n ≤ k.toNat + 4 :=
    n_toom3Eval a0 a1 a2 (k := k.toNat) (by omega) (by omega) (by omega)
  have hpb : pb.1.n ≤ k.toNat + 4 ∧ pb.2.1.n ≤ k.toNat + 4 ∧ pb.2.2.2.n ≤ k.toNat + 4 :=
    n_toom3Eval b0 b1 b2 (k := k.toNat) (by omega) (by omega) (by omega)
  have hcn := c.n_le
  let r0 := rec.full a0 b0 (by omega) (by omega)
  let r1 := rec.full pa.1 pb.1 (by omega) (by omega)
  let rm := rec.full pa.2.1 pb.2.1 (by omega) (by omega)
  let r2 := rec.full pa.2.2.2 pb.2.2.2 (by omega) (by omega)
  let ri := rec.full a2 b2 (by omega) (by omega)
  have hr0 : r0.n ≤ 2 * k.toNat := by
    have : r0.n ≤ a0.n + b0.n := rec.n_full_le a0 b0 (by omega) (by omega); omega
  have hri : ri.n + 4 * k.toNat ≤ 2 * n.toNat := by
    have : ri.n ≤ a2.n + b2.n := rec.n_full_le a2 b2 (by omega) (by omega); omega
  let e := toom3Interp r0 r1 rm (pa.2.2.1 != pb.2.2.1) r2 ri
  ⟨toom3Compose c co n k hc (by omega) r0 e.1 e.2.1 e.2.2 ri hr0 hri, by simp⟩

/-- The Toom-4 split `n = 3 k + l` with `k = ⌈n / 4⌉`. -/
public theorem toom4_split (n : USize) (c : BigNat) (hn : n.toNat ≤ c.n) :
    ((n + 3) / 4).toNat = (n.toNat + 3) / 4 := by
  have e3 : (3 : USize).toNat = 3 := usize_lit_toNat 3 (by decide)
  have e4 : (4 : USize).toNat = 4 := usize_lit_toNat 4 (by decide)
  rw [USize.toNat_div, e4, toNat_add_of_lt_size (by have := c.n_small; rw [e3]; omega), e3]

set_option maxHeartbeats 1000000 in
/-- Toom-4 multiplication of `a[ao, ao + n)` and `b[bo, bo + n)` into `c[co, co + 2 n)`, with the
evaluation points `0, 1, -1, 2, -2, 1/2, ∞`. -/
@[inline, expose] public def toom4Into {n : USize} (rec : MulRec (2 * n.toNat)) (a : BigNat) (ao : USize)
    (ha : ao.toNat + n.toNat ≤ a.n) (b : BigNat) (bo : USize) (hb : bo.toNat + n.toNat ≤ b.n)
    (c : BigNat) (co : USize) (hc : co.toNat + 2 * n.toNat ≤ c.n) (hn : 64 ≤ n.toNat) :
    {c' : BigNat // c'.n = c.n} :=
  have hk : {x : USize // x.toNat = (n.toNat + 3) / 4} := ⟨(n + 3) / 4, toom4_split n c (by omega)⟩
  let k := hk.1
  have ek : k.toNat = (n.toNat + 3) / 4 := hk.2
  have e2k : (k + k).toNat = 2 * k.toNat := (c.add_toNat (by omega)).trans (by omega)
  have e3k : (k + k + k).toNat = 3 * k.toNat := by
    rw [c.add_toNat (by rw [e2k]; omega), e2k]; omega
  have eak : (ao + k).toNat = ao.toNat + k.toNat := a.add_toNat (by omega)
  have eak2 : (ao + (k + k)).toNat = ao.toNat + 2 * k.toNat := by
    rw [a.add_toNat (by rw [e2k]; omega), e2k]
  have eak3 : (ao + (k + k + k)).toNat = ao.toNat + 3 * k.toNat := by
    rw [a.add_toNat (by rw [e3k]; omega), e3k]
  have ean : (ao + n).toNat = ao.toNat + n.toNat := a.add_toNat (by omega)
  have ebk : (bo + k).toNat = bo.toNat + k.toNat := b.add_toNat (by omega)
  have ebk2 : (bo + (k + k)).toNat = bo.toNat + 2 * k.toNat := by
    rw [b.add_toNat (by rw [e2k]; omega), e2k]
  have ebk3 : (bo + (k + k + k)).toNat = bo.toNat + 3 * k.toNat := by
    rw [b.add_toNat (by rw [e3k]; omega), e3k]
  have ebn : (bo + n).toNat = bo.toNat + n.toNat := b.add_toNat (by omega)
  let a0 := slice a ao (ao + k)
  let a1 := slice a (ao + k) (ao + (k + k))
  let a2 := slice a (ao + (k + k)) (ao + (k + k + k))
  let a3 := slice a (ao + (k + k + k)) (ao + n)
  let b0 := slice b bo (bo + k)
  let b1 := slice b (bo + k) (bo + (k + k))
  let b2 := slice b (bo + (k + k)) (bo + (k + k + k))
  let b3 := slice b (bo + (k + k + k)) (bo + n)
  have sa0 : a0.n ≤ k.toNat := by
    have : a0.n ≤ (ao + k).toNat - ao.toNat := (n_slice_le a ao (ao + k)).1; omega
  have sa1 : a1.n ≤ k.toNat := by
    have : a1.n ≤ (ao + (k + k)).toNat - (ao + k).toNat := (n_slice_le a _ _).1; omega
  have sa2 : a2.n ≤ k.toNat := by
    have : a2.n ≤ (ao + (k + k + k)).toNat - (ao + (k + k)).toNat := (n_slice_le a _ _).1; omega
  have sa3 : a3.n ≤ n.toNat - 3 * k.toNat := by
    have : a3.n ≤ (ao + n).toNat - (ao + (k + k + k)).toNat := (n_slice_le a _ _).1; omega
  have sb0 : b0.n ≤ k.toNat := by
    have : b0.n ≤ (bo + k).toNat - bo.toNat := (n_slice_le b bo (bo + k)).1; omega
  have sb1 : b1.n ≤ k.toNat := by
    have : b1.n ≤ (bo + (k + k)).toNat - (bo + k).toNat := (n_slice_le b _ _).1; omega
  have sb2 : b2.n ≤ k.toNat := by
    have : b2.n ≤ (bo + (k + k + k)).toNat - (bo + (k + k)).toNat := (n_slice_le b _ _).1; omega
  have sb3 : b3.n ≤ n.toNat - 3 * k.toNat := by
    have : b3.n ≤ (bo + n).toNat - (bo + (k + k + k)).toNat := (n_slice_le b _ _).1; omega
  let pa := toom4Eval a0 a1 a2 a3
  let pb := toom4Eval b0 b1 b2 b3
  have hpa : pa.1.n ≤ k.toNat + 6 ∧ pa.2.1.1.n ≤ k.toNat + 6 ∧ pa.2.2.1.n ≤ k.toNat + 6 ∧
      pa.2.2.2.1.1.n ≤ k.toNat + 6 ∧ pa.2.2.2.2.n ≤ k.toNat + 6 :=
    n_toom4Eval a0 a1 a2 a3 (k := k.toNat) (by omega) (by omega) (by omega) (by omega)
  have hpb : pb.1.n ≤ k.toNat + 6 ∧ pb.2.1.1.n ≤ k.toNat + 6 ∧ pb.2.2.1.n ≤ k.toNat + 6 ∧
      pb.2.2.2.1.1.n ≤ k.toNat + 6 ∧ pb.2.2.2.2.n ≤ k.toNat + 6 :=
    n_toom4Eval b0 b1 b2 b3 (k := k.toNat) (by omega) (by omega) (by omega) (by omega)
  have hcn := c.n_le
  let r0 := rec.full a0 b0 (by omega) (by omega)
  let r1 := rec.full pa.1 pb.1 (by omega) (by omega)
  let rm1 := rec.full pa.2.1.1 pb.2.1.1 (by omega) (by omega)
  let r2 := rec.full pa.2.2.1 pb.2.2.1 (by omega) (by omega)
  let rm2 := rec.full pa.2.2.2.1.1 pb.2.2.2.1.1 (by omega) (by omega)
  let rh := rec.full pa.2.2.2.2 pb.2.2.2.2 (by omega) (by omega)
  let ri := rec.full a3 b3 (by omega) (by omega)
  have hr0 : r0.n ≤ 2 * k.toNat := by
    have : r0.n ≤ a0.n + b0.n := rec.n_full_le a0 b0 (by omega) (by omega); omega
  have hri : ri.n + 6 * k.toNat ≤ 2 * n.toNat := by
    have : ri.n ≤ a3.n + b3.n := rec.n_full_le a3 b3 (by omega) (by omega); omega
  let e := toom4Interp r0 r1 rm1 (pa.2.1.2 != pb.2.1.2) r2 rm2 (pa.2.2.2.1.2 != pb.2.2.2.1.2) rh ri
  ⟨toom4Compose c co n k hc (by omega) r0 e.1 e.2.1 e.2.2.1 e.2.2.2.1 e.2.2.2.2 ri hr0 hri, by simp⟩

/-- `a[ao, ao + na) * b[bo, bo + nb)` into `c[co, co + na + nb)` for `nb < na`: `a[ao, ao + nb) * b`,
then the rest of `a` times `b`. -/
@[inline, expose] public def unbalInto {na nb : USize} (rec : MulRec (na.toNat + nb.toNat)) (a : BigNat) (ao : USize)
    (ha : ao.toNat + na.toNat ≤ a.n) (b : BigNat) (bo : USize) (hb : bo.toNat + nb.toNat ≤ b.n)
    (c : BigNat) (co : USize) (hc : co.toNat + na.toNat + nb.toNat ≤ c.n)
    (hn : 0 < nb.toNat ∧ nb.toNat < na.toNat) : {c' : BigNat // c'.n = c.n} :=
  have eab : (ao + nb).toNat = ao.toNat + nb.toNat := a.add_toNat (by omega)
  have ecb : (co + nb).toNat = co.toNat + nb.toNat := c.add_toNat (by omega)
  have eab' : (na - nb).toNat = na.toNat - nb.toNat :=
    USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega))
  let c1 := rec a ao nb (by omega) b bo nb hb c co (by omega) (by omega)
  let s := copyWin (zeros nb (by have := b.n_le; omega)) 0 c1.1 (co + nb) nb
    (by rw [c1.2, ecb]; omega) (by simp)
  let c2 := rec a (ao + nb) (na - nb) (by omega) b bo nb hb c1.1 (co + nb)
    (by rw [c1.2, ecb, eab']; omega) (by omega)
  ⟨addWin c2.1 (co + nb) na (by rw [c2.2, c1.2, ecb]; omega) s 0 nb (by simp [s]) (by omega) 0
    (by simp) 0, by rw [n_addWin, c2.2, c1.2]⟩

/-- Whether `a[ao, ao + i)` and `b[bo, bo + i)` are equal, comparing from the top digit down. -/
@[expose] public def eqWin (a : BigNat) (ao : USize) (b : BigNat) (bo : USize) (n : USize)
    (ha : ao.toNat + n.toNat ≤ a.n) (hb : bo.toNat + n.toNat ≤ b.n) (i : USize)
    (hi : i.toNat ≤ n.toNat) : Bool :=
  if h : 0 < i then
    have h' : 0 < i.toNat := USize.lt_iff_toNat_lt.mp h
    have e : (i - 1).toNat = i.toNat - 1 := toNat_pred h'
    if a.get (ao + (i - 1)) (by rw [a.add_toNat (by omega), e]; omega) !=
        b.get (bo + (i - 1)) (by rw [b.add_toNat (by omega), e]; omega) then false
    else eqWin a ao b bo n ha hb (i - 1) (by omega)
  else true
termination_by i.toNat
decreasing_by rw [e]; omega

/--
`c[co, co + na + nb) := a[ao, ao + na) * b[bo, bo + nb)` by the transforms (`a[ao, ao + na)`
squared when `sq`), or `none` if they do not apply.
-/
@[inline, expose] public def nttInto (a : BigNat) (ao na : USize) (ha : ao.toNat + na.toNat ≤ a.n)
    (b : BigNat) (bo nb : USize) (hb : bo.toNat + nb.toNat ≤ b.n) (sq : Bool) (c : BigNat) (co : USize)
    (hc : co.toNat + na.toNat + nb.toNat ≤ c.n) : Option {c' : BigNat // c'.n = c.n} :=
  match nttMul a ao na ha b bo nb hb sq with
  | some r =>
    have hs : (na + nb).toNat = na.toNat + nb.toNat :=
      toNat_add_of_lt_size (by have := c.n_lt_size'; omega)
    if hr : na.toNat + nb.toNat ≤ r.n then
      some ⟨copyWin c co r 0 (na + nb) (by rw [hs]; simpa using hr) (by rw [hs]; omega), by simp⟩
    else none
  | none => none

/--
`c[co, co + na + nb) := a[ao, ao + na) * b[bo, bo + nb)`, by schoolbook, Karatsuba, Toom-3 or Toom-4
multiplication or the transforms; the other digits of `c` are unchanged.
-/
@[expose] public def mulInto (a : BigNat) (ao na : USize) (ha : ao.toNat + na.toNat ≤ a.n)
    (b : BigNat) (bo nb : USize) (hb : bo.toNat + nb.toNat ≤ b.n) (c : BigNat) (co : USize)
    (hc : co.toNat + na.toNat + nb.toNat ≤ c.n) : {c' : BigNat // c'.n = c.n} :=
  if hab : na < nb then mulInto b bo nb hb a ao na ha c co (by omega)
  else
    have hab' := not_lt_toNat hab
    if h0 : nb = 0 then ⟨zeroWin c co na (by omega), by simp⟩
    else
      have h0' : 0 < nb.toNat := by
        have : nb.toNat ≠ 0 := fun e => h0 (USize.toNat_inj.mp (by simpa using e))
        omega
      if hn : na = nb then
        have hn' : na.toNat = nb.toNat := by rw [hn]
        if eqWin a ao b bo na ha (by omega) na (Nat.le_refl _) then
          if hs : na < sqrKaratsubaThreshold then
            ⟨sqrBaseInto a ao na ha (by omega) c co (by omega), by simp⟩
          else
            have hk' : 80 ≤ na.toNat := by
              have := not_lt_toNat hs
              rwa [sqrKaratsubaThreshold_toNat] at this
            -- `a` for `b`, so that the compiler shares the evaluations of the two operands
            if na < sqrToom3Threshold then
              karaInto (n := na)
                (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
                a ao ha a ao ha c co (by omega) (by omega)
            else if hs4 : na < sqrToom4Threshold then
              toom3Into (n := na)
                (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
                a ao ha a ao ha c co (by omega) (by omega)
            else
              have : 64 ≤ na.toNat := by
                have := not_lt_toNat hs4; rw [sqrToom4Threshold_toNat] at this; omega
              match (if na < sqrNttThreshold then none
                  else nttInto a ao na ha a ao na ha true c co (by omega)) with
              | some r => r
              | none =>
                toom4Into (n := na)
                  (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
                  a ao ha a ao ha c co (by omega) this
        else if hk : nb < karatsubaThreshold then
          ⟨mulBaseInto a ao na ha b bo nb hb h0' c co hc, by simp⟩
        else
          have hk' : 32 ≤ nb.toNat := by
            have := not_lt_toNat hk; rwa [karatsubaThreshold_toNat] at this
          if na < toom3Threshold then
            karaInto (n := na)
              (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
              a ao ha b bo (by omega) c co (by omega) (by omega)
          else if hs4 : na < toom4Threshold then
            toom3Into (n := na)
              (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
              a ao ha b bo (by omega) c co (by omega) (by omega)
          else
            have : 64 ≤ na.toNat := by
              have := not_lt_toNat hs4; rw [toom4Threshold_toNat] at this; omega
            match (if nb < nttThreshold then none
                else nttInto a ao na ha b bo nb hb false c co hc) with
            | some r => r
            | none =>
              toom4Into (n := na)
                (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
                a ao ha b bo (by omega) c co (by omega) this
      else if hk : nb < karatsubaThreshold then
        ⟨mulBaseInto a ao na ha b bo nb hb h0' c co hc, by simp⟩
      else
        have hn' : nb.toNat < na.toNat := by
          have : na.toNat ≠ nb.toNat := fun e => hn (USize.toNat_inj.mp e)
          omega
        match (if nb < nttThreshold then none
            else nttInto a ao na ha b bo nb hb false c co hc) with
        | some r => r
        | none =>
          unbalInto (fun x xo nx hx y yo ny hy c co hc _ => mulInto x xo nx hx y yo ny hy c co hc)
            a ao ha b bo hb c co hc ⟨h0', hn'⟩
termination_by (na.toNat + nb.toNat, if na.toNat < nb.toNat then 1 else 0)
decreasing_by
  · have := USize.lt_iff_toNat_lt.mp hab
    apply Prod.Lex.right'
    · omega
    · simp only [this, ite_true]; split <;> omega
  all_goals (apply Prod.Lex.left; omega)

/--
Multiplication: schoolbook, Karatsuba, Toom-3 or Toom-4 depending on the sizes, with squares
detected; aborts if the result would exceed `maxBytes`.
-/
@[expose] public def mul (a b : BigNat) : Res BigNat :=
  if h : (a.n + b.n) * 8 ≤ maxBytes then
    pure (mulInto a 0 a.usize (by simp [usize_toNat]) b 0 b.usize (by simp [usize_toNat])
      (prodBuf a b h) 0 (by simp [usize_toNat])).1.normalize
  else Res.oom ()

/-! ## Powers -/

@[expose] public def powLoop (base : BigNat) (e : USize) (acc : BigNat) : Res BigNat :=
  if _h : e = 0 then pure acc else do
    -- parenthesized so that `do` does not move the continuation into the branches
    let acc ← (if e &&& 1 == 1 then mul acc base else pure acc)
    if e == 1 then return acc else powLoop (← mul base base) (e >>> 1) acc
termination_by e.toNat
decreasing_by
  have : e.toNat ≠ 0 := fun h' => _h (USize.toNat_inj.mp (by simpa using h'))
  have e1 : (1 : USize).toNat % System.Platform.numBits = 1 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  rw [USize.toNat_shiftRight, e1, Nat.shiftRight_eq_div_pow]
  omega

@[expose] public def pow (a : BigNat) (e : USize) : Res BigNat := powLoop a e (ofUInt64 1)

end Lean.Runtime.Big
