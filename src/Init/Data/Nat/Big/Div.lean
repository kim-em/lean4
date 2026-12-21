/-
Copyright (c) 2026 Lean FRO, LLC. All rights reserved.
Released under Apache 2.0 license as described in the file LICENSE.
Authors: Sebastian Ullrich
-/
module

prelude
public import Init.Data.Nat.Big.Div.Barrett
import all Init.Data.ByteArray.Extra

/-!
# Big natural numbers: division

The choice of the division algorithm by operand sizes for `divMod` and `div`: long division
(`Init.Data.Nat.Big.Div.Basecase`), divide and conquer (`Init.Data.Nat.Big.Div.DC`) or Barrett's
division (`Init.Data.Nat.Big.Div.Barrett`); and modular powers. The thresholds are in
`Init.Data.Nat.Big.Tuning`.
-/

set_option compiler.extract_closed false

namespace Lean.Runtime.Big

open BigNat

/-! ## Quotient and remainder -/

/--
The number of divisor digits from which `divMod` uses Barrett's division, for quotients of at least
`3 / 5` as many digits, and `div` for quotients of at least twice as many digits.
-/
@[expose] public def muDigits : Nat := 2500

/--
The number of divisor digits from which `div` uses Barrett's division for quotients of at least as
many digits; below, divide and conquer without the last remainder is as fast.
-/
@[expose] public def muQDigits : Nat := 4000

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

end Lean.Runtime.Big
