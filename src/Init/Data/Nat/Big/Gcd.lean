/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Kim Morrison
-/
module

prelude
public import Init.Data.Nat.Big.Div

/-!
# Big natural numbers: greatest common divisor

Lehmer's algorithm, and half-gcd above `hgcdThreshold` digits.

Each Lehmer step takes the leading 128 bits of both numbers, computes a matrix of digits `M` of
determinant `1` with `(a, b) = M (x, y)` for smaller `x` and `y`, and applies `M⁻¹` to the full
numbers in one pass. The matrix comes from two runs of the single-precision phase of GMP's
`mpn_hgcd2`: one on the leading digits, one on the leading digits of the numbers it reduces them to.
It reduces both numbers by about 62 bits per pass.

Nothing about the matrix needs a proof: a step checks that its entries are below `2^63`, that its
determinant is `1`, that both results are nonnegative and that they are smaller than the numbers,
and takes a step of Euclid's algorithm otherwise. This way of checking unverified cofactors follows
François G. Dorais' lean4-mpn (https://github.com/fgdorais/lean4-mpn).

Half-gcd (Schönhage, Möller) computes the matrix that halves two numbers of `n` digits from the
matrices of their top halves, recursively, and applies matrices with the generic multiplication,
so that a reduction costs `O(M(n) log n)` rather than `O(n²)`. Its matrices are not checked:
`tests/verif` proves that each has determinant `1` and relates the numbers exactly, whatever
the quotients. A matrix that does not reduce enough only costs time, and an operation that would
not fit into `maxBytes` makes the step fall back to Lehmer's.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Digits -/

/-- `x` without its trailing zero bits, for `x ≠ 0`. -/
@[inline, expose] public def oddPart (x : UInt64) : UInt64 := x >>> (x &&& (0 - x)).log2

public theorem oddPart_le (x : UInt64) : (oddPart x).toNat ≤ x.toNat := by
  rw [oddPart, UInt64.toNat_shiftRight]; exact Nat.shiftRight_le _ _

/--
The greatest common divisor of `a` and `b`, each odd or `0`, by Stein's algorithm: the difference
of two odd numbers is even, and dropping its trailing zero bits keeps the divisors in common with
an odd number.
-/
@[expose] public def gcdOdd (a b : UInt64) : UInt64 :=
  if _h : a = 0 then b
  else if _h' : b = 0 ∨ a = b then a
  else if _h'' : a < b then gcdOdd a (oddPart (b - a))
  else gcdOdd (oddPart (a - b)) b
termination_by a.toNat + b.toNat
decreasing_by
  · have h1 := oddPart_le (b - a)
    have h2 : (b - a).toNat = b.toNat - a.toNat := UInt64.toNat_sub_of_le _ _ (UInt64.le_of_lt _h'')
    have h3 : a.toNat ≠ 0 := fun h => _h (UInt64.toNat_inj.mp (by simpa using h))
    have h4 := UInt64.lt_iff_toNat_lt.mp _h''
    omega
  · have h1 := oddPart_le (a - b)
    have h5 : b ≤ a := UInt64.not_lt.mp _h''
    have h2 : (a - b).toNat = a.toNat - b.toNat := UInt64.toNat_sub_of_le _ _ h5
    have h3 : b.toNat ≠ 0 := fun h => _h' (Or.inl (UInt64.toNat_inj.mp (by simpa using h)))
    have h6 : a.toNat ≠ b.toNat := fun h => _h' (Or.inr (UInt64.toNat_inj.mp h))
    have h4 := UInt64.le_iff_toNat_le.mp h5
    omega

/-- Euclid's algorithm on digits. -/
@[expose] public def gcdDigit (a b : UInt64) : UInt64 :=
  if _h : b = 0 then a else gcdDigit b (a % b)
termination_by b.toNat
decreasing_by
  rw [UInt64.toNat_mod]
  exact Nat.mod_lt _ (Nat.pos_of_ne_zero fun h' => _h (UInt64.toNat_inj.mp h'))

/--
The greatest common divisor of two digits by Stein's binary algorithm (`gcdOdd` on their odd
parts), which is faster than `gcdDigit` on full digits.
-/
@[expose] public def gcdWord (a b : UInt64) : UInt64 :=
  if a = 0 then b else if b = 0 then a else
  let za := (a &&& (0 - a)).log2
  let zb := (b &&& (0 - b)).log2
  gcdOdd (a >>> za) (b >>> zb) <<< (if za < zb then za else zb)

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

/-- The high digit of `(hi * 2^64 + lo) * 2^s`, for `s < 64`. -/
@[inline, expose] public def topWord (hi lo s : UInt64) : UInt64 :=
  (hi <<< s) ||| ((lo >>> 1) >>> (63 - s))

/-- A `2 × 2` matrix of digits. -/
public structure DigitMat where
  u00 : UInt64
  u01 : UInt64
  u10 : UInt64
  u11 : UInt64

/--
The single-precision phase of GMP's `mpn_hgcd2` on `a ≥ b`, with the matrix `M` so far: alternately
subtracts multiples of `b` from `a` and of `a` from `b`, multiplying `M` by the corresponding
elementary matrices, while both stay at least `2^33`. A quotient of `1`, the most common, costs a
comparison rather than a division.
-/
@[expose] public def hgcdHalf (a b u00 u01 u10 u11 fuel : UInt64) : DigitMat :=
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
@[inline, expose] public def hgcdHalf' (a b : UInt64) : DigitMat :=
  if a ≥ b then hgcdHalf a b 1 0 0 1 64
  else
    let m := hgcdHalf b a 1 0 0 1 64
    ⟨m.u11, m.u10, m.u01, m.u00⟩

/-- The high digit of `u x - v y` modulo `2^128`. -/
@[inline, expose] public def combHi (u v xh xl yh yl : UInt64) : UInt64 :=
  u.mulHi xl + u * xh - v.mulHi yl - v * yh - (if u * xl < v * yl then 1 else 0)

/--
A matrix of determinant `1` for the leading 128 bits `ah * 2^64 + al` and `bh * 2^64 + bl` of two
numbers, the larger with its top bit set: `hgcdHalf'` on the leading digits, then on the leading
digits of the numbers the first matrix reduces the leading 128 bits to, and their product.
-/
@[inline, expose] public def hgcd2 (ah al bh bl : UInt64) : DigitMat :=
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

/-- Whether `u00 u11 = u01 u10 + 1`, for entries below `2^63`. -/
@[inline, expose] public def DigitMat.detOne (m : DigitMat) : Bool :=
  let l := m.u01 * m.u10 + 1
  m.u00.mulHi m.u11 == m.u01.mulHi m.u10 + (if l == 0 then 1 else 0) && m.u00 * m.u11 == l

/-! ## Lehmer's step -/

/--
`c[i] := (u x - v y)[i]` and `d[i] := (w y - z x)[i]` for `i < n`, for `u, v, w, z < 2^63`, with a
carry for each in two's complement. Returns whether both carries end at `0`, that is, whether both
differences are nonnegative and fit into `n` digits.
-/
@[expose] public def lehmerLoop (x y : BigNat) (n : USize) (u v w z : UInt64) (i : USize)
    (k1 k2 : UInt64) (c d : BigNat) (hc : n.toNat ≤ c.n) (hd : n.toNat ≤ d.n)
    (_hi : i.toNat ≤ n.toNat) : BigNat × BigNat × Bool :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    let xi := getOr0 x i
    let yi := getOr0 y i
    -- `u xi - v yi + k1` as `sh * 2^64 + sl`
    let dl := u * xi - v * yi
    let dh := u.mulHi xi - v.mulHi yi - (if u * xi < v * yi then 1 else 0)
    let sl := dl + k1
    let sh := dh + (if k1 >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) + (if sl < dl then 1 else 0)
    -- `w yi - z xi + k2` as `fh * 2^64 + fl`
    let el := w * yi - z * xi
    let eh := w.mulHi yi - z.mulHi xi - (if w * yi < z * xi then 1 else 0)
    let fl := el + k2
    let fh := eh + (if k2 >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) + (if fl < el then 1 else 0)
    lehmerLoop x y n u v w z (i + 1) sh fh (c.set i (by omega) sl) (d.set i (by omega) fl)
      (by simp; omega) (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else (c, d, k1 == 0 && k2 == 0)
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- The larger digit count of `a` and `b`. -/
@[inline, expose] public def maxUsize (a b : BigNat) : USize :=
  if a.usize < b.usize then b.usize else a.usize

public theorem maxUsize_toNat (a b : BigNat) : (maxUsize a b).toNat = max a.n b.n := by
  have ha := a.usize_toNat
  have hb := b.usize_toNat
  unfold maxUsize
  rw [Nat.max_def]
  split
  · next h => have := USize.lt_iff_toNat_lt.mp h; split <;> omega
  · next h => have := not_lt_toNat h; split <;> omega

public theorem maxUsize_le (a b : BigNat) : (maxUsize a b).toNat * 8 ≤ maxBytes := by
  rw [maxUsize_toNat]; have := a.n_le; have := b.n_le; omega

/--
The matrix `S = hgcd2 ah al bh bl` of a window of `a` and `b`, and `S⁻¹ (a, b)`, if `S` passes the
checks of a Lehmer step: entries below `2^63`, determinant `1`, and nonnegative results.
-/
@[inline, expose] public def lehmerWin (a b : BigNat) (ah al bh bl : UInt64) :
    Option (DigitMat × BigNat × BigNat) :=
  let m := hgcd2 ah al bh bl
  if (m.u01 != 0 || m.u10 != 0) && (m.u00 ||| m.u01 ||| m.u10 ||| m.u11) >>> 63 == 0 &&
      m.detOne then
    let n := maxUsize a b
    match lehmerLoop a b n m.u11 m.u01 m.u00 m.u10 0 0 0 (zeros n (maxUsize_le a b))
        (zeros n (maxUsize_le a b)) (by simp) (by simp) (by simp) with
    | (c, d, ok) => if ok then some (m, c.normalize, d.normalize) else none
  else none

/-- `lehmerWin` on the leading 128 bits of `a` and `b`, of at most `n` digits. -/
@[inline, expose] public def lehmerTop (a b : BigNat) (n : USize) :
    Option (DigitMat × BigNat × BigNat) :=
  let t := n - 1
  let s := clz64 (getOr0 a t ||| getOr0 b t)
  lehmerWin a b (topWord (getOr0 a t) (getOr0 a (t - 1)) s)
    (topWord (getOr0 a (t - 1)) (getOr0 a (t - 2)) s) (topWord (getOr0 b t) (getOr0 b (t - 1)) s)
    (topWord (getOr0 b (t - 1)) (getOr0 b (t - 2)) s)

/--
One step of Lehmer's algorithm on `a` and `b` with at least two digits: the numbers `M⁻¹ (a, b)`
for the matrix `hgcd2` of their leading 128 bits, if they pass the checks.
-/
@[expose] public def lehmerStep (a b : BigNat) : Option (BigNat × BigNat) :=
  match lehmerTop a b (maxUsize a b) with
  | some (_, x, y) =>
    if cmp x a != .gt && cmp y b != .gt && (cmp x a == .lt || cmp y b == .lt) then some (x, y)
    else none
  | none => none

/-! ## Half-gcd -/

/--
A `2 × 2` matrix of `BigNat`s. Half-gcd reduces `(a, b)` to `(x, y)` with `(a, b) = M (x, y)`,
that is `a = u00 x + u01 y` and `b = u10 x + u11 y`, for a matrix `M` of determinant `1`.
-/
public structure BigMat where
  u00 : BigNat
  u01 : BigNat
  u10 : BigNat
  u11 : BigNat

/-- The identity matrix, as a function so that it is not a module-level constant. -/
@[inline, expose] public def BigMat.one (_ : Unit) : BigMat :=
  ⟨ofUInt64 1, empty, empty, ofUInt64 1⟩

/-- `a * b`, or `none` if the product might not fit into `maxBytes`. -/
@[inline, expose] public def mulO (a b : BigNat) : Option BigNat :=
  if (a.n + b.n + 1) * 8 ≤ maxBytes then some (mul a b).get else none

/-- `a + b`, or `none` if the sum might not fit into `maxBytes`. -/
@[inline, expose] public def addO (a b : BigNat) : Option BigNat :=
  if (max a.n b.n + 1) * 8 ≤ maxBytes then some (add a b).get else none

/-- `a + q * b`. -/
@[inline, expose] public def addMulO (a q b : BigNat) : Option BigNat := do addO a (← mulO q b)

/-- `a * 2^(64 k)`, or `none` if it might not fit into `maxBytes`. -/
@[inline, expose] public def shiftO (a : BigNat) (k : USize) : Option BigNat :=
  if (a.n + k.toNat) * 8 ≤ maxBytes then some (shiftDigits a k).get else none

/-- Quotient and remainder, or `none` if they might not fit into `maxBytes`. -/
@[inline, expose] public def divModO (a b : BigNat) : Option (BigNat × BigNat) :=
  if (2 * a.n + 8) * 8 ≤ maxBytes then some (divMod a b).get else none

/-- `c[i] := (u x + v y + k)[i]` for `i < n`, with the carry `k`. -/
@[expose] public def mulAdd2Loop (x y : BigNat) (n : USize) (u v : UInt64) (i : USize) (k : UInt64)
    (c : BigNat) (hc : n.toNat ≤ c.n) (_hi : i.toNat ≤ n.toNat) : BigNat :=
  if h : i < n then
    have hi' := USize.lt_iff_toNat_lt.mp h
    let xi := getOr0 x i
    let yi := getOr0 y i
    let pl := u * xi
    let l1 := pl + v * yi
    let h1 := u.mulHi xi + v.mulHi yi + (if l1 < pl then 1 else 0)
    let l2 := l1 + k
    mulAdd2Loop x y n u v (i + 1) (h1 + (if l2 < l1 then 1 else 0)) (c.set i (by omega) l2)
      (by simp; omega) (by rw [toNat_succ_of_lt h]; omega)
  else c
termination_by n.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

/-- `u x + v y` for `u, v < 2^63`. -/
@[expose] public def mulAdd2 (x y : BigNat) (u v : UInt64) : Option BigNat :=
  let m := maxUsize x y + 1
  if h : m.toNat * 8 ≤ maxBytes then
    some (mulAdd2Loop x y m u v 0 0 (zeros m h) (by simp) (by simp)).normalize
  else none

/-- `M S` for a matrix `S` of digits below `2^63`. -/
@[expose] public def BigMat.mulDigit (M : BigMat) (S : DigitMat) : Option BigMat := do
  return ⟨← mulAdd2 M.u00 M.u01 S.u00 S.u10, ← mulAdd2 M.u00 M.u01 S.u01 S.u11,
    ← mulAdd2 M.u10 M.u11 S.u00 S.u10, ← mulAdd2 M.u10 M.u11 S.u01 S.u11⟩

/-- `M N`. -/
@[expose] public def BigMat.mul (M N : BigMat) : Option BigMat := do
  return ⟨← addO (← mulO M.u00 N.u00) (← mulO M.u01 N.u10),
    ← addO (← mulO M.u00 N.u01) (← mulO M.u01 N.u11),
    ← addO (← mulO M.u10 N.u00) (← mulO M.u11 N.u10),
    ← addO (← mulO M.u10 N.u01) (← mulO M.u11 N.u11)⟩

/--
A Lehmer step of half-gcd that keeps both numbers above `2^(64 s)`: on the leading 128 bits, or, if
the larger number has `s + 1` digits, on its top two digits, so that the matrix does not reduce
the numbers past digit `s`.
-/
@[expose] public def hgcdLehmer (s : USize) (a b : BigNat) : Option (DigitMat × BigNat × BigNat) :=
  if b.usize + 1 < a.usize || a.usize + 1 < b.usize then none else
  let n := maxUsize a b
  let t := n - 1
  let w :=
    if n == s + 1 then lehmerWin a b (getOr0 a t) (getOr0 a (t - 1)) (getOr0 b t) (getOr0 b (t - 1))
    else lehmerTop a b n
  match w with
  | some (S, x, y) => if s < x.usize && s < y.usize then some (S, x, y) else none
  | none => none

/--
A step of Euclid's algorithm on `(a, b)` with the matrix `M` so far, unless the remainder would have
at most `s` digits: `(true, M', a', b')` with `M (a, b) = M' (a', b')`, or `(false, M, a, b)`.
-/
@[expose] public def euclidStep (s : USize) (a b : BigNat) (M : BigMat) :
    Option (Bool × BigMat × BigNat × BigNat) :=
  if cmp a b == .lt then do
    let (q, r) ← divModO b a
    if r.usize ≤ s then return (false, M, a, b)
    return (true, ⟨← addMulO M.u00 q M.u01, M.u01, ← addMulO M.u10 q M.u11, M.u11⟩, a, r)
  else do
    let (q, r) ← divModO a b
    if r.usize ≤ s then return (false, M, a, b)
    return (true, ⟨M.u00, ← addMulO M.u01 q M.u00, M.u10, ← addMulO M.u11 q M.u10⟩, r, b)

/--
The base case of half-gcd: Lehmer and Euclid steps while both numbers have more than `s` digits,
at most `fuel` of them.
-/
@[expose] public def hgcdBase (s : USize) : Nat → BigNat → BigNat → BigMat →
    Option (BigMat × BigNat × BigNat)
  | 0, a, b, M => some (M, a, b)
  | fuel + 1, a, b, M =>
    if a.usize ≤ s || b.usize ≤ s then some (M, a, b) else
    match hgcdLehmer s a b with
    | some (S, x, y) => do hgcdBase s fuel x y (← M.mulDigit S)
    | none => do
      let (ok, M', a', b') ← euclidStep s a b M
      if ok then hgcdBase s fuel a' b' M' else some (M, a, b)

/--
`M⁻¹ (a, b)` from `(α, β) = M⁻¹ (⌊a / 2^(64 p)⌋, ⌊b / 2^(64 p)⌋)`, by products with the low `p`
digits only; `none` if a result would be negative.
-/
@[expose] public def applySplit (M : BigMat) (α β a b : BigNat) (p : USize) :
    Option (BigNat × BigNat) := do
  let al := slice a 0 p
  let bl := slice b 0 p
  let X ← addO (← shiftO α p) (← mulO M.u11 al)
  let X' ← mulO M.u01 bl
  let Y ← addO (← shiftO β p) (← mulO M.u00 bl)
  let Y' ← mulO M.u10 al
  if cmp X X' == .lt || cmp Y Y' == .lt then none else some (sub X X', sub Y Y')

/-- The size up to which half-gcd takes Lehmer steps. -/
@[inline, expose] public def hgcdBaseSize : USize := 128

/--
Half-gcd: a matrix `M` of determinant `1` and `(x, y) = M⁻¹ (a, b)` with both of more than `s`
digits for `s = ⌊n / 2⌋ + 1`, where `n` is the larger digit count. Above `hgcdBaseSize` digits,
by half-gcd of the top half, extended to the full numbers by `applySplit`, a step of Euclid's
algorithm, and half-gcd of the top digits of what is left. The recursion depth is bounded by `fuel`.
-/
@[expose] public def hgcd : Nat → BigNat → BigNat → Option (BigMat × BigNat × BigNat)
  | 0, a, b => some (BigMat.one (), a, b)
  | fuel + 1, a, b =>
    let n := maxUsize a b
    let s := (n >>> 1) + 1
    if a.usize ≤ s || b.usize ≤ s then some (BigMat.one (), a, b)
    else if n ≤ hgcdBaseSize then hgcdBase s (64 * n.toNat) a b (BigMat.one ())
    else do
      let (M₁, α, β) ← hgcd fuel (slice a s n) (slice b s n)
      let (a₁, b₁) ← applySplit M₁ α β a b s
      if a₁.usize ≤ s || b₁.usize ≤ s then return (M₁, a₁, b₁)
      let (ok, M₂, a₂, b₂) ← euclidStep s a₁ b₁ M₁
      if !ok then return (M₂, a₂, b₂)
      let m := maxUsize a₂ b₂
      let p := 2 * s - m
      let (M₃, γ, δ) ← hgcd fuel (slice a₂ p m) (slice b₂ p m)
      let (a₃, b₃) ← applySplit M₃ γ δ a₂ b₂ p
      return (← M₂.mul M₃, a₃, b₃)

/--
One reduction of `a` and `b` by half-gcd of their top third, as GMP's `mpn_gcd`: the matrix of the
top digits brings them down by about a sixth of their digits.
-/
@[expose] public def hgcdStep (a b : BigNat) : Option (BigNat × BigNat) := do
  let n := maxUsize a b
  let p := n - n / 3
  let (M, α, β) ← hgcd 64 (slice a p n) (slice b p n)
  let (x, y) ← applySplit M α β a b p
  if cmp x a != .gt && cmp y b != .gt && (cmp x a == .lt || cmp y b == .lt) then some (x, y)
  else none

/-! ## The algorithm -/

/--
The digit count from which `gcd` reduces by half-gcd rather than by Lehmer's steps: about the
break-even point with Toom multiplication, measured on random inputs and inputs with a common
factor.
-/
@[inline, expose] public def hgcdThreshold : USize := 600

/--
A reduction of `a` and `b` with at least two digits whose digit counts differ by at most one: a
step of half-gcd from `hgcdThreshold` digits on, and Lehmer's step below it or if that fails.
-/
@[expose] public def reduceStep (a b : BigNat) : Option (BigNat × BigNat) :=
  if b.usize + 1 < a.usize || a.usize + 1 < b.usize then none
  else if hgcdThreshold ≤ maxUsize a b then
    match hgcdStep a b with
    | some p => some p
    | none => lehmerStep a b
  else lehmerStep a b

/--
A step of the greatest common divisor of `a` and `b ≠ 0`: the greatest common divisor itself and `0`
if either has at most one digit, `reduceStep` if it succeeds, and a step of Euclid's algorithm
otherwise.
-/
@[expose] public def gcdStep (a b : BigNat) : Res (BigNat × BigNat) :=
  if a.usize ≤ 1 then
    let a0 := low64 a
    if b.usize ≤ 1 then pure (ofUInt64 (gcdDigit a0 (low64 b)), empty)
    else if a0 == 0 then pure (b, empty)
    else pure (ofUInt64 (gcdDigit a0 (divModSmall b a0).2), empty)
  else if b.usize ≤ 1 then
    let b0 := low64 b
    pure (ofUInt64 (gcdDigit b0 (divModSmall a b0).2), empty)
  else
    match reduceStep a b with
    | some p => pure p
    | none =>
      -- the check that the remainder is below the divisor is for the termination of `gcdLoop`
      if cmp a b == .lt then do
        let r := (← divMod b a).2
        if cmp r a == .lt then return (a, r) else return (← Res.oom (), empty)
      else do
        let r := (← divMod a b).2
        if cmp r b == .lt then return (b, r) else return (← Res.oom (), empty)

/-! ### Termination

`gcdLoop` checks with `cmp` that each step decreases `(b, a)` lexicographically. `cmpKey` orders
`BigNat`s as `cmp` does, normalized or not, so that the check proves termination.
-/

/-- The digits of `a` below `i` as a number. -/
public noncomputable def cmpLow (a : BigNat) (i : USize) (h : i.toNat ≤ a.n) : Nat :=
  if h0 : 0 < i.toNat then
    (a.get (i - 1) (by rw [toNat_pred h0]; omega)).toNat * 2 ^ (64 * (i.toNat - 1)) +
      cmpLow a (i - 1) (by rw [toNat_pred h0]; omega)
  else 0
termination_by i.toNat
decreasing_by rw [toNat_pred h0]; omega

public theorem cmpLow_lt (a : BigNat) (i : USize) (h : i.toNat ≤ a.n) :
    cmpLow a i h < 2 ^ (64 * i.toNat) := by
  fun_induction cmpLow a i h with
  | case1 i h h0 ih =>
    have hd := (a.get (i - 1) (by rw [toNat_pred h0]; omega)).toNat_lt
    generalize (a.get (i - 1) (by rw [toNat_pred h0]; omega)).toNat = d at *
    rw [toNat_pred h0] at ih
    have e : 2 ^ (64 * i.toNat) = 2 ^ 64 * 2 ^ (64 * (i.toNat - 1)) := by
      rw [← Nat.pow_add]; congr 1; omega
    have : (d + 1) * 2 ^ (64 * (i.toNat - 1)) ≤ 2 ^ 64 * 2 ^ (64 * (i.toNat - 1)) :=
      Nat.mul_le_mul_right _ hd
    rw [Nat.succ_mul] at this
    omega
  | case2 i h h0 => exact Nat.two_pow_pos _

public theorem cmpLow_congr (a : BigNat) {i j : USize} (e : i = j) (hi hj) :
    cmpLow a i hi = cmpLow a j hj := by
  subst e; rfl

public theorem cmpLoop_cmpLow (a b : BigNat) (i : USize) (ha hb) :
    (cmpLoop a b i ha hb = .lt → cmpLow a i ha < cmpLow b i hb) ∧
      (cmpLoop a b i ha hb = .eq → cmpLow a i ha = cmpLow b i hb) := by
  fun_induction cmpLoop a b i ha hb with
  | case1 i ha hb h x y hxy hl =>
    rw [cmpLow, cmpLow]
    simp only [h, ↓reduceDIte]
    have hla := cmpLow_lt a (i - 1) (by rw [toNat_pred h]; omega)
    have := cmpLow_lt b (i - 1) (by rw [toNat_pred h]; omega)
    have hP : 2 ^ (64 * (i - 1).toNat) = 2 ^ (64 * (i.toNat - 1)) := by rw [toNat_pred h]
    rw [hP] at hla this
    generalize cmpLow a (i - 1) _ = la at *
    generalize cmpLow b (i - 1) _ = lb at *
    have hl : (a.get (i - 1) (by rw [toNat_pred h]; omega)).toNat <
        (b.get (i - 1) (by rw [toNat_pred h]; omega)).toNat := UInt64.lt_iff_toNat_lt.mp hl
    have := Nat.mul_le_mul_right (2 ^ (64 * (i.toNat - 1))) hl
    rw [Nat.succ_mul] at this
    exact ⟨fun _ => by omega, nofun⟩
  | case2 => exact ⟨nofun, nofun⟩
  | case3 i ha hb h x y hxy ih =>
    rw [cmpLow, cmpLow]
    simp only [h, ↓reduceDIte]
    have e : x = y := by simpa using hxy
    have e' : (a.get (i - 1) (by rw [toNat_pred h]; omega)).toNat =
        (b.get (i - 1) (by rw [toNat_pred h]; omega)).toNat := congrArg UInt64.toNat e
    rw [e']
    exact ⟨fun hc => by have := ih.1 hc; omega, fun hc => by rw [ih.2 hc]⟩
  | case4 i ha hb h =>
    rw [cmpLow, cmpLow]
    simp only [h, ↓reduceDIte]
    exact ⟨nofun, fun _ => by simp⟩

/-- A key that `cmp` compares: the digit count first, then the digits from the top. -/
public noncomputable def cmpKey (a : BigNat) : Nat := 2 ^ (64 * a.n) + cmpLow a a.usize a.usize_le

public theorem cmpKey_of_cmp (a b : BigNat) :
    (cmp a b = .lt → cmpKey a < cmpKey b) ∧ (cmp a b = .eq → cmpKey a = cmpKey b) := by
  unfold cmp cmpKey
  dsimp only
  split
  · next h =>
    have hn : a.n = b.n := by
      have := congrArg USize.toNat h; rwa [usize_toNat, usize_toNat] at this
    have hc := cmpLoop_cmpLow a b a.usize a.usize_le (by rw [h]; exact b.usize_le)
    rw [cmpLow_congr b h (by rw [h]; exact b.usize_le) b.usize_le] at hc
    rw [hn]
    exact ⟨fun e => by have := hc.1 e; omega, fun e => by have := hc.2 e; omega⟩
  · next h =>
    have hne : a.n ≠ b.n := fun e => h (USize.toNat_inj.mp (by rw [usize_toNat, usize_toNat, e]))
    split
    · next hlt =>
      have hab : a.n < b.n := by
        have := USize.lt_iff_toNat_lt.mp hlt; rwa [usize_toNat, usize_toNat] at this
      have h1 := cmpLow_lt a a.usize a.usize_le
      rw [usize_toNat] at h1
      have h2 : 2 ^ (64 * a.n) * 2 ≤ 2 ^ (64 * b.n) := by
        rw [← Nat.pow_succ]; exact Nat.pow_le_pow_right (by decide) (by omega)
      exact ⟨fun _ => by omega, nofun⟩
    · exact ⟨nofun, nofun⟩

public theorem n_empty : empty.n = 0 := by simp [BigNat.n, empty, size_replicate]

public theorem cmpKey_empty_lt (b : BigNat) (hb : b.usize ≠ 0) : cmpKey empty < cmpKey b := by
  have h1 := cmpLow_lt empty empty.usize empty.usize_le
  rw [usize_toNat, n_empty] at h1
  have hb1 : 1 ≤ b.n := by
    have : b.usize.toNat ≠ 0 := fun h => hb (USize.toNat_inj.mp (by rw [h]; rfl))
    rw [usize_toNat] at this; omega
  have : 2 ^ 64 ≤ 2 ^ (64 * b.n) := Nat.pow_le_pow_right (by decide) (by omega)
  unfold cmpKey
  rw [n_empty]
  omega

/-- `(x, y)` is below `(a, b)` in the order of `gcdLoop`: `(b, a)` lexicographically by `cmpKey`. -/
public def GcdBelow (x y a b : BigNat) : Prop :=
  cmpKey y < cmpKey b ∨ (cmpKey y = cmpKey b ∧ cmpKey x < cmpKey a)

/-- The check of `lehmerStep` and `hgcdStep`. -/
public theorem gcdBelow_of_check (x y a b : BigNat)
    (h : (cmp x a != .gt && cmp y b != .gt && (cmp x a == .lt || cmp y b == .lt)) = true) :
    GcdBelow x y a b := by
  have hx := cmpKey_of_cmp x a
  have hy := cmpKey_of_cmp y b
  unfold GcdBelow
  revert h hx hy
  cases cmp x a <;> cases cmp y b <;> simp_all <;> omega

public theorem lehmerStep_below (a b x y : BigNat) (h : lehmerStep a b = some (x, y)) :
    GcdBelow x y a b := by
  unfold lehmerStep at h
  split at h
  · split at h
    · next hc =>
      simp only [Option.some.injEq, Prod.mk.injEq] at h
      obtain ⟨rfl, rfl⟩ := h
      exact gcdBelow_of_check _ _ a b hc
    · exact absurd h (by simp)
  · exact absurd h (by simp)

public theorem hgcdStep_below (a b x y : BigNat) (h : hgcdStep a b = some (x, y)) :
    GcdBelow x y a b := by
  unfold hgcdStep at h
  simp only [bind, Option.bind] at h
  split at h
  · exact absurd h (by simp)
  · dsimp only at h
    split at h
    · exact absurd h (by simp)
    · dsimp only at h
      split at h
      · next hc =>
        simp only [Option.some.injEq, Prod.mk.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        exact gcdBelow_of_check _ _ a b hc
      · exact absurd h (by simp)

public theorem reduceStep_below (a b x y : BigNat) (h : reduceStep a b = some (x, y)) :
    GcdBelow x y a b := by
  unfold reduceStep at h
  split at h
  · exact absurd h (by simp)
  split at h
  · split at h
    · rename_i q hq
      rw [Option.some.inj h] at hq
      exact hgcdStep_below a b x y hq
    · exact lehmerStep_below a b x y h
  · exact lehmerStep_below a b x y h

/-- Each step of `gcdLoop` decreases `(b, a)`. -/
public theorem gcdStep_below (a b : BigNat) (hb : b.usize ≠ 0) :
    GcdBelow (gcdStep a b).get.1 (gcdStep a b).get.2 a b := by
  have he := cmpKey_empty_lt b hb
  unfold gcdStep
  dsimp only
  split
  · split
    · exact Or.inl he
    · split
      · exact Or.inl he
      · exact Or.inl he
  · split
    · exact Or.inl he
    · split
      · next p hp =>
        obtain ⟨x, y⟩ := p
        exact reduceStep_below a b x y hp
      · split
        · next hab =>
          have hab := (cmpKey_of_cmp a b).1 (by simpa using hab)
          simp only [Res.bind_get]
          split
          · next hr => exact Or.inl (Nat.lt_trans ((cmpKey_of_cmp _ _).1 (by simpa using hr)) hab)
          · exact Or.inl he
        · simp only [Res.bind_get]
          split
          · next hr => exact Or.inl ((cmpKey_of_cmp _ _).1 (by simpa using hr))
          · exact Or.inl he

/-- The greatest common divisor, by `gcdStep` until `b` is `0`. -/
@[expose] public def gcdLoop (a b : BigNat) : Res BigNat :=
  if _hb : b.usize = 0 then pure a
  else do
    let r ← (gcdStep a b).attach
    gcdLoop r.1.1 r.1.2
termination_by (cmpKey b, cmpKey a)
decreasing_by
  rw [r.2]
  rcases gcdStep_below a b ‹_› with h | ⟨e, h⟩
  · exact Prod.Lex.left _ _ h
  · rw [e]; exact Prod.Lex.right _ h

/-! ## Two digits -/

/-- `(hi * 2^64 + lo) % d` for `d ≠ 0`. -/
@[inline, expose] public def rem21 (hi lo d : UInt64) : UInt64 :=
  lo - UInt64.divWide (hi % d) lo d * d

/-- Whether `ah * 2^64 + al < bh * 2^64 + bl`. -/
@[inline, expose] public def lt21 (ah al bh bl : UInt64) : Bool := ah < bh || (ah == bh && al < bl)

/-- A lower bound `q ≥ 1` of the quotient of `ah * 2^64 + al ≥ bh * 2^64 + bl` with `bh ≠ 0`. -/
@[inline, expose] public def quot21 (ah bh : UInt64) : UInt64 :=
  let q := ah / (bh + 1)
  if q == 0 then 1 else q

/--
The greatest common divisor of `ah * 2^64 + al` and `bh * 2^64 + bl` by Euclid's algorithm on two
digits, with the lower bound `quot21` of each quotient, until `b` has one digit. It is `0` if `b` is
`0` while `a` has two digits or after `fuel` steps, and otherwise the greatest common divisor.
-/
@[expose] public def gcd21 : Nat → UInt64 → UInt64 → UInt64 → UInt64 → UInt64
  | 0, _, _, _, _ => 0
  | fuel + 1, ah, al, bh, bl =>
    if bh == 0 then
      if bl == 0 then (if ah == 0 then al else 0)
      else gcdDigit bl (rem21 ah al bl)
    else if lt21 ah al bh bl then gcd21 fuel bh bl ah al
    else
      let q := quot21 ah bh
      let pl := q * bl
      let ph := q * bh + UInt64.mulHi q bl
      gcd21 fuel bh bl (ah - ph - (if al < pl then 1 else 0)) (al - pl)

/--
The greatest common divisor: by `gcd21` if both operands have at most two digits and its result is
not `0`, and otherwise by `gcdLoop`.
-/
@[expose] public def gcd (a b : BigNat) : Res BigNat :=
  if a.usize ≤ 2 && b.usize ≤ 2 then
    let g := gcd21 400 (getOr0 a 1) (getOr0 a 0) (getOr0 b 1) (getOr0 b 0)
    if g != 0 then pure (ofUInt64 g) else gcdLoop a b
  else gcdLoop a b

end Lean.Runtime.Big
