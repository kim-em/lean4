/-
Copyright (c) 2026 François G. Dorais. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: François G. Dorais, Kim Morrison
-/
module

prelude
public import Init.Data.Nat.Big.Div

/-!
# Big natural numbers: greatest common divisor

Lehmer's algorithm: two runs of the single-precision phase of GMP's `mpn_hgcd2` on the leading
128 bits of the two numbers give a matrix of cofactors, and a single pass over the digits applies
its inverse to both numbers at once. The cofactors come from unverified word arithmetic; they are
only used once the matrix has been checked to have entries below `2^63` and determinant `1`, which
makes the step keep the greatest common divisor.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Linear combinations -/

/--
`c[i..n) := (u * x - v * y)[i..n)` and `d[i..n) := (w * y - z * x)[i..n)` in one pass, for
`u, v, w, z < 2^63`, with a signed carry in two's complement for each. Returns whether both carries
end at `0`, that is, whether both differences are nonnegative and fit into `n` digits.
-/
@[expose] public def mulSubMul2 (x y : BigNat) (n : USize) (u v w z : UInt64) (i : USize)
    (k1 k2 : UInt64) (c d : BigNat) (hc : n.toNat ≤ c.n) (hd : n.toNat ≤ d.n)
    (_hi : i.toNat ≤ n.toNat) : BigNat × BigNat × Bool :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    let xi := getOr0 x i
    let yi := getOr0 y i
    -- `u * xi - v * yi + k1` as `sh * 2^64 + sl`
    let dl := u * xi - v * yi
    let dh := u.mulHi xi - v.mulHi yi - (if u * xi < v * yi then 1 else 0)
    let sl := dl + k1
    let sh := dh + (if k1 >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) + (if sl < dl then 1 else 0)
    -- `w * yi - z * xi + k2` as `fh * 2^64 + fl`
    let el := w * yi - z * xi
    let eh := w.mulHi yi - z.mulHi xi - (if w * yi < z * xi then 1 else 0)
    let fl := el + k2
    let fh := eh + (if k2 >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) + (if fl < el then 1 else 0)
    mulSubMul2 x y n u v w z (i + 1) sh fh (c.set i (by omega) sl) (d.set i (by omega) fl)
      (by simp; omega) (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else (c, d, k1 == 0 && k2 == 0)
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- The larger digit count of `x` and `y`. -/
@[inline, expose] public def maxUsize (x y : BigNat) : USize :=
  if x.usize ≤ y.usize then y.usize else x.usize

public theorem maxUsize_toNat (x y : BigNat) : (maxUsize x y).toNat = max x.n y.n := by
  simp only [maxUsize]
  split
  · next h =>
    rw [y.usize_toNat]
    have := USize.le_iff_toNat_le.mp h
    rw [x.usize_toNat, y.usize_toNat] at this
    omega
  · next h =>
    rw [x.usize_toNat]
    have := mt USize.le_iff_toNat_le.mpr h; rw [x.usize_toNat, y.usize_toNat] at this; omega

public theorem maxUsize_le (x y : BigNat) : (maxUsize x y).toNat * 8 ≤ maxBytes := by
  rw [maxUsize_toNat]; have := x.n_le; have := y.n_le; omega

/-! ## Cofactors

Nothing about the cofactors needs a proof: `wmatOf` checks them before they are used.
-/

/-- A `2 × 2` matrix of words, with unboxed fields. -/
public structure Cofactors where
  u00 : UInt64
  u01 : UInt64
  u10 : UInt64
  u11 : UInt64

/-- The number of leading zero bits of `x`, and `63` for `x = 0`. -/
@[inline, expose] public def clz64 (x : UInt64) : UInt64 :=
  let n0 : UInt64 := if x >>> 32 == 0 then 32 else 0
  let x := x <<< n0
  let n1 : UInt64 := if x >>> 48 == 0 then 16 else 0
  let x := x <<< n1
  let n2 : UInt64 := if x >>> 56 == 0 then 8 else 0
  let x := x <<< n2
  let n3 : UInt64 := if x >>> 60 == 0 then 4 else 0
  let x := x <<< n3
  let n4 : UInt64 := if x >>> 62 == 0 then 2 else 0
  let x := x <<< n4
  let n5 : UInt64 := if x >>> 63 == 0 then 1 else 0
  n0 + n1 + n2 + n3 + n4 + n5

/-- The high word of `(hi * 2^64 + lo) * 2^s`, for `s < 64`. -/
@[inline, expose] public def topWord (hi lo s : UInt64) : UInt64 :=
  (hi <<< s) ||| ((lo >>> 1) >>> (63 - s))

/--
The single-precision phase of GMP's `mpn_hgcd2` on words `a ≥ b`, with the matrix `M` so far:
alternately subtracts multiples of `b` from `a` and of `a` from `b`, multiplying `M` by the
corresponding elementary matrices, while both stay at least `2^33`. A quotient of `1`, the most
common, costs a comparison rather than a division.
-/
@[expose] public def hgcdHalf (a b u00 u01 u10 u11 fuel : UInt64) : Cofactors :=
  if _hf : fuel = 0 then ⟨u00, u01, u10, u11⟩ else
  let a := a - b
  if a < 0x200000000 then ⟨u00, u01, u10, u11⟩ else
  let (a, u01, u11, stop) :=
    if a ≤ b then (a, u01 + u00, u11 + u10, false)
    else
      let q := a / b
      let r := a % b
      if r < 0x200000000 then (r, u01 + q * u00, u11 + q * u10, true)
      else (r, u01 + (q + 1) * u00, u11 + (q + 1) * u10, false)
  if stop then ⟨u00, u01, u10, u11⟩ else
  let b := b - a
  if b < 0x200000000 then ⟨u00, u01, u10, u11⟩ else
  if b ≤ a then hgcdHalf a b (u00 + u01) u01 (u10 + u11) u11 (fuel - 1)
  else
    let q := b / a
    let r := b % a
    if r < 0x200000000 then ⟨u00 + q * u01, u01, u10 + q * u11, u11⟩
    else hgcdHalf a r (u00 + (q + 1) * u01) u01 (u10 + (q + 1) * u11) u11 (fuel - 1)
termination_by fuel.toNat
decreasing_by
  all_goals
    have : fuel.toNat ≠ 0 := fun h' => _hf (UInt64.toNat_inj.mp (by simpa using h'))
    rw [UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.mpr (by simp; omega))]
    simp; omega

/-- `hgcdHalf` from the identity, on either order of `a` and `b`. -/
@[inline, expose] public def hgcdHalf' (a b : UInt64) : Cofactors :=
  if a ≥ b then hgcdHalf a b 1 0 0 1 64
  else
    let m := hgcdHalf b a 1 0 0 1 64
    ⟨m.u11, m.u10, m.u01, m.u00⟩

/-- The high word of `u * X - v * Y` modulo `2^128`. -/
@[inline, expose] public def combHi (u v xh xl yh yl : UInt64) : UInt64 :=
  u.mulHi xl + u * xh - v.mulHi yl - v * yh - (if u * xl < v * yl then 1 else 0)

/--
The cofactors of two runs of the single-precision phase of GMP's `mpn_hgcd2`, for the leading 128
bits `ah * 2^64 + al` and `bh * 2^64 + bl` of two numbers, the larger with its top bit set: a matrix
`M` of determinant `1` with `(a, b) = M (x, y)` for smaller `x` and `y`. The first run is on the
leading words, the second on the leading words of the numbers the first reduces the leading 128
bits to; `M` is the product.
-/
@[inline, expose] public def cofactors2 (ah al bh bl : UInt64) : Cofactors :=
  if ah < 0x200000000 || bh < 0x200000000 then ⟨1, 0, 0, 1⟩ else
  let m := hgcdHalf' ah bh
  let xh := combHi m.u11 m.u01 ah al bh bl
  let xl := m.u11 * al - m.u01 * bl
  let yh := combHi m.u00 m.u10 bh bl ah al
  let yl := m.u00 * bl - m.u10 * al
  if xh ||| yh < 0x100000000 then m else
  let s := clz64 (xh ||| yh)
  let x := topWord xh xl s
  let y := topWord yh yl s
  if x < 0x200000000 || y < 0x200000000 then m else
  let m₂ := hgcdHalf' x y
  ⟨m.u00 * m₂.u00 + m.u01 * m₂.u10, m.u00 * m₂.u01 + m.u01 * m₂.u11,
    m.u10 * m₂.u00 + m.u11 * m₂.u10, m.u10 * m₂.u01 + m.u11 * m₂.u11⟩

/-! ## Checked matrices -/

/-- Whether `a * d = b * c + 1`, for `b, c < 2^63`. -/
@[inline, expose] public def eqPlusOne (a d b c : UInt64) : Bool :=
  let l := b * c + 1
  a.mulHi d == b.mulHi c + (if l = 0 then 1 else 0) && a * d == l

/-- A `2 × 2` matrix of words of determinant `1`, with unboxed fields. -/
public structure WMat where
  s11 : UInt64
  s12 : UInt64
  s21 : UInt64
  s22 : UInt64

/--
The matrix of the cofactors `m`, when its entries are below `2^63`, it is not the identity, and its
determinant is `1`.
-/
@[inline, expose] public def wmatOf (m : Cofactors) : Option WMat :=
  if (m.u00 ||| m.u01 ||| m.u10 ||| m.u11) >>> 63 == 0 && (m.u01 != 0 || m.u10 != 0) &&
      eqPlusOne m.u00 m.u11 m.u01 m.u10 then
    some ⟨m.u00, m.u01, m.u10, m.u11⟩
  else none

/-- The numbers `(x, y)` with `(a, b) = S (x, y)`, when they are nonnegative, in one pass. -/
@[inline, expose] public def applyW (S : WMat) (a b : BigNat) : Option (BigNat × BigNat) :=
  let n := maxUsize a b
  match mulSubMul2 a b n S.s22 S.s12 S.s11 S.s21 0 0 0 (zeros n (maxUsize_le a b))
      (zeros n (maxUsize_le a b)) (by simp) (by simp) (by simp) with
  | (c, d, ok) => if ok then some (c.normalize, d.normalize) else none

/--
Lehmer's step on `a` and `b` with at least two digits: two numbers with the same greatest common
divisor, or `none`.
-/
@[expose] public def lehmerStep (a b : BigNat) : Option (BigNat × BigNat) :=
  let n := maxUsize a b
  let t := n - 1
  let s := clz64 (getOr0 a t ||| getOr0 b t)
  let m := cofactors2 (topWord (getOr0 a t) (getOr0 a (t - 1)) s)
    (topWord (getOr0 a (t - 1)) (getOr0 a (t - 2)) s) (topWord (getOr0 b t) (getOr0 b (t - 1)) s)
    (topWord (getOr0 b (t - 1)) (getOr0 b (t - 2)) s)
  match wmatOf m with
  | some S => applyW S a b
  | none => none

/-! ## Two digits -/

/-- Euclid's algorithm on words. -/
@[expose] public def gcdUInt64 (a b : UInt64) : UInt64 :=
  if _h : b = 0 then a else gcdUInt64 b (a % b)
termination_by b.toNat
decreasing_by
  rw [UInt64.toNat_mod]
  exact Nat.mod_lt _ (Nat.pos_of_ne_zero fun h' => _h (UInt64.toNat_inj.mp (by simpa using h')))

/-- Whether `ah * 2^64 + al < bh * 2^64 + bl`. -/
@[inline, expose] public def lt2 (ah al bh bl : UInt64) : Bool := ah < bh || (ah == bh && al < bl)

/--
An estimate of the quotient of `ah * 2^64 + al ≥ bh * 2^64 + bl` that is never too large:
`⌊ah / (bh + 1)⌋`, at least `1`.
-/
@[inline, expose] public def q2 (ah bh : UInt64) : UInt64 :=
  let q := ah / (bh + 1); if q = 0 then 1 else q

/-- `(ah * 2^64 + al) % d` for `d ≠ 0`. -/
@[inline, expose] public def rem2 (ah al d : UInt64) : UInt64 := (divStep (ah % d) al d).2

/-- The `BigNat` `h * 2^64 + l`. -/
@[expose] public def ofUInt64x2 (h l : UInt64) : BigNat :=
  have h2 : (2 : USize).toNat = 2 := two_usize_toNat
  have hz : (2 : USize).toNat * 8 ≤ maxBytes := by
    rw [h2]; rcases System.Platform.numBits_eq with e | e <;> simp [maxBytes, e]
  (((zeros 2 hz).set 0 (by simp [h2]) l).set 1 (by simp [h2]) h).normalize

/--
The greatest common divisor of `ah * 2^64 + al` and `bh * 2^64 + bl` by Euclid's algorithm on pairs
of words, like GMP's `mpn_gcd_22`: steps `a - q * b` by the estimate `q2`, which is never too large,
until `b` fits in a word; Euclid's algorithm on `BigNat`s once the fuel runs out, which it never
does.
-/
@[expose] public def gcd2 : Nat → UInt64 → UInt64 → UInt64 → UInt64 → Res BigNat
  | 0, ah, al, bh, bl => gcdEuclid (ofUInt64x2 ah al) (ofUInt64x2 bh bl)
  | f + 1, ah, al, bh, bl =>
    if bh = 0 then
      if bl = 0 then pure (ofUInt64x2 ah al) else pure (ofUInt64 (gcdUInt64 bl (rem2 ah al bl)))
    else if lt2 ah al bh bl then gcd2 f bh bl ah al
    else
      let q := q2 ah bh
      let ml := q * bl
      gcd2 f bh bl (ah - (q * bh + q.mulHi bl) - (if al < ml then 1 else 0)) (al - ml)

/-! ## Lehmer's algorithm -/

/--
A step of the greatest common divisor while `b` has more than two digits: Lehmer's step when it
makes `b` smaller, and otherwise a step of Euclid's algorithm.
-/
@[expose] public def gcdStep (a b : BigNat) : Res (BigNat × BigNat) :=
  if cmp a b == .lt then pure (b, a)
  else
    match lehmerStep a b with
    | some (x, y) =>
      if cmp y b == .lt then pure (if cmp x y == .lt then (y, x) else (x, y))
      else do return (b, (← divMod a b).2)
    | none => do return (b, (← divMod a b).2)

/--
The greatest common divisor, by `gcdStep` while the smaller number has more than two digits and
then by `gcd2`, after a step of Euclid's algorithm if the larger has more than two digits.
-/
@[expose] public def gcd (a b : BigNat) : Res BigNat := do
  let mut a := a
  let mut b := b
  while b.usize > 2 do
    (a, b) ← gcdStep a b
  if b.usize == 0 then return a
  if a.usize ≤ 2 then gcd2 256 (getOr0 a 1) (getOr0 a 0) (getOr0 b 1) (getOr0 b 0)
  else
    let r := (← divMod a b).2
    gcd2 256 (getOr0 b 1) (getOr0 b 0) (getOr0 r 1) (getOr0 r 0)

end Lean.Runtime.Big
