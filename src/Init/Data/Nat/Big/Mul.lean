/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Sebastian Ullrich
-/
module

prelude
public import Init.Data.Nat.Big.Mul.Basecase
public import Init.Data.Nat.Big.Mul.Toom
public import Init.Data.Nat.Big.Ntt
import all Init.Data.ByteArray.Extra

/-!
# Big natural numbers: multiplication

The choice of the multiplication algorithm by operand sizes, `mulInto`: schoolbook
(`Init.Data.Nat.Big.Mul.Basecase`), Karatsuba, Toom-3 and Toom-4 (`Init.Data.Nat.Big.Mul.Toom`) or
the transforms (`Init.Data.Nat.Big.Ntt`), with squares detected; and powers. The thresholds are in
`Init.Data.Nat.Big.Tuning`.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Multiplication -/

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
@[inline, expose] public def nttThreshold : USize := 1150

/-- Squares of at least this many digits use the transforms. -/
@[inline, expose] public def sqrNttThreshold : USize := 1200

public theorem karatsubaThreshold_toNat : karatsubaThreshold.toNat = 32 := usize_lit_toNat 32 (by decide)

public theorem toom3Threshold_toNat : toom3Threshold.toNat = 250 := usize_lit_toNat 250 (by decide)

public theorem sqrKaratsubaThreshold_toNat : sqrKaratsubaThreshold.toNat = 80 :=
  usize_lit_toNat 80 (by decide)

public theorem toom4Threshold_toNat : toom4Threshold.toNat = 600 := usize_lit_toNat 600 (by decide)

public theorem sqrToom4Threshold_toNat : sqrToom4Threshold.toNat = 700 := usize_lit_toNat 700 (by decide)

public theorem sqrToom3Threshold_toNat : sqrToom3Threshold.toNat = 450 := usize_lit_toNat 450 (by decide)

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
