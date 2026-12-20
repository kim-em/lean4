/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Sebastian Ullrich
-/
module

prelude
public import Init.Data.Nat.Big.Mul

/-!
# Big natural numbers: division

Long division (Knuth's algorithm D, estimating quotient digits with Möller and Granlund's
reciprocal method, two per pass for long divisors), Newton division, `divMod` and modular
powers of `BigNat`s.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Long division -/

/--
Knuth's correction of the estimated quotient digit `qh` with remainder `rh`: decrements `qh` while
`qh * vsec > rh * 2^64 + unext`, adding `vtop` to `rh`, until `rh` no longer fits in a digit.
-/
@[expose] public def recheck (qh rh vtop vsec unext : UInt64) : UInt64 :=
  let p := mulAdd qh vsec 0 0
  if qh != 0 && (rh < p.2 || (rh == p.2 && unext < p.1)) then
    let r := addc rh vtop 0
    if r.2 == 0 then recheck (qh - 1) r.1 vtop vsec unext else qh - 1
  else qh
termination_by qh.toNat
decreasing_by
  rename_i h _
  have hq : qh ≠ 0 := by simp only [Bool.and_eq_true, bne_iff_ne, ne_eq] at h; exact h.1
  have h1 : qh.toNat ≠ 0 := fun h0 => hq (UInt64.toNat_inj.mp (by rw [h0]; rfl))
  rw [UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.mpr (by simp; omega))]
  simp; omega

/--
The quotient digit of `uh * 2^128 + ul * 2^64 + u2` by `vtop * 2^64 + vsec`, for `uh ≤ vtop`, estimated
from the leading digits and corrected by `recheck`.
-/
@[inline, expose] public def trial (uh ul u2 vtop vsec : UInt64) : UInt64 :=
  if uh < vtop then
    let p := divStep uh ul vtop
    recheck p.1 p.2 vtop vsec u2
  else
    -- `uh = vtop`, where the estimate `2^64 - 1` leaves the remainder `ul + vtop`
    let r := addc ul vtop 0
    if r.2 == 0 then recheck 0xFFFFFFFFFFFFFFFF r.1 vtop vsec u2 else 0xFFFFFFFFFFFFFFFF


/--
The reciprocal `⌊(2^192 - 1) / (d1 * 2^64 + d0)⌋ - 2^64` of a divisor with `2^63 ≤ d1`, as computed
by GMP's `invert_pi1`. `estimate` checks every quotient digit it computes with it, so nothing relies
on this value being right.
-/
@[expose] public def recip32 (d1 d0 : UInt64) : UInt64 :=
  -- `⌊(2^128 - 1) / d1⌋ - 2^64`
  let v := UInt64.divWide (~~~d1) 0xFFFFFFFFFFFFFFFF d1
  let p := d1 * v + d0
  let ov := p < d0
  let ge := p ≥ d1
  let v := if ov then (if ge then v - 2 else v - 1) else v
  let p := if ov then (if ge then p - d1 - d1 else p - d1) else p
  let t1 := UInt64.mulHi d0 v
  let t0 := d0 * v
  let p := p + t1
  if p < t1 then
    if p > d1 || (p == d1 && t0 ≥ d0) then v - 2 else v - 1
  else v

/--
Möller and Granlund's division of `n2 * 2^128 + n1 * 2^64 + n0` by `d1 * 2^64 + d0` with the
reciprocal `dinv` (`recip32`), as GMP's `udiv_qr_3by2`: the quotient digit and the two digits of the
remainder, correct if `dinv` is and `n2 * 2^64 + n1 < d1 * 2^64 + d0`.
-/
@[inline, expose] public def div32 (dinv n2 n1 n0 d1 d0 : UInt64) : UInt64 × UInt64 × UInt64 :=
  let lo := n2 * dinv
  let q0 := lo + n1
  let q := UInt64.mulHi n2 dinv + n2 + (if q0 < lo then 1 else 0)
  -- `(r1, r0) := (n1 - d1 q, n0) - (d1, d0) - d0 q`, modulo `2^128`
  let r1 := n1 - d1 * q
  let t1 := UInt64.mulHi d0 q
  let t0 := d0 * q
  let r0 := n0 - d0
  let r1 := r1 - d1 - (if n0 < d0 then 1 else 0)
  let r1 := r1 - t1 - (if r0 < t0 then 1 else 0)
  let r0 := r0 - t0
  -- the candidate `q + 1` is one too big exactly if `r1 ≥ q0`
  let m : UInt64 := 0 - (if r1 ≥ q0 then 1 else 0)
  let q := q + 1 + m
  let r0 := r0 + (m &&& d0)
  let r1 := r1 + (m &&& d1) + (if r0 < (m &&& d0) then 1 else 0)
  -- a rare final correction, when the remainder is still at least the divisor
  let f : UInt64 := if r1 > d1 || (r1 == d1 && r0 ≥ d0) then 1 else 0
  let m : UInt64 := 0 - f
  (q + f, r1 - (m &&& d1) - (if r0 < (m &&& d0) then 1 else 0), r0 - (m &&& d0))

/-- Whether `q * (d1 * 2^64 + d0) + r1 * 2^64 + r0 = n2 * 2^128 + n1 * 2^64 + n0` with
`r1 * 2^64 + r0 < d1 * 2^64 + d0`, exactly. -/
@[inline, expose] public def div32Ok (n2 n1 n0 d1 d0 q r1 r0 : UInt64) : Bool :=
  let l0 := q * d0
  let h0 := UInt64.mulHi q d0
  let l1 := q * d1
  let h1 := UInt64.mulHi q d1
  let s0 := l0 + r0
  let u := h0 + l1
  let u2 := u + r1
  let s1 := u2 + (if s0 < l0 then 1 else 0)
  let s2 := h1 + (if u < h0 then 1 else 0) + (if u2 < u then 1 else 0) + (if s1 < u2 then 1 else 0)
  s0 == n0 && s1 == n1 && s2 == n2 && (r1 < d1 || (r1 == d1 && r0 < d0))

/--
The quotient digit of `uh * 2^128 + ul * 2^64 + u2` by `vtop * 2^64 + vsec`, by `div32` with the
reciprocal `dinv` if its result checks, and by `trial` otherwise.
-/
@[inline, expose] public def estimate (dinv uh ul u2 vtop vsec : UInt64) : UInt64 :=
  let t := div32 dinv uh ul u2 vtop vsec
  if div32Ok uh ul u2 vtop vsec t.1 t.2.1 t.2.2 then t.1 else trial uh ul u2 vtop vsec

/--
`u[off..off+n] -= q * v[0..n)`, modulo `2^(64 (n + 1))`: subtracts `q * v` from the `n + 1` digits of
`u` at `off`, where `k` is the high digit of the product and the borrows so far.
-/
@[expose] public def submul1Loop (q : UInt64) (v : BigNat) (n : USize) (hn : n.toNat ≤ v.n) (off : USize)
    (i : USize) (k : UInt64) (u : BigNat) (hu : off.toNat + n.toNat < u.n) (_hi : i.toNat ≤ n.toNat) :
    BigNat :=
  have hon : (off + n).toNat = off.toNat + n.toNat :=
    toNat_add_of_lt_size (by have := u.n_lt_size; omega)
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have hoi : (off + i).toNat = off.toNat + i.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    let p := mulAdd q (v.get i (by omega)) 0 k
    let x := u.get (off + i) (by omega)
    submul1Loop q v n hn off (i+1) (p.2 + (if x < p.1 then 1 else 0))
      (u.set (off + i) (by omega) (x - p.1)) (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else u.set (off + n) (by omega) (u.get (off + n) (by omega) - k)
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_submul1Loop (q v n hn off i k u hu hi) :
    (submul1Loop q v n hn off i k u hu hi).n = u.n := by
  fun_induction submul1Loop q v n hn off i k u hu hi <;> simp_all

/-- `u[off..off+len) += v[0..len)` (reading digits of `v` past its end as `0`), dropping the final
carry. -/
@[expose] public def addInPlace (v : BigNat) (len off : USize) (i : USize) (k : UInt64) (u : BigNat)
    (hu : off.toNat + len.toNat ≤ u.n) (_hi : i.toNat ≤ len.toNat) : BigNat :=
  if h : i < len then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have hoi : (off + i).toNat = off.toNat + i.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    let p := addc (getOr0 v i) (u.get (off + i) (by omega)) k
    addInPlace v len off (i+1) p.2 (u.set (off + i) (by omega) p.1) (by simp; omega)
      (by rw [toNat_succ_of_lt h]; omega)
  else u
termination_by len.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_addInPlace (v len off i k u hu hi) : (addInPlace v len off i k u hu hi).n = u.n := by
  fun_induction addInPlace v len off i k u hu hi <;> simp_all

/--
Knuth's algorithm D on the normalized `u` and `v` (`n ≥ 2` digits), where `dinv` is the reciprocal
of the top two digits `vtop` and `vsec` of `v`.
-/
@[expose] public def divNLoop (v : BigNat) (n : USize) (hn2 : 2 ≤ n.toNat) (hnv : n.toNat ≤ v.n)
    (vtop vsec dinv : UInt64) (j1 : USize) (q u : BigNat) (hq : j1.toNat ≤ q.n)
    (hu : j1.toNat + n.toNat ≤ u.n) : BigNat × BigNat :=
  if h : j1 = 0 then (q, u) else
    have hj1 : 0 < j1.toNat := by
      have : j1.toNat ≠ 0 := fun h' => h (USize.toNat_inj.mp (by simpa using h'))
      omega
    let j := j1 - 1
    have hj : j.toNat = j1.toNat - 1 := toNat_pred hj1
    have hjn : (j + n).toNat = j.toNat + n.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    have hjn1 : (j + n - 1).toNat = j.toNat + n.toNat - 1 := by rw [toNat_pred (by omega), hjn]
    have hjn2 : (j + n - 2).toNat = j.toNat + n.toNat - 2 := by rw [toNat_sub_two (by omega), hjn]
    let qh := estimate dinv (u.get (j + n) (by omega)) (u.get (j + n - 1) (by omega))
      (u.get (j + n - 2) (by omega)) vtop vsec
    let u1 := submul1Loop qh v n hnv j 0 0 u (by omega) (by simp)
    have hu1 : j1.toNat + n.toNat ≤ u1.n := by simp [u1]; omega
    have hn1 : (n + 1).toNat = n.toNat + 1 := toNat_succ_of_lt_size (by have := u.n_lt_size; omega)
    if u1.get (j + n) (by omega) != 0 then
      divNLoop v n hn2 hnv vtop vsec dinv j (q.set j (by omega) (qh - 1))
        (addInPlace v (n + 1) j 0 0 u1 (by rw [hn1]; omega) (by simp)) (by simp; omega)
        (by simp; omega)
    else
      divNLoop v n hn2 hnv vtop vsec dinv j (q.set j (by omega) qh) u1 (by simp; omega) (by omega)
termination_by j1.toNat
decreasing_by all_goals (rw [toNat_pred hj1]; omega)

@[simp] public theorem n_divNLoop_snd (v n hn2 hnv vtop vsec dinv j1 q u hq hu) :
    (divNLoop v n hn2 hnv vtop vsec dinv j1 q u hq hu).2.n = u.n := by
  fun_induction divNLoop v n hn2 hnv vtop vsec dinv j1 q u hq hu <;> simp_all +zetaDelta

/--
`u[off..off+n+2) -= (q0 + q1 * 2^64) * v[0..n)`, modulo `2^(64 (n + 2))`: one pass for two quotient
digits, where `c0 + c1 * 2^64` is the part of the product and the borrows still to be subtracted.
-/
@[expose] public def submul2Loop (q0 q1 : UInt64) (v : BigNat) (n : USize) (hn : n.toNat ≤ v.n)
    (off i : USize) (c0 c1 : UInt64) (u : BigNat) (hu : off.toNat + n.toNat + 1 < u.n)
    (_hi : i.toNat ≤ n.toNat) : BigNat :=
  have hon : (off + n).toNat = off.toNat + n.toNat :=
    toNat_add_of_lt_size (by have := u.n_lt_size; omega)
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have hoi : (off + i).toNat = off.toNat + i.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    let y := v.get i (by omega)
    let z := u.get (off + i) (by omega)
    let lo0 := y * q0
    let lo1 := y * q1
    let d := z - lo0
    let e := y.mulHi q0 + (if z < lo0 then 1 else 0)
    let f := e + lo1
    let b := if d < c0 then 1 else 0
    let g := f + c1
    let k := g + b
    submul2Loop q0 q1 v n hn off (i+1) k
      (y.mulHi q1 + (if f < lo1 then 1 else 0) + (if g < c1 then 1 else 0) + (if k < b then 1 else 0))
      (u.set (off + i) (by omega) (d - c0)) (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else
    have hon1 : (off + n + 1).toNat = off.toNat + n.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := u.n_lt_size; omega), hon]
    let t0 := u.get (off + n) (by omega)
    let t1 := u.get (off + n + 1) (by omega)
    (u.set (off + n) (by omega) (t0 - c0)).set (off + n + 1) (by rw [n_set, hon1]; omega)
      (t1 - c1 - (if t0 < c0 then 1 else 0))
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_submul2Loop (q0 q1 v n hn off i c0 c1 u hu hi) :
    (submul2Loop q0 q1 v n hn off i c0 c1 u hu hi).n = u.n := by
  fun_induction submul2Loop q0 q1 v n hn off i c0 c1 u hu hi <;> simp_all

/--
Adds `v` back to the window `u[j..j+n+2)` and decrements the two-digit quotient `q0 + q1 * 2^64`
until the top two digits of the window are zero, at most `fuel` times.
-/
@[expose] public def fixup2 (v : BigNat) (n j : USize) (q0 q1 : UInt64) (u : BigNat)
    (hu : j.toNat + n.toNat + 1 < u.n) : (fuel : Nat) → BigNat × UInt64 × UInt64
  | 0 => (u, q0, q1)
  | fuel + 1 =>
    have hjn : (j + n).toNat = j.toNat + n.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    have hjn1 : (j + n + 1).toNat = j.toNat + n.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := u.n_lt_size; omega), hjn]
    if u.get (j + n) (by omega) == 0 && u.get (j + n + 1) (by omega) == 0 then (u, q0, q1)
    else
      have hn2 : (n + 2).toNat = n.toNat + 2 := by
        rw [USize.toNat_add, two_usize_toNat, ← USize.size_eq_two_pow,
          Nat.mod_eq_of_lt (by have := u.n_lt_size; omega)]
      fixup2 v n j (q0 - 1) (if q0 == 0 then q1 - 1 else q1)
        (addInPlace v (n + 2) j 0 0 u (by rw [hn2]; omega) (by simp)) (by simp; omega) fuel

@[simp] public theorem n_fixup2 (v n j q0 q1 u hu fuel) : (fixup2 v n j q0 q1 u hu fuel).1.n = u.n := by
  induction fuel generalizing q0 q1 u with
  | zero => rfl
  | succ k ih => simp only [fixup2]; split <;> simp [ih]

/-- Writes the digits `a` and `b` to `q[j]` and `q[j+1]`. -/
@[inline, expose] public def set2 (q : BigNat) (j : USize) (hq : j.toNat + 1 < q.n) (a b : UInt64) :
    BigNat :=
  have hj1 : (j + 1).toNat = j.toNat + 1 := toNat_succ_of_lt_size (by have := q.n_lt_size; omega)
  (q.set j (by omega) a).set (j + 1) (by rw [n_set]; omega) b

@[simp] public theorem n_set2 (q j hq a b) : (set2 q j hq a b).n = q.n := by simp [set2]

/--
The slow path of `divNLoop2`: corrects the two quotient digits `q0 + q1 * 2^64` by `fixup2` and
writes them to `q[j]` and `q[j+1]`.
-/
@[expose] public def fixStep (v : BigNat) (n j : USize) (q0 q1 : UInt64) (q u : BigNat)
    (hq : j.toNat + 1 < q.n) (hu : j.toNat + n.toNat + 1 < u.n) : BigNat × BigNat :=
  let f := fixup2 v n j q0 q1 u hu (q0.toNat + 2 ^ 64 * q1.toNat)
  (set2 q j hq f.2.1 f.2.2, f.1)

@[simp] public theorem n_fixStep_fst (v n j q0 q1 q u hq hu) :
    (fixStep v n j q0 q1 q u hq hu).1.n = q.n := by simp only [fixStep, n_set2]

@[simp] public theorem n_fixStep_snd (v n j q0 q1 q u hq hu) :
    (fixStep v n j q0 q1 q u hq hu).2.n = u.n := by simp only [fixStep, n_fixup2]

/--
Knuth's test of the two-digit estimate `q0 + q1 * 2^64` with remainder `r0 + r1 * 2^64` by the
third divisor digit `v3` and the next dividend digit `w`: whether `(q0 + q1 * 2^64) * v3` exceeds
`(r0 + r1 * 2^64) * 2^64 + w`.
-/
@[inline, expose] public def test2 (q0 q1 r0 r1 v3 w : UInt64) : Bool :=
  let l0 := q0 * v3
  let h0 := q0.mulHi v3
  let l1 := q1 * v3
  let p1 := h0 + l1
  let p2 := q1.mulHi v3 + (if p1 < h0 then 1 else 0)
  r1 < p2 || (r1 == p2 && (r0 < p1 || (r0 == p1 && w < l0)))

/--
The two quotient digits of the window `u[j..j+n+2)` by `v` from its top five digits by two
`div32` steps and up to two corrections by `test2`, if the steps check, so that they are never
too small.
-/
@[inline, expose] public def estimate2 (dinv w4 w3 w2 w1 w0 v1 v2 v3 : UInt64) : UInt64 × UInt64 × Bool :=
  let a := div32 dinv w4 w3 w2 v1 v2
  let b := div32 dinv a.2.1 a.2.2 w1 v1 v2
  let ok := div32Ok w4 w3 w2 v1 v2 a.1 a.2.1 a.2.2 && div32Ok a.2.1 a.2.2 w1 v1 v2 b.1 b.2.1 b.2.2
  -- `(q0, q1)`, `(r0, r1)`: the quotient and remainder of the top four digits by `v1 v2`
  if test2 b.1 a.1 b.2.2 b.2.1 v3 w0 then
    let q1 := if b.1 == 0 then a.1 - 1 else a.1
    let q0 := b.1 - 1
    let r0 := b.2.2 + v2
    let r1 := b.2.1 + v1 + (if r0 < v2 then 1 else 0)
    let c := (b.2.1 + v1 < v1) || (r1 < b.2.1 + v1)
    if !c && test2 q0 q1 r0 r1 v3 w0 then
      (if q0 == 0 then q1 - 1 else q1, q0 - 1, ok)
    else (q1, q0, ok)
  else (a.1, b.1, ok)

/-- The number of divisor digits from which `divNLoop2` takes two quotient digits per pass. -/
@[expose] public def div2Digits : Nat := 16

/--
Knuth's algorithm D taking two quotient digits per pass while at least two remain, as
`divNLoop`, for `n ≥ 3`. When the estimate does not check, `divNLoop` finishes.
-/
@[expose] public def divNLoop2 (v : BigNat) (n : USize) (hn3 : 3 ≤ n.toNat) (hnv : n.toNat ≤ v.n)
    (vtop vsec vthd dinv : UInt64) (j1 : USize) (q u : BigNat) (hq : j1.toNat ≤ q.n)
    (hu : j1.toNat + n.toNat ≤ u.n) : BigNat × BigNat :=
  if h : 2 ≤ j1.toNat then
    let j := j1 - 2
    have hj : j.toNat = j1.toNat - 2 := toNat_sub_two h
    have hjn : (j + n).toNat = j.toNat + n.toNat :=
      toNat_add_of_lt_size (by have := u.n_lt_size; omega)
    have hjn1 : (j + n + 1).toNat = j.toNat + n.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := u.n_lt_size; omega), hjn]
    have hjnm1 : (j + n - 1).toNat = j.toNat + n.toNat - 1 := by rw [toNat_pred (by omega), hjn]
    have hjnm2 : (j + n - 2).toNat = j.toNat + n.toNat - 2 := by rw [toNat_sub_two (by omega), hjn]
    have hjnm3 : (j + n - 3).toNat = j.toNat + n.toNat - 3 := by
      rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by
        rw [hjn]; rcases System.Platform.numBits_eq with e | e <;> simp [USize.toNat_ofNat, e] <;> omega)),
        hjn]
      rcases System.Platform.numBits_eq with e | e <;> simp [USize.toNat_ofNat, e]
    have hj1 : (j + 1).toNat = j.toNat + 1 := toNat_succ_of_lt_size (by have := q.n_lt_size; omega)
    let e := estimate2 dinv (u.get (j + n + 1) (by omega)) (u.get (j + n) (by omega))
      (u.get (j + n - 1) (by omega)) (u.get (j + n - 2) (by omega)) (u.get (j + n - 3) (by omega))
      vtop vsec vthd
    if e.2.2 then
      let u1 := submul2Loop e.2.1 e.1 v n hnv j 0 0 0 u (by omega) (by simp)
      have hu1 : u1.n = u.n := n_submul2Loop ..
      if u1.get (j + n) (by rw [hu1]; omega) == 0 && u1.get (j + n + 1) (by rw [hu1]; omega) == 0
      then
        divNLoop2 v n hn3 hnv vtop vsec vthd dinv j (set2 q j (by omega) e.2.1 e.1) u1
          (by rw [n_set2]; omega) (by rw [hu1]; omega)
      else
        let r := fixStep v n j e.2.1 e.1 q u1 (by omega) (by rw [hu1]; omega)
        have hr1 : r.1.n = q.n := n_fixStep_fst ..
        have hr2 : r.2.n = u.n := (n_fixStep_snd ..).trans hu1
        divNLoop2 v n hn3 hnv vtop vsec vthd dinv j r.1 r.2 (by rw [hr1]; omega) (by rw [hr2]; omega)
    else divNLoop v n (by omega) hnv vtop vsec dinv j1 q u hq hu
  else divNLoop v n (by omega) hnv vtop vsec dinv j1 q u hq hu
termination_by j1.toNat
decreasing_by all_goals (rw [toNat_sub_two h]; omega)

@[simp] public theorem n_divNLoop2_snd (v n hn3 hnv vtop vsec vthd dinv j1 q u hq hu) :
    (divNLoop2 v n hn3 hnv vtop vsec vthd dinv j1 q u hq hu).2.n = u.n := by
  fun_induction divNLoop2 v n hn3 hnv vtop vsec vthd dinv j1 q u hq hu <;> simp_all +zetaDelta

/-- The divisor shifted left by `s < 64`. -/
@[inline, expose] public def shiftDivisor (b : BigNat) (lb : USize) (hlb : lb.toNat = b.n) (s : UInt64)
    (h : (lb.toNat + 1) * 8 ≤ maxBytes) : {v : BigNat // lb.toNat ≤ v.n} :=
  have hlb1 : (lb + 1).toNat = lb.toNat + 1 := toNat_succ_of_lt_size (by have := maxBytes_lt; omega)
  if s == 0 then ⟨b, by omega⟩
  else ⟨shlLoop b lb 0 s 0 hlb 0 (zeros (lb + 1) (by omega))
      (by simp only [n_zeros, USize.toNat_zero, Nat.zero_add]; omega) (by simp),
    by simp only [n_zeros, n_shlLoop]; omega⟩

/-- The dividend shifted left by `s < 64`, with one more digit. -/
@[inline, expose] public def shiftDividend (a : BigNat) (la : USize) (hla : la.toNat = a.n) (s : UInt64)
    (h : (la.toNat + 1) * 8 ≤ maxBytes) : {u : BigNat // u.n = la.toNat + 1} :=
  have hla1 : (la + 1).toNat = la.toNat + 1 := toNat_succ_of_lt_size (by have := maxBytes_lt; omega)
  if s == 0 then
    ⟨copyLoop a la 0 0 hla (zeros (la + 1) (by omega))
      (by simp only [n_zeros, USize.toNat_zero, Nat.zero_add]; omega) (by simp),
      by simp only [n_zeros, n_copyLoop]; omega⟩
  else
    ⟨shlLoop a la 0 s 0 hla 0 (zeros (la + 1) (by omega))
      (by simp only [n_zeros, USize.toNat_zero, Nat.zero_add]; omega) (by simp),
      by simp only [n_zeros, n_shlLoop]; omega⟩

/-- The low `lb` digits of `u`, shifted right by `s < 64`. -/
@[inline, expose] public def knuthRem (u : BigNat) (lb : USize) (hlb : lb.toNat ≤ u.n) (s : UInt64)
    (h : lb.toNat * 8 ≤ maxBytes) : BigNat :=
  if s == 0 then u.take lb hlb
  else shrLoop (u.take lb hlb) 0 lb s (by simp) 0 (zeros lb h) (by simp) (by simp)

/--
Knuth's algorithm D on the normalized `u` and `v` (`n ≥ 2` digits), two quotient digits per pass
when `v` has at least `div2Digits` digits.
-/
@[inline, expose] public def knuthLoop (v : BigNat) (n : USize) (hn2 : 2 ≤ n.toNat) (hnv : n.toNat ≤ v.n)
    (j1 : USize) (q u : BigNat) (hq : j1.toNat ≤ q.n) (hu : j1.toNat + n.toNat ≤ u.n) : BigNat × BigNat :=
  have hn1 : (n - 1).toNat = n.toNat - 1 := toNat_pred (by omega)
  have hn2' : (n - 2).toNat = n.toNat - 2 := toNat_sub_two (by omega)
  let vtop := v.get (n - 1) (by omega)
  let vsec := v.get (n - 2) (by omega)
  if h3 : div2Digits ≤ n.toNat ∧ 3 ≤ n.toNat then
    have hn3 : (n - 3).toNat = n.toNat - 3 := by
      rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by
        rcases System.Platform.numBits_eq with e | e <;> simp [USize.toNat_ofNat, e] <;> omega))]
      rcases System.Platform.numBits_eq with e | e <;> simp [USize.toNat_ofNat, e]
    divNLoop2 v n h3.2 hnv vtop vsec (v.get (n - 3) (by omega)) (recip32 vtop vsec) j1 q u hq hu
  else divNLoop v n hn2 hnv vtop vsec (recip32 vtop vsec) j1 q u hq hu

@[simp] public theorem n_knuthLoop_snd (v n hn2 hnv j1 q u hq hu) :
    (knuthLoop v n hn2 hnv j1 q u hq hu).2.n = u.n := by
  unfold knuthLoop; split <;> simp

/-- Algorithm D on the operands `v` and `u`, already shifted left by `s`. -/
@[inline, expose] public def knuthCore (a b : BigNat) (h : 2 ≤ b.n ∧ b.n ≤ a.n ∧ (a.n + 1) * 8 ≤ maxBytes) (s : UInt64)
    (v : {v : BigNat // b.usize.toNat ≤ v.n}) (u : {u : BigNat // u.n = a.usize.toNat + 1}) : BigNat × BigNat :=
  have hla : a.usize.toNat = a.n := a.usize_toNat
  have hlb : b.usize.toNat = b.n := b.usize_toNat
  have hb2 := h.1
  have hba := h.2.1
  have hfit := h.2.2
  have hm : (a.usize - b.usize).toNat = a.usize.toNat - b.usize.toNat :=
    USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by omega))
  have hm1 : (a.usize - b.usize + 1).toNat = a.usize.toNat - b.usize.toNat + 1 := by
    rw [toNat_succ_of_lt_size (by have := maxBytes_lt; omega), hm]
  let p := knuthLoop v.1 b.usize (by omega) v.2 (a.usize - b.usize + 1)
    (zeros (a.usize - b.usize + 1) (by omega)) u.1 (by simp) (by have := u.2; omega)
  have hp : b.usize.toNat ≤ p.2.n := by simp only [p, n_knuthLoop_snd]; have := u.2; omega
  (p.1.normalize, (knuthRem p.2 b.usize hp s (by omega)).normalize)

/-- Knuth's algorithm D for `2 ≤ b.n ≤ a.n`. -/
@[expose] public def knuth (a b : BigNat) (h : 2 ≤ b.n ∧ b.n ≤ a.n ∧ (a.n + 1) * 8 ≤ maxBytes) : BigNat × BigNat :=
  have hlb : b.usize.toNat = b.n := b.usize_toNat
  have hla : a.usize.toNat = a.n := a.usize_toNat
  have hlb1 : (b.usize - 1).toNat = b.usize.toNat - 1 := toNat_pred (by omega)
  -- normalize so that the top digit of the divisor has its high bit set
  let s := 63 - (b.get (b.usize - 1) (by omega)).log2
  knuthCore a b h s (shiftDivisor b b.usize hlb s (by omega)) (shiftDividend a a.usize hla s (by omega))

/-- Quotient and remainder by long division; `b = 0` gives `(0, a)`. -/
@[expose] public def divModBasecase (a b : BigNat) : Res (BigNat × BigNat) :=
  if cmp a b == .lt then pure (empty, a)
  else if h1 : b.usize = 1 then
    let p := divModSmall a (b.get 0 (by have := b.usize_toNat; rw [h1] at this; simp at this ⊢; omega))
    pure (p.1, ofUInt64 p.2)
  else if h : 2 ≤ b.n ∧ b.n ≤ a.n then
    if h' : (a.n + 1) * 8 ≤ maxBytes then pure (knuth a b ⟨h.1, h.2, h'⟩)
    else (fun o => (o, o)) <$> Res.oom ()
  else pure (empty, a)


/-! ## Newton division -/

@[inline, expose] public def bitLen (a : BigNat) : USize :=
  let n := a.usize
  if h : n = 0 then 0
  else
    have hn : 0 < n.toNat := by
      have : n.toNat ≠ 0 := fun h' => h (USize.toNat_inj.mp (by simpa using h'))
      omega
    ((n - 1) <<< 6) + (a.get (n - 1) (by rw [toNat_pred hn, a.usize_toNat] at *; omega)).log2.toUSize + 1

@[inline, expose] public def pow2 (k : USize) : Res BigNat := shiftLeft (ofUInt64 1) k

/--
Approximates `2^(m + L) / b`, where `m` is the bit length of `b`, by Newton iteration, using only the
top `L + 64` bits of `b`. Division only relies on the result through checked corrections.
-/
@[expose] public def recip (b : BigNat) (L : USize) : Res BigNat :=
  let m := bitLen b
  let b := if m > L + 64 then shiftRight b (m - (L + 64)) else b
  let m := bitLen b
  if _hL : L < 2048 then do return (← divModBasecase (← pow2 (m + L)) b).1
  else do
    let h := (L >>> 1) + 1
    -- `y ≈ 2^(m + h) / b`
    let y ← recip b h
    -- one Newton step: `x = y 2^(L-h) + y (2^(m+h) - b y) / 2^(m + 2h - L)`
    let t ← pow2 (m + h)
    let p ← mul b y
    let sh := m + 2 * h - L
    let base ← shiftLeft y (L - h)
    if cmp p t != .gt then add base (shiftRight (← mul y (sub t p)) sh)
    else
      let d := shiftRight (← mul y (sub p t)) sh
      return if cmp d base == .gt then empty else sub base d
termination_by L.toNat
decreasing_by
  have hL' := not_lt_toNat _hL
  have e : (2048 : USize).toNat = 2048 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]
  have e1 : (1 : USize).toNat % System.Platform.numBits = 1 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  have hs : (L >>> 1).toNat = L.toNat / 2 := by
    rw [USize.toNat_shiftRight, e1, Nat.shiftRight_eq_div_pow]
  have := L.toNat_lt_size
  rw [toNat_succ_of_lt_size (by omega), hs]
  omega

/-- Steps the quotient estimate `q` (with `qb = q * b`) down until `qb ≤ a`. -/
@[expose] public def newtonDown (a b : BigNat) (q qb : BigNat) : BigNat × BigNat := Id.run do
  let mut q := q
  let mut qb := qb
  while cmp qb a == .gt do
    q := sub q (ofUInt64 1)
    qb := sub qb b
  return (q, sub a qb)

/-- Steps the quotient estimate `q` (with `q * b + r = a`) up until `r < b`. -/
@[expose] public def newtonUp (b q r : BigNat) : Res (BigNat × BigNat) := do
  let mut q := q
  let mut r := r
  while cmp r b != .lt do
    q ← add q (ofUInt64 1)
    r := sub r b
  return (q, r)

/--
Corrects the quotient estimate `q` to the exact quotient and remainder. The size check, which a
good estimate always passes, keeps `mul q b` from overflowing.
-/
@[inline, expose] public def newtonFinish (a b q : BigNat) : Res (BigNat × BigNat) :=
  if q.n + b.n ≤ a.n + 2 then do
    let qb ← mul q b
    if cmp qb a == .gt then return newtonDown a b q qb else newtonUp b q (sub a qb)
  else divModBasecase a b

/-- Quotient and remainder by `b ≠ 0` via a Newton reciprocal, for `b ≤ a`. -/
@[expose] public def divModNewton (a b : BigNat) : Res (BigNat × BigNat) := do
  let m := bitLen b
  let n := bitLen a
  let L := n - m + 1
  let x ← recip b L
  -- only the top `L + 64` bits of `a` affect the quotient beyond the final correction
  let s := if n > L + 64 then n - (L + 64) else 0
  newtonFinish a b (shiftRight (← mul (shiftRight a s) x) (m + L - s))

/--
Quotient and remainder. Uses Newton division if both `b` and the quotient have at least 393216 bits
(above the measured break-even point), and long division otherwise.
-/
@[expose] public def divMod (a b : BigNat) : Res (BigNat × BigNat) :=
  let m := bitLen b
  let n := bitLen a
  if m ≥ 393216 && n ≥ m + 393216 then divModNewton a b else divModBasecase a b


/-! ## Modular powers -/

@[expose] public def powModLoop (e m : BigNat) (nbits i : USize) (base acc : BigNat) :
    Res BigNat :=
  if _h : i < nbits then do
    let bit := (getOr0 e (i >>> 6) >>> (i &&& 63).toUInt64) &&& 1
    -- parenthesized so that `do` does not move the continuations into the branches
    let acc ← (if bit == 1 then do return (← divMod (← mul acc base) m).2 else pure acc)
    let base ← (if i + 1 < nbits then do return (← divMod (← mul base base) m).2 else pure base)
    powModLoop e m nbits (i + 1) base acc
  else pure acc
termination_by nbits.toNat - i.toNat
decreasing_by
  have := USize.lt_iff_toNat_lt.mp _h
  rw [toNat_succ_of_lt_size (by have := nbits.toNat_lt_size; omega)]; omega

/-- `a ^ e % m` for `m > 1`. -/
@[expose] public def powMod (a e m : BigNat) : Res BigNat :=
  if e.usize == 0 then pure (ofUInt64 1)
  else do powModLoop e m (log2 e + 1) 0 (← divMod a m).2 (ofUInt64 1)

/-! ## Printing -/

/-- Möller and Granlund's reciprocal `⌊(2^128 - 1) / 10^19⌋ - 2^64` of `10^19`. -/
@[inline, expose] public def ten19Recip : UInt64 := 15581492618384294730

/--
Möller and Granlund's estimate of the quotient of `r * 2^64 + x` by `10^19` with the reciprocal
`ten19Recip`, as in `udiv_qrnnd_preinv`.
-/
@[inline, expose] public def div19Est (r x : UInt64) : UInt64 :=
  let lo := ten19Recip * r
  let q0 := lo + x
  let q1 := UInt64.mulHi ten19Recip r + r + 1 + (if q0 < lo then 1 else 0)
  let m := x - q1 * ten19
  let q1 := if m > q0 then q1 - 1 else q1
  let m := if m > q0 then m + ten19 else m
  if m ≥ ten19 then q1 + 1 else q1

/--
The quotient of `r * 2^64 + x` by `10^19`, for `r < 10^19`: `div19Est`, checked, and computed by
`divWide` if the check fails, which it does not.
-/
@[inline, expose] public def div19 (r x : UInt64) : UInt64 :=
  let q := div19Est r x
  let rem := x - q * ten19
  if UInt64.mulHi q ten19 + (if x < rem then 1 else 0) == r && rem < ten19 then q
  else UInt64.divWide r x ten19

/--
Divides the digits `a[0, j)` by `10^19` in place, from the top, where `r` is the remainder so far,
and stores the remainder in digit `sc`.
-/
@[expose] public def div19Loop (a : BigNat) (sc : USize) (hsc : sc.toNat < a.n) (j : USize)
    (hj : j.toNat ≤ sc.toNat) (r : UInt64) : BigNat :=
  if h : 0 < j.toNat then
    have hp := toNat_pred h
    let x := a.get (j - 1) (by omega)
    let q := div19 r x
    div19Loop (a.set (j - 1) (by omega) q) sc (by simp; omega) (j - 1) (by omega) (x - q * ten19)
  else a.set sc hsc r
termination_by j.toNat
decreasing_by omega

@[simp] public theorem n_div19Loop (a sc hsc j hj r) : (div19Loop a sc hsc j hj r).n = a.n := by
  fun_induction div19Loop a sc hsc j hj r <;> simp_all

/--
Writes the digits of `a[0, len)`, 19 per pass, ending before `pos`, by dividing in place by `10^19`;
digit `sc` holds each remainder.
-/
@[expose] public def toDecimalBase {L : Nat} (a : BigNat) (sc : USize) (hsc : sc.toNat < a.n)
    (len : USize) (hlen : len.toNat ≤ sc.toNat) (s : DecBuf L) (pos : USize)
    (hpos : pos.toNat ≤ L) : DecBuf L :=
  if h : 0 < len.toNat ∧ 19 ≤ pos.toNat then
    have hp := toNat_pred h.1
    let a' := div19Loop a sc hsc len hlen 0
    have hn : a'.n = a.n := n_div19Loop ..
    let len' := if a'.get (len - 1) (by omega) == 0 then len - 1 else len
    have hl : len'.toNat ≤ sc.toNat := by simp only [len']; split <;> omega
    have h19 := toNat_sub_toUSize pos 19 h.2
    toDecimalBase a' sc (by omega) len' hl
      (writeDigits s pos hpos 19 h.2 (a'.get sc (by omega))) (pos - (19 : Nat).toUSize) (by omega)
  else s
termination_by pos.toNat
decreasing_by omega


/-- Below this many digits, `toDecimalRec` converts by `toDecimalBase`. -/
@[expose] public def decimalSplitDigits : Nat := 20

/--
Writes the digits of `a`, zero-padded, ending before `pos`, by `toDecimalBase` on a copy of `a` with a
spare digit for the remainders.
-/
@[expose] public def toDecimalLeaf {L : Nat} (a : BigNat) (s : DecBuf L) (pos : USize)
    (hpos : pos.toNat ≤ L) : Res (DecBuf L) := do
  let c ← if h : (a.n + 1) * 8 ≤ maxBytes then
      pure (zeros (a.usize + 1) (by rw [a.usize_succ_toNat]; exact h))
    else Res.oom ()
  if h : a.n < c.n then
    let c' := copyLoop a a.usize 0 0 a.usize_toNat c (by simp [a.usize_toNat]; omega) (by simp)
    have hc : c'.n = c.n := n_copyLoop ..
    pure (toDecimalBase c' a.usize (by rw [hc, a.usize_toNat]; exact h) a.usize (Nat.le_refl _) s
      pos hpos)
  else pure s

/-- Extends `acc`, which ends in `10^(19 * 2^(acc.size - 1))`, by squares of at most `n + 1` digits. -/
@[expose] public def decimalPows (n : Nat) : Nat → Array BigNat → Res (Array BigNat)
  | 0, acc => pure acc
  | fuel + 1, acc =>
    let p := acc.back!
    if 2 * p.n ≤ n + 1 && (2 * p.n + 1) * 8 ≤ maxBytes then do
      decimalPows n fuel (acc.push (← mul p p))
    else pure acc

/--
Writes the digits of `a`, zero-padded, ending before `pos`. At level `k + 1`, splits `a` by
`pows[k]`, which is `10^(19 * 2^k)`, writes the remainder at level `k` and the quotient, unless it is
zero, at level `k` ending `19 * 2^k` digits further left.
-/
@[expose] public def toDecimalRec {L : Nat} (pows : Array BigNat) :
    Nat → BigNat → DecBuf L → (pos : USize) → pos.toNat ≤ L → Res (DecBuf L)
  | 0, a, s, pos, hpos => toDecimalLeaf a s pos hpos
  | k + 1, a, s, pos, hpos =>
    if h : k < pows.size ∧ decimalSplitDigits ≤ a.n ∧ (a.n + 3) * 8 ≤ maxBytes then
      if a.n < pows[k].n then toDecimalRec pows k a s pos hpos
      else if hk : 19 * 2 ^ k ≤ pos.toNat then do
        let p ← divMod a pows[k]
        let s ← toDecimalRec pows k p.2 s pos hpos
        if p.1.usize == 0 then pure s
        else
          have h' := toNat_sub_toUSize pos (19 * 2 ^ k) hk
          toDecimalRec pows k p.1 s (pos - (19 * 2 ^ k).toUSize) (by omega)
      else toDecimalLeaf a s pos hpos
    else toDecimalLeaf a s pos hpos

/-- The decimal representation of `a`. -/
@[expose] public def toDecimal (a : BigNat) : Res String :=
  if a.usize == 0 then pure "0" else
  let L := 19 * (a.n + a.n / 63 + 1)
  have hL : L < USize.size := by
    have := a.n_le; have := maxBytes_lt; have := eight_le_maxBytes
    simp only [L]; omega
  have hp : L.toUSize.toNat ≤ L := by rw [natToUSize_toNat_of_lt L hL]; exact Nat.le_refl _
  do
    let s ← if a.n < decimalSplitDigits then toDecimalLeaf a (DecBuf.zeros L) L.toUSize hp
      else do
        let pows ← decimalPows a.n 64 #[ofUInt64 ten19]
        toDecimalRec pows pows.size a (DecBuf.zeros L) L.toUSize hp
    return s.toString (s.firstNonzero 0)


/-! ## Parsing -/

/-- Below this many digits, `ofDigitsRec` parses by `ofDigitsFast`. -/
@[expose] public def parseBasecaseDigits : Nat := 3000

/--
Extends `acc`, which ends in `10^(9 * 2^(acc.size - 1))`, by squares until `9 * 2^acc.size` is at
least `len`.
-/
@[expose] public def parsePows (len : Nat) : Nat → Array BigNat → Res (Array BigNat)
  | 0, acc => pure acc
  | fuel + 1, acc =>
    let p := acc.back!
    if 9 <<< acc.size < len && (2 * p.n + 1) * 8 ≤ maxBytes then do
      parsePows len fuel (acc.push (← mul p p))
    else pure acc

/--
The value of the decimal digits `b[lo, lo + len)`. At level `i + 1`, splits off the low
`9 * 2^i` digits, parses both parts at level `i` and combines them with `pows[i]`, which is
`10^(9 * 2^i)`.
-/
@[expose] public def ofDigitsRec (pows : Array BigNat) (b : ByteArray) :
    Nat → Nat → Nat → Res BigNat
  | 0, lo, len => ofDigitsFast b lo len
  | i + 1, lo, len =>
    if h : i < pows.size ∧ parseBasecaseDigits < len then
      let l := 9 <<< i
      if l < len then do
        let hi ← ofDigitsRec pows b i lo (len - l)
        let lw ← ofDigitsRec pows b i (lo + (len - l)) l
        if (hi.n + pows[i].n + lw.n + 2) * 8 ≤ maxBytes then add (← mul hi pows[i]) lw
        else ofDigits b lo len
      else ofDigitsRec pows b i lo len
    else ofDigitsFast b lo len

/-- The value of the decimal digits `b[lo, lo + len)`, which must all be digits. -/
@[expose] public def ofDigitsDC (b : ByteArray) (lo len : Nat) : Res BigNat :=
  if len ≤ parseBasecaseDigits then ofDigitsFast b lo len else do
    let pows ← parsePows len 64 #[ofUInt64 1000000000]
    ofDigitsRec pows b pows.size lo len

end Lean.Runtime.Big
