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
reciprocal method, two per pass for long divisors), divide-and-conquer division, `divMod` and
modular powers of `BigNat`s.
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


/-! ## Divide-and-conquer division -/

/-- The number of divisor digits from which `divMod` divides by divide and conquer. -/
@[expose] public def dcDigits : Nat := 400

/-- The number of divisor digits below which `divDC` uses long division. -/
@[expose] public def dcBaseDigits : Nat := 128

/-- The number of quotient digits below which `divDC` uses long division. -/
@[expose] public def dcQuotDigits : Nat := 64

/-- Digits `[lo, hi)` of `a`, normalized. -/
@[inline, expose] public def digitsBetween (a : BigNat) (lo hi : Nat) : BigNat :=
  slice a lo.toUSize hi.toUSize

/--
`lo % 2^(64 j) + hi * 2^(64 j)`: the low `j` digits of `lo`, padded with zeros, then the digits of
`hi`, in a new buffer; aborts if the result would exceed `maxBytes`.
-/
@[expose] public def concatDigits (lo : BigNat) (j : Nat) (hi : BigNat) : Res BigNat :=
  if h : (j + hi.n) * 8 ≤ maxBytes then
    have := lo.n_mul_eight_le
    have := hi.n_mul_eight_le
    -- room for one more byte, as in `zeros`
    let c := (ByteArray.replicate ((j + hi.n) * 8 + 1) 0).shrink ((j + hi.n) * 8)
    have hc : c.size = (j + hi.n) * 8 := by rw [size_shrink, size_replicate]; omega
    let c := lo.bytes.copySlice 0 c 0 (min lo.n j * 8)
    have hc : c.size = (j + hi.n) * 8 := by
      simp only [c, ByteArray.copySlice_eq_append, ByteArray.size_append, ByteArray.size_extract,
        ByteArray.size_data, hc]
      omega
    pure (BigNat.normalize
      { bytes := hi.bytes.copySlice 0 c (j * 8) (hi.n * 8)
        size_mod := by
          simp only [ByteArray.copySlice_eq_append, ByteArray.size_append, ByteArray.size_extract,
            ByteArray.size_data, hc]
          omega
        size_le := by
          simp only [ByteArray.copySlice_eq_append, ByteArray.size_append, ByteArray.size_extract,
            ByteArray.size_data, hc]
          omega })
  else Res.oom ()

/--
Adds `v` to `t` and decrements `q` while `t < p`, at most `fuel` times; `none` if `t < p` still
holds then.
-/
@[expose] public def dcFix (v p q t : BigNat) : Nat → Res (Option (BigNat × BigNat))
  | 0 => pure (if cmp t p == .lt then none else some (q, t))
  | fuel + 1 =>
    if cmp t p == .lt then do dcFix v p (sub q (ofUInt64 1)) (← add t v) fuel
    else pure (some (q, t))

/-- `2^(64 s) - 1`. -/
@[expose] public def dcOnes (s : Nat) : Res BigNat := do
  return sub (← shiftLeft (ofUInt64 1) (64 * s).toUSize) (ofUInt64 1)

/--
The estimate `(2^(64 s) - 1, wh - (2^(64 s) - 1) * vh)`, for when the top `s` digits of `wh` are at
least `vh`.
-/
@[expose] public def dcEstTop (wh vh : BigNat) (s : Nat) : Res (BigNat × BigNat) := do
  pure (← dcOnes s, ← add (sub wh (← shiftDigits vh s.toUSize)) vh)

/--
Given an estimate `e` of the quotient of `w = ⌊u / 2^(64 j)⌋` by `v` and the remainder `e.2` of the
top digits of `w` by those of `v`, the quotient and remainder of `w` by `v`.
-/
@[expose] public def dcCorrect (u v : BigNat) (n s j : Nat) (e : BigNat × BigNat) :
    Res (BigNat × BigNat) := do
  -- `w - e.1 * v = t - p`
  let p ← mul e.1 (digitsBetween v 0 (n - s))
  let t ← concatDigits (digitsBetween u j (j + n - s)) (n - s) e.2
  match ← dcFix v p e.1 t 4 with
  | some (q, t) => pure (q, sub t p)
  | none => divModBasecase (digitsBetween u j (u.n)) v

/--
Quotient and remainder of `u` by `v`, for `2^(64 (n - 1)) ≤ v < 2^(64 n)` and `u < v * 2^(64 k)`,
by divide and conquer (Burnikel and Ziegler's method, as GMP's `mpn_dcpi1_div_qr`): the top
`s ≤ n / 2` quotient digits are those of `w = ⌊u / 2^(64 (k - s))⌋` by `v`, which the quotient of
the top `2 s` digits of `w` by the top `s` digits of `v` overestimates; a product with the low
digits of `v` and at most four additions of `v` (two if `v` is normalized) correct the estimate,
and the rest is divided recursively. Long division takes over below `dcBaseDigits` divisor or
`dcQuotDigits` quotient digits, and if the estimate needs more corrections.
-/
@[expose] public def divDC (u v : BigNat) (n k : Nat) : Res (BigNat × BigNat) :=
  if _h : n < dcBaseDigits ∨ k < dcQuotDigits then divModBasecase u v
  else
    let s := if k % (n / 2) = 0 then n / 2 else k % (n / 2)
    let j := k - s
    let wh := digitsBetween u (j + n - s) (u.n)
    let vh := digitsBetween v (n - s) n
    do
    -- `(q, r)` with `q * vh + r = wh` and `w / v ≤ q`
    let e ← (if cmp (digitsBetween wh s (2 * s)) vh != .lt then dcEstTop wh vh s
      else divDC wh vh s s)
    let d ← dcCorrect u v n s j e
    let r ← divDC (← concatDigits u j d.2) v n j
    return (← concatDigits r.1 j d.1, r.2)
termination_by (n, k)
decreasing_by
  all_goals
    have h2 : 2 ≤ dcBaseDigits := by decide
    have h1 : 1 ≤ dcQuotDigits := by decide
    have hm : 0 < n / 2 := by omega
    have := Nat.mod_lt k hm
    have := Nat.mod_le k (n / 2)
  · apply Prod.Lex.left
    split <;> omega
  · apply Prod.Lex.right
    split
    · omega
    · rename_i hk
      have : 0 < k % (n / 2) := Nat.pos_of_ne_zero hk
      omega

/-- Quotient and remainder by divide and conquer, for `b ≠ 0`, of the operands shifted to set the top
bit of `b`. -/
@[expose] public def divModDC (a b : BigNat) (hb : 0 < b.n) : Res (BigNat × BigNat) :=
  have : (b.usize - 1).toNat < b.n := by
    rw [toNat_pred (by rw [b.usize_toNat]; omega), b.usize_toNat]; omega
  let sh := (63 - (b.get (b.usize - 1) this).log2).toUSize
  do
  let v ← shiftLeft b sh
  let u ← shiftLeft a sh
  let k := if cmp (digitsBetween u (u.n - v.n) (u.n)) v == .lt then u.n - v.n else u.n - v.n + 1
  let r ← divDC u v v.n k
  return (r.1.normalize, shiftRight r.2 sh)

/-! ## Barrett division

Barrett's division by the reciprocal of the top `h` digits of the divisor, `h` quotient digits at a
time, for large divisors and quotients. The reciprocal comes from Newton's iteration, with products
modulo `2^(64 N) - 1` by the cyclic transforms (`nttMulCyc`), and is then checked and corrected to
`⌊2^(128 h) / vh⌋` by one full product. From it, the estimate of each block of quotient digits is
within a few units, so that the remainder is small and follows from its residue modulo
`2^(64 N) - 1`, again by the cyclic transforms, at about half the cost of the full product.
-/

/-- `x` modulo `2^(64 N) - 1` by at most `fuel` folds of the digits from `N` onto the low ones. -/
@[expose] public def foldW (x : BigNat) (N : Nat) : Nat → Res BigNat
  | 0 => pure x
  | fuel + 1 =>
    if x.n ≤ N then pure x
    else do foldW (← add (digitsBetween x 0 N) (digitsBetween x N x.n)) N fuel

/-- `(max N0 (a.n + b.n), a * b)`. -/
@[inline, expose] public def mulWExact (a b : BigNat) (N0 : Nat) : Res (Nat × BigNat) := do
  return (max N0 (a.n + b.n), ← mul a b)

/--
`(N, c)` with `N0 ≤ N`, `c < 2^(64 N)` and `c` congruent to `a * b` modulo `2^(64 N) - 1`: by the
cyclic transforms if they are shorter than the product, else the product itself.
-/
@[expose] public def mulW (a b : BigNat) (N0 : Nat) : Res (Nat × BigNat) :=
  let p := nttCycParams N0
  let N := p.2.2 * 2 ^ p.2.1 / 64
  if N0 ≤ N ∧ N ≤ 2 * N0 + 64 ∧ N < a.n + b.n then do
    let a' ← foldW a N 3
    let b' ← foldW b N 3
    match nttMulCyc a' b' p.1 p.2.1 p.2.2 with
    | some c =>
      let c ← foldW c N 3
      if c.n ≤ N then pure (N, c) else mulWExact a b N0
    | none => mulWExact a b N0
  else mulWExact a b N0

/--
`(s, d)` with `X - Y = ±d` (`-` if `s`) from `A` and `P` congruent to `X` and `Y` modulo
`2^(64 N) - 1`, for `A, P < 2^(64 N)` and `|X - Y| < 2^(64 (N - 1))`.
-/
@[expose] public def signedDiff (A P : BigNat) (N : Nat) : Res (Bool × BigNat) := do
  let W ← dcOnes N
  let d ← (if cmp A P == .lt then do return sub (← add A W) P else pure (sub A P))
  let T ← shiftLeft (ofUInt64 1) (64 * (N - 1)).toUSize
  return (if cmp d T == .lt then (false, d) else (true, sub W d))

/--
Adds `1` to `q` and subtracts `v` from `r` while `v ≤ r`, at most `fuel` times; `none` if `v ≤ r`
still holds then.
-/
@[expose] public def muFix (v q r : BigNat) : Nat → Res (Option (BigNat × BigNat))
  | 0 => pure (if cmp r v == .lt then some (q, r) else none)
  | fuel + 1 =>
    if cmp r v == .lt then pure (some (q, r))
    else do muFix v (← add q (ofUInt64 1)) (sub r v) fuel

/--
The quotient and remainder of `blk < v 2^(64 h)` by `v` of `n` digits with its top bit set, from
`x = ⌊2^(128 h) / vh⌋` for the top `h` digits `vh` of `v`; `none` if the corrections do not decide.
-/
@[expose] public def muBlock (v x blk : BigNat) (n h : Nat) : Res (Option (BigNat × BigNat)) := do
  let rt := digitsBetween blk (n - 1) blk.n
  let qq := digitsBetween (← mul rt x) (h + 1) (rt.n + x.n)
  let w ← mulW qq v (n + 2)
  let A ← foldW blk w.1 3
  if A.n ≤ w.1 then
    let s ← signedDiff A w.2 w.1
    if s.1 then
      -- `blk = qq v - s.2`
      match ← dcFix v s.2 qq empty 6 with
      | some (q, t) => pure (some (q, sub t s.2))
      | none => pure none
    else muFix v qq s.2 6
  else pure none

/-- The number of divisor digits up to which `muRecip` divides directly. -/
@[expose] public def muRecipDigits : Nat := 300

/--
An approximation of `⌊2^(128 n) / v⌋` for `v` of `n` digits with its top bit set, of at most `n + 2`
digits: by Newton's iteration from the reciprocal of the top `n / 2 + 1` digits, with the product
by `v` modulo `2^(64 N) - 1`. Its accuracy does not matter for the results of `muDivMod`, which
checks it.
-/
@[expose] public def muRecip (v : BigNat) (n : Nat) : Res BigNat :=
  if _h : n ≤ muRecipDigits then
    if hv : 0 < v.n then do
      return (← divModDC (← shiftLeft (ofUInt64 1) (128 * n).toUSize) v hv).1
    else pure empty
  else
    let h := n / 2 + 1
    do
    let xh ← muRecip (digitsBetween v (n - h) n) h
    let w ← mulW v xh (n + 2)
    let one ← shiftLeft (ofUInt64 1) (64 * (if w.1 ≤ n + h then n + h - w.1 else n + h)).toUSize
    let s ← signedDiff one w.2 w.1
    let x0 ← shiftDigits xh (n - h).toUSize
    let e := digitsBetween s.2 (h - 2) s.2.n
    let c := digitsBetween (← mul xh e) (h + 2) (xh.n + e.n)
    let x ← (if s.1 then do return sub x0 (← add c (ofUInt64 1)) else add x0 c)
    return (if x.n ≤ n + 2 then x else empty)
termination_by n
decreasing_by
  have : muRecipDigits = 300 := rfl
  omega

/--
Corrects `x` with `p = x vh` to `⌊t / vh⌋`, adding or subtracting `1` at most `fuel` times; `none`
if that does not reach it.
-/
@[expose] public def muRecipFix (vh t x p : BigNat) : Nat → Res (Option BigNat)
  | 0 => pure (if cmp t p != .lt && cmp (sub t p) vh == .lt then some x else none)
  | fuel + 1 =>
    if cmp t p == .lt then muRecipFix vh t (sub x (ofUInt64 1)) (sub p vh) fuel
    else if cmp (sub t p) vh == .lt then pure (some x)
    else do muRecipFix vh t (← add x (ofUInt64 1)) (← add p vh) fuel

/--
Blocks `j - 1, …, 0` of `h` digits of `u` after the quotient `q` and remainder `r` of the digits
above them, by `muBlock`; `none` if a block is not decided.
-/
@[expose] public def muLoop (u v x : BigNat) (n h : Nat) : Nat → BigNat → BigNat →
    Res (Option (BigNat × BigNat))
  | 0, q, r => pure (some (q, r))
  | j + 1, q, r => do
    match ← muBlock v x (← concatDigits (digitsBetween u (j * h) (j * h + h)) h r) n h with
    | some (qq, rr) => muLoop u v x n h j (← concatDigits qq h q) rr
    | none => pure none

/-- The work of a product of `m` by `m` digits by the transforms, as `nttSearch` counts it. -/
@[inline, expose] public def mulWork (m : Nat) : Nat :=
  let p := nttParams m m
  p.1 * 2 ^ p.2.1 * (p.2.1 + 4)

/-- The work of a product modulo `2^(64 N) - 1` by the cyclic transforms. -/
@[inline, expose] public def mulWWork (N : Nat) : Nat :=
  let p := nttCycParams N
  p.1 * 2 ^ p.2.1 * (p.2.1 + 4)

/--
The estimated work of `muDivMod` for `k` quotient digits by `n` divisor digits in `b` blocks of
`⌈k / b⌉` digits, in half products: about five for the reciprocal and its check, and for each
block two for the estimate and two for the wrapped product with the divisor.
-/
@[inline, expose] public def muWork (n k b : Nat) : Nat :=
  (5 + 2 * b) * mulWork ((k + b - 1) / b) + 2 * b * mulWWork (n + 2)

/--
The number of quotient digits per block of `muDivMod` for `k` quotient digits by `n` divisor
digits: `⌈k / b⌉` for the least number `b ≥ 2` of blocks of at most `n` digits, or for one block
more if `muWork` estimates that as at least 5% less work (when the transform lengths are kinder to
the shorter blocks); at least `1` and at most `n`.
-/
@[inline, expose] public def muBlockDigits (n k : Nat) : Nat :=
  let b := max 2 ((k + n - 1) / n)
  let b := if 20 * muWork n k (b + 1) < 19 * muWork n k b then b + 1 else b
  max 1 (min n ((k + b - 1) / b))

/--
Quotient and remainder of `u` by `v`, for `2^(64 n - 1) ≤ v < 2^(64 n)` and `u < v * 2^(64 k)`,
by Barrett's division; by divide and conquer if the reciprocal or a block is not decided.
-/
@[expose] public def muDivMod (u v : BigNat) (n k : Nat) : Res (BigNat × BigNat) :=
  let h := muBlockDigits n k
  let nb := (k + h - 1) / h
  let vh := digitsBetween v (n - h) n
  do
  let x0 ← muRecip vh h
  let t ← shiftLeft (ofUInt64 1) (128 * h).toUSize
  match ← muRecipFix vh t x0 (← mul x0 vh) 4 with
  | some x =>
    match ← muLoop u v x n h nb empty (digitsBetween u (nb * h) u.n) with
    | some r => pure r
    | none => divDC u v n k
  | none => divDC u v n k

/-- Quotient and remainder by Barrett's division, for `b ≠ 0`, as `divModDC`. -/
@[expose] public def divModMu (a b : BigNat) (hb : 0 < b.n) : Res (BigNat × BigNat) :=
  have : (b.usize - 1).toNat < b.n := by
    rw [toNat_pred (by rw [b.usize_toNat]; omega), b.usize_toNat]; omega
  let sh := (63 - (b.get (b.usize - 1) this).log2).toUSize
  do
  let v ← shiftLeft b sh
  let u ← shiftLeft a sh
  let k := if cmp (digitsBetween u (u.n - v.n) (u.n)) v == .lt then u.n - v.n else u.n - v.n + 1
  let r ← muDivMod u v v.n k
  return (r.1.normalize, shiftRight r.2 sh)

/--
The number of divisor digits from which `divMod` uses Barrett's division, for quotients of at least
`3 / 5` as many digits, and `div` for quotients of at least twice as many digits.
-/
@[expose] public def muDigits : Nat := 5000

/--
The number of divisor digits from which `div` uses Barrett's division for quotients of at least as
many digits; below, divide and conquer without the last remainder is as fast.
-/
@[expose] public def muQDigits : Nat := 8000

/--
Quotient and remainder. Uses Barrett's division if `b` has at least `muDigits` digits and `a` at least
`8 / 5` as many, divide and conquer if `b` has at least `dcDigits` digits and the quotient at
least `dcQuotDigits`, and long division otherwise.
-/
@[expose] public def divMod (a b : BigNat) : Res (BigNat × BigNat) :=
  if h : muDigits ≤ b.n ∧ 8 * b.n ≤ 5 * a.n ∧ (4 * a.n + 64) * 8 ≤ maxBytes then
    divModMu a b (by have : 1 ≤ muDigits := by decide
                     omega)
  else if h : dcDigits ≤ b.n ∧ b.n + dcQuotDigits ≤ a.n then
    divModDC a b (by have : 1 ≤ dcDigits := by decide
                     omega)
  else divModBasecase a b


/-! ## Quotients -/

/--
`dcFix` for when only bounds `L ≤ p ≤ H` of `p` are known: `some q` once `H ≤ t`, after adding `v` to
`t` and decrementing `q` while `t < L`, at most `fuel` times; `none` if the bounds cannot decide.
-/
@[expose] public def dcFixQ (v L H q t : BigNat) : Nat → Res (Option BigNat)
  | 0 => pure (if cmp t H != .lt then some q else none)
  | fuel + 1 =>
    if cmp t H != .lt then pure (some q)
    else if cmp t L == .lt then do dcFixQ v L H (sub q (ofUInt64 1)) (← add t v) fuel
    else pure none

/--
The quotient of `u` by `v` from an estimate `e` as in `dcCorrect` with `j = 0`, without the
remainder: the product of `e.1` with the low digits of `v` is bounded by the product with the top two
of them, which decides the corrections unless the remainder is within `e.1 * 2^(64 m)` of a multiple
of `v`, where `dcCorrect` decides them.
-/
@[expose] public def dcCorrectQ (u v : BigNat) (n s : Nat) (e : BigNat × BigNat) : Res BigNat :=
  if n - s ≤ 2 then (·.1) <$> dcCorrect u v n s 0 e
  else do
    let m := n - s - 2
    let L ← shiftLeft (← mul e.1 (digitsBetween v m (n - s))) (64 * m).toUSize
    let H ← add L (← shiftLeft e.1 (64 * m).toUSize)
    let t ← concatDigits (digitsBetween u 0 (n - s)) (n - s) e.2
    match ← dcFixQ v L H e.1 t 4 with
    | some q => pure q
    | none => (·.1) <$> dcCorrect u v n s 0 e

/--
The quotient of `u` by `v` as `(divDC u v n k).1`, with the corrections of the last block of
quotient digits decided by `dcCorrectQ`.
-/
@[expose] public def divQDC (u v : BigNat) (n k : Nat) : Res BigNat :=
  if _h : n < dcBaseDigits ∨ k < dcQuotDigits then (·.1) <$> divModBasecase u v
  else
    let s := if k % (n / 2) = 0 then n / 2 else k % (n / 2)
    let j := k - s
    let wh := digitsBetween u (j + n - s) (u.n)
    let vh := digitsBetween v (n - s) n
    do
    let e ← (if cmp (digitsBetween wh s (2 * s)) vh != .lt then dcEstTop wh vh s
      else divDC wh vh s s)
    if j = 0 then dcCorrectQ u v n s e
    else
      let d ← dcCorrect u v n s j e
      let r ← divQDC (← concatDigits u j d.2) v n j
      concatDigits r j d.1
termination_by k
decreasing_by
  have h2 : 2 ≤ dcBaseDigits := by decide
  have h1 : 1 ≤ dcQuotDigits := by decide
  have hm : 0 < n / 2 := by omega
  have := Nat.mod_lt k hm
  have := Nat.mod_le k (n / 2)
  split <;> omega

/-- `divModDC`'s quotient, by `divQDC`. -/
@[expose] public def divQ (a b : BigNat) (hb : 0 < b.n) : Res BigNat :=
  have : (b.usize - 1).toNat < b.n := by
    rw [toNat_pred (by rw [b.usize_toNat]; omega), b.usize_toNat]; omega
  let sh := (63 - (b.get (b.usize - 1) this).log2).toUSize
  do
  let v ← shiftLeft b sh
  let u ← shiftLeft a sh
  let k := if cmp (digitsBetween u (u.n - v.n) (u.n)) v == .lt then u.n - v.n else u.n - v.n + 1
  let r ← divQDC u v v.n k
  return r.normalize

/--
The number of divisor digits from which `div` divides by divide and conquer, below `dcDigits` as
the quotient alone saves the last correction.
-/
@[expose] public def divQDigits : Nat := 160

/--
The quotient `(divMod a b).1`: by Barrett's division from `muDigits` divisor digits if `a` has at least
three times as many, or from `muQDigits` if it has twice as many; else by `divQ` from `divQDigits`
divisor and `dcQuotDigits` quotient digits if twice the dividend fits into `maxBytes`.
-/
@[expose] public def div (a b : BigNat) : Res BigNat :=
  if h : muDigits ≤ b.n ∧ (3 * b.n ≤ a.n ∨ muQDigits ≤ b.n ∧ 2 * b.n ≤ a.n) ∧
      (4 * a.n + 64) * 8 ≤ maxBytes then
    (·.1) <$> divModMu a b (by have : 1 ≤ muDigits := by decide
                               omega)
  else if h : divQDigits ≤ b.n ∧ b.n + dcQuotDigits ≤ a.n ∧ (2 * a.n + 8) * 8 ≤ maxBytes then
    divQ a b (by have : 1 ≤ divQDigits := by decide
                 omega)
  else (·.1) <$> divMod a b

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
@[expose] public def parseBasecaseDigits : Nat := 1000

/-- `5^k`, for `k ≤ 27`, below `2^64`. -/
@[expose] public def pow5Word : Nat → UInt64
  | 0 => 1
  | k + 1 => 5 * pow5Word k

/--
The powers `5^k` for `ofDigitsRec`, smallest first, each with its exponent `k`: from `5^e` for the
exponents `e, e / 2, e / 4, …` down to one of at most `27`, each the square of the one below, times
`5` for an odd exponent, as long as the squares fit into `maxBytes`. Splitting off `e` digits with
`10^e = 5^e * 2^e` halves the digits at each level, and the powers of five have about two thirds
of the digits of the powers of ten.
-/
@[expose] public def parsePows : Nat → Nat → Res (Array (BigNat × Nat))
  | 0, _ => pure #[]
  | fuel + 1, e =>
    if e ≤ 27 then pure #[(ofUInt64 (pow5Word e), e)]
    else do
      let ps ← parsePows fuel (e / 2)
      match ps.back? with
      | none => pure ps
      | some (p, k) =>
        if (2 * p.n + 2) * 8 ≤ maxBytes then
          let s ← mul p p
          if e % 2 = 1 then pure (ps.push (← mulAddSmall s 5 0, 2 * k + 1))
          else pure (ps.push (s, 2 * k))
        else pure ps

/--
The value of the decimal digits `b[lo, lo + len)`. At level `i + 1`, with `pows[i] = (5^e, e)`,
splits off the low `e` digits, parses both parts at level `i` and combines them as
`hi * 5^e * 2^e + lw`.
-/
@[expose] public def ofDigitsRec (pows : Array (BigNat × Nat)) (b : ByteArray) :
    Nat → Nat → Nat → Res BigNat
  | 0, lo, len => ofDigitsFast b lo len
  | i + 1, lo, len =>
    if h : i < pows.size ∧ parseBasecaseDigits < len then
      let e := pows[i].2
      if e < len then do
        let hi ← ofDigitsRec pows b i lo (len - e)
        let lw ← ofDigitsRec pows b i (lo + (len - e)) e
        if e < maxBytes ∧ (hi.n + pows[i].1.n + e / 64 + lw.n + 2) * 8 ≤ maxBytes then
          add (← shiftLeft (← mul hi pows[i].1) e.toUSize) lw
        else ofDigits b lo len
      else ofDigitsRec pows b i lo len
    else ofDigitsFast b lo len

/--
The value of the decimal digits `b[lo, lo + len)`, which must all be digits: by `ofDigitsRec` with
the powers of five from `len / 2` down, so that the splits are balanced.
-/
@[expose] public def ofDigitsDC (b : ByteArray) (lo len : Nat) : Res BigNat :=
  if len ≤ parseBasecaseDigits then ofDigitsFast b lo len else do
    let pows ← parsePows 64 (len / 2)
    ofDigitsRec pows b pows.size lo len

end Lean.Runtime.Big
