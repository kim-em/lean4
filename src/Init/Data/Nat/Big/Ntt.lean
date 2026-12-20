/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Kim Morrison
-/
module

prelude
public import Init.Data.Nat.Big.Basic

/-!
# Big natural numbers: multiplication by number-theoretic transforms

Products of large `BigNat`s by cyclic convolution modulo three or four primes `p < 2^62` with
`2^32 ∣ p - 1`, recombined by the Chinese remainder theorem.

The operands are cut into `cnt` coefficients of `bits` bits. Modulo each prime, both coefficient
sequences are transformed by a radix-4 Cooley–Tukey transform of length `L = 2^k`, multiplied
pointwise, and transformed back. The transform is the reduction tree of `x^L - 1`: a block of
length `2m` that holds a polynomial modulo `x^(2m) - ζ^2` is split into its residues modulo
`x^m - ζ` and `x^m + ζ`, by the butterfly `(u, v) ↦ (u + ζ v, u - ζ v)`. The twiddle `ζ` of block
`j` at every level is entry `j` of one table `T`, with `T[0] = 1` and `T[j]^2 = (-1)^j T[j/2]`.
The inverse butterfly `(u, v) ↦ (u + v, (u - v) ζ⁻¹)` undoes a butterfly up to a factor `2`,
and the pointwise products absorb the factor `L` and the Montgomery factors.

Residues are kept lazily reduced: below `4p` in the forward transform and below `2p` in the
inverse transform, with Montgomery multiplication (`mont`) by constants below `p`.

For lengths between powers of two there is a truncated transform of length `3 Q` with `Q = 2^(k-2)`:
the residues modulo `x^Q - 1`, `x^Q + 1` and `x^Q - i`, for `i = T[1]` a square root of `-1`, are
computed from the three blocks of the operands (`split3Loop`) and transformed as the first three
quarters of a transform of length `4 Q`; the inverse stops at blocks of length `Q`, and
`crt3Loop` recovers the product from its three residues. The modulus `(x^Q - 1) (x^Q + 1) (x^Q - i)`
is not cyclic, so the product must have fewer than `3 Q` coefficients.

The coefficient size is chosen so that the coefficients of the product are below the product of
the primes, and the length, `2^k` or `3 2^(k-2)`, and the number of primes so that the work
`r L (k + 4)` is least.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Arithmetic modulo a prime -/

/--
The Montgomery product `a b 2^-64` modulo `p`, in `(0, 2p)`, for `a b < 2^64 p`, where
`p pinv = 1` modulo `2^64`.
-/
@[inline, expose] public def mont (p pinv a b : UInt64) : UInt64 :=
  a.mulHi b - ((a * b) * pinv).mulHi p + p

/-- The Montgomery reduction `(hi 2^64 + lo) 2^-64` modulo `p`, in `(0, 2p)`, for `hi < p`. -/
@[inline, expose] public def redc (p pinv hi lo : UInt64) : UInt64 :=
  hi - (lo * pinv).mulHi p + p

/-- `x - q` if `q ≤ x`, else `x`. -/
@[inline, expose] public def red (q x : UInt64) : UInt64 := if q ≤ x then x - q else x

/-- `x ^ (2^e)` for Montgomery forms, reduced. -/
@[expose] public def sqrN (p pinv x : UInt64) : Nat → UInt64
  | 0 => x
  | e + 1 => sqrN p pinv (red p (mont p pinv x x)) e

/-! ## The primes

Prime `i < 4` is `p_i = c_i 2^32 + 1 < 2^62`, with `pinv_i = p_i⁻¹` modulo `2^64`,
`r2_i = 2^128` modulo `p_i`, and Montgomery forms `w_i`, `wi_i` of a root of unity of order
`2^32` and of its inverse.
-/

/-- The number of primes available. -/
@[inline, expose] public def nttPrimes : Nat := 4

@[inline, expose] public def nttSel (i : Nat) (a b c d : UInt64) : UInt64 :=
  match i with
  | 0 => a
  | 1 => b
  | 2 => c
  | _ => d

@[inline, expose] public def nttP (i : Nat) : UInt64 :=
  nttSel i 4611685941117976577 4611685692009873409 4611685606110527489 4611685318347718657

@[inline, expose] public def nttPinv (i : Nat) : UInt64 :=
  nttSel i 13835058132591575041 13835058381699678209 13835058467599024129 13835058755361832961

@[inline, expose] public def nttR2 (i : Nat) : UInt64 :=
  nttSel i 1600614052114192 120654358717815824 243181185737883664 1190404268312890832

@[inline, expose] public def nttW (i : Nat) : UInt64 :=
  nttSel i 2792303819690741421 2628389886092687593 1135714406626236147 622496634104913356

@[inline, expose] public def nttWi (i : Nat) : UInt64 :=
  nttSel i 1577290060753370366 1885212413829795336 4124570470714909244 3514557282475776642

/--
The Montgomery form, modulo `p_i`, of `p_0 ⋯ p_(j-1)`, for `j < i`: the Garner weights.
-/
@[inline, expose] public def nttGarnerM (i j : Nat) : UInt64 :=
  match i, j with
  | 1, _ => 1305670057980
  | 2, 0 => 1649267441660
  | 2, _ => 49397518382803968
  | _, 0 => 2800318676988
  | _, 1 => 264739636641413840
  | _, _ => 1302448226945898488

/-- The Montgomery form, modulo `p_i`, of `(p_0 ⋯ p_(i-1))⁻¹`, for `0 < i`. -/
@[inline, expose] public def nttGarnerQ (i : Nat) : UInt64 :=
  nttSel i 0 1908283734698826364 1155877610249497595 1367717814470554323

/-! ## Twiddle tables -/

public theorem sixteen_le_maxBytes : 16 ≤ maxBytes := by
  rw [maxBytes_eq]; rcases System.Platform.numBits_eq with h | h <;> simp [h]

public theorem BigNat.n_lt_size' (c : BigNat) : c.n * 16 + 16 < USize.size := by
  have := c.n_le; have := maxBytes_lt; have := sixteen_le_maxBytes; omega

/-- Sums of indices into a `BigNat` do not wrap. -/
public theorem BigNat.toNat_add_le (a : BigNat) {x y : USize} (h : x.toNat + y.toNat ≤ a.n * 8 + 16) :
    (x + y).toNat = x.toNat + y.toNat :=
  toNat_add_of_lt_size (by have := a.n_lt_size'; omega)

public theorem usize_four_toNat : (4 : USize).toNat = 4 :=
  USize.toNat_ofNat_of_lt' (n := 4) (Nat.lt_of_lt_of_le (by decide) USize.le_size)

public theorem BigNat.toNat_of_le_usize (a : BigNat) {x : USize} (h : x ≤ a.usize) : x.toNat ≤ a.n := by
  have := USize.le_iff_toNat_le.mp h; rwa [usize_toNat] at this

public theorem BigNat.toNat_of_lt_usize (a : BigNat) {x : USize} (h : x < a.usize) : x.toNat < a.n := by
  have := USize.lt_iff_toNat_lt.mp h; rwa [usize_toNat] at this

public theorem usize_shr_toNat (m : USize) (s : Nat) (hs : s < 32) :
    (m >>> USize.ofNat s).toNat = m.toNat / 2 ^ s := by
  have : (USize.ofNat s).toNat % System.Platform.numBits = s := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h] <;> omega
  rw [USize.toNat_shiftRight, this, Nat.shiftRight_eq_div_pow]

/-- `t[s + j] := t[j] c` for `j < s`. -/
@[expose] public def twFill (p pinv c : UInt64) (t : BigNat) (s : USize) (hs : s.toNat + s.toNat ≤ t.n)
    (j : USize) : BigNat :=
  if h : j < s then
    have hj := USize.lt_iff_toNat_lt.mp h
    have e : (s + j).toNat = s.toNat + j.toNat :=
      toNat_add_of_lt_size (by have := t.n_lt_size'; omega)
    twFill p pinv c (t.set (s + j) (by omega) (red p (mont p pinv (t.get j (by omega)) c))) s
      (by simp only [n_set]; omega) (j + 1)
  else t
termination_by s.toNat - j.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_twFill (p pinv c t s hs j) : (twFill p pinv c t s hs j).n = t.n := by
  fun_induction twFill p pinv c t s hs j <;> simp_all

/--
Fills `t[s, 2s)` from `t[0, s)` for `s = 2^l, 2^(l+1), …` while `2s ≤ t.n`, with the factor
`w^(2^(e - l))` at `s = 2^l`.
-/
@[expose] public def twLoop (p pinv w : UInt64) (e : Nat) (t : BigNat) (s : USize) (hs : 0 < s.toNat)
    (l : Nat) : BigNat :=
  if h : s.toNat + s.toNat ≤ t.n then
    have e2 : (s + s).toNat = s.toNat + s.toNat :=
      toNat_add_of_lt_size (by have := t.n_lt_size'; omega)
    twLoop p pinv w e (twFill p pinv (sqrN p pinv w (e - l)) t s h 0) (s + s) (by omega) (l + 1)
  else t
termination_by t.n - s.toNat
decreasing_by simp only [n_twFill]; omega

@[simp] public theorem n_twLoop (p pinv w e t s hs l) : (twLoop p pinv w e t s hs l).n = t.n := by
  fun_induction twLoop p pinv w e t s hs l <;> simp_all

/--
The twiddle table of length `half = L / 2` for the root `wL` of order `L = 2^k` (Montgomery
forms): `t[0] = one`, `t[s + j] = t[j] wL^(L / 4s)`.
-/
@[inline, expose] public def twTable (p pinv one wL : UInt64) (k : Nat) (half : USize)
    (h : half.toNat * 8 ≤ maxBytes) (h1 : 0 < half.toNat) : BigNat :=
  twLoop p pinv wL (k - 2) ((zeros half h).set 0 (by simp; omega) one) 1
    (by have := usize_lit_toNat' 1; omega) 0
where
  usize_lit_toNat' (k : Nat) : (1 : USize).toNat = 1 := by simp

/-! ## The forward transform -/

/-- The butterflies `(a[t], a[t + m]) ↦ (u + ζ v, u - ζ v)` for `t < hi`. -/
@[expose] public def fwdInner (p pinv z : UInt64) (a : BigNat) (m hi : USize)
    (hm : hi.toNat + m.toNat ≤ a.n) (t : USize) : BigNat :=
  if h : t < hi then
    have ht := USize.lt_iff_toNat_lt.mp h
    have e : (t + m).toNat = t.toNat + m.toNat :=
      toNat_add_of_lt_size (by have := a.n_lt_size'; omega)
    let p2 := p + p
    let u := red p2 (a.get t (by omega))
    let v := mont p pinv (a.get (t + m) (by omega)) z
    fwdInner p pinv z ((a.set t (by omega) (u + v)).set (t + m) (by simp only [n_set]; omega)
      (u - v + p2)) m hi (by simp only [n_set]; omega) (t + 1)
  else a
termination_by hi.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_fwdInner (p pinv z a m hi hm t) : (fwdInner p pinv z a m hi hm t).n = a.n := by
  fun_induction fwdInner p pinv z a m hi hm t <;> simp_all

/-- One level on the blocks of length `2m` from `base`, block `j` with `tw[j]`. -/
@[expose] public def fwdBlocks (p pinv : UInt64) (a tw : BigNat) (m : USize) (hm : 0 < m.toNat)
    (hmn : m.toNat ≤ a.n) (base j : USize) (hb : base.toNat ≤ a.n) (_hj : j.toNat ≤ tw.n) : BigNat :=
  if h : base + m + m ≤ a.usize ∧ j < tw.usize then
    have e : (base + m).toNat = base.toNat + m.toNat := a.toNat_add_le (by omega)
    have e2 : (base + m + m).toNat = base.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e]; omega), e]
    have h1 : base.toNat + m.toNat + m.toNat ≤ a.n := by rw [← e2]; exact a.toNat_of_le_usize h.1
    have h2 : j.toNat < tw.n := tw.toNat_of_lt_usize h.2
    fwdBlocks p pinv (fwdInner p pinv (tw.get j h2) a m (base + m) (by omega) base) tw m hm
      (by simp only [n_fwdInner]; omega) (base + m + m) (j + 1) (by simp only [n_fwdInner]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - base.toNat
decreasing_by simp only [n_fwdInner]; omega

@[simp] public theorem n_fwdBlocks (p pinv a tw m hm hmn base j hb hj) :
    (fwdBlocks p pinv a tw m hm hmn base j hb hj).n = a.n := by
  fun_induction fwdBlocks p pinv a tw m hm hmn base j hb hj <;> simp_all

/--
Two levels of butterflies on the quarters `a[t], a[t + h], a[t + 2h], a[t + 3h]` for `t < hi`,
with the twiddle `z` of the block and `z0`, `z1` of its halves.
-/
@[expose] public def fwd4Inner (p pinv z z0 z1 : UInt64) (a : BigNat) (h hi : USize)
    (hh : hi.toNat + h.toNat + h.toNat + h.toNat ≤ a.n) (t : USize) : BigNat :=
  if ht : t < hi then
    have ht := USize.lt_iff_toNat_lt.mp ht
    have e1 : (t + h).toNat = t.toNat + h.toNat :=
      toNat_add_of_lt_size (by have := a.n_lt_size'; omega)
    have e2 : (t + h + h).toNat = t.toNat + h.toNat + h.toNat := by
      rw [toNat_add_of_lt_size (by have := a.n_lt_size'; omega), e1]
    have e3 : (t + h + h + h).toNat = t.toNat + h.toNat + h.toNat + h.toNat := by
      rw [toNat_add_of_lt_size (by have := a.n_lt_size'; omega), e2]
    let p2 := p + p
    let a0 := a.get t (by omega)
    let a1 := a.get (t + h) (by omega)
    let a2 := a.get (t + h + h) (by omega)
    let a3 := a.get (t + h + h + h) (by omega)
    let u := red p2 a0
    let v := mont p pinv a2 z
    let b0 := u + v
    let b2 := u - v + p2
    let u' := red p2 a1
    let v' := mont p pinv a3 z
    let b1 := u' + v'
    let b3 := u' - v' + p2
    let x := red p2 b0
    let y := mont p pinv b1 z0
    let x' := red p2 b2
    let y' := mont p pinv b3 z1
    fwd4Inner p pinv z z0 z1 ((((a.set t (by omega) (x + y)).set (t + h) (by simp only [n_set]; omega)
      (x - y + p2)).set (t + h + h) (by simp only [n_set]; omega) (x' + y')).set (t + h + h + h)
      (by simp only [n_set]; omega) (x' - y' + p2)) h hi (by simp only [n_set]; omega) (t + 1)
  else a
termination_by hi.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt ht]; omega

@[simp] public theorem n_fwd4Inner (p pinv z z0 z1 a h hi hh t) :
    (fwd4Inner p pinv z z0 z1 a h hi hh t).n = a.n := by
  fun_induction fwd4Inner p pinv z z0 z1 a h hi hh t <;> simp_all

/-- Two levels on the blocks of length `4h` from `base`, block `j`. -/
@[expose] public def fwd4Blocks (p pinv : UInt64) (a tw : BigNat) (h : USize) (hh : 0 < h.toNat)
    (hhn : h.toNat ≤ a.n) (base j : USize) (hb : base.toNat ≤ a.n) (hj : j.toNat ≤ tw.n) : BigNat :=
  if hc : base + h + h + h + h ≤ a.usize ∧ j + j + 1 < tw.usize then
    have e : (base + h).toNat = base.toNat + h.toNat := a.toNat_add_le (by omega)
    have e2 : (base + h + h).toNat = base.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e]; omega), e]
    have e3 : (base + h + h + h).toNat = base.toNat + h.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e2]; omega), e2]
    have e4 : (base + h + h + h + h).toNat = base.toNat + h.toNat + h.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e3]; omega), e3]
    have h1 : base.toNat + h.toNat + h.toNat + h.toNat + h.toNat ≤ a.n := by
      rw [← e4]; exact a.toNat_of_le_usize hc.1
    have ej : (j + j).toNat = j.toNat + j.toNat := tw.toNat_add_le (by omega)
    have ej1 : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej]
    have h2 : j.toNat + j.toNat + 1 < tw.n := by rw [← ej1]; exact tw.toNat_of_lt_usize hc.2
    fwd4Blocks p pinv (fwd4Inner p pinv (tw.get j (by omega)) (tw.get (j + j) (by omega))
      (tw.get (j + j + 1) (by omega)) a h (base + h) (by omega) base) tw h hh
      (by simp only [n_fwd4Inner]; omega) (base + h + h + h + h) (j + 1)
      (by simp only [n_fwd4Inner]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - base.toNat
decreasing_by simp only [n_fwd4Inner]; omega

@[simp] public theorem n_fwd4Blocks (p pinv a tw h hh hhn base j hb hj) :
    (fwd4Blocks p pinv a tw h hh hhn base j hb hj).n = a.n := by
  fun_induction fwd4Blocks p pinv a tw h hh hhn base j hb hj <;> simp_all

/-- The last two levels: blocks of length `4` from `t`, block `j`. -/
@[expose] public def fwd4Last (p pinv : UInt64) (a tw : BigNat) (t j : USize) (ht : t.toNat ≤ a.n)
    (hj : j.toNat ≤ tw.n) : BigNat :=
  if hc : t + 4 ≤ a.usize ∧ j + j + 1 < tw.usize then
    have e4' : (t + 4).toNat = t.toNat + 4 := by
      rw [a.toNat_add_le (by rw [usize_four_toNat]; omega), usize_four_toNat]
    have ej' : (j + j).toNat = j.toNat + j.toNat := tw.toNat_add_le (by omega)
    have ej1' : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej']
    have hb : t.toNat + 4 ≤ a.n ∧ j.toNat + j.toNat + 1 < tw.n :=
      ⟨by rw [← e4']; exact a.toNat_of_le_usize hc.1, by rw [← ej1']; exact tw.toNat_of_lt_usize hc.2⟩
    have e1 : (t + 1).toNat = t.toNat + 1 := toNat_succ_of_lt_size (by have := a.n_lt_size'; omega)
    have e2 : (t + 1 + 1).toNat = t.toNat + 2 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e1]
    have e3 : (t + 1 + 1 + 1).toNat = t.toNat + 3 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e2]
    have e4 : (t + 1 + 1 + 1 + 1).toNat = t.toNat + 4 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e3]
    have ej : (j + j).toNat = j.toNat + j.toNat :=
      toNat_add_of_lt_size (by have := tw.n_lt_size'; omega)
    have ej1 : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej]
    let z := tw.get j (by omega)
    let z0 := tw.get (j + j) (by omega)
    let z1 := tw.get (j + j + 1) (by omega)
    let p2 := p + p
    let a0 := a.get t (by omega)
    let a1 := a.get (t + 1) (by omega)
    let a2 := a.get (t + 1 + 1) (by omega)
    let a3 := a.get (t + 1 + 1 + 1) (by omega)
    let u := red p2 a0
    let v := mont p pinv a2 z
    let b0 := u + v
    let b2 := u - v + p2
    let u' := red p2 a1
    let v' := mont p pinv a3 z
    let b1 := u' + v'
    let b3 := u' - v' + p2
    let x := red p2 b0
    let y := mont p pinv b1 z0
    let x' := red p2 b2
    let y' := mont p pinv b3 z1
    fwd4Last p pinv ((((a.set t (by omega) (x + y)).set (t + 1) (by simp only [n_set]; omega)
      (x - y + p2)).set (t + 1 + 1) (by simp only [n_set]; omega) (x' + y')).set (t + 1 + 1 + 1)
      (by simp only [n_set]; omega) (x' - y' + p2)) tw (t + 1 + 1 + 1 + 1) (j + 1)
      (by simp only [n_set]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - t.toNat
decreasing_by simp only [n_set]; omega

@[simp] public theorem n_fwd4Last (p pinv a tw t j ht hj) : (fwd4Last p pinv a tw t j ht hj).n = a.n := by
  fun_induction fwd4Last p pinv a tw t j ht hj <;> simp_all

/-- The levels with blocks of length at most `2m`, two at a time. -/
@[expose] public def fwdLevels (p pinv : UInt64) (a tw : BigNat) (m : USize) : BigNat :=
  if hmn : m.toNat ≤ a.n then
    if h2 : m = 2 then fwd4Last p pinv a tw 0 0 (by simp) (by simp)
    else if h1 : m = 1 then
      fwdBlocks p pinv a tw 1 (by simp) (by rw [← h1]; exact hmn) 0 0 (by simp) (by simp)
    else if hm : 2 < m.toNat then
      have e : (m >>> 1).toNat = m.toNat / 2 := usize_shr_toNat m 1 (by decide)
      have e2 : (m >>> 2).toNat = m.toNat / 4 := usize_shr_toNat m 2 (by decide)
      fwdLevels p pinv (fwd4Blocks p pinv a tw (m >>> 1) (by omega) (by omega) 0 0 (by simp) (by simp))
        tw (m >>> 2)
    else a
  else a
termination_by m.toNat
decreasing_by omega

@[simp] public theorem n_fwdLevels (p pinv a tw m) : (fwdLevels p pinv a tw m).n = a.n := by
  fun_induction fwdLevels p pinv a tw m <;> simp_all

/--
The levels with blocks of length at most `2m`, after one level on the blocks of length `2m` when
`one`: so that an odd number of levels ends in `fwd4Last` rather than in a level on blocks of `2`.
-/
@[inline, expose] public def fwdTop (p pinv : UInt64) (a tw : BigNat) (m : USize) (one : Bool) : BigNat :=
  if h : one = true ∧ 0 < m.toNat ∧ m.toNat ≤ a.n then
    fwdLevels p pinv (fwdBlocks p pinv a tw m h.2.1 h.2.2 0 0 (by simp) (by simp)) tw (m >>> 1)
  else fwdLevels p pinv a tw m

@[simp] public theorem n_fwdTop (p pinv a tw m one) : (fwdTop p pinv a tw m one).n = a.n := by
  simp only [fwdTop]; split <;> simp

/-! ## The inverse transform -/

/-- The inverse butterflies `(a[t], a[t + m]) ↦ (u + v, (u - v) ζ⁻¹)` for `t < hi`. -/
@[expose] public def invInner (p pinv z : UInt64) (a : BigNat) (m hi : USize)
    (hm : hi.toNat + m.toNat ≤ a.n) (t : USize) : BigNat :=
  if h : t < hi then
    have ht := USize.lt_iff_toNat_lt.mp h
    have e : (t + m).toNat = t.toNat + m.toNat :=
      toNat_add_of_lt_size (by have := a.n_lt_size'; omega)
    let p2 := p + p
    let u := a.get t (by omega)
    let v := a.get (t + m) (by omega)
    invInner p pinv z ((a.set t (by omega) (red p2 (u + v))).set (t + m) (by simp only [n_set]; omega)
      (mont p pinv (u - v + p2) z)) m hi (by simp only [n_set]; omega) (t + 1)
  else a
termination_by hi.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_invInner (p pinv z a m hi hm t) : (invInner p pinv z a m hi hm t).n = a.n := by
  fun_induction invInner p pinv z a m hi hm t <;> simp_all

/-- One level on the blocks of length `2m` from `base`, block `j` with `tw[j]`. -/
@[expose] public def invBlocks (p pinv : UInt64) (a tw : BigNat) (m : USize) (hm : 0 < m.toNat)
    (hmn : m.toNat ≤ a.n) (base j : USize) (hb : base.toNat ≤ a.n) (_hj : j.toNat ≤ tw.n) : BigNat :=
  if h : base + m + m ≤ a.usize ∧ j < tw.usize then
    have e : (base + m).toNat = base.toNat + m.toNat := a.toNat_add_le (by omega)
    have e2 : (base + m + m).toNat = base.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e]; omega), e]
    have h1 : base.toNat + m.toNat + m.toNat ≤ a.n := by rw [← e2]; exact a.toNat_of_le_usize h.1
    have h2 : j.toNat < tw.n := tw.toNat_of_lt_usize h.2
    invBlocks p pinv (invInner p pinv (tw.get j h2) a m (base + m) (by omega) base) tw m hm
      (by simp only [n_invInner]; omega) (base + m + m) (j + 1) (by simp only [n_invInner]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - base.toNat
decreasing_by simp only [n_invInner]; omega

@[simp] public theorem n_invBlocks (p pinv a tw m hm hmn base j hb hj) :
    (invBlocks p pinv a tw m hm hmn base j hb hj).n = a.n := by
  fun_induction invBlocks p pinv a tw m hm hmn base j hb hj <;> simp_all

/-- Undoes two levels on the quarters `a[t], a[t + h], a[t + 2h], a[t + 3h]` for `t < hi`. -/
@[expose] public def inv4Inner (p pinv z z0 z1 : UInt64) (a : BigNat) (h hi : USize)
    (hh : hi.toNat + h.toNat + h.toNat + h.toNat ≤ a.n) (t : USize) : BigNat :=
  if ht : t < hi then
    have ht := USize.lt_iff_toNat_lt.mp ht
    have e1 : (t + h).toNat = t.toNat + h.toNat :=
      toNat_add_of_lt_size (by have := a.n_lt_size'; omega)
    have e2 : (t + h + h).toNat = t.toNat + h.toNat + h.toNat := by
      rw [toNat_add_of_lt_size (by have := a.n_lt_size'; omega), e1]
    have e3 : (t + h + h + h).toNat = t.toNat + h.toNat + h.toNat + h.toNat := by
      rw [toNat_add_of_lt_size (by have := a.n_lt_size'; omega), e2]
    let p2 := p + p
    let c0 := a.get t (by omega)
    let c1 := a.get (t + h) (by omega)
    let c2 := a.get (t + h + h) (by omega)
    let c3 := a.get (t + h + h + h) (by omega)
    let b0 := red p2 (c0 + c1)
    let b1 := mont p pinv (c0 - c1 + p2) z0
    let b2 := red p2 (c2 + c3)
    let b3 := mont p pinv (c2 - c3 + p2) z1
    inv4Inner p pinv z z0 z1 ((((a.set t (by omega) (red p2 (b0 + b2))).set (t + h)
      (by simp only [n_set]; omega) (red p2 (b1 + b3))).set (t + h + h) (by simp only [n_set]; omega)
      (mont p pinv (b0 - b2 + p2) z)).set (t + h + h + h) (by simp only [n_set]; omega)
      (mont p pinv (b1 - b3 + p2) z)) h hi (by simp only [n_set]; omega) (t + 1)
  else a
termination_by hi.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt ht]; omega

@[simp] public theorem n_inv4Inner (p pinv z z0 z1 a h hi hh t) :
    (inv4Inner p pinv z z0 z1 a h hi hh t).n = a.n := by
  fun_induction inv4Inner p pinv z z0 z1 a h hi hh t <;> simp_all

/-- Two levels on the blocks of length `4h` from `base`, block `j`. -/
@[expose] public def inv4Blocks (p pinv : UInt64) (a tw : BigNat) (h : USize) (hh : 0 < h.toNat)
    (hhn : h.toNat ≤ a.n) (base j : USize) (hb : base.toNat ≤ a.n) (hj : j.toNat ≤ tw.n) : BigNat :=
  if hc : base + h + h + h + h ≤ a.usize ∧ j + j + 1 < tw.usize then
    have e : (base + h).toNat = base.toNat + h.toNat := a.toNat_add_le (by omega)
    have e2 : (base + h + h).toNat = base.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e]; omega), e]
    have e3 : (base + h + h + h).toNat = base.toNat + h.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e2]; omega), e2]
    have e4 : (base + h + h + h + h).toNat = base.toNat + h.toNat + h.toNat + h.toNat + h.toNat := by
      rw [a.toNat_add_le (by rw [e3]; omega), e3]
    have h1 : base.toNat + h.toNat + h.toNat + h.toNat + h.toNat ≤ a.n := by
      rw [← e4]; exact a.toNat_of_le_usize hc.1
    have ej : (j + j).toNat = j.toNat + j.toNat := tw.toNat_add_le (by omega)
    have ej1 : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej]
    have h2 : j.toNat + j.toNat + 1 < tw.n := by rw [← ej1]; exact tw.toNat_of_lt_usize hc.2
    inv4Blocks p pinv (inv4Inner p pinv (tw.get j (by omega)) (tw.get (j + j) (by omega))
      (tw.get (j + j + 1) (by omega)) a h (base + h) (by omega) base) tw h hh
      (by simp only [n_inv4Inner]; omega) (base + h + h + h + h) (j + 1)
      (by simp only [n_inv4Inner]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - base.toNat
decreasing_by simp only [n_inv4Inner]; omega

@[simp] public theorem n_inv4Blocks (p pinv a tw h hh hhn base j hb hj) :
    (inv4Blocks p pinv a tw h hh hhn base j hb hj).n = a.n := by
  fun_induction inv4Blocks p pinv a tw h hh hhn base j hb hj <;> simp_all

/-- Undoes the first two levels: blocks of length `4` from `t`, block `j`. -/
@[expose] public def inv4First (p pinv : UInt64) (a tw : BigNat) (t j : USize) (ht : t.toNat ≤ a.n)
    (hj : j.toNat ≤ tw.n) : BigNat :=
  if hc : t + 4 ≤ a.usize ∧ j + j + 1 < tw.usize then
    have e4' : (t + 4).toNat = t.toNat + 4 := by
      rw [a.toNat_add_le (by rw [usize_four_toNat]; omega), usize_four_toNat]
    have ej' : (j + j).toNat = j.toNat + j.toNat := tw.toNat_add_le (by omega)
    have ej1' : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej']
    have hb : t.toNat + 4 ≤ a.n ∧ j.toNat + j.toNat + 1 < tw.n :=
      ⟨by rw [← e4']; exact a.toNat_of_le_usize hc.1, by rw [← ej1']; exact tw.toNat_of_lt_usize hc.2⟩
    have e1 : (t + 1).toNat = t.toNat + 1 := toNat_succ_of_lt_size (by have := a.n_lt_size'; omega)
    have e2 : (t + 1 + 1).toNat = t.toNat + 2 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e1]
    have e3 : (t + 1 + 1 + 1).toNat = t.toNat + 3 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e2]
    have e4 : (t + 1 + 1 + 1 + 1).toNat = t.toNat + 4 := by
      rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega), e3]
    have ej : (j + j).toNat = j.toNat + j.toNat :=
      toNat_add_of_lt_size (by have := tw.n_lt_size'; omega)
    have ej1 : (j + j + 1).toNat = j.toNat + j.toNat + 1 := by
      rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega), ej]
    let z := tw.get j (by omega)
    let z0 := tw.get (j + j) (by omega)
    let z1 := tw.get (j + j + 1) (by omega)
    let p2 := p + p
    let c0 := a.get t (by omega)
    let c1 := a.get (t + 1) (by omega)
    let c2 := a.get (t + 1 + 1) (by omega)
    let c3 := a.get (t + 1 + 1 + 1) (by omega)
    let b0 := red p2 (c0 + c1)
    let b1 := mont p pinv (c0 - c1 + p2) z0
    let b2 := red p2 (c2 + c3)
    let b3 := mont p pinv (c2 - c3 + p2) z1
    inv4First p pinv ((((a.set t (by omega) (red p2 (b0 + b2))).set (t + 1)
      (by simp only [n_set]; omega) (red p2 (b1 + b3))).set (t + 1 + 1) (by simp only [n_set]; omega)
      (mont p pinv (b0 - b2 + p2) z)).set (t + 1 + 1 + 1) (by simp only [n_set]; omega)
      (mont p pinv (b1 - b3 + p2) z)) tw (t + 1 + 1 + 1 + 1) (j + 1)
      (by simp only [n_set]; omega)
      (by rw [toNat_succ_of_lt_size (by have := tw.n_lt_size'; omega)]; omega)
  else a
termination_by a.n - t.toNat
decreasing_by simp only [n_set]; omega

@[simp] public theorem n_inv4First (p pinv a tw t j ht hj) : (inv4First p pinv a tw t j ht hj).n = a.n := by
  fun_induction inv4First p pinv a tw t j ht hj <;> simp_all

/-- Undoes the levels with blocks of length more than `m`, two at a time, from `m = 1`. -/
@[expose] public def invLevels (p pinv : UInt64) (a tw : BigNat) (m : USize) (hm : 0 < m.toNat) :
    BigNat :=
  if h4 : m.toNat + m.toNat + m.toNat + m.toNat ≤ a.n then
    have e2 : (m + m).toNat = m.toNat + m.toNat := a.toNat_add_le (by omega)
    have e3 : (m + m + m).toNat = m.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e2]; omega), e2]
    have e4 : (m + m + m + m).toNat = m.toNat + m.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e3]; omega), e3]
    invLevels p pinv (if m = 1 then inv4First p pinv a tw 0 0 (by simp) (by simp)
      else inv4Blocks p pinv a tw m hm (by omega) 0 0 (by simp) (by simp)) tw
      (m + m + m + m) (by omega)
  else if h2 : m.toNat + m.toNat ≤ a.n then
    invBlocks p pinv a tw m hm (by omega) 0 0 (by simp) (by simp)
  else a
termination_by a.n - m.toNat
decreasing_by split <;> simp only [n_inv4First, n_inv4Blocks] <;> omega

@[simp] public theorem n_invLevels (p pinv a tw m hm) : (invLevels p pinv a tw m hm).n = a.n := by
  fun_induction invLevels p pinv a tw m hm <;> (try split) <;> simp_all

/-! ## Coefficients -/

/-- Word `w` of `x[xo, xo + nx)`, or `0` past it. -/
@[inline, expose] public def wordAt (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (w : USize) : UInt64 :=
  if h : w < nx then
    x.get (xo + w) (by
      have := USize.lt_iff_toNat_lt.mp h
      rw [toNat_add_of_lt_size (by have := x.n_lt_size'; omega)]; omega)
  else 0

/-- The low `b` bits, for `0 < b ≤ 64`. -/
@[inline, expose] public def lowBits (x b : UInt64) : UInt64 := x &&& ((0 - 1) >>> (64 - b))

/--
The coefficient of `bits ≤ 124` bits at bit `pos` of `x[xo, xo + nx)`, as Montgomery
`c 2^-64` modulo `p`, in `(0, 2p)`.
-/
@[inline, expose] public def coeffAt (p pinv : UInt64) (x : BigNat) (xo nx : USize)
    (hx : xo.toNat + nx.toNat ≤ x.n) (bits : UInt64) (pos : USize) : UInt64 :=
  let w := pos >>> 6
  let sh := (pos &&& 63).toUInt64
  let x0 := wordAt x xo nx hx w
  let x1 := wordAt x xo nx hx (w + 1)
  let lo := (x0 >>> sh) ||| ((x1 <<< 1) <<< (63 - sh))
  if bits ≤ 64 then redc p pinv 0 (lowBits lo bits)
  else
    let x2 := wordAt x xo nx hx (w + 2)
    let mid := (x1 >>> sh) ||| ((x2 <<< 1) <<< (63 - sh))
    redc p pinv (lowBits mid (bits - 64)) lo

/-- Stores coefficient `c` at index `i < 2 half` through the first level of the transform. -/
@[inline, expose] public def splitStep (p c : UInt64) (out : BigNat) (half i : USize)
    (hout : half.toNat + half.toNat ≤ out.n) (hi : i.toNat < half.toNat + half.toNat) : BigNat :=
  if hl : i < half then
    have hl := USize.lt_iff_toNat_lt.mp hl
    have e : (i + half).toNat = i.toNat + half.toNat := out.toNat_add_le (by omega)
    (out.set i (by omega) c).set (i + half) (by simp only [n_set]; omega) c
  else
    have hl := not_lt_toNat hl
    have e : (i - half).toNat = i.toNat - half.toNat :=
      USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr hl)
    let o := out.get (i - half) (by omega)
    (out.set (i - half) (by omega) (o + c)).set i (by simp only [n_set]; omega) (o - c + p + p)

@[simp] public theorem n_splitStep (p c out half i hout hi) :
    (splitStep p c out half i hout hi).n = out.n := by
  simp only [splitStep]; split <;> simp only [n_set]

/--
Coefficients `i ≤ c < cnt` of `x[xo, xo + nx)` into `out` of length `2 half`, through the first
level of the transform: `out[c] = out[c + half] = a_c` for `c < half`, then
`out[c - half] += a_c` and `out[c] := out[c - half] - a_c`.
-/
@[expose] public def splitLoop (p pinv : UInt64) (x : BigNat) (xo nx : USize)
    (hx : xo.toNat + nx.toNat ≤ x.n) (bits : UInt64) (bw : USize) (cnt half : USize) (out : BigNat)
    (hout : half.toNat + half.toNat ≤ out.n) (i pos : USize) : BigNat :=
  if h : i < cnt ∧ i < half + half then
    have e : (half + half).toNat = half.toNat + half.toNat := out.toNat_add_le (by omega)
    have h2 : i.toNat < half.toNat + half.toNat := by rw [← e]; exact USize.lt_iff_toNat_lt.mp h.2
    splitLoop p pinv x xo nx hx bits bw cnt half
      (splitStep p (coeffAt p pinv x xo nx hx bits pos) out half i hout h2)
      (by simp only [n_splitStep]; omega) (i + 1) (pos + bw)
  else out
termination_by cnt.toNat - i.toNat
decreasing_by rw [toNat_succ_of_lt h.1]; have := USize.lt_iff_toNat_lt.mp h.1; omega

@[simp] public theorem n_splitLoop (p pinv x xo nx hx bits bw cnt half out hout i pos) :
    (splitLoop p pinv x xo nx hx bits bw cnt half out hout i pos).n = out.n := by
  fun_induction splitLoop p pinv x xo nx hx bits bw cnt half out hout i pos <;> simp_all

/-! ## Pointwise products -/

/-- `a[i] := a[i] b[i] K` (Montgomery) for `i < a.n`. -/
@[expose] public def pointMul (p pinv K : UInt64) (a b : BigNat) (hab : a.n ≤ b.n) (i : USize) : BigNat :=
  if hu : i < a.usize then
    have h : i.toNat < a.n := a.toNat_of_lt_usize hu
    let p2 := p + p
    let c := mont p pinv (red p2 (mont p pinv (red p2 (a.get i h)) (red p2 (b.get i (by omega))))) K
    pointMul p pinv K (a.set i h c) b (by simp only [n_set]; omega) (i + 1)
  else a
termination_by a.n - i.toNat
decreasing_by simp only [n_set]; rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega)]; omega

@[simp] public theorem n_pointMul (p pinv K a b hab i) : (pointMul p pinv K a b hab i).n = a.n := by
  fun_induction pointMul p pinv K a b hab i <;> simp_all

/-- `a[i] := a[i]^2 K` (Montgomery) for `i < a.n`. -/
@[expose] public def pointSqr (p pinv K : UInt64) (a : BigNat) (i : USize) : BigNat :=
  if hu : i < a.usize then
    have h : i.toNat < a.n := a.toNat_of_lt_usize hu
    let p2 := p + p
    let x := red p2 (a.get i h)
    pointSqr p pinv K (a.set i h (mont p pinv (red p2 (mont p pinv x x)) K)) (i + 1)
  else a
termination_by a.n - i.toNat
decreasing_by simp only [n_set]; rw [toNat_succ_of_lt_size (by have := a.n_lt_size'; omega)]; omega

@[simp] public theorem n_pointSqr (p pinv K a i) : (pointSqr p pinv K a i).n = a.n := by
  fun_induction pointSqr p pinv K a i <;> simp_all

/-! ## The convolution modulo one prime -/

/--
The cyclic convolution of length `L = 2^k` of the coefficients of `x` and `y` (of `y` itself
when `sq`) modulo `p_i`: `L` residues below `2p_i`.
-/
@[inline, expose] public def convPrime (i : Nat) (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n) (sq : Bool) (bits : UInt64)
    (bw cx cy : USize) (k : Nat) (half : USize) (hL : half.toNat * 16 ≤ maxBytes) (h1 : 0 < half.toNat) :
    BigNat :=
  let p := nttP i
  let pinv := nttPinv i
  let r2 := nttR2 i
  let one := red p (mont p pinv 1 r2)
  let wL := sqrN p pinv (nttW i) (32 - k)
  let wLi := sqrN p pinv (nttWi i) (32 - k)
  have hh : half.toNat * 8 ≤ maxBytes := by omega
  let tw := twTable p pinv one wL k half hh h1
  let twi := twTable p pinv one wLi k half hh h1
  let linv := p - ((p - 1) >>> k.toUInt64)
  let r3 := red p (mont p pinv r2 r2)
  let r4 := red p (mont p pinv r3 r2)
  let r5 := red p (mont p pinv r4 r2)
  let K := red p (mont p pinv r5 linv)
  have e2 : (half + half).toNat = half.toNat + half.toNat :=
    toNat_add_of_lt_size (by have := maxBytes_lt; omega)
  have hz : (half + half).toNat * 8 ≤ maxBytes := by omega
  have hzn : half.toNat + half.toNat ≤ (zeros (half + half) hz).n := by rw [n_zeros, e2]; omega
  let fa := fwdTop p pinv (splitLoop p pinv x xo nx hx bits bw cx half (zeros (half + half) hz)
    hzn 0 0) tw (half >>> 1) (k % 2 == 0)
  let fa :=
    if sq then pointSqr p pinv K fa 0
    else
      let fb := fwdTop p pinv (splitLoop p pinv y yo ny hy bits bw cy half
        (zeros (half + half) hz) hzn 0 0) tw (half >>> 1) (k % 2 == 0)
      pointMul p pinv K fa fb (by simp only [fa, fb, n_fwdTop, n_splitLoop]; omega) 0
  invLevels p pinv fa twi 1 (by simp)

/-! ## Truncated transforms

A product with at most `3 L / 4` coefficients is determined by its residues modulo `x^Q - 1`,
`x^Q + 1` and `x^Q - i` for `Q = L / 4` and `i = ζ 1`, a square root of `-1`: the blocks `0`, `1`
and `2` of length `Q` of the transform of length `L` after two levels. The truncated transform
computes these three residues of each operand directly, then the levels below them, the pointwise
products and the inverse levels up to blocks of length `Q`, and recombines the three residues of
the product. This saves a quarter of the work for products that the transform of length `L`
would only fill to between a half and three quarters.
-/

/--
The coefficients `t`, `Q + t` and `2Q + t` of `bits` bits of `x[xo, xo + nx)`, at the bits `pos`,
`pos + qb` and `pos + 2 qb`, into `out[t]`, `out[Q + t]` and `out[2Q + t]` as their contributions
to the residues modulo `x^Q - 1`, `x^Q + 1` and `x^Q - i` (Montgomery form `iw`), for `t < Q`.
-/
@[expose] public def split3Loop (p pinv iw : UInt64) (x : BigNat) (xo nx : USize)
    (hx : xo.toNat + nx.toNat ≤ x.n) (bits : UInt64) (bw Q qb : USize) (out : BigNat)
    (hout : Q.toNat + Q.toNat + Q.toNat ≤ out.n) (t pos : USize) : BigNat :=
  if h : t < Q then
    have ht := USize.lt_iff_toNat_lt.mp h
    have e1 : (Q + t).toNat = Q.toNat + t.toNat := out.toNat_add_le (by omega)
    have e0 : (Q + Q).toNat = Q.toNat + Q.toNat := out.toNat_add_le (by omega)
    have e2 : (Q + Q + t).toNat = Q.toNat + Q.toNat + t.toNat := by
      rw [out.toNat_add_le (by rw [e0]; omega), e0]
    let p2 := p + p
    let c0 := coeffAt p pinv x xo nx hx bits pos
    let c1 := coeffAt p pinv x xo nx hx bits (pos + qb)
    let c2 := coeffAt p pinv x xo nx hx bits (pos + qb + qb)
    let e := red p2 (c0 + c2)
    let f := red p2 (c0 - c2 + p2)
    let m := mont p pinv c1 iw
    split3Loop p pinv iw x xo nx hx bits bw Q qb
      (((out.set t (by omega) (e + c1)).set (Q + t) (by simp only [n_set]; omega) (e - c1 + p2)).set
        (Q + Q + t) (by simp only [n_set]; omega) (f + m))
      (by simp only [n_set]; omega) (t + 1) (pos + bw)
  else out
termination_by Q.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_split3Loop (p pinv iw x xo nx hx bits bw Q qb out hout t pos) :
    (split3Loop p pinv iw x xo nx hx bits bw Q qb out hout t pos).n = out.n := by
  fun_induction split3Loop p pinv iw x xo nx hx bits bw Q qb out hout t pos <;> simp_all

/-- Undoes the levels with blocks of length at most `top`, two at a time, from `m = 1`. -/
@[expose] public def invLevelsTo (p pinv : UInt64) (a tw : BigNat) (top : Nat) (m : USize)
    (hm : 0 < m.toNat) : BigNat :=
  if h4 : m.toNat + m.toNat + m.toNat + m.toNat ≤ a.n ∧ m.toNat + m.toNat + m.toNat + m.toNat ≤ top then
    have e2 : (m + m).toNat = m.toNat + m.toNat := a.toNat_add_le (by omega)
    have e3 : (m + m + m).toNat = m.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e2]; omega), e2]
    have e4 : (m + m + m + m).toNat = m.toNat + m.toNat + m.toNat + m.toNat := by
      rw [a.toNat_add_le (by rw [e3]; omega), e3]
    invLevelsTo p pinv (if m = 1 then inv4First p pinv a tw 0 0 (by simp) (by simp)
      else inv4Blocks p pinv a tw m hm (by omega) 0 0 (by simp) (by simp)) tw top
      (m + m + m + m) (by omega)
  else if h2 : m.toNat + m.toNat ≤ a.n ∧ m.toNat + m.toNat ≤ top then
    invBlocks p pinv a tw m hm (by omega) 0 0 (by simp) (by simp)
  else a
termination_by a.n - m.toNat
decreasing_by split <;> simp only [n_inv4First, n_inv4Blocks] <;> omega

@[simp] public theorem n_invLevelsTo (p pinv a tw top m hm) : (invLevelsTo p pinv a tw top m hm).n = a.n := by
  fun_induction invLevelsTo p pinv a tw top m hm <;> (try split) <;> simp_all

/--
The coefficients `t`, `Q + t` and `2Q + t` of a polynomial of degree below `3Q` from a quarter of
its residues modulo `x^Q - 1`, `x^Q + 1` and `x^Q - i` at `a[t]`, `a[Q + t]` and `a[2Q + t]`, for
`t < Q`, reduced below `2p`.
-/
@[expose] public def crt3Loop (p pinv iw : UInt64) (a : BigNat) (Q : USize)
    (ha : Q.toNat + Q.toNat + Q.toNat ≤ a.n) (t : USize) : BigNat :=
  if h : t < Q then
    have ht := USize.lt_iff_toNat_lt.mp h
    have e1 : (Q + t).toNat = Q.toNat + t.toNat := a.toNat_add_le (by omega)
    have e0 : (Q + Q).toNat = Q.toNat + Q.toNat := a.toNat_add_le (by omega)
    have e2 : (Q + Q + t).toNat = Q.toNat + Q.toNat + t.toNat := by
      rw [a.toNat_add_le (by rw [e0]; omega), e0]
    let p2 := p + p
    let r0 := a.get t (by omega)
    let r1 := a.get (Q + t) (by omega)
    let r2 := a.get (Q + Q + t) (by omega)
    let s := red p2 (r0 + r1)
    let d := red p2 (r0 - r1 + p2)
    let id := mont p pinv d iw
    let w := red p2 (r2 + r2)
    let u := red p2 (s + w)
    let v := red p2 (s - w + p2)
    crt3Loop p pinv iw
      (((a.set t (by omega) (red p2 (u - id + p2))).set (Q + t) (by simp only [n_set]; omega)
        (red p2 (d + d))).set (Q + Q + t) (by simp only [n_set]; omega) (red p2 (v + id)))
      Q (by simp only [n_set]; omega) (t + 1)
  else a
termination_by Q.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt h]; omega

@[simp] public theorem n_crt3Loop (p pinv iw a Q ha t) : (crt3Loop p pinv iw a Q ha t).n = a.n := by
  fun_induction crt3Loop p pinv iw a Q ha t <;> simp_all

/--
The convolution of `convPrime` for at most `3 Q` coefficients of the product, `Q = 2^(k-2)`, by the
truncated transform: `3 Q` residues below `2p_i`.
-/
@[inline, expose] public def convPrime3 (i : Nat) (x : BigNat) (xo nx : USize)
    (hx : xo.toNat + nx.toNat ≤ x.n) (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n)
    (sq : Bool) (bits : UInt64) (bw : USize) (k : Nat) (half : USize)
    (hL : half.toNat * 16 ≤ maxBytes) (h1 : 1 < half.toNat) : BigNat :=
  let p := nttP i
  let pinv := nttPinv i
  let r2 := nttR2 i
  let one := red p (mont p pinv 1 r2)
  let wL := sqrN p pinv (nttW i) (32 - k)
  let wLi := sqrN p pinv (nttWi i) (32 - k)
  have hh : half.toNat * 8 ≤ maxBytes := by omega
  let tw := twTable p pinv one wL k half hh (by omega)
  let twi := twTable p pinv one wLi k half hh (by omega)
  let iw := if h : (1 : USize).toNat < tw.n then tw.get 1 h else 0
  let linv := p - ((p - 1) >>> k.toUInt64)
  let r3 := red p (mont p pinv r2 r2)
  let r4 := red p (mont p pinv r3 r2)
  let r5 := red p (mont p pinv r4 r2)
  let K := red p (mont p pinv r5 linv)
  let Q := half >>> 1
  have eQ : Q.toNat = half.toNat / 2 := usize_shr_toNat half 1 (by decide)
  have e2 : (Q + Q).toNat = Q.toNat + Q.toNat :=
    toNat_add_of_lt_size (by have := maxBytes_lt; omega)
  have e3 : (Q + Q + Q).toNat = Q.toNat + Q.toNat + Q.toNat := by
    rw [toNat_add_of_lt_size (by have := maxBytes_lt; omega), e2]
  have hz : (Q + Q + Q).toNat * 8 ≤ maxBytes := by omega
  have hzn : Q.toNat + Q.toNat + Q.toNat ≤ (zeros (Q + Q + Q) hz).n := by rw [n_zeros, e3]; omega
  let qb := Q * bw
  let fa := fwdTop p pinv (split3Loop p pinv iw x xo nx hx bits bw Q qb (zeros (Q + Q + Q) hz)
    hzn 0 0) tw (Q >>> 1) (k % 2 == 1)
  let fa :=
    if sq then pointSqr p pinv K fa 0
    else
      let fb := fwdTop p pinv (split3Loop p pinv iw y yo ny hy bits bw Q qb
        (zeros (Q + Q + Q) hz) hzn 0 0) tw (Q >>> 1) (k % 2 == 1)
      pointMul p pinv K fa fb (by simp only [fa, fb, n_fwdTop, n_split3Loop]; omega) 0
  let g := invLevelsTo p pinv fa twi Q.toNat 1 (by simp)
  if h : Q.toNat + Q.toNat + Q.toNat ≤ g.n then crt3Loop p pinv iw g Q h 0 else g

/-! ## Recombination

The residues of coefficient `c` modulo the primes are `res[i L + c]`. Garner's algorithm turns
them in place into the digits `v_i` of the coefficient in the mixed radix `p_0, p_1, …`:
`v_i = (res_i - Σ_{j<i} v_j p_0 ⋯ p_(j-1)) (p_0 ⋯ p_(i-1))⁻¹` modulo `p_i`. The product is then
`Σ_i p_0 ⋯ p_(i-1) V_i` with `V_i = Σ_c v_i[c] 2^(bits c)`, by Horner's rule from the top, modulo
`2^(64 n)`.
-/

/-- `a[o + t] := a[o + t]` reduced below `p`, from below `2p`, for `t < L`. -/
@[expose] public def reduceLoop (p : UInt64) (a : BigNat) (o L : USize) (h : o.toNat + L.toNat ≤ a.n)
    (t : USize) : BigNat :=
  if ht : t < L then
    have ht := USize.lt_iff_toNat_lt.mp ht
    have e : (o + t).toNat = o.toNat + t.toNat := a.toNat_add_le (by omega)
    reduceLoop p (a.set (o + t) (by omega) (red p (red (p + p) (a.get (o + t) (by omega))))) o L
      (by simp only [n_set]; omega) (t + 1)
  else a
termination_by L.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt ht]; omega

@[simp] public theorem n_reduceLoop (p a o L h t) : (reduceLoop p a o L h t).n = a.n := by
  fun_induction reduceLoop p a o L h t <;> simp_all

/-- `a[d + t] := a[d + t] - a[s + t] M` modulo `p` (Montgomery), reduced, for `t < L`. -/
@[expose] public def garnerSub (p pinv M : UInt64) (a : BigNat) (d s L : USize)
    (hd : d.toNat + L.toNat ≤ a.n) (hs : s.toNat + L.toNat ≤ a.n) (t : USize) : BigNat :=
  if ht : t < L then
    have ht := USize.lt_iff_toNat_lt.mp ht
    have e : (d + t).toNat = d.toNat + t.toNat := a.toNat_add_le (by omega)
    have e' : (s + t).toNat = s.toNat + t.toNat := a.toNat_add_le (by omega)
    let x := a.get (d + t) (by omega)
    let y := red p (mont p pinv (a.get (s + t) (by omega)) M)
    garnerSub p pinv M (a.set (d + t) (by omega) (red p (x + p - y))) d s L
      (by simp only [n_set]; omega) (by simp only [n_set]; omega) (t + 1)
  else a
termination_by L.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt ht]; omega

@[simp] public theorem n_garnerSub (p pinv M a d s L hd hs t) : (garnerSub p pinv M a d s L hd hs t).n = a.n := by
  fun_induction garnerSub p pinv M a d s L hd hs t <;> simp_all

/-- `a[d + t] := a[d + t] Q` (Montgomery), reduced, for `t < L`. -/
@[expose] public def garnerScale (p pinv Q : UInt64) (a : BigNat) (d L : USize)
    (hd : d.toNat + L.toNat ≤ a.n) (t : USize) : BigNat :=
  if ht : t < L then
    have ht := USize.lt_iff_toNat_lt.mp ht
    have e : (d + t).toNat = d.toNat + t.toNat := a.toNat_add_le (by omega)
    garnerScale p pinv Q (a.set (d + t) (by omega) (red p (mont p pinv (a.get (d + t) (by omega)) Q))) d L
      (by simp only [n_set]; omega) (t + 1)
  else a
termination_by L.toNat - t.toNat
decreasing_by rw [toNat_succ_of_lt ht]; omega

@[simp] public theorem n_garnerScale (p pinv Q a d L hd t) : (garnerScale p pinv Q a d L hd t).n = a.n := by
  fun_induction garnerScale p pinv Q a d L hd t <;> simp_all

/-- The Garner digits modulo `p_i`: subtracts the digits `j ≤ l < i`, then scales. -/
@[expose] public def garnerPrime (a : BigNat) (L : USize) (i j : Nat) : BigNat :=
  if j < i then
    let d := USize.ofNat i * L
    let s := USize.ofNat j * L
    if h : d.toNat + L.toNat ≤ a.n ∧ s.toNat + L.toNat ≤ a.n then
      garnerPrime (garnerSub (nttP i) (nttPinv i) (nttGarnerM i j) a d s L h.1 h.2 0) L i (j + 1)
    else a
  else
    let d := USize.ofNat i * L
    if h : d.toNat + L.toNat ≤ a.n then garnerScale (nttP i) (nttPinv i) (nttGarnerQ i) a d L h 0
    else a
termination_by i - j

@[simp] public theorem n_garnerPrime (a L i j) : (garnerPrime a L i j).n = a.n := by
  fun_induction garnerPrime a L i j <;> simp_all

/-- Reduces the residues modulo `p_i` and turns them into Garner digits. -/
@[inline, expose] public def garnerStep (a : BigNat) (L : USize) (i : Nat) : BigNat :=
  let d := USize.ofNat i * L
  let a := if h : d.toNat + L.toNat ≤ a.n then reduceLoop (nttP i) a d L h 0 else a
  if i = 0 then a else garnerPrime a L i 0

@[simp] public theorem n_garnerStep (a L i) : (garnerStep a L i).n = a.n := by
  simp only [garnerStep]; split <;> split <;> simp

/-- The Garner digits modulo `p_i, …, p_(r-1)`. -/
@[expose] public def garnerAll (a : BigNat) (L : USize) (r i : Nat) : BigNat :=
  if i < r then garnerAll (garnerStep a L i) L r (i + 1) else a
termination_by r - i

@[simp] public theorem n_garnerAll (a L r i) : (garnerAll a L r i).n = a.n := by
  fun_induction garnerAll a L r i <;> simp_all

/-- `xw[j, n) := xw[j, n) p + carry`, modulo `2^(64 (n - j))`. -/
@[expose] public def mulAddW (p : UInt64) (xw : BigNat) (j : USize) (carry : UInt64) : BigNat :=
  if h : j < xw.usize then
    have hj : j.toNat < xw.n := xw.toNat_of_lt_usize h
    let m := mulAdd (xw.get j hj) p carry 0
    mulAddW p (xw.set j hj m.1) (j + 1) m.2
  else xw
termination_by xw.n - j.toNat
decreasing_by
  have := xw.toNat_of_lt_usize h
  simp only [n_set]
  rw [toNat_succ_of_lt_size (by have := xw.n_lt_size'; omega)]; omega

@[simp] public theorem n_mulAddW (p xw j carry) : (mulAddW p xw j carry).n = xw.n := by
  fun_induction mulAddW p xw j carry <;> simp_all

/-- `out[o, n) += carry`, modulo `2^(64 (n - o))`. -/
@[expose] public def carryLoop (out : BigNat) (o : USize) (carry : UInt64) : BigNat :=
  if carry = 0 then out
  else if h : o < out.usize then
    have ho : o.toNat < out.n := out.toNat_of_lt_usize h
    let s := out.get o ho + carry
    carryLoop (out.set o ho s) (o + 1) (if s < carry then 1 else 0)
  else out
termination_by out.n - o.toNat
decreasing_by
  have := out.toNat_of_lt_usize h
  simp only [n_set]
  rw [toNat_succ_of_lt_size (by have := out.n_lt_size'; omega)]; omega

@[simp] public theorem n_carryLoop (out o carry) : (carryLoop out o carry).n = out.n := by
  fun_induction carryLoop out o carry <;> simp_all

/-- `out += lo 2^(64 w) + hi 2^(64 (w + 1))`, modulo `2^(64 n)`. -/
@[inline, expose] public def addTwo (out : BigNat) (w : USize) (lo hi : UInt64) : BigNat :=
  if h : w < out.usize then
    have hw : w.toNat < out.n := out.toNat_of_lt_usize h
    let q := addc (out.get w hw) lo 0
    let out := out.set w hw q.1
    if h1 : w + 1 < out.usize then
      have hw1 : (w + 1).toNat < out.n := out.toNat_of_lt_usize h1
      let q' := addc (out.get (w + 1) hw1) hi q.2
      carryLoop (out.set (w + 1) hw1 q'.1) (w + 1 + 1) q'.2
    else out
  else out

@[simp] public theorem n_addTwo (out w lo hi) : (addTwo out w lo hi).n = out.n := by
  simp only [addTwo]; split <;> (try split) <;> simp

/-- `out += Σ_{i ≤ c < cnt} a[o + c] 2^(pos + bw (c - i))`, modulo `2^(64 n)`, for digits below `2^63`. -/
@[expose] public def packAdd (out a : BigNat) (o cnt bw : USize) (h : o.toNat + cnt.toNat ≤ a.n)
    (c pos : USize) : BigNat :=
  if hc : c < cnt then
    have hc := USize.lt_iff_toNat_lt.mp hc
    have e : (o + c).toNat = o.toNat + c.toNat := a.toNat_add_le (by omega)
    let d := a.get (o + c) (by omega)
    let sh := (pos &&& 63).toUInt64
    packAdd (addTwo out (pos >>> 6) (d <<< sh) ((d >>> 1) >>> (63 - sh))) a o cnt bw h (c + 1)
      (pos + bw)
  else out
termination_by cnt.toNat - c.toNat
decreasing_by rw [toNat_succ_of_lt hc]; omega

@[simp] public theorem n_packAdd (out a o cnt bw h c pos) : (packAdd out a o cnt bw h c pos).n = out.n := by
  fun_induction packAdd out a o cnt bw h c pos <;> simp_all

/-- Horner's rule over the primes `i - 1, …, 0`: `out := out p_l + V_l`. -/
@[expose] public def hornerAll (a : BigNat) (L cnt bw : USize) (out : BigNat) : Nat → BigNat
  | 0 => out
  | i + 1 =>
    let o := USize.ofNat i * L
    let out := mulAddW (nttP i) out 0 0
    hornerAll a L cnt bw (if h : o.toNat + cnt.toNat ≤ a.n then packAdd out a o cnt bw h 0 0 else out) i

@[simp] public theorem n_hornerAll (a L cnt bw out i) : (hornerAll a L cnt bw out i).n = out.n := by
  induction i generalizing out <;> simp only [hornerAll] <;> (try split) <;> simp_all

/-! ## Parameters and the product -/

/-- `⌈log₂ n⌉`. -/
@[inline, expose] public def clog2 (n : Nat) : Nat := if n ≤ 1 then 0 else Nat.log2 (n - 1) + 1

/-- The number of coefficients of `bits` bits of `n` words. -/
@[inline, expose] public def nttCount (n bits : Nat) : Nat := (64 * n + bits - 1) / bits

/--
Whether `r` primes, length `2^k` and `bits`-bit coefficients fit a product of `na` and `nb` words.
The length is a shift, which does not allocate while it is small, unlike `2 ^ k`.
-/
@[inline, expose] public def nttFits (na nb r k bits : Nat) : Bool :=
  3 ≤ r && r ≤ nttPrimes && 2 ≤ k && k ≤ 32 && 0 < bits && bits ≤ 124 &&
    nttCount na bits + nttCount nb bits ≤ (1 <<< k) + 1 &&
    2 * bits + clog2 (nttCount nb bits) + 1 ≤ 62 * r

/-- The least number of primes, from `3`, for which `bits`-bit coefficients fit, or `0`. -/
@[inline, expose] public def nttPrimesFor (na nb k bits : Nat) : Nat :=
  if nttFits na nb 3 k bits then 3 else if nttFits na nb 4 k bits then 4 else 0

/--
Whether `r` primes, the truncated transform of length `3 2^(k-2)` and `bits`-bit coefficients fit a
product of `na` and `nb` words.
-/
@[inline, expose] public def ntt3Fits (na nb r k bits : Nat) : Bool :=
  3 ≤ r && r ≤ nttPrimes && 4 ≤ k && k ≤ 32 && 0 < bits && bits ≤ 124 &&
    nttCount na bits + nttCount nb bits ≤ 3 * (1 <<< (k - 2)) + 1 &&
    2 * bits + clog2 (nttCount nb bits) + 1 ≤ 62 * r

/-- The least number of primes, from `3`, for which the truncated transform fits, or `0`. -/
@[inline, expose] public def ntt3PrimesFor (na nb k bits : Nat) : Nat :=
  if ntt3Fits na nb 3 k bits then 3 else if ntt3Fits na nb 4 k bits then 4 else 0

/--
The work `r M (k + 4)` of `r` primes and the transform length `M`: `3 2^(k-2)` if `tr`, else `2^k`.
It is a `UInt64`, at most `4 2^32 36 < 2^40` for `k ≤ 32`, so that no big `Nat` arises on 32-bit
platforms.
-/
@[inline, expose] public def nttWork (r k : Nat) (tr : Bool) : UInt64 :=
  r.toUInt64 * (if tr then 3 <<< (k - 2).toUInt64 else 1 <<< k.toUInt64) * (k + 4).toUInt64

/--
`⌈s / (L - 1)⌉`, the coefficient size of `nttSearch` for `s` bits and length `L`, or `0` if it is
above `124`, so that it is a small `Nat`.
-/
@[inline, expose] public def nttBits (s L : UInt64) : Nat :=
  let b := (s + L - 2) / (L - 1)
  if b ≤ 124 then b.toNat else 0

/--
The search over the lengths `2^k` and `3 2^(k-2)`, for `k ≤ 32` and `2^(k+6) ≤ maxBytes`, for the
least work `r M (k + 4)` of `r` primes and length `M`. The lengths, the bit count `s = 64 (na + nb)`
and the work are `UInt64`s, and `na`, `nb`, `k` and the coefficient sizes small, so that no step
creates a big `Nat`, on 32-bit platforms too.
-/
@[expose] public def nttSearch (na nb : Nat) (s : UInt64) (k : Nat) (best : Nat × Nat × Nat × Bool)
    (cost : UInt64) : Nat × Nat × Nat × Bool :=
  let L : UInt64 := 1 <<< k.toUInt64
  if k ≤ 32 ∧ L * 64 ≤ maxBytes.toUInt64 then
    let bits := nttBits s L
    let r := nttPrimesFor na nb k bits
    let c := nttWork r k false
    let bits3 := nttBits s (3 <<< (k - 2).toUInt64)
    let r3 := ntt3PrimesFor na nb k bits3
    let c3 := nttWork r3 k true
    -- the recursion under the conditions, so that the kernel does not unfold it for symbolic sizes
    if r ≠ 0 ∧ (cost = 0 ∨ c < cost) then
      if 4 ≤ k ∧ r3 ≠ 0 ∧ (c = 0 ∨ c3 < c) then nttSearch na nb s (k + 1) (r3, k, bits3, true) c3
      else nttSearch na nb s (k + 1) (r, k, bits, false) c
    else if 4 ≤ k ∧ r3 ≠ 0 ∧ (cost = 0 ∨ c3 < cost) then
      nttSearch na nb s (k + 1) (r3, k, bits3, true) c3
    else nttSearch na nb s (k + 1) best cost
  else best
termination_by 33 - k

/--
`(r, k, bits, tr)`: the parameters for a product of `na` and `nb` words, by the truncated transform
of length `3 2^(k-2)` if `tr`, else by the transform of length `2^k`; `r = 0` if there are none or
`16 (na + nb) > maxBytes`, which keeps `64 na` and `64 nb` small.
-/
@[inline, expose] public def nttParams (na nb : Nat) : Nat × Nat × Nat × Bool :=
  if (na + nb) * 16 ≤ maxBytes then nttSearch na nb (64 * (na + nb).toUInt64) 2 (0, 0, 0, false) 0
  else (0, 0, 0, false)

/-- `res[o + t] := s[t]` for `t < s.n`, within `res`. -/
@[expose] public def copyInto (res s : BigNat) (o t : USize) : BigNat :=
  if h : t < s.usize ∧ o + t < res.usize then
    have ht : t.toNat < s.n := by rw [← usize_toNat]; exact USize.lt_iff_toNat_lt.mp h.1
    have ho : (o + t).toNat < res.n := by rw [← usize_toNat]; exact USize.lt_iff_toNat_lt.mp h.2
    copyInto (res.set (o + t) ho (s.get t ht)) s o (t + 1)
  else res
termination_by s.n - t.toNat
decreasing_by
  have := USize.lt_iff_toNat_lt.mp h.1
  rw [usize_toNat] at this
  rw [toNat_succ_of_lt_size (by have := s.n_lt_size'; omega)]; omega

@[simp] public theorem n_copyInto (res s o t) : (copyInto res s o t).n = res.n := by
  fun_induction copyInto res s o t <;> simp_all

/-- The residues modulo `p_i`, …, `p_(r-1)` into `res` at `i L`. -/
@[inline, expose] public def convAll (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n) (sq : Bool) (bits : UInt64)
    (bw cx cy : USize) (k : Nat) (half : USize) (hL : half.toNat * 16 ≤ maxBytes) (h1 : 0 < half.toNat)
    (r : Nat) (res : BigNat) : Nat → BigNat
  | 0 => res
  | i + 1 =>
    convAll x xo nx hx y yo ny hy sq bits bw cx cy k half hL h1 r
      (copyInto res (convPrime (r - (i + 1)) x xo nx hx y yo ny hy sq bits bw cx cy k half hL h1)
        (USize.ofNat (r - (i + 1)) * (half + half)) 0) i

/-- The residues modulo `p_i`, …, `p_(r-1)` into `res` at `i L3`, by the truncated transform. -/
@[inline, expose] public def convAll3 (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n) (sq : Bool) (bits : UInt64)
    (bw : USize) (k : Nat) (half : USize) (hL : half.toNat * 16 ≤ maxBytes) (h1 : 1 < half.toNat)
    (r : Nat) (L3 : USize) (res : BigNat) : Nat → BigNat
  | 0 => res
  | i + 1 =>
    convAll3 x xo nx hx y yo ny hy sq bits bw k half hL h1 r L3
      (copyInto res (convPrime3 (r - (i + 1)) x xo nx hx y yo ny hy sq bits bw k half hL h1)
        (USize.ofNat (r - (i + 1)) * L3) 0) i

/--
The product of `x[xo, xo + nx)` and `y[yo, yo + ny)` by the truncated transform of length
`3 2^(k-2)`, in `nx + ny` words, or `none` if the sizes are out of range.
-/
@[inline, expose] public def nttMul3 (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n) (sq : Bool) (r k b : Nat) :
    Option BigNat :=
  let cx := nttCount nx.toNat b
  let cy := nttCount ny.toNat b
  if h : ntt3Fits nx.toNat ny.toNat r k b ∧ 2 ^ k * r * 16 ≤ maxBytes ∧
      (nx.toNat + ny.toNat) * 8 ≤ maxBytes then
    have hk : 2 ^ (k - 1) * 16 ≤ maxBytes := by
      have : 2 ^ (k - 1) ≤ 2 ^ k := Nat.pow_le_pow_right (by decide) (by omega)
      have : 2 ^ k * 16 ≤ 2 ^ k * r * 16 := Nat.mul_le_mul_right _ (Nat.le_mul_of_pos_right _ (by
        simp [ntt3Fits] at h; omega))
      omega
    have hsz : 2 ^ (k - 1) < USize.size := by have := maxBytes_lt; omega
    let half := USize.ofNat (2 ^ (k - 1))
    have ehalf : half.toNat = 2 ^ (k - 1) := USize.toNat_ofNat_of_lt' hsz
    have h1 : 1 < half.toNat := by
      rw [ehalf]; have : 4 ≤ k := by simp [ntt3Fits] at h; omega
      exact Nat.one_lt_two_pow (by omega)
    let L3 := USize.ofNat (3 * 2 ^ (k - 2))
    have hres : (2 ^ k * r) * 8 ≤ maxBytes := by omega
    have hrs : 2 ^ k * r < USize.size := by have := maxBytes_lt; omega
    let res := convAll3 x xo nx hx y yo ny hy sq b.toUInt64 (USize.ofNat b) k half
      (by rw [ehalf]; exact hk) h1 r L3
      (zeros (USize.ofNat (2 ^ k * r)) (by rw [USize.toNat_ofNat_of_lt' hrs]; exact hres)) r
    have hn : (nx + ny).toNat * 8 ≤ maxBytes := by
      rw [toNat_add_of_lt_size (by have := maxBytes_lt; omega)]; exact h.2.2
    some (hornerAll (garnerAll res L3 r 0) L3 (USize.ofNat (cx + cy - 1)) (USize.ofNat b)
      (zeros (nx + ny) hn) r)
  else none

/--
The product of `x[xo, xo + nx)` and `y[yo, yo + ny)` (of `x` with itself when `sq`) by the
transforms, in `nx + ny` words, or `none` if the sizes are out of range.
-/
@[expose] public def nttMul (x : BigNat) (xo nx : USize) (hx : xo.toNat + nx.toNat ≤ x.n)
    (y : BigNat) (yo ny : USize) (hy : yo.toNat + ny.toNat ≤ y.n) (sq : Bool) : Option BigNat :=
  let (r, k, b, tr) := nttParams nx.toNat ny.toNat
  if tr then nttMul3 x xo nx hx y yo ny hy sq r k b else
  let cx := nttCount nx.toNat b
  let cy := nttCount ny.toNat b
  if h : nttFits nx.toNat ny.toNat r k b ∧ 2 ^ k * r * 16 ≤ maxBytes ∧
      (nx.toNat + ny.toNat) * 8 ≤ maxBytes then
    have hk : 2 ^ (k - 1) * 16 ≤ maxBytes := by
      have : 2 ^ (k - 1) ≤ 2 ^ k := Nat.pow_le_pow_right (by decide) (by omega)
      have : 2 ^ k * 16 ≤ 2 ^ k * r * 16 := Nat.mul_le_mul_right _ (Nat.le_mul_of_pos_right _ (by
        simp [nttFits] at h; omega))
      omega
    have hsz : 2 ^ (k - 1) < USize.size := by have := maxBytes_lt; omega
    let half := USize.ofNat (2 ^ (k - 1))
    have ehalf : half.toNat = 2 ^ (k - 1) := USize.toNat_ofNat_of_lt' hsz
    have h1 : 0 < half.toNat := by rw [ehalf]; exact Nat.two_pow_pos _
    let L := half + half
    have hres : (2 ^ k * r) * 8 ≤ maxBytes := by omega
    have hrs : 2 ^ k * r < USize.size := by have := maxBytes_lt; omega
    let res := convAll x xo nx hx y yo ny hy sq b.toUInt64 (USize.ofNat b) (USize.ofNat cx)
      (USize.ofNat cy) k half (by rw [ehalf]; exact hk) h1 r
      (zeros (USize.ofNat (2 ^ k * r)) (by rw [USize.toNat_ofNat_of_lt' hrs]; exact hres)) r
    have hn : (nx + ny).toNat * 8 ≤ maxBytes := by
      rw [toNat_add_of_lt_size (by have := maxBytes_lt; omega)]; exact h.2.2
    some (hornerAll (garnerAll res L r 0) L (USize.ofNat (cx + cy - 1)) (USize.ofNat b)
      (zeros (nx + ny) hn) r)
  else none

/-! ## Products modulo `2^(64 N) - 1`

The cyclic convolution of length `L` of the coefficients of `x` and `y` gives the product modulo
`2^(bits L) - 1` from operands below `2^(bits L)`, at the cost of a product of `bits L / 64` words
rather than of `x.n + y.n`.
-/

/--
Whether `r` primes, length `2^k` and `bits`-bit coefficients fit a cyclic product modulo
`2^(bits 2^k) - 1`: one more bit than `nttFits`, as each coefficient of the product is the sum of
two coefficients of the linear convolution.
-/
@[inline, expose] public def nttCycFits (r k bits : Nat) : Bool :=
  3 ≤ r && r ≤ nttPrimes && 6 ≤ k && k ≤ 32 && 0 < bits && bits ≤ 124 &&
    2 * bits + k + 2 ≤ 62 * r

/-- The least number of primes, from `3`, for which a cyclic product fits, or `0`. -/
@[inline, expose] public def nttCycPrimesFor (k bits : Nat) : Nat :=
  if nttCycFits 3 k bits then 3 else if nttCycFits 4 k bits then 4 else 0

/--
The search over the lengths `2^k, …, 2^32` for the least work `r 2^k (k + 4)`, in `UInt64`s as
`nttSearch`, for `s = 64 n` bits.
-/
@[expose] public def nttCycSearch (s : UInt64) (k : Nat) (best : Nat × Nat × Nat) (cost : UInt64) :
    Nat × Nat × Nat :=
  if k ≤ 32 then
    let L : UInt64 := 1 <<< k.toUInt64
    let b := (s + L - 1) / L
    let bits := if b ≤ 124 then b.toNat else 0
    let r := nttCycPrimesFor k bits
    let c := nttWork r k false
    if r ≠ 0 ∧ (cost = 0 ∨ c < cost) then nttCycSearch s (k + 1) (r, k, bits) c
    else nttCycSearch s (k + 1) best cost
  else best
termination_by 33 - k

/--
`(r, k, bits)`: the parameters of a cyclic product modulo `2^(bits 2^k) - 1` with
`64 n ≤ bits 2^k`, or `r = 0`.
-/
@[inline, expose] public def nttCycParams (n : Nat) : Nat × Nat × Nat :=
  nttCycSearch (64 * n.toUInt64) 6 (0, 0, 0) 0

/--
A number congruent to `x y` modulo `2^(bits 2^k) - 1`, for `x` and `y` below `2^(bits 2^k)`, by
the cyclic convolution of length `2^k` modulo `r` primes; `none` if the parameters do not fit.
-/
@[expose] public def nttMulCyc (x y : BigNat) (r k bits : Nat) : Option BigNat :=
  let cx := nttCount x.n bits
  let cy := nttCount y.n bits
  if h : nttCycFits r k bits ∧ 0 < x.n ∧ 0 < y.n ∧ cx ≤ 2 ^ k ∧ cy ≤ 2 ^ k ∧
      2 ^ k * r * 16 ≤ maxBytes ∧ (bits * 2 ^ k / 64 + 4) * 8 ≤ maxBytes then
    have hk : 2 ^ (k - 1) * 16 ≤ maxBytes := by
      have : 2 ^ (k - 1) ≤ 2 ^ k := Nat.pow_le_pow_right (by decide) (by omega)
      have : 2 ^ k * 16 ≤ 2 ^ k * r * 16 := Nat.mul_le_mul_right _ (Nat.le_mul_of_pos_right _ (by
        simp [nttCycFits] at h; omega))
      omega
    have hsz : 2 ^ (k - 1) < USize.size := by have := maxBytes_lt; omega
    let half := USize.ofNat (2 ^ (k - 1))
    have ehalf : half.toNat = 2 ^ (k - 1) := USize.toNat_ofNat_of_lt' hsz
    have h1 : 0 < half.toNat := by rw [ehalf]; exact Nat.two_pow_pos _
    let L := half + half
    have hres : (2 ^ k * r) * 8 ≤ maxBytes := by omega
    have hrs : 2 ^ k * r < USize.size := by have := maxBytes_lt; omega
    let res := convAll x 0 x.usize (by simp [usize_toNat]) y 0 y.usize (by simp [usize_toNat])
      false bits.toUInt64 (USize.ofNat bits) (USize.ofNat cx) (USize.ofNat cy) k half
      (by rw [ehalf]; exact hk) h1 r
      (zeros (USize.ofNat (2 ^ k * r)) (by rw [USize.toNat_ofNat_of_lt' hrs]; exact hres)) r
    have hw : (bits * 2 ^ k / 64 + 4) < USize.size := by have := maxBytes_lt; omega
    some (hornerAll (garnerAll res L r 0) L L (USize.ofNat bits)
      (zeros (USize.ofNat (bits * 2 ^ k / 64 + 4))
        (by rw [USize.toNat_ofNat_of_lt' hw]; exact h.2.2.2.2.2.2)) r).normalize
  else none

end Lean.Runtime.Big
