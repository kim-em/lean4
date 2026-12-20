/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Kim Morrison
-/
module

prelude
public import Init.Data.Nat.Big.Div

/-!
# Big natural numbers: square roots

Zimmermann's Karatsuba square root, as in GMP's `mpn_sqrtrem`: the root of the top half of the
digits and its remainder, recursively, give the root of the whole number with one division by
the root of the top half and one square. The square roots of one, two and four words are its base
cases.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Words -/

public theorem isqrtLoop_dec {n x : UInt64} (h : ¬(x.mulHi x == 0 && x * x ≤ n) = true) :
    ((x + n / x) >>> 1).toNat < x.toNat := by
  have hlt : n.toNat < x.toNat * x.toNat := by
    have hm := UInt64.toNat_mulHi_mul_add x x
    have hn := n.toNat_lt
    by_cases h0 : x.mulHi x = 0
    · have h1 : ¬ x * x ≤ n := by simpa [h0] using h
      have h2 := UInt64.lt_iff_toNat_lt.mp (UInt64.not_le.mp h1)
      rw [h0] at hm
      simp only [UInt64.toNat_zero, Nat.zero_mul, Nat.zero_add] at hm
      omega
    · have : 0 < (x.mulHi x).toNat := by
        have : (x.mulHi x).toNat ≠ 0 := fun e => h0 (UInt64.toNat_inj.mp (by simpa using e))
        omega
      have : 2 ^ 64 ≤ (x.mulHi x).toNat * 2 ^ 64 := Nat.le_mul_of_pos_left _ this
      have : n.toNat < 2 ^ 64 := hn
      omega
  have hx : 0 < x.toNat := by
    rcases Nat.eq_zero_or_pos x.toNat with e | e
    · rw [e] at hlt; omega
    · exact e
  have hq : n.toNat / x.toNat < x.toNat := (Nat.div_lt_iff_lt_mul hx).mpr hlt
  have h1 : (1 : UInt64).toNat % 64 = 1 := rfl
  rw [UInt64.toNat_shiftRight, UInt64.toNat_add, UInt64.toNat_div, h1, Nat.shiftRight_eq_div_pow,
    Nat.pow_one]
  have := x.toNat_lt
  generalize n.toNat / x.toNat = d at hq
  generalize x.toNat = c at *
  by_cases ho : c + d < 2 ^ 64
  · rw [Nat.mod_eq_of_lt ho]; omega
  · rw [Nat.mod_eq_sub_mod (by omega), Nat.mod_eq_of_lt (by omega)]; omega

/-- Newton's iteration for `⌊√n⌋` from `x`, until `x * x ≤ n`; exact if `⌊√n⌋ ≤ x < 2^62`. -/
@[expose] public def isqrtLoop (n x : UInt64) : UInt64 :=
  if _h : x.mulHi x == 0 && x * x ≤ n then x
  else isqrtLoop n ((x + n / x) >>> 1)
termination_by x.toNat
decreasing_by exact isqrtLoop_dec _h

/--
`⌊√n⌋`, by Newton's iteration from the Newton step `(2^m + n / 2^m) / 2` from `2^m`, for
`m = ⌊(log₂ n + 1) / 2⌋`, which is at most 6% above the root.
-/
@[inline, expose] public def isqrtWord (n : UInt64) : UInt64 :=
  if n ≤ 1 then n
  else
    let m := (n.log2 + 1) >>> 1
    isqrtLoop n ((((1 : UInt64) <<< m) + (n >>> m)) >>> 1)

/--
`(s, rlo, rhi)` with `s = ⌊√N⌋` and `N - s² = rhi * 2^64 + rlo` for `N = hi * 2^64 + lo` with
`2^62 ≤ hi`: the root of `hi` by `isqrtLoop`, then one step of Zimmermann's square root with
half-words as digits.
-/
@[inline, expose] public def sqrtRem2 (hi lo : UInt64) : UInt64 × UInt64 × UInt64 :=
  let t := isqrtLoop hi
    (if hi ≥ 0x8000000000000000 then (0x80000000 : UInt64) + (hi >>> 33) else (0x40000000 : UInt64) + (hi >>> 32))
  let r := hi - t * t
  let d := t <<< 1
  let xl := (r <<< 32) ||| (lo >>> 32)
  let q := UInt64.divWide (r >>> 32) xl d
  let s :=
    -- a quotient of `2^32` overestimates by one
    if q == 0x100000000 then (t <<< 32) + 0xFFFFFFFF
    else
      let u := xl - q * d
      if u >>> 32 != 0 || q * q ≤ (u <<< 32) ||| (lo &&& 0xFFFFFFFF) then (t <<< 32) + q
      else (t <<< 32) + q - 1
  let p := s * s
  (s, lo - p, hi - s.mulHi s - (if lo < p then 1 else 0))

/--
`(s1, s0)` with `s1 * 2^64 + s0 = ⌊√N⌋` for `N = (t² + r) * 2^128 + n1 * 2^64 + n0`, where `t` is the
root and `r = rhi * 2^64 + rlo` the remainder of the top two words: the step of Zimmermann's square
root, with the quotient and remainder by `2 t` from those by `t`.
-/
@[inline, expose] public def sqrtRem4Root (t rlo rhi n1 n0 : UInt64) : UInt64 × UInt64 :=
  -- the quotient `Q = q1 * 2^64 + q0` and remainder `R` of `(rhi * 2^64 + rlo) * 2^64 + n1` by `t`
  let q1 := UInt64.divWide rhi rlo t
  let r1 := rlo - q1 * t
  let q0 := UInt64.divWide r1 n1 t
  let R := n1 - q0 * t
  -- `Q / 2 = 2^64` overestimates by one
  if q1 == 2 then (t, 0xFFFFFFFFFFFFFFFF)
  else
    let q := (q1 <<< 63) ||| (q0 >>> 1)
    -- `u = uhi * 2^64 + ulo` is the remainder by `2 t`
    let odd := q0 &&& 1 == 1
    let ulo := if odd then R + t else R
    let uhi : UInt64 := if odd && ulo < t then 1 else 0
    let qh := q.mulHi q
    if uhi != 0 || qh < ulo || (qh == ulo && q * q ≤ n0) then (t, q)
    else (if q == 0 then t - 1 else t, q - 1)

/-- `(r2, r1, r0)`, the low three words of `N - s²` for `s = s1 * 2^64 + s0`. -/
@[inline, expose] public def subSq4 (n2 n1 n0 s1 s0 : UInt64) : UInt64 × UInt64 × UInt64 :=
  let a0 := s0 * s0
  let a1 := s0.mulHi s0
  let m0 := s0 * s1
  let m1 := s0.mulHi s1
  let x1 := a1 + m0
  let y1 := x1 + m0
  let p2 := m1 + m1 + s1 * s1 + (if x1 < a1 then 1 else 0) + (if y1 < x1 then 1 else 0)
  let d1 := n1 - y1
  let b0 : UInt64 := if n0 < a0 then 1 else 0
  let b1 : UInt64 := (if n1 < y1 then 1 else 0) + (if d1 < b0 then 1 else 0)
  (n2 - p2 - b1, d1 - b0, n0 - a0)

/--
`(s1, s0, r2, r1, r0)` with `s1 * 2^64 + s0 = ⌊√N⌋` and `N - ⌊√N⌋² = r2 * 2^128 + r1 * 2^64 + r0`
for `N = n3 * 2^192 + n2 * 2^128 + n1 * 2^64 + n0` with `2^62 ≤ n3`: one step of Zimmermann's square
root on `sqrtRem2`.
-/
@[inline, expose] public def sqrtRem4 (n3 n2 n1 n0 : UInt64) :
    UInt64 × UInt64 × UInt64 × UInt64 × UInt64 :=
  let p := sqrtRem2 n3 n2
  let s := sqrtRem4Root p.1 p.2.1 p.2.2 n1 n0
  let r := subSq4 n2 n1 n0 s.1 s.2
  (s.1, s.2, r.1, r.2.1, r.2.2)

/--
`⌊√a⌋` for `a = a1 * 2^64 + a0` with `a1 ≠ 0`: `sqrtRem2` on `a * 4^c` for the `c` that sets one of
the top two bits, and the root shifted back.
-/
@[inline, expose] public def sqrtWords2 (a1 a0 : UInt64) : UInt64 :=
  let sh := (63 - a1.log2) &&& 62
  let hi := (a1 <<< sh) ||| ((a0 >>> 1) >>> (63 - sh))
  (sqrtRem2 hi (a0 <<< sh)).1 >>> (sh >>> 1)

/-! ## Fixed sizes

Zimmermann's square root of six, eight and ten words in local variables, on `sqrtRem4`, with the
root of the top four or six words as the divisor `t` of two or three words. Each returns a flag,
which is `false` in the rare cases that it leaves to the general code: a quotient by `t` of `2`
times the digit base, and, where the remainder is needed, a root that is one too big.
-/

/--
`(q, r1, r0)`, the quotient and remainder of `x2 * 2^128 + x1 * 2^64 + x0` by `t1 * 2^64 + t0`, for
`x2 * 2^64 + x1 < t1 * 2^64 + t0` with `2^63 ≤ t1`: `trial`, which is at most one too big, and the
remainder, corrected by adding `t` back if it is negative.
-/
@[inline, expose] public def div3by2 (x2 x1 x0 t1 t0 : UInt64) : UInt64 × UInt64 × UInt64 :=
  let q := trial x2 x1 x0 t1 t0
  let p0 := mulAdd q t0 0 0
  let p1 := mulAdd q t1 p0.2 0
  let d0 := subb x0 p0.1 0
  let d1 := subb x1 p1.1 d0.2
  let d2 := subb x2 p1.2 d1.2
  let neg := d2.2 != 0
  let e0 := addc d0.1 t0 0
  let e1 := addc d1.1 t1 e0.2
  (if neg then q - 1 else q, if neg then e1.1 else d1.1, if neg then e0.1 else d0.1)

/--
`(q, r2, r1, r0)`, the quotient and remainder of `x3 * 2^192 + x2 * 2^128 + x1 * 2^64 + x0` by the
three words `t = t2 * 2^128 + t1 * 2^64 + t0`, for `x3 * 2^128 + x2 * 2^64 + x1 < t` with
`2^63 ≤ t2`, as `div3by2`.
-/
@[inline, expose] public def div4by3 (x3 x2 x1 x0 t2 t1 t0 : UInt64) :
    UInt64 × UInt64 × UInt64 × UInt64 :=
  let q := trial x3 x2 x1 t2 t1
  let p0 := mulAdd q t0 0 0
  let p1 := mulAdd q t1 p0.2 0
  let p2 := mulAdd q t2 p1.2 0
  let d0 := subb x0 p0.1 0
  let d1 := subb x1 p1.1 d0.2
  let d2 := subb x2 p2.1 d1.2
  let d3 := subb x3 p2.2 d2.2
  let neg := d3.2 != 0
  let e0 := addc d0.1 t0 0
  let e1 := addc d1.1 t1 e0.2
  let e2 := addc d2.1 t2 e1.2
  (if neg then q - 1 else q, if neg then e2.1 else d2.1, if neg then e1.1 else d1.1,
    if neg then e0.1 else d0.1)

/--
`(ge, bad, b1, b0)` for the remainder `r = r2 * 2^128 + r1 * 2^64 + r0` of a root
`t = t1 * 2^64 + t0`: whether `t ≤ r`, whether also `t ≤ r - t`, and `r - t` or `r`, whichever
`ge` says is below `t` unless `bad`.
-/
@[inline, expose] public def reduce2 (r2 r1 r0 t1 t0 : UInt64) : Bool × Bool × UInt64 × UInt64 :=
  let s0 := subb r0 t0 0
  let s1 := subb r1 t1 s0.2
  let s2 := subb r2 0 s1.2
  let ge := s2.2 == 0
  let b0 := if ge then s0.1 else r0
  let b1 := if ge then s1.1 else r1
  let w0 := subb b0 t0 0
  let w1 := subb b1 t1 w0.2
  (ge, ge && w1.2 == 0, b1, b0)

/-- `reduce2` for a remainder of four words and a root of three. -/
@[inline, expose] public def reduce3 (r3 r2 r1 r0 t2 t1 t0 : UInt64) :
    Bool × Bool × UInt64 × UInt64 × UInt64 :=
  let s0 := subb r0 t0 0
  let s1 := subb r1 t1 s0.2
  let s2 := subb r2 t2 s1.2
  let s3 := subb r3 0 s2.2
  let ge := s3.2 == 0
  let b0 := if ge then s0.1 else r0
  let b1 := if ge then s1.1 else r1
  let b2 := if ge then s2.1 else r2
  let w0 := subb b0 t0 0
  let w1 := subb b1 t1 w0.2
  let w2 := subb b2 t2 w1.2
  (ge, ge && w2.2 == 0, b2, b1, b0)

/-- The top bit `1` if `b`, as a digit. -/
@[inline, expose] public def topBit (b : Bool) : UInt64 := (if b then 1 else 0 : UInt64) <<< 63

/--
`(ok, s2, s1, s0, r3, r2, r1, r0)` with `s2 * 2^128 + s1 * 2^64 + s0 = ⌊√N⌋` and
`r3 * 2^192 + r2 * 2^128 + r1 * 2^64 + r0 = N - ⌊√N⌋²` if `ok`, for the six words `N` with
`2^62 ≤ n5`: one step of Zimmermann's square root on `sqrtRem4`, with one-word digits.
-/
@[inline, expose] public def sqrtRem6 (n5 n4 n3 n2 n1 n0 : UInt64) :
    Bool × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 :=
  let p := sqrtRem4 n5 n4 n3 n2
  let t1 := p.1; let t0 := p.2.1
  let b := reduce2 p.2.2.1 p.2.2.2.1 p.2.2.2.2 t1 t0
  let d := div3by2 b.2.2.1 b.2.2.2 n1 t1 t0
  let q := topBit b.1 ||| (d.1 >>> 1)
  -- the remainder by `2 t`
  let odd := d.1 &&& 1 == 1
  let u0' := addc d.2.2 t0 0
  let u1' := addc d.2.1 t1 u0'.2
  let u0 := if odd then u0'.1 else d.2.2
  let u1 := if odd then u1'.1 else d.2.1
  let u2 := if odd then u1'.2 else 0
  -- `u * 2^64 + n0 - q²`, which is negative only if the root is one too big
  let qq := mulAdd q q 0 0
  let e0 := subb n0 qq.1 0
  let e1 := subb u0 qq.2 e0.2
  let e2 := subb u1 0 e1.2
  let e3 := subb u2 0 e2.2
  (!b.2.1 && e3.2 == 0, t1, t0, q, e3.1, e2.1, e1.1, e0.1)

/--
`(ok, s3, s2, s1, s0)` with `s3 * 2^192 + s2 * 2^128 + s1 * 2^64 + s0 = ⌊√N⌋` if `ok`, for the eight
words `N` with `2^62 ≤ n7`: one step of Zimmermann's square root on `sqrtRem6`, with one-word digits.
-/
@[inline, expose] public def sqrt8 (n7 n6 n5 n4 n3 n2 n1 n0 : UInt64) :
    Bool × UInt64 × UInt64 × UInt64 × UInt64 :=
  let p := sqrtRem6 n7 n6 n5 n4 n3 n2
  let t2 := p.2.1; let t1 := p.2.2.1; let t0 := p.2.2.2.1
  let b := reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2 t2 t1 t0
  let d := div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n1 t2 t1 t0
  let q := topBit b.1 ||| (d.1 >>> 1)
  let odd := d.1 &&& 1 == 1
  let c2 := d.2.1; let c1 := d.2.2.1; let c0 := d.2.2.2
  let u0' := addc c0 t0 0
  let u1' := addc c1 t1 u0'.2
  let u2' := addc c2 t2 u1'.2
  -- no correction if the remainder `u` by `2 t` is at least `2^64`
  let big := if odd then u2'.2 != 0 || u2'.1 != 0 || u1'.1 != 0 else c2 != 0 || c1 != 0
  let u0 := if odd then u0'.1 else c0
  let qq := mulAdd q q 0 0
  let f0 := subb n0 qq.1 0
  let f1 := subb u0 qq.2 f0.2
  (p.1 && !b.2.1, t2, t1, t0, if !big && f1.2 != 0 then q - 1 else q)

/--
`(ok, s4, s3, s2, s1, s0, r5, r4, r3, r2, r1, r0)` with the five words `s` of `⌊√N⌋` and the six
words `r` of `N - ⌊√N⌋²` if `ok`, for the ten words `N` with `2^62 ≤ n9`: one step of Zimmermann's
square root on `sqrtRem6`, with two-word digits.
-/
@[inline, expose] public def sqrtRem10 (n9 n8 n7 n6 n5 n4 n3 n2 n1 n0 : UInt64) :
    Bool × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 ×
      UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 :=
  let p := sqrtRem6 n9 n8 n7 n6 n5 n4
  let t2 := p.2.1; let t1 := p.2.2.1; let t0 := p.2.2.2.1
  let b := reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2 t2 t1 t0
  let d := div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n3 t2 t1 t0
  let e := div4by3 d.2.1 d.2.2.1 d.2.2.2 n2 t2 t1 t0
  let q1 := topBit b.1 ||| (d.1 >>> 1)
  let q0 := ((d.1 &&& 1) <<< 63) ||| (e.1 >>> 1)
  let odd := e.1 &&& 1 == 1
  let c2 := e.2.1; let c1 := e.2.2.1; let c0 := e.2.2.2
  let u0' := addc c0 t0 0
  let u1' := addc c1 t1 u0'.2
  let u2' := addc c2 t2 u1'.2
  let u0 := if odd then u0'.1 else c0
  let u1 := if odd then u1'.1 else c1
  let u2 := if odd then u2'.1 else c2
  let u3 := if odd then u2'.2 else 0
  -- `q² = w3 * 2^192 + w2 * 2^128 + w1 * 2^64 + w0`
  let a0 := mulAdd q0 q0 0 0
  let m := mulAdd q0 q1 0 0
  let x0 := addc a0.2 m.1 0
  let x1 := addc x0.1 m.1 0
  let a2 := mulAdd q1 q1 m.2 (x0.2 + x1.2)
  let x2 := addc a2.1 m.2 0
  let f0 := subb n0 a0.1 0
  let f1 := subb n1 x1.1 f0.2
  let f2 := subb u0 x2.1 f1.2
  let f3 := subb u1 (a2.2 + x2.2) f2.2
  let f4 := subb u2 0 f3.2
  let f5 := subb u3 0 f4.2
  (p.1 && !b.2.1 && f5.2 == 0, t2, t1, t0, q1, q0, f5.1, f4.1, f3.1, f2.1, f1.1, f0.1)

/-! ## Digits -/

public theorem two_usize_toNat' : (2 : USize).toNat = 2 := two_usize_toNat

public theorem twentyfour_le_maxBytes : 24 ≤ maxBytes := by
  rcases System.Platform.numBits_eq with h | h <;> simp [maxBytes, h]

/-- The `BigNat` with the digits `lo, hi`. -/
@[inline, expose] public def ofWords2 (lo hi : UInt64) : BigNat :=
  (((zeros 2 (by rw [two_usize_toNat]; have := twentyfour_le_maxBytes; omega)).set 0
    (by simp [two_usize_toNat]) lo).set 1 (by simp [two_usize_toNat]) hi).normalize

/-- The `BigNat` with the digits `d0, d1, d2`. -/
@[inline, expose] public def ofWords3 (d0 d1 d2 : UInt64) : BigNat :=
  ((((zeros 3 (by rw [three_usize_toNat]; have := twentyfour_le_maxBytes; omega)).set 0
    (by simp [three_usize_toNat]) d0).set 1 (by simp [three_usize_toNat]) d1).set 2
    (by simp [three_usize_toNat]) d2).normalize

public theorem four_usize_toNat : (4 : USize).toNat = 4 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

public theorem five_usize_toNat : (5 : USize).toNat = 5 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

public theorem six_usize_toNat : (6 : USize).toNat = 6 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

public theorem fortyeight_le_maxBytes : 48 ≤ maxBytes := by
  rcases System.Platform.numBits_eq with h | h <;> simp [maxBytes, h]

/-- The `BigNat` with the digits `d0, d1, d2, d3`. -/
@[inline, expose] public def ofWords4 (d0 d1 d2 d3 : UInt64) : BigNat :=
  (((((zeros 4 (by rw [four_usize_toNat]; have := fortyeight_le_maxBytes; omega)).set 0
    (by simp [four_usize_toNat]) d0).set 1 (by simp [four_usize_toNat]) d1).set 2
    (by simp [four_usize_toNat]) d2).set 3 (by simp [four_usize_toNat]) d3).normalize

/-- The `BigNat` with the digits `d0, …, d4`. -/
@[inline, expose] public def ofWords5 (d0 d1 d2 d3 d4 : UInt64) : BigNat :=
  ((((((zeros 5 (by rw [five_usize_toNat]; have := fortyeight_le_maxBytes; omega)).set 0
    (by simp [five_usize_toNat]) d0).set 1 (by simp [five_usize_toNat]) d1).set 2
    (by simp [five_usize_toNat]) d2).set 3 (by simp [five_usize_toNat]) d3).set 4
    (by simp [five_usize_toNat]) d4).normalize

/-- The `BigNat` with the digits `d0, …, d5`. -/
@[inline, expose] public def ofWords6 (d0 d1 d2 d3 d4 d5 : UInt64) : BigNat :=
  (((((((zeros 6 (by rw [six_usize_toNat]; have := fortyeight_le_maxBytes; omega)).set 0
    (by simp [six_usize_toNat]) d0).set 1 (by simp [six_usize_toNat]) d1).set 2
    (by simp [six_usize_toNat]) d2).set 3 (by simp [six_usize_toNat]) d3).set 4
    (by simp [six_usize_toNat]) d4).set 5 (by simp [six_usize_toNat]) d5).normalize

/--
The root and remainder of `N < 2^(128 n)` with `2^(128 n) ≤ 4 N` by `sqrtRem6` for `n = 3` and
`sqrtRem10` for `n = 5`, unless their flag is `false`.
-/
@[inline, expose] public def sqrtRemFast (N : BigNat) (n : USize) : Option (BigNat × BigNat) :=
  if n == 3 then
    let p := sqrtRem6 (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
    if p.1 then
      some (ofWords3 p.2.2.2.1 p.2.2.1 p.2.1,
        ofWords4 p.2.2.2.2.2.2.2 p.2.2.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.1)
    else none
  else if n == 5 then
    let p := sqrtRem10 (getOr0 N 9) (getOr0 N 8) (getOr0 N 7) (getOr0 N 6) (getOr0 N 5)
      (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
    if p.1 then
      some (ofWords5 p.2.2.2.2.2.1 p.2.2.2.2.1 p.2.2.2.1 p.2.2.1 p.2.1,
        ofWords6 p.2.2.2.2.2.2.2.2.2.2.2 p.2.2.2.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2.2.2.1
          p.2.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.1)
    else none
  else none

/--
The root of `N < 2^(128 n)` with `2^(128 n) ≤ 4 N` by `sqrtRem6` for `n = 3` and `sqrt8` for
`n = 4`, unless their flag is `false`.
-/
@[inline, expose] public def sqrtTopFast (N : BigNat) (n : USize) : Option BigNat :=
  if n == 3 then
    let p := sqrtRem6 (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
    if p.1 then some (ofWords3 p.2.2.2.1 p.2.2.1 p.2.1) else none
  else if n == 4 then
    let p := sqrt8 (getOr0 N 7) (getOr0 N 6) (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2)
      (getOr0 N 1) (getOr0 N 0)
    if p.1 then some (ofWords4 p.2.2.2.2 p.2.2.2.1 p.2.2.1 p.2.1) else none
  else none

public theorem BigNat.usize_add_toNat' (a : BigNat) (l : USize) (h : (a.n + l.toNat) * 8 ≤ maxBytes) :
    (a.usize + l).toNat = a.n + l.toNat := by
  rw [toNat_add_of_lt_size (by have := maxBytes_lt; rw [a.usize_toNat]; omega), a.usize_toNat]

public theorem size_copySlice_le (src : ByteArray) (dst : ByteArray) (dO len : Nat)
    (h : dO + len ≤ dst.size) (h' : len ≤ src.size) : (src.copySlice 0 dst dO len).size = dst.size := by
  rw [ByteArray.copySlice_eq_append]
  simp only [ByteArray.size_append, ByteArray.size_extract, ByteArray.size_data]
  omega

/--
`hi * 2^(64 l) + lo % 2^(64 l)`: the digits of `hi` above the low `l` digits of `lo`, in one
buffer.
-/
@[inline, expose] public def joinDigits (hi lo : BigNat) (l : USize) : Res BigNat :=
  if hi.usize == 0 then pure (slice lo 0 l)
  else if h : (hi.n + l.toNat) * 8 ≤ maxBytes then
    have hk := hi.usize_add_toNat' l h
    let c := zeros (hi.usize + l) (by rw [hk]; exact h)
    have hl8 : (l <<< 3).toNat = l.toNat * 8 := shiftLeft_toNat l (by have := maxBytes_lt; omega)
    have hh8 : (hi.usize <<< 3).toNat = hi.n * 8 :=
      by rw [shiftLeft_toNat hi.usize (by have := maxBytes_lt; rw [hi.usize_toNat]; omega),
        hi.usize_toNat]
    have hc : c.bytes.size = (hi.n + l.toNat) * 8 := by
      simp only [c, bytes_zeros, size_replicate, hk]
    let b := hi.bytes.copySlice 0 c.bytes (l <<< 3).toNat (hi.usize <<< 3).toNat
    have hb : b.size = (hi.n + l.toNat) * 8 := by
      rw [size_copySlice_le _ _ _ _ (by rw [hc, hl8, hh8]; omega)
        (by rw [hh8]; exact hi.n_mul_eight_le), hc]
    let k := clampHi lo l
    have hk8 : (k.1 <<< 3).toNat = k.1.toNat * 8 :=
      shiftLeft_toNat k.1 (by have := maxBytes_lt; have := k.2; omega)
    pure (BigNat.normalize
      { bytes := lo.bytes.copySlice 0 b 0 (k.1 <<< 3).toNat
        size_mod := by
          rw [size_copySlice_le _ _ _ _ (by rw [hb, hk8]; have := k.2; omega)
            (by rw [hk8]; have := k.2; have := lo.n_mul_eight_le; omega), hb]
          omega
        size_le := by
          rw [size_copySlice_le _ _ _ _ (by rw [hb, hk8]; have := k.2; omega)
            (by rw [hk8]; have := k.2; have := lo.n_mul_eight_le; omega), hb]
          omega })
  else Res.oom ()

/-! ## Normalizing shift -/

/-- `c[q + i] := a[i] << s | a[i-1] >> (64 - s)` for `i ≤ la`, as `shlLoop`, but skipping the top
digit `q + la` if it does not fit into `c`. -/
@[expose] public def shlLoopIn (a : BigNat) (la q : USize) (s : UInt64) (i : USize) (hla : la.toNat = a.n)
    (prev : UInt64) (c : BigNat) (hc : q.toNat + la.toNat ≤ c.n) (_hi : i.toNat ≤ la.toNat) : BigNat :=
  if h : i < la then
    have hi' := USize.lt_iff_toNat_lt.mp h
    have hqi : (q + i).toNat = q.toNat + i.toNat := toNat_add_of_lt_size (by
      have := c.n_lt_size; omega)
    let x := a.get i (by omega)
    shlLoopIn a la q s (i+1) hla x (c.set (q + i) (by omega) ((x <<< s) ||| (prev >>> (64 - s))))
      (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else if h' : q.toNat + la.toNat < c.n then
    have hql : (q + la).toNat = q.toNat + la.toNat := toNat_add_of_lt_size (by
      have := c.n_lt_size; omega)
    c.set (q + la) (by omega) (prev >>> (64 - s))
  else c
termination_by la.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/--
`a * 2^sh` in a buffer of `m` digits, meaningful for `a * 2^sh < 2^(64 m)`: unlike `shiftLeft`, this
does not need a spare digit above the result, so it cannot run out of memory when the result fits.
-/
@[inline, expose] public def shiftLeftIn (a : BigNat) (sh m : USize) : Res BigNat :=
  let q := sh >>> 6
  let s := (sh &&& 63).toUInt64
  if h : a.n + q.toNat ≤ m.toNat ∧ m.toNat * 8 ≤ maxBytes then
    let c := zeros m h.2
    have hc : c.n = m.toNat := by simp only [c, n_zeros]
    pure (if s == 0 then copyLoop a a.usize q 0 (BigNat.usize_toNat a) c
        (by rw [hc, BigNat.usize_toNat]; omega) (by simp)
      else shlLoopIn a a.usize q s 0 (BigNat.usize_toNat a) 0 c
        (by rw [hc, BigNat.usize_toNat]; omega) (by simp)).normalize
  else Res.oom ()

/-- The number of significant bits. -/
@[inline, expose] public def bitLen (a : BigNat) : USize :=
  let n := a.usize
  if h : n = 0 then 0
  else
    have hn : 0 < n.toNat := by
      have : n.toNat ≠ 0 := fun h' => h (USize.toNat_inj.mp (by simpa using h'))
      omega
    ((n - 1) <<< 6) + (a.get (n - 1) (by rw [toNat_pred hn, a.usize_toNat] at *; omega)).log2.toUSize + 1

/-! ## Zimmermann's square root -/

/--
Quotient and remainder by the root `t` of a level, which has its top bit set: by long division,
or `divMod` (for divide-and-conquer division) from `dcDigits` digits on if its scratch space fits
into `maxBytes`.
-/
@[inline, expose] public def sqrtDivMod (x t : BigNat) : Res (BigNat × BigNat) :=
  if t.n < dcDigits ∨ maxBytes < (2 * x.n + 8) * 8 then
    if h : 2 ≤ t.n ∧ t.n ≤ x.n ∧ (x.n + 1) * 8 ≤ maxBytes then pure (knuth x t h)
    else divModBasecase x t
  else divMod x t

/--
One step of Zimmermann's square root: for the root `t` and remainder `r` of `N / 2^(128 l)`,
`(s, q, u)` with the quotient `q` and the remainder `u` of `r * 2^(64 l) + (N / 2^(64 l)) % 2^(64 l)`
by `2 t`, and `s = t * 2^(64 l) + q`. The quotient by `2 t` is half the quotient by `t`.
-/
@[inline, expose] public def sqrtStep (N t r : BigNat) (l : USize) :
    Res (BigNat × BigNat × BigNat) := do
  let x ← joinDigits r (slice N l (l <<< 1)) l
  let d ← sqrtDivMod x t
  let q := shiftRight d.1 1
  let u ← if low64 d.1 &&& 1 == 1 then add d.2 t else pure d.2
  let s ← if q.usize ≤ l then joinDigits t q l else do add (← shiftDigits t l) q
  return (s, q, u)

public theorem sqrtRemRec_dec {n : USize} (h : ¬ n ≤ 2) : (n - (n >>> 1)).toNat < n.toNat := by
  have h2 : 2 < n.toNat := by
    have := not_le_toNat h; rw [two_usize_toNat] at this; exact this
  have e1 : (1 : USize).toNat % System.Platform.numBits = 1 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  have hs : (n >>> 1).toNat = n.toNat / 2 := by
    rw [USize.toNat_shiftRight, e1, Nat.shiftRight_eq_div_pow, Nat.pow_one]
  rw [USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by rw [hs]; omega)), hs]
  omega

/--
`(⌊√N⌋, N - ⌊√N⌋²)` for `N < 2^(128 n)` with `2^(128 n) ≤ 4 N`: the root `t` and remainder of the
top `2 (n - l)` digits, for `l = ⌊n / 2⌋`, by recursion, then `sqrtStep`, and the correction of
`s` by one if `q² > u * 2^(64 l) + N % 2^(64 l)`.
-/
@[expose] public def sqrtRemRec (N : BigNat) (n : USize) : Res (BigNat × BigNat) :=
  if n ≤ 1 then
    let p := sqrtRem2 (getOr0 N 1) (getOr0 N 0)
    pure (ofUInt64 p.1, ofWords2 p.2.1 p.2.2)
  else if _h : n ≤ 2 then
    let p := sqrtRem4 (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
    pure (ofWords2 p.2.1 p.1, ofWords3 p.2.2.2.2 p.2.2.2.1 p.2.2.1)
  else match sqrtRemFast N n with
  | some r => pure r
  | none => do
    let l := n >>> 1
    let p ← sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)
    let st ← sqrtStep N p.1 p.2 l
    let U ← joinDigits st.2.2 N l
    let q2 ← mul st.2.1 st.2.1
    if cmp q2 U != .gt then return (st.1, sub U q2)
    else
      let one := ofUInt64 1
      return (sub st.1 one, sub (← add U (sub (← add st.1 st.1) one)) q2)
termination_by n.toNat
decreasing_by exact sqrtRemRec_dec _h

/--
`⌊√N⌋` for `N < 2^(128 n)` with `2^(128 n) ≤ 4 N`, as `sqrtRemRec` without the remainder. The top
level splits off `l = ⌊(n - 1) / 2⌋ < n - l` digits, so that usually `2^(64 l) ≤ u` and the
correction needs no square.
-/
@[expose] public def sqrtTop (N : BigNat) (n : USize) : Res BigNat :=
  if n ≤ 1 then pure (ofUInt64 (sqrtRem2 (getOr0 N 1) (getOr0 N 0)).1)
  else if n ≤ 2 then
    let p := sqrtRem4 (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
    pure (ofWords2 p.2.1 p.1)
  else match sqrtTopFast N n with
  | some r => pure r
  | none => do
    let l := (n - 1) >>> 1
    let p ← sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)
    let st ← sqrtStep N p.1 p.2 l
    if l < st.2.2.usize then return st.1
    let U ← joinDigits st.2.2 N l
    let q2 ← mul st.2.1 st.2.1
    return if cmp q2 U != .gt then st.1 else sub st.1 (ofUInt64 1)

/--
`⌊√a⌋`: by `isqrtWord` and `sqrtWords2` up to two digits, and otherwise by `sqrtTop` on `a * 4^c`
for the `c` that gives it an even number `2 n` of digits with one of the top two bits set, shifted
back by `c` bits.
-/
@[expose] public def sqrtBig (a : BigNat) : Res BigNat :=
  if a.usize ≤ 1 then pure (ofUInt64 (isqrtWord (low64 a)))
  else if a.usize ≤ 2 then pure (ofUInt64 (sqrtWords2 (getOr0 a 1) (getOr0 a 0)))
  else do
    let bits := bitLen a
    let n := (bits + 127) >>> 7
    let c := ((n <<< 7) - bits) >>> 1
    return shiftRight (← sqrtTop (← shiftLeftIn a (c <<< 1) (n <<< 1)) n) c

end Lean.Runtime.Big
