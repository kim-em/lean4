module

import all Init.Data.ByteArray.Basic
import all Init.Data.ByteArray.Extra
import all Init.Data.UInt.Log2
import all Init.Data.Fin.Log2
public import Verif.Init.Data.Nat.Big.Bits

/-!
Correctness of the square root of `BigNat`s, `sqrtBig`: it computes `Nat.sqrt` (`sqrtBig_spec`), and
it never runs out of memory (`sqrtBig_ok`).

The facts about `Nat.sqrt` and Zimmermann's step (`karatsuba_sqrt`) are adapted from
François G. Dorais's lean4-mpn (`MPN/Generic/Sqrt.lean`, Apache 2.0).
-/

namespace Lean.Runtime.Big

/-! ## Facts about `Nat.sqrt` -/

/-- `⌊√N⌋` is the `r` with `r² ≤ N < (r + 1)²`. -/
public theorem eq_sqrt {r N : Nat} (h₁ : r * r ≤ N) (h₂ : N < (r + 1) * (r + 1)) :
    r = Nat.sqrt N := by
  have s₁ := Nat.sqrt_le N
  have s₂ := Nat.lt_succ_sqrt N
  rcases Nat.lt_trichotomy r (Nat.sqrt N) with h | h | h
  · have := Nat.mul_self_le_mul_self (show r + 1 ≤ Nat.sqrt N by lia)
    lia
  · exact h
  · have := Nat.mul_self_le_mul_self (show Nat.sqrt N + 1 ≤ r by lia)
    simp only [Nat.succ_eq_add_one] at s₂
    lia

/-- `x ≤ ⌊√N⌋` when `x² ≤ N`. -/
public theorem le_sqrt_of {x N : Nat} (h : x * x ≤ N) : x ≤ Nat.sqrt N := by
  refine Nat.le_of_not_lt fun hlt => ?_
  have := Nat.mul_self_le_mul_self (show Nat.sqrt N + 1 ≤ x from hlt)
  have := Nat.lt_succ_sqrt N
  simp only [Nat.succ_eq_add_one] at this
  lia

/-- The root of a value below `P²` is below `P`. -/
public theorem sqrt_lt_of {N P : Nat} (h : N < P * P) : Nat.sqrt N < P := by
  refine Nat.lt_of_not_le fun hge => ?_
  have := Nat.mul_self_le_mul_self hge
  have := Nat.sqrt_le N
  lia

/-- One step of Newton's iteration stays at or above `s` when `s² ≤ N`, by AM-GM. -/
public theorem le_newton {x s N : Nat} (hx : 0 < x) (hs : s * s ≤ N) :
    s ≤ (x + N / x) / 2 := by
  refine Nat.le_of_not_lt fun hlt => ?_
  have hN : N < x * (N / x + 1) := Nat.lt_mul_div_succ N hx
  generalize N / x = q at *
  have h2 : x + q + 1 ≤ 2 * s := by lia
  have h3 := Nat.mul_self_le_mul_self h2
  -- `4 x (q + 1) ≤ (x + q + 1)²`, since their difference is a square.
  have h4 : 4 * (x * (q + 1)) ≤ (x + q + 1) * (x + q + 1) := by
    have e : ((x : Int) + q + 1) * ((x : Int) + q + 1) - 4 * ((x : Int) * (q + 1)) =
        ((x : Int) - (q + 1)) * ((x : Int) - (q + 1)) := by grind
    have hsq : 0 ≤ ((x : Int) - (q + 1)) * ((x : Int) - (q + 1)) := by
      rcases Int.le_total 0 ((x : Int) - (q + 1)) with h | h
      · exact Int.mul_nonneg h h
      · exact Int.mul_nonneg_of_nonpos_of_nonpos h h
    have h : ((4 * (x * (q + 1)) : Nat) : Int) ≤ (((x + q + 1) * (x + q + 1) : Nat) : Int) := by
      push_cast; lia
    exact_mod_cast h
  have : 2 * s * (2 * s) = 4 * (s * s) := by rw [Nat.mul_mul_mul_comm]
  lia

/-- The remainder of the root is at most twice the root. -/
public theorem sqrt_rem_le (N : Nat) : N - Nat.sqrt N * Nat.sqrt N ≤ 2 * Nat.sqrt N := by
  have := Nat.lt_succ_sqrt N
  simp only [Nat.succ_eq_add_one, Nat.add_mul, Nat.mul_add, Nat.mul_one, Nat.one_mul] at this
  lia

/-- Normalizing by `4ᶜ`: `⌊√(a 4ᶜ)⌋ / 2ᶜ = ⌊√a⌋`. -/
public theorem sqrt_mul_four_pow (a c : Nat) :
    Nat.sqrt (a * 2 ^ (2 * c)) / 2 ^ c = Nat.sqrt a := by
  have h₁ := Nat.sqrt_le a
  have h₂ := Nat.lt_succ_sqrt a
  simp only [Nat.succ_eq_add_one] at h₂
  generalize Nat.sqrt a = t at *
  have hP : 2 ^ (2 * c) = 2 ^ c * 2 ^ c := by rw [← Nat.pow_add]; congr 1; lia
  have hlo : t * 2 ^ c ≤ Nat.sqrt (a * 2 ^ (2 * c)) := le_sqrt_of (by
    rw [hP]
    have := Nat.mul_le_mul_right (2 ^ c * 2 ^ c) h₁
    calc t * 2 ^ c * (t * 2 ^ c) = t * t * (2 ^ c * 2 ^ c) := by
          rw [Nat.mul_mul_mul_comm]
      _ ≤ a * (2 ^ c * 2 ^ c) := this)
  have hhi : Nat.sqrt (a * 2 ^ (2 * c)) < (t + 1) * 2 ^ c := by
    apply sqrt_lt_of
    rw [hP]
    have := Nat.mul_lt_mul_of_pos_right h₂ (show 0 < 2 ^ c * 2 ^ c from
      Nat.mul_pos (Nat.two_pow_pos _) (Nat.two_pow_pos _))
    calc a * (2 ^ c * 2 ^ c) < (t + 1) * (t + 1) * (2 ^ c * 2 ^ c) := this
      _ = (t + 1) * 2 ^ c * ((t + 1) * 2 ^ c) := by rw [Nat.mul_mul_mul_comm]
  apply Nat.le_antisymm
  · rw [Nat.div_le_iff_le_mul_add_pred (Nat.two_pow_pos _)]
    have := Nat.two_pow_pos c
    rw [Nat.add_mul, Nat.one_mul] at hhi
    lia
  · exact (Nat.le_div_iff_mul_le (Nat.two_pow_pos _)).2 hlo

/-! ## Zimmermann's step -/

/--
Zimmermann's Karatsuba square root step, as in GMP's `mpn_dc_sqrtrem`: for `N = N' B² + a₁ B + a₀`
with `a₁, a₀ < B` and `B ≤ 2 t`, where `t = ⌊√N'⌋`, the quotient `q` and the remainder `u` of
`(N' - t²) B + a₁` by `2 t` give `s = t B + q` and `U = u B + a₀`; then `q ≤ B`, `⌊√N⌋ < (t + 1) B`,
and `⌊√N⌋` is `s` with the remainder `U - q²` when `q² ≤ U`, and `s - 1` with the remainder
`U + 2 s - 1 - q²` otherwise.
-/
public theorem karatsuba_sqrt {B N' a₁ a₀ t q u : Nat} (ht : t = Nat.sqrt N')
    (ha₁ : a₁ < B) (ha₀ : a₀ < B) (hs : B ≤ 2 * t)
    (hq : q = ((N' - t * t) * B + a₁) / (2 * t)) (hu : u = ((N' - t * t) * B + a₁) % (2 * t)) :
    q ≤ B ∧ Nat.sqrt (N' * B * B + a₁ * B + a₀) < (t + 1) * B ∧
    (q * q ≤ u * B + a₀ →
      Nat.sqrt (N' * B * B + a₁ * B + a₀) = t * B + q ∧
        N' * B * B + a₁ * B + a₀ - (t * B + q) * (t * B + q) = u * B + a₀ - q * q) ∧
    (u * B + a₀ < q * q →
      Nat.sqrt (N' * B * B + a₁ * B + a₀) = t * B + q - 1 ∧
        N' * B * B + a₁ * B + a₀ - (t * B + q - 1) * (t * B + q - 1) =
          u * B + a₀ + (2 * (t * B + q) - 1) - q * q ∧
        1 ≤ q ∧ q * q ≤ u * B + a₀ + (2 * (t * B + q) - 1)) := by
  subst hq hu
  have h₁ := Nat.sqrt_le N'
  have h₂ := Nat.lt_succ_sqrt N'
  simp only [Nat.succ_eq_add_one] at h₂
  rw [← ht] at h₁ h₂
  have hr : N' - t * t ≤ 2 * t := by
    rw [Nat.add_mul, Nat.mul_add, Nat.mul_one, Nat.one_mul] at h₂; lia
  have ht0 : 0 < 2 * t := by lia
  have hdm := Nat.div_add_mod ((N' - t * t) * B + a₁) (2 * t)
  have hu := Nat.mod_lt ((N' - t * t) * B + a₁) ht0
  generalize ((N' - t * t) * B + a₁) / (2 * t) = q at *
  generalize ((N' - t * t) * B + a₁) % (2 * t) = u at *
  generalize hR : N' - t * t = r at *
  have hN' : N' = t * t + r := by lia
  subst hN'
  have hqB : q ≤ B := by
    refine Nat.le_of_not_lt fun hlt => ?_
    have := Nat.mul_le_mul_left (2 * t) (show B + 1 ≤ q from hlt)
    have := Nat.mul_le_mul_right B hr
    have := Nat.mul_le_mul_left (2 * t) hs
    rw [Nat.mul_add, Nat.mul_one] at *
    lia
  -- the root is below `(t + 1) B`
  have hlt : Nat.sqrt ((t * t + r) * B * B + a₁ * B + a₀) < (t + 1) * B := by
    apply sqrt_lt_of
    have hr' : r + 1 ≤ 2 * t + 1 := by lia
    have e : (t + 1) * B * ((t + 1) * B) = (t * t + 2 * t + 1) * B * B := by grind
    rw [e]
    have : (t * t + r + 1) * B * B ≤ (t * t + 2 * t + 1) * B * B :=
      Nat.mul_le_mul_right B (Nat.mul_le_mul_right B (by lia))
    have : a₁ * B + a₀ < B * B := by
      have := Nat.mul_le_mul_right B (show a₁ + 1 ≤ B by lia)
      rw [Nat.add_mul, Nat.one_mul] at this
      lia
    have e2 : (t * t + r + 1) * B * B = (t * t + r) * B * B + B * B := by grind
    lia
  refine ⟨hqB, hlt, ?_⟩
  -- `N + q² = s² + U`.
  have key : (t * t + r) * B * B + a₁ * B + a₀ + q * q =
      (t * B + q) * (t * B + q) + (u * B + a₀) := by
    have e : r * B + a₁ = 2 * t * q + u := by lia
    have e' : (r * B + a₁) * B = (2 * t * q + u) * B := by rw [e]
    grind
  have hq2 : q * q ≤ B * B := Nat.mul_self_le_mul_self hqB
  have hBs : B * B ≤ 2 * t * B := Nat.mul_le_mul_right B hs
  have huB : u * B + a₀ < 2 * t * B := by
    have := Nat.mul_le_mul_right B (show u + 1 ≤ 2 * t from hu)
    rw [Nat.add_mul, Nat.one_mul] at this
    lia
  generalize (t * t + r) * B * B + a₁ * B + a₀ = N at *
  constructor
  · intro hle
    refine ⟨(eq_sqrt (by lia) ?_).symm, by lia⟩
    have : (t * B + q + 1) * (t * B + q + 1) =
        (t * B + q) * (t * B + q) + 2 * (t * B) + 2 * q + 1 := by grind
    have : 2 * (t * B) = 2 * t * B := by rw [Nat.mul_assoc]
    lia
  · intro hlt
    have hq1 : 1 ≤ q := by
      rcases Nat.eq_zero_or_pos q with h | h
      · subst h; simp at hlt
      · exact h
    have e : (t * B + q - 1) * (t * B + q - 1) + 2 * (t * B + q) =
        (t * B + q) * (t * B + q) + 1 := by
      obtain ⟨p, hp⟩ : ∃ p, t * B + q = p + 1 := ⟨t * B + q - 1, by lia⟩
      rw [hp, Nat.add_sub_cancel]
      grind
    have : 2 * (t * B) = 2 * t * B := by rw [Nat.mul_assoc]
    refine ⟨(eq_sqrt (by lia) ?_).symm, by lia, hq1, by lia⟩
    rw [Nat.sub_add_cancel (by lia)]
    lia

/-- The three parts of `N` at `B²` and `B`. -/
public theorem split3 (N B : Nat) : N = N / (B * B) * B * B + N / B % B * B + N % B := by
  have h1 := Nat.div_add_mod N B
  have h2 := Nat.div_add_mod (N / B) B
  rw [Nat.div_div_eq_div_mul] at h2
  generalize N / (B * B) = c at *
  generalize N / B % B = b at *
  generalize N % B = a at *
  generalize N / B = d at *
  subst h2 h1
  grind

/-- The quotient and remainder by `2 t` from those by `t`. -/
public theorem divmod_two_mul (X t : Nat) (ht : 0 < t) :
    X / (2 * t) = X / t / 2 ∧ X % (2 * t) = X % t + X / t % 2 * t := by
  have h1 := Nat.div_add_mod X t
  have h2 := Nat.div_add_mod (X / t) 2
  have h3 := Nat.mod_lt X ht
  have h4 := Nat.mod_lt (X / t) (show 0 < 2 by decide)
  generalize X / t = Q at *
  generalize X % t = R at *
  generalize Q / 2 = q at *
  generalize Q % 2 = b at *
  subst h1
  have e : t * (2 * q + b) + R = (2 * t) * q + (R + b * t) := by grind
  have hlt : R + b * t < 2 * t := by
    have : b * t ≤ 1 * t := Nat.mul_le_mul_right t (by lia)
    lia
  rw [← h2, e, Nat.mul_add_div (by lia), Nat.div_eq_of_lt hlt, Nat.mul_add_mod,
    Nat.mod_eq_of_lt hlt]
  simp

/-! ## Words -/

public theorem toNat_mul_of_lt (a b : UInt64) (h : a.toNat * b.toNat < 2 ^ 64) :
    (a * b).toNat = a.toNat * b.toNat := by
  rw [UInt64.toNat_mul, Nat.mod_eq_of_lt h]

public theorem toNat_add_of_lt' (a b : UInt64) (h : a.toNat + b.toNat < 2 ^ 64) :
    (a + b).toNat = a.toNat + b.toNat := by
  rw [UInt64.toNat_add, Nat.mod_eq_of_lt h]

public theorem toNat_sub_of_le' (a b : UInt64) (h : b.toNat ≤ a.toNat) :
    (a - b).toNat = a.toNat - b.toNat :=
  UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.mpr h)

public theorem toNat_shiftLeft' (a b : UInt64) (hb : b.toNat < 64) :
    (a <<< b).toNat = a.toNat * 2 ^ b.toNat % 2 ^ 64 := by
  rw [UInt64.toNat_shiftLeft, Nat.mod_eq_of_lt hb, Nat.shiftLeft_eq]

public theorem toNat_shiftRight' (a b : UInt64) (hb : b.toNat < 64) :
    (a >>> b).toNat = a.toNat / 2 ^ b.toNat := by
  rw [UInt64.toNat_shiftRight, Nat.mod_eq_of_lt hb, Nat.shiftRight_eq_div_pow]

/-- `x * x ≤ n` as `isqrtLoop` tests it. -/
public theorem sq_le_iff (n x : UInt64) :
    (x.mulHi x == 0 && x * x ≤ n) = true ↔ x.toNat * x.toNat ≤ n.toNat := by
  have hm := UInt64.toNat_mulHi_mul_add x x
  have hn := n.toNat_lt
  constructor
  · intro h
    simp only [Bool.and_eq_true, beq_iff_eq, decide_eq_true_eq] at h
    rw [h.1] at hm
    have := UInt64.le_iff_toNat_le.mp h.2
    simp only [UInt64.toNat_zero, Nat.zero_mul, Nat.zero_add] at hm
    omega
  · intro h
    have h0 : (x.mulHi x).toNat = 0 := by
      rcases Nat.eq_zero_or_pos (x.mulHi x).toNat with e | e
      · exact e
      · have : 2 ^ 64 ≤ (x.mulHi x).toNat * 2 ^ 64 := Nat.le_mul_of_pos_left _ e
        omega
    have h1 : x.mulHi x = 0 := UInt64.toNat_inj.mp (by rw [h0]; rfl)
    simp only [h1, Bool.and_eq_true, beq_self_eq_true, decide_eq_true_eq, true_and]
    apply UInt64.le_iff_toNat_le.mpr
    omega

/-- Newton's iteration from `x ≥ ⌊√n⌋` computes `⌊√n⌋` if `x` leaves room for a carry. -/
public theorem isqrtLoop_spec (n x : UInt64) (hx : Nat.sqrt n.toNat ≤ x.toNat)
    (hb : x.toNat + 2 < 2 ^ 63) : (isqrtLoop n x).toNat = Nat.sqrt n.toNat := by
  fun_induction isqrtLoop n x with
  | case1 x h =>
    exact Nat.le_antisymm (le_sqrt_of ((sq_le_iff n x).mp h)) hx
  | case2 x h ih =>
    have hlt := isqrtLoop_dec h
    have hnot : ¬ x.toNat * x.toNat ≤ n.toNat := fun h' => h ((sq_le_iff n x).mpr h')
    have hx0 : 0 < x.toNat := by
      rcases Nat.eq_zero_or_pos x.toNat with e | e
      · rw [e] at hnot; simp at hnot
      · exact e
    -- `n / x ≤ x + 2`, so that `x + n / x` does not overflow
    have hs := Nat.lt_succ_sqrt n.toNat
    simp only [Nat.succ_eq_add_one] at hs
    have hs' : n.toNat < (x.toNat + 1) * (x.toNat + 1) :=
      Nat.lt_of_lt_of_le hs (Nat.mul_self_le_mul_self (by omega))
    have hq : n.toNat / x.toNat ≤ x.toNat + 2 := by
      apply Nat.div_le_of_le_mul
      have : (x.toNat + 1) * (x.toNat + 1) = x.toNat * (x.toNat + 2) + 1 := by grind
      omega
    have hnext : ((x + n / x) >>> 1).toNat = (x.toNat + n.toNat / x.toNat) / 2 := by
      rw [toNat_shiftRight' _ _ (by decide), toNat_add_of_lt' _ _ (by rw [UInt64.toNat_div]; omega),
        UInt64.toNat_div]
      rfl
    apply ih
    · rw [hnext]; exact le_newton hx0 (Nat.sqrt_le _)
    · omega

public theorem sqrt_zero_one (n : Nat) (h : n ≤ 1) : Nat.sqrt n = n := by
  unfold Nat.sqrt; simp [h]

/-- `isqrtWord` computes `Nat.sqrt`. -/
public theorem isqrtWord_spec (n : UInt64) : (isqrtWord n).toNat = Nat.sqrt n.toNat := by
  unfold isqrtWord
  split
  · next h => rw [sqrt_zero_one _ (UInt64.le_iff_toNat_le.mp h)]
  · next h =>
    have h2 : 2 ≤ n.toNat := by have := UInt64.lt_iff_toNat_lt.mp (UInt64.not_le.mp h); simp at this; omega
    have hn0 : n.toNat ≠ 0 := by omega
    have hL1 : 1 ≤ Nat.log2 n.toNat := (Nat.le_log2 hn0).mpr (by simpa using h2)
    have hL2 : Nat.log2 n.toNat < 64 := (Nat.log2_lt hn0).mpr n.toNat_lt
    have hm : ((n.log2 + 1) >>> 1).toNat = (Nat.log2 n.toNat + 1) / 2 := by
      rw [toNat_shiftRight' _ _ (by decide), toNat_add_of_lt' _ _ (by rw [UInt64.toNat_log2']; simp; omega),
        UInt64.toNat_log2']
      rfl
    generalize hM : (n.log2 + 1) >>> 1 = m at hm
    generalize hk : (Nat.log2 n.toNat + 1) / 2 = k at hm
    have hk1 : 1 ≤ k := by omega
    have hk2 : k ≤ 32 := by omega
    have hp : ((1 : UInt64) <<< m).toNat = 2 ^ k := by
      rw [toNat_shiftLeft' _ _ (by omega), hm]
      simp only [UInt64.toNat_one, Nat.one_mul]
      exact Nat.mod_eq_of_lt (Nat.pow_lt_pow_right (by decide) (by omega))
    have hpk : 2 ^ k ≤ 2 ^ 32 := Nat.pow_le_pow_right (by decide) hk2
    have hd : (n >>> m).toNat = n.toNat / 2 ^ k := by rw [toNat_shiftRight' _ _ (by omega), hm]
    have hd2 : n.toNat / 2 ^ k ≤ n.toNat / 2 :=
      Nat.div_le_div_left (by have := Nat.pow_le_pow_right (show 0 < 2 by decide) hk1; simpa using this)
        (by decide)
    have hn := n.toNat_lt
    have hx : ((((1 : UInt64) <<< m) + (n >>> m)) >>> 1).toNat = (2 ^ k + n.toNat / 2 ^ k) / 2 := by
      rw [toNat_shiftRight' _ _ (by decide), toNat_add_of_lt' _ _ (by rw [hp, hd]; omega), hp, hd]
      rfl
    apply isqrtLoop_spec
    · rw [hx]; exact le_newton (Nat.two_pow_pos k) (Nat.sqrt_le _)
    · rw [hx]; omega

/-- The two-word remainder `N - s²` of `sqrtRem2`, for `s² ≤ N`. -/
public theorem sub_sq2_spec (hi lo s : UInt64)
    (hle : s.toNat * s.toNat ≤ hi.toNat * 2 ^ 64 + lo.toNat) :
    (lo - s * s).toNat + (hi - s.mulHi s - (if lo < s * s then 1 else 0)).toNat * 2 ^ 64 =
      hi.toNat * 2 ^ 64 + lo.toNat - s.toNat * s.toNat := by
  have hm := UInt64.toNat_mulHi_mul_add s s
  have hlo := lo.toNat_lt
  have hhi := hi.toNat_lt
  generalize s * s = pl at *
  generalize s.mulHi s = ph at *
  have hpl := pl.toNat_lt
  have hph := ph.toNat_lt
  generalize s.toNat * s.toNat = P at *
  split
  · next hb =>
    have hb' := UInt64.lt_iff_toNat_lt.mp hb
    have h1 : (lo - pl).toNat = lo.toNat + 2 ^ 64 - pl.toNat := by
      rw [UInt64.toNat_sub]; omega
    have h2 : (hi - ph - 1).toNat = hi.toNat - ph.toNat - 1 := by
      rw [toNat_sub_of_le' _ _ (by rw [toNat_sub_of_le' _ _ (by omega)]; simp; omega),
        toNat_sub_of_le' _ _ (by omega)]
      simp
    rw [h1, h2]; omega
  · next hb =>
    have hb' := UInt64.le_iff_toNat_le.mp (UInt64.not_lt.mp hb)
    have h1 : (lo - pl).toNat = lo.toNat - pl.toNat := toNat_sub_of_le' _ _ hb'
    have h2 : (hi - ph - 0).toNat = hi.toNat - ph.toNat := by
      rw [UInt64.sub_zero, toNat_sub_of_le' _ _ (by omega)]
    rw [h1, h2]; omega

public theorem or_shift32 (r a : UInt64) (ha : a.toNat < 2 ^ 32) :
    ((r <<< 32) ||| a).toNat = r.toNat % 2 ^ 32 * 2 ^ 32 + a.toNat := by
  rw [UInt64.toNat_or, toNat_shiftLeft' _ _ (by decide)]
  simp only [UInt64.reduceToNat]
  rw [show (2 : Nat) ^ 64 = 2 ^ 32 * 2 ^ 32 by rfl, Nat.mul_mod_mul_right,
    ByteArray.or_shift_eq_add _ _ _ ha]

/-- `sqrtRem2` computes the root and the remainder of a double word with one of its top two bits set. -/
public theorem sqrtRem2_spec (hi lo : UInt64) (h : 2 ^ 62 ≤ hi.toNat) :
    (sqrtRem2 hi lo).1.toNat = Nat.sqrt (hi.toNat * 2 ^ 64 + lo.toNat) ∧
      (sqrtRem2 hi lo).2.1.toNat + (sqrtRem2 hi lo).2.2.toNat * 2 ^ 64 =
        hi.toNat * 2 ^ 64 + lo.toNat -
          Nat.sqrt (hi.toNat * 2 ^ 64 + lo.toNat) * Nat.sqrt (hi.toNat * 2 ^ 64 + lo.toNat) := by
  have hhi := hi.toNat_lt
  have hlo := lo.toNat_lt
  have hsub := sub_sq2_spec hi lo
  generalize hN : hi.toNat * 2 ^ 64 + lo.toNat = N at hsub ⊢
  have hsplit : N =
      hi.toNat * 2 ^ 32 * 2 ^ 32 + lo.toNat / 2 ^ 32 * 2 ^ 32 + lo.toNat % 2 ^ 32 := by
    have := Nat.div_add_mod lo.toNat (2 ^ 32)
    rw [← hN, Nat.mul_assoc, ← Nat.pow_add, Nat.add_assoc, Nat.mul_comm (lo.toNat / 2 ^ 32), this]
  clear hN
  -- the root `t` of `hi`
  have hx0 : ∀ x : UInt64, x = (if hi ≥ 0x8000000000000000 then (0x80000000 : UInt64) + (hi >>> 33)
      else (0x40000000 : UInt64) + (hi >>> 32)) →
      Nat.sqrt hi.toNat ≤ x.toNat ∧ x.toNat + 2 < 2 ^ 63 := by
    intro x hx
    subst hx
    split
    · rw [toNat_add_of_lt' _ _ (by rw [toNat_shiftRight' _ _ (by decide)]; simp; omega),
        toNat_shiftRight' _ _ (by decide)]
      simp only [UInt64.reduceToNat]
      refine ⟨?_, by omega⟩
      have := le_newton (x := 2 ^ 32) (N := hi.toNat) (by decide) (Nat.sqrt_le _)
      have e : hi.toNat / 8589934592 = hi.toNat / 2 ^ 32 / 2 := by
        rw [Nat.div_div_eq_div_mul]
      omega
    · rw [toNat_add_of_lt' _ _ (by rw [toNat_shiftRight' _ _ (by decide)]; simp; omega),
        toNat_shiftRight' _ _ (by decide)]
      simp only [UInt64.reduceToNat]
      refine ⟨?_, by omega⟩
      have := le_newton (x := 2 ^ 31) (N := hi.toNat) (by decide) (Nat.sqrt_le _)
      omega
  unfold sqrtRem2
  dsimp only
  generalize hX0 : (if hi ≥ 0x8000000000000000 then (0x80000000 : UInt64) + (hi >>> 33)
      else (0x40000000 : UInt64) + (hi >>> 32)) = x0
  obtain ⟨hx1, hx2⟩ := hx0 x0 hX0.symm
  have ht := isqrtLoop_spec hi x0 hx1 hx2
  clear hx0 hX0 hx1 hx2
  generalize isqrtLoop hi x0 = t at ht
  have htl : 2 ^ 31 ≤ t.toNat := by rw [ht]; exact le_sqrt_of (by simpa using h)
  have htu : t.toNat < 2 ^ 32 := by rw [ht]; exact sqrt_lt_of (by simpa using hhi)
  have htt : (t * t).toNat = t.toNat * t.toNat := toNat_mul_of_lt _ _ (by
    have := Nat.mul_lt_mul'' htu htu; simpa using this)
  have hsq := Nat.sqrt_le hi.toNat
  have hrem := sqrt_rem_le hi.toNat
  rw [← ht] at hsq hrem
  have hr : (hi - t * t).toNat = hi.toNat - t.toNat * t.toNat := by
    rw [toNat_sub_of_le' _ _ (by rw [htt]; exact hsq), htt]
  generalize hi - t * t = r at hr
  have hd : (t <<< 1).toNat = 2 * t.toNat := by
    rw [toNat_shiftLeft' _ _ (by decide)]; simp; omega
  generalize t <<< 1 = d at hd
  -- `X = r 2^32 + lo / 2^32 = xh 2^64 + xl`
  have ha1 : (lo >>> 32).toNat = lo.toNat / 2 ^ 32 := toNat_shiftRight' _ _ (by decide)
  have hxl : ((r <<< 32) ||| (lo >>> 32)).toNat = r.toNat % 2 ^ 32 * 2 ^ 32 + lo.toNat / 2 ^ 32 := by
    rw [or_shift32 _ _ (by rw [ha1]; omega), ha1]
  generalize (r <<< 32) ||| (lo >>> 32) = xl at hxl
  have hxh : (r >>> 32).toNat = r.toNat / 2 ^ 32 := toNat_shiftRight' _ _ (by decide)
  have hxhd : (r >>> 32).toNat < d.toNat := by rw [hxh, hd]; omega
  have hX : (r >>> 32).toNat * 2 ^ 64 + xl.toNat =
      (hi.toNat - t.toNat * t.toNat) * 2 ^ 32 + lo.toNat / 2 ^ 32 := by
    rw [hxh, hxl, ← hr]
    have := Nat.div_add_mod r.toNat (2 ^ 32)
    omega
  have hq := UInt64.toNat_divWide (lo := xl) hxhd
  have hu := UInt64.toNat_sub_mul_divWide (lo := xl) hxhd
  rw [hX, hd] at hq hu
  generalize UInt64.divWide (r >>> 32) xl d = q at hq hu
  generalize hU : xl - q * d = u at hu
  -- Zimmermann's step with `B = 2^32`
  obtain ⟨hqB, hlt, k₁, k₂⟩ := karatsuba_sqrt (B := 2 ^ 32) (N' := hi.toNat)
    (a₁ := lo.toNat / 2 ^ 32) (a₀ := lo.toNat % 2 ^ 32) ht (Nat.div_lt_of_lt_mul (by omega))
    (Nat.mod_lt _ (by decide)) (by omega) hq hu
  rw [← hsplit] at hlt k₁ k₂
  -- the root
  have hroot : ∀ s : UInt64, s = (if q == 0x100000000 then (t <<< 32) + 0xFFFFFFFF
      else if u >>> 32 != 0 || q * q ≤ (u <<< 32) ||| (lo &&& 0xFFFFFFFF) then (t <<< 32) + q
      else (t <<< 32) + q - 1) → s.toNat = Nat.sqrt N := by
    intro s hs
    have htB : (t <<< 32).toNat = t.toNat * 2 ^ 32 := by
      rw [toNat_shiftLeft' _ _ (by decide)]; simp; omega
    subst hs
    split
    · next hqe =>
      have hq' : q.toNat = 2 ^ 32 := by simpa using congrArg UInt64.toNat (eq_of_beq hqe)
      rw [toNat_add_of_lt' _ _ (by rw [htB]; simp; omega), htB]
      by_cases hc : q.toNat * q.toNat ≤ u.toNat * 2 ^ 32 + lo.toNat % 2 ^ 32
      · have := (k₁ hc).1; rw [hq'] at this
        exact absurd hlt (by rw [this, Nat.add_mul, Nat.one_mul]; exact Nat.lt_irrefl _)
      · have := (k₂ (Nat.lt_of_not_le hc)).1; rw [hq'] at this
        rw [this, Nat.add_sub_assoc (by decide)]; rfl
    · next hqe =>
      have hq' : q.toNat < 2 ^ 32 := by
        have : q.toNat ≠ 2 ^ 32 := fun e => hqe (by simp [UInt64.toNat_inj.mp (by rw [e]; rfl : q.toNat = (0x100000000 : UInt64).toNat)])
        omega
      have hqq : (q * q).toNat = q.toNat * q.toNat := toNat_mul_of_lt _ _ (by
        have := Nat.mul_lt_mul'' hq' hq'; simpa using this)
      have hs0 : ((t <<< 32) + q).toNat = t.toNat * 2 ^ 32 + q.toNat :=
        by rw [toNat_add_of_lt' _ _ (by rw [htB]; omega), htB]
      have hu2 : u.toNat < 2 ^ 33 := by rw [hu]; exact Nat.lt_of_lt_of_le (Nat.mod_lt _ (by omega)) (by omega)
      have hcond : (u >>> 32 != 0 || q * q ≤ (u <<< 32) ||| (lo &&& 0xFFFFFFFF)) = true ↔
          q.toNat * q.toNat ≤ u.toNat * 2 ^ 32 + lo.toNat % 2 ^ 32 := by
        have hand : (lo &&& 0xFFFFFFFF).toNat = lo.toNat % 2 ^ 32 := by
          rw [UInt64.toNat_and]
          have : (0xFFFFFFFF : UInt64).toNat = 2 ^ 32 - 1 := rfl
          rw [this, Nat.and_two_pow_sub_one_eq_mod]
        have hush := toNat_shiftRight' u 32 (by decide)
        simp only [UInt64.reduceToNat] at hush
        by_cases hbig : 2 ^ 32 ≤ u.toNat
        · have h1 : (u >>> 32 != 0) = true := by
            simp only [bne_iff_ne, ne_eq]
            intro e; rw [e] at hush; simp at hush; omega
          simp only [h1, Bool.true_or, true_iff]
          have := Nat.mul_lt_mul'' hq' hq'
          have : 2 ^ 32 * 2 ^ 32 ≤ u.toNat * 2 ^ 32 := Nat.mul_le_mul_right _ hbig
          omega
        · have h1 : (u >>> 32 != 0) = false := by
            simp only [bne_eq_false_iff_eq]
            apply UInt64.toNat_inj.mp; rw [hush]; simp; omega
          rw [h1, Bool.false_or, decide_eq_true_iff, UInt64.le_iff_toNat_le, hqq,
            or_shift32 _ _ (by rw [hand]; omega), hand, Nat.mod_eq_of_lt (by omega)]
      split
      · next hc => rw [hs0]; exact ((k₁ (hcond.mp hc)).1).symm
      · next hc =>
        have hc' : ¬ q.toNat * q.toNat ≤ u.toNat * 2 ^ 32 + lo.toNat % 2 ^ 32 :=
          fun h' => hc (hcond.mpr h')
        obtain ⟨e1, -, e3, -⟩ := k₂ (by omega)
        rw [toNat_sub_of_le' _ _ (by rw [hs0]; simp; omega), hs0, e1]
        simp
  generalize hS : (if q == 0x100000000 then (t <<< 32) + 0xFFFFFFFF
      else if u >>> 32 != 0 || q * q ≤ (u <<< 32) ||| (lo &&& 0xFFFFFFFF) then (t <<< 32) + q
      else (t <<< 32) + q - 1) = s
  have hs := hroot s hS.symm
  refine ⟨hs, ?_⟩
  rw [hsub s (by rw [hs]; exact Nat.sqrt_le _), hs]

public theorem toNat_sub_eq (a b : UInt64) :
    (a - b).toNat + b.toNat = a.toNat + (if a < b then 1 else 0) * 2 ^ 64 := by
  have ha := a.toNat_lt; have hb := b.toNat_lt
  rw [UInt64.toNat_sub]
  split
  · next h => have := UInt64.lt_iff_toNat_lt.mp h; omega
  · next h => have := UInt64.le_iff_toNat_le.mp (UInt64.not_lt.mp h); omega

public theorem toNat_add_eq (a b : UInt64) :
    (a + b).toNat + (if a + b < a then 1 else 0) * 2 ^ 64 = a.toNat + b.toNat := by
  have ha := a.toNat_lt; have hb := b.toNat_lt
  have e := UInt64.toNat_add a b
  split
  · next h => have := UInt64.lt_iff_toNat_lt.mp h; omega
  · next h => have := UInt64.le_iff_toNat_le.mp (UInt64.not_lt.mp h); omega

public theorem toNat_ite01 (c : Prop) [Decidable c] :
    (if c then (1 : UInt64) else 0).toNat = if c then 1 else 0 := by
  split <;> rfl

public theorem sq3_carry {A0 A1 M0 M1 X1 Y1 P2 Q Q0 Q1 q k j c1 c2 : Nat}
    (ha : A1 * 2 ^ 64 + A0 = Q0) (hm : M1 * 2 ^ 64 + M0 = Q1) (hk : q + k * 2 ^ 64 = Q)
    (hx1 : X1 + c1 * 2 ^ 64 = A1 + M0) (hy1 : Y1 + c2 * 2 ^ 64 = X1 + M0)
    (hj : P2 + j * 2 ^ 64 = M1 + M1 + q + c1 + c2) :
    Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0 = P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0 + (j + k) * 2 ^ 192 := by
  lia

public theorem sub3_borrow {c3 c4 c5 c6 c7 R0 R1 R2 T P2 Y1 A0 D1 B0 B1 N0 N1 N2 : Nat}
    (hb0 : B0 = c5) (hr1 : R1 + B0 = D1 + c4 * 2 ^ 64) (hb1 : B1 = c3 + c4)
    (hr2 : R2 + B1 = T + c7 * 2 ^ 64) (hr0 : R0 + A0 = N0 + c5 * 2 ^ 64)
    (hd1 : D1 + Y1 = N1 + c3 * 2 ^ 64) (hr2a : T + P2 = N2 + c6 * 2 ^ 64) :
    R0 + R1 * 2 ^ 64 + R2 * 2 ^ 128 + (P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0) =
      N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0 + (c6 + c7) * 2 ^ 192 := by
  omega

public theorem sub3_final {R0 R1 R2 P2 Y1 A0 N0 N1 N2 N3 Q Q1 Q0 j k c : Nat}
    (h0 : R0 < 2 ^ 64) (h1 : R1 < 2 ^ 64) (h2 : R2 < 2 ^ 64)
    (P1 : Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0 = P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0 + (j + k) * 2 ^ 192)
    (P2' : R0 + R1 * 2 ^ 64 + R2 * 2 ^ 128 + (P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0) =
      N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0 + c * 2 ^ 192)
    (hle : Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0 ≤ N3 * 2 ^ 192 + N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0)
    (hlt : N3 * 2 ^ 192 + N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0 - (Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0) <
      2 ^ 192) :
    R0 + R1 * 2 ^ 64 + R2 * 2 ^ 128 =
      N3 * 2 ^ 192 + N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0 - (Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0) := by
  omega

public theorem sub_sq4_spec (n3 n2 n1 n0 s1 s0 : UInt64)
    (hle : (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) ≤
      n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat)
    (hlt : n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat -
      (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) < 2 ^ 192) :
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
    (n0 - a0).toNat + (d1 - b0).toNat * 2 ^ 64 + (n2 - p2 - b1).toNat * 2 ^ 128 =
      n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat -
        (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) := by
  intro a0 a1 m0 m1 x1 y1 p2 d1 b0 b1
  have ha : a1.toNat * 2 ^ 64 + a0.toNat = s0.toNat * s0.toNat := UInt64.toNat_mulHi_mul_add s0 s0
  have hm : m1.toNat * 2 ^ 64 + m0.toNat = s0.toNat * s1.toNat := UInt64.toNat_mulHi_mul_add s0 s1
  have hx1 : x1.toNat + (if x1 < a1 then 1 else 0) * 2 ^ 64 = a1.toNat + m0.toNat :=
    toNat_add_eq a1 m0
  have hy1 : y1.toNat + (if y1 < x1 then 1 else 0) * 2 ^ 64 = x1.toNat + m0.toNat :=
    toNat_add_eq x1 m0
  have hr0 := toNat_sub_eq n0 a0
  have hd1 : d1.toNat + y1.toNat = n1.toNat + (if n1 < y1 then 1 else 0) * 2 ^ 64 :=
    toNat_sub_eq n1 y1
  have hr1 := toNat_sub_eq d1 b0
  have hr2a := toNat_sub_eq n2 p2
  have hr2 := toNat_sub_eq (n2 - p2) b1
  have hss : ∃ k, (s1 * s1).toNat + k * 2 ^ 64 = s1.toNat * s1.toNat :=
    ⟨s1.toNat * s1.toNat / 2 ^ 64, by rw [UInt64.toNat_mul]; omega⟩
  obtain ⟨k, hk⟩ := hss
  have hp2 : ∃ j, p2.toNat + j * 2 ^ 64 = m1.toNat + m1.toNat + (s1 * s1).toNat +
      (if x1 < a1 then 1 else 0) + (if y1 < x1 then 1 else 0) := by
    refine ⟨(m1.toNat + m1.toNat + (s1 * s1).toNat + (if x1 < a1 then 1 else 0) +
      (if y1 < x1 then 1 else 0)) / 2 ^ 64, ?_⟩
    simp only [p2, UInt64.toNat_add, toNat_ite01]
    have := Nat.div_add_mod (m1.toNat + m1.toNat + (s1 * s1).toNat + (if x1 < a1 then 1 else 0) +
      (if y1 < x1 then 1 else 0)) (2 ^ 64)
    split <;> split <;> simp only [Nat.mod_add_mod] <;> omega
  obtain ⟨j, hj⟩ := hp2
  have hb0 : b0.toNat = if n0 < a0 then 1 else 0 := toNat_ite01 _
  have hb1 : b1.toNat = (if n1 < y1 then 1 else 0) + (if d1 < b0 then 1 else 0) := by
    simp only [b1]; rw [UInt64.toNat_add, toNat_ite01, toNat_ite01]
    split <;> split <;> rfl
  have hS : (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) =
      s1.toNat * s1.toNat * 2 ^ 128 + s0.toNat * s1.toNat * 2 * 2 ^ 64 + s0.toNat * s0.toNat := by
    simp only [Nat.add_mul, Nat.mul_add]
    rw [Nat.mul_comm s0.toNat (s1.toNat * 2 ^ 64)]
    simp only [Nat.mul_assoc, Nat.mul_comm, Nat.mul_left_comm]
    omega
  rw [hS] at hle hlt ⊢
  clear_value b1 b0 d1 p2 y1 x1 m1 m0 a1 a0
  have i1 : (if x1 < a1 then 1 else 0) ≤ 1 := by split <;> decide
  have i2 : (if y1 < x1 then 1 else 0) ≤ 1 := by split <;> decide
  have i3 : (if n1 < y1 then 1 else 0) ≤ 1 := by split <;> decide
  have i4 : (if d1 < b0 then 1 else 0) ≤ 1 := by split <;> decide
  have i5 : (if n0 < a0 then 1 else 0) ≤ 1 := by split <;> decide
  generalize (if x1 < a1 then 1 else 0) = c1 at *
  generalize (if y1 < x1 then 1 else 0) = c2 at *
  generalize (if n1 < y1 then 1 else 0) = c3 at *
  generalize (if d1 < b0 then 1 else 0) = c4 at *
  generalize (if n0 < a0 then 1 else 0) = c5 at *
  generalize (if n2 < p2 then 1 else 0) = c6 at *
  generalize (if n2 - p2 < b1 then 1 else 0) = c7 at *
  have := (n0 - a0).toNat_lt; have := (d1 - b0).toNat_lt; have := (n2 - p2 - b1).toNat_lt
  have := (n2 - p2).toNat_lt; have := p2.toNat_lt; have := y1.toNat_lt; have := a0.toNat_lt
  have := d1.toNat_lt; have := b0.toNat_lt; have := b1.toNat_lt
  generalize (n0 - a0).toNat = R0 at *
  generalize (d1 - b0).toNat = R1 at *
  generalize (n2 - p2 - b1).toNat = R2 at *
  generalize (n2 - p2).toNat = T at *
  generalize p2.toNat = P2 at *
  generalize y1.toNat = Y1 at *
  generalize x1.toNat = X1 at *
  generalize a0.toNat = A0 at *
  generalize a1.toNat = A1 at *
  generalize m0.toNat = M0 at *
  generalize m1.toNat = M1 at *
  generalize d1.toNat = D1 at *
  generalize b0.toNat = B0 at *
  generalize b1.toNat = B1 at *
  generalize n0.toNat = N0 at *
  generalize n1.toNat = N1 at *
  generalize n2.toNat = N2 at *
  generalize n3.toNat = N3 at *
  generalize (s1 * s1).toNat = q at *
  generalize s0.toNat * s0.toNat = Q0 at *
  generalize s0.toNat * s1.toNat = Q1 at *
  generalize s1.toNat * s1.toNat = Q at *
  have P1 : Q * 2 ^ 128 + Q1 * 2 * 2 ^ 64 + Q0 =
      P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0 + (j + k) * 2 ^ 192 := by
    exact sq3_carry ha hm hk hx1 hy1 hj
  have P2' : R0 + R1 * 2 ^ 64 + R2 * 2 ^ 128 + (P2 * 2 ^ 128 + Y1 * 2 ^ 64 + A0) =
      N2 * 2 ^ 128 + N1 * 2 ^ 64 + N0 + (c6 + c7) * 2 ^ 192 := by
    exact sub3_borrow hb0 hr1 hb1 hr2 hr0 hd1 hr2a
  exact sub3_final (by assumption) (by assumption) (by assumption) P1 P2' hle hlt

public theorem subSq4_spec (n3 n2 n1 n0 s1 s0 : UInt64)
    (hle : (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) ≤
      n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat)
    (hlt : n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat -
      (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) < 2 ^ 192) :
    (subSq4 n2 n1 n0 s1 s0).2.2.toNat + (subSq4 n2 n1 n0 s1 s0).2.1.toNat * 2 ^ 64 +
        (subSq4 n2 n1 n0 s1 s0).1.toNat * 2 ^ 128 =
      n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat -
        (s1.toNat * 2 ^ 64 + s0.toNat) * (s1.toNat * 2 ^ 64 + s0.toNat) :=
  sub_sq4_spec n3 n2 n1 n0 s1 s0 hle hlt

public theorem or_shift63 (q1 q0 : UInt64) (h : q1 ≤ 1) :
    ((q1 <<< 63) ||| (q0 >>> 1)).toNat = q1.toNat * 2 ^ 63 + q0.toNat / 2 := by
  have h1 := UInt64.le_iff_toNat_le.mp h
  simp only [UInt64.toNat_one] at h1
  have hq0 := q0.toNat_lt
  have hs : (q1 <<< 63).toNat = q1.toNat * 2 ^ 63 := by
    rw [toNat_shiftLeft' _ _ (by decide)]; simp only [UInt64.reduceToNat]
    exact Nat.mod_eq_of_lt (by lia)
  have hr : (q0 >>> 1).toNat = q0.toNat / 2 := by
    rw [toNat_shiftRight' _ _ (by decide)]; rfl
  rw [UInt64.toNat_or, hs, hr, ByteArray.or_shift_eq_add _ _ _ (by lia)]

public theorem and1_eq_one (x : UInt64) : (x &&& 1 == 1) = true ↔ x.toNat % 2 = 1 := by
  have : (x &&& 1).toNat = x.toNat % 2 := by
    rw [UInt64.toNat_and]; exact Nat.and_one_is_mod _
  constructor
  · intro h; rw [← this, eq_of_beq h]; rfl
  · intro h; simp only [beq_iff_eq]; apply UInt64.toNat_inj.mp; rw [this, h]; rfl

/-- The quotient test of `sqrtRem4`: `q² ≤ u * 2^64 + n0` for `u = uhi * 2^64 + ulo`. -/
public theorem sq_test_iff (q ulo n0 : UInt64) (uhi : UInt64) (hu : uhi.toNat ≤ 1) :
    (uhi != 0 || q.mulHi q < ulo || (q.mulHi q == ulo && q * q ≤ n0)) = true ↔
      q.toNat * q.toNat ≤ (uhi.toNat * 2 ^ 64 + ulo.toNat) * 2 ^ 64 + n0.toNat := by
  have hm := UInt64.toNat_mulHi_mul_add q q
  have hq := q.toNat_lt
  have hl := (q * q).toNat_lt
  have hh := (q.mulHi q).toNat_lt
  have hqq : q.toNat * q.toNat < 2 ^ 64 * 2 ^ 64 := Nat.mul_lt_mul'' hq hq
  have hn := n0.toNat_lt
  have hul := ulo.toNat_lt
  generalize q.toNat * q.toNat = Q at *
  simp only [Bool.or_eq_true, bne_iff_ne, ne_eq, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq,
    UInt64.lt_iff_toNat_lt, UInt64.le_iff_toNat_le, ← UInt64.toNat_inj, UInt64.toNat_zero]
  generalize (q.mulHi q).toNat = H at *
  generalize (q * q).toNat = L at *
  generalize ulo.toNat = U at *
  generalize n0.toNat = M at *
  generalize uhi.toNat = V at *
  constructor
  · rintro ((h | h) | ⟨h1, h2⟩)
    · have : V = 1 := by lia
      subst this; lia
    · have : H + 1 ≤ U := h
      have : (H + 1) * 2 ^ 64 ≤ U * 2 ^ 64 := Nat.mul_le_mul_right _ this
      lia
    · subst h1; lia
  · intro h
    by_cases hV : V = 0
    · subst hV
      by_cases hc : H < U
      · exact Or.inl (Or.inr hc)
      · right
        have : U ≤ H := by lia
        rcases Nat.lt_or_eq_of_le this with h' | h'
        · have : (U + 1) * 2 ^ 64 ≤ H * 2 ^ 64 := Nat.mul_le_mul_right _ h'
          lia
        · subst h'; exact ⟨rfl, by lia⟩
    · exact Or.inl (Or.inl hV)

public theorem sqrtRem4Root_spec (t rlo rhi n1 n0 : UInt64) {N' N : Nat} (hN'l : 2 ^ 126 ≤ N')
    (hp1 : t.toNat = Nat.sqrt N') (hp2 : rlo.toNat + rhi.toNat * 2 ^ 64 = N' - t.toNat * t.toNat)
    (hsplit : N = N' * 2 ^ 64 * 2 ^ 64 + n1.toNat * 2 ^ 64 + n0.toNat) :
    (sqrtRem4Root t rlo rhi n1 n0).1.toNat * 2 ^ 64 + (sqrtRem4Root t rlo rhi n1 n0).2.toNat =
      Nat.sqrt N := by
  have hn1 := n1.toNat_lt; have hn0 := n0.toNat_lt
  have htl : 2 ^ 63 ≤ t.toNat := by
    rw [hp1]; exact le_sqrt_of (by lia)
  have htu := t.toNat_lt
  have hrr := sqrt_rem_le N'
  rw [← hp1] at hrr
  have hrhi : rhi.toNat < t.toNat := by have := rlo.toNat_lt; lia
  generalize hs : sqrtRem4Root t rlo rhi n1 n0 = s
  unfold sqrtRem4Root at hs
  dsimp only at hs
  subst hs
  -- the division by `t`
  have hq1 := UInt64.toNat_divWide (lo := rlo) hrhi
  have hr1 := UInt64.toNat_sub_mul_divWide (lo := rlo) hrhi
  generalize UInt64.divWide rhi rlo t = q1 at hq1 hr1 ⊢
  generalize rlo - q1 * t = r1 at hr1 ⊢
  have hr1t : r1.toNat < t.toNat := by rw [hr1]; exact Nat.mod_lt _ (by lia)
  have hq0 := UInt64.toNat_divWide (lo := n1) hr1t
  have hR := UInt64.toNat_sub_mul_divWide (lo := n1) hr1t
  generalize UInt64.divWide r1 n1 t = q0 at hq0 hR ⊢
  generalize n1 - q0 * t = R at hR ⊢
  have hRt : R.toNat < t.toNat := by rw [hR]; exact Nat.mod_lt _ (by lia)
  -- `X = (N' - t²) * 2^64 + n1 = (q1 * 2^64 + q0) * t + R`
  have hX : (N' - t.toNat * t.toNat) * 2 ^ 64 + n1.toNat =
      (q1.toNat * 2 ^ 64 + q0.toNat) * t.toNat + R.toNat := by
    rw [← hp2]
    have e1 := Nat.div_add_mod (rhi.toNat * 2 ^ 64 + rlo.toNat) t.toNat
    have e2 := Nat.div_add_mod (r1.toNat * 2 ^ 64 + n1.toNat) t.toNat
    rw [← hq1, ← hr1] at e1
    rw [← hq0, ← hR] at e2
    have e3 : (rlo.toNat + rhi.toNat * 2 ^ 64) * 2 ^ 64 = (t.toNat * q1.toNat + r1.toNat) * 2 ^ 64 := by
      rw [e1]; lia
    rw [e3]
    grind
  obtain ⟨X, hXe⟩ : ∃ X, (N' - t.toNat * t.toNat) * 2 ^ 64 + n1.toNat = X := ⟨_, rfl⟩
  rw [hXe] at hX
  have ht0 : 0 < t.toNat := by lia
  obtain ⟨hXd, hXm⟩ := div_mod_of_eq ht0 hX hRt
  obtain ⟨d1, d2⟩ := divmod_two_mul X t.toNat ht0
  rw [hXd] at d1 d2; rw [hXm] at d2
  obtain ⟨hqB, hlt, k₁, k₂⟩ := karatsuba_sqrt (B := 2 ^ 64) (N' := N') (a₁ := n1.toNat)
    (a₀ := n0.toNat) hp1 hn1 hn0 (by lia) (q := X / (2 * t.toNat)) (u := X % (2 * t.toNat))
    (by rw [hXe]) (by rw [hXe])
  rw [← hsplit] at hlt k₁ k₂
  rw [d1, d2] at k₁ k₂
  rw [d1] at hqB
  clear d1 d2 hXd hXm hX hXe hq1 hr1 hq0 hR hp2 hrr hsplit
  have hq0l := q0.toNat_lt
  split
  · next hq2 =>
    have hq2' : q1.toNat = 2 := by simpa using congrArg UInt64.toNat (eq_of_beq hq2)
    rw [hq2'] at hqB k₁ k₂
    have hQ : (2 * 2 ^ 64 + q0.toNat) / 2 = 2 ^ 64 := by lia
    rw [hQ] at k₁ k₂
    by_cases hc : 2 ^ 64 * 2 ^ 64 ≤ (R.toNat + (2 * 2 ^ 64 + q0.toNat) % 2 * t.toNat) * 2 ^ 64 + n0.toNat
    · have := (k₁ hc).1; rw [this] at hlt; lia
    · have := (k₂ (by lia)).1
      rw [this]; simp only [UInt64.reduceToNat]; lia
  · next hq2 =>
    have hq1l : q1.toNat ≤ 1 := by
      have : q1.toNat ≠ 2 := fun e => hq2 (by simp [UInt64.toNat_inj.mp (by rw [e]; rfl : q1.toNat = (2 : UInt64).toNat)])
      lia
    have hq := or_shift63 q1 q0 (UInt64.le_iff_toNat_le.mpr hq1l)
    have hqv : q1.toNat * 2 ^ 63 + q0.toNat / 2 = (q1.toNat * 2 ^ 64 + q0.toNat) / 2 := by lia
    rw [hqv] at hq
    generalize (q1 <<< 63) ||| (q0 >>> 1) = q at hq ⊢
    have hqlt : q.toNat < 2 ^ 64 := q.toNat_lt
    have hodd := and1_eq_one q0
    have hpar : (q1.toNat * 2 ^ 64 + q0.toNat) % 2 = q0.toNat % 2 := by lia
    rw [hpar] at k₁ k₂
    rw [← hq] at k₁ k₂
    -- `u = uhi * 2^64 + ulo`
    have hu : ∀ ulo uhi : UInt64, ulo = (if (q0 &&& 1 == 1) = true then R + t else R) →
        uhi = (if ((q0 &&& 1 == 1) && decide (ulo < t)) = true then 1 else 0) →
        uhi.toNat ≤ 1 ∧ uhi.toNat * 2 ^ 64 + ulo.toNat = R.toNat + q0.toNat % 2 * t.toNat := by
      intro ulo uhi hulo huhi
      by_cases ho : (q0 &&& 1 == 1) = true
      · have ho' := hodd.mp ho
        simp only [ho, ↓reduceIte] at hulo
        subst hulo
        rw [ho'] at *
        have hs := UInt64.toNat_add R t
        by_cases hc : R.toNat + t.toNat < 2 ^ 64
        · have hge : ¬ (R + t < t) := by
            rw [UInt64.lt_iff_toNat_lt, hs, Nat.mod_eq_of_lt hc]; lia
          simp only [ho, hge, decide_false, Bool.and_false, Bool.false_eq_true, ite_false] at huhi
          subst huhi; simp only [UInt64.toNat_zero]; rw [hs, Nat.mod_eq_of_lt hc]; lia
        · have hv : (R + t).toNat = R.toNat + t.toNat - 2 ^ 64 := by rw [hs]; lia
          have hlt' : R + t < t := by rw [UInt64.lt_iff_toNat_lt, hv]; lia
          simp only [ho, hlt', decide_true, Bool.and_self, ite_true] at huhi
          subst huhi; simp only [UInt64.toNat_one]; rw [hv]; lia
      · have ho' : q0.toNat % 2 = 0 := by
          have : ¬ q0.toNat % 2 = 1 := fun e => ho (hodd.mpr e)
          lia
        simp only [ho, Bool.false_eq_true, ↓reduceIte] at hulo
        simp only [ho, Bool.false_and, Bool.false_eq_true, ite_false] at huhi
        subst hulo huhi
        rw [ho']; simp
    generalize hUlo : (if (q0 &&& 1 == 1) = true then R + t else R) = ulo
    generalize hUhi : (if ((q0 &&& 1 == 1) && decide (ulo < t)) = true then (1 : UInt64) else 0) = uhi
    obtain ⟨hu1, hu2⟩ := hu ulo uhi hUlo.symm hUhi.symm
    rw [← hu2] at k₁ k₂
    have ht := sq_test_iff q ulo n0 uhi hu1
    split
    · next hc =>
      rw [← (k₁ (ht.mp hc)).1]
    · next hc =>
      have hc' : ¬ q.toNat * q.toNat ≤ (uhi.toNat * 2 ^ 64 + ulo.toNat) * 2 ^ 64 + n0.toNat :=
        fun h' => hc (ht.mpr h')
      obtain ⟨e1, -, e3, -⟩ := k₂ (by lia)
      have hq0' : (q == 0) = false := by
        simp only [beq_eq_false_iff_ne, ne_eq]; intro e; rw [e] at e3; simp at e3
      simp only [hq0', Bool.false_eq_true, ite_false]
      rw [e1, toNat_sub_of_le' _ _ (by simpa using e3)]
      simp only [UInt64.toNat_one]; lia

public theorem sqrtRem4_spec (n3 n2 n1 n0 : UInt64) (h : 2 ^ 62 ≤ n3.toNat) {N : Nat}
    (hN : n3.toNat * 2 ^ 192 + n2.toNat * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat = N) :
    (sqrtRem4 n3 n2 n1 n0).1.toNat * 2 ^ 64 + (sqrtRem4 n3 n2 n1 n0).2.1.toNat = Nat.sqrt N ∧
    (sqrtRem4 n3 n2 n1 n0).2.2.2.2.toNat + (sqrtRem4 n3 n2 n1 n0).2.2.2.1.toNat * 2 ^ 64 +
        (sqrtRem4 n3 n2 n1 n0).2.2.1.toNat * 2 ^ 128 = N - Nat.sqrt N * Nat.sqrt N := by
  have hn3 := n3.toNat_lt; have hn2 := n2.toNat_lt; have hn1 := n1.toNat_lt; have hn0 := n0.toNat_lt
  have hsplit : N = (n3.toNat * 2 ^ 64 + n2.toNat) * 2 ^ 64 * 2 ^ 64 + n1.toNat * 2 ^ 64 + n0.toNat := by
    subst hN; lia
  obtain ⟨hp1, hp2⟩ := sqrtRem2_spec n3 n2 h
  have hN'l : 2 ^ 126 ≤ n3.toNat * 2 ^ 64 + n2.toNat := by lia
  obtain ⟨N', hN'⟩ : ∃ N', n3.toNat * 2 ^ 64 + n2.toNat = N' := ⟨_, rfl⟩
  rw [hN'] at hp1 hp2 hsplit hN'l
  have hs := sqrtRem4Root_spec (sqrtRem2 n3 n2).1 (sqrtRem2 n3 n2).2.1 (sqrtRem2 n3 n2).2.2 n1 n0
    hN'l hp1 (by rw [hp1]; exact hp2) hsplit
  generalize hP : sqrtRem4 n3 n2 n1 n0 = P
  obtain ⟨a, b, c, d, e⟩ := P
  dsimp only
  unfold sqrtRem4 at hP
  dsimp only at hP
  generalize sqrtRem4Root (sqrtRem2 n3 n2).1 (sqrtRem2 n3 n2).2.1 (sqrtRem2 n3 n2).2.2 n1 n0 = s at hs hP
  simp only [Prod.mk.injEq] at hP
  obtain ⟨ha, hb, hc, hd, he⟩ := hP
  rw [← ha, ← hb, ← hc, ← hd, ← he]
  refine ⟨hs, ?_⟩
  have hle := Nat.sqrt_le N
  have hlt : N - Nat.sqrt N * Nat.sqrt N < 2 ^ 192 := by
    have := sqrt_rem_le N
    have : Nat.sqrt N < 2 ^ 128 := sqrt_lt_of (by lia)
    lia
  rw [← hs, ← hN] at hle hlt
  have := subSq4_spec n3 n2 n1 n0 s.1 s.2 hle hlt
  rw [hN, hs] at this
  exact this

public theorem sqrtWords2_spec (a1 a0 : UInt64) (h : a1 ≠ 0) :
    (sqrtWords2 a1 a0).toNat = Nat.sqrt (a1.toNat * 2 ^ 64 + a0.toNat) := by
  have ha1 := a1.toNat_lt; have ha0 := a0.toNat_lt
  have hn0 : a1.toNat ≠ 0 := fun e => h (UInt64.toNat_inj.mp (by simpa using e))
  have hL1 := Nat.log2_self_le hn0
  have hL2 := Nat.lt_log2_self (n := a1.toNat)
  have hL : Nat.log2 a1.toNat < 64 := (Nat.log2_lt hn0).mpr ha1
  unfold sqrtWords2
  have hsh : ((63 - a1.log2) &&& 62).toNat = (63 - Nat.log2 a1.toNat) / 2 * 2 := by
    rw [UInt64.toNat_and, toNat_shift31]
    have : (62 : UInt64).toNat = 2 ^ 6 - 2 := rfl
    rw [this]
    have hm : 63 - Nat.log2 a1.toNat < 64 := by lia
    generalize 63 - Nat.log2 a1.toNat = m at hm ⊢
    have key : ∀ m, m < 64 → m &&& (2 ^ 6 - 2) = m / 2 * 2 := by decide
    exact key m hm
  generalize (63 - a1.log2) &&& 62 = sh at hsh ⊢
  generalize hc : (63 - Nat.log2 a1.toNat) / 2 = c at hsh
  have hc1 : 62 ≤ Nat.log2 a1.toNat + 2 * c := by lia
  have hc2 : Nat.log2 a1.toNat + 2 * c ≤ 63 := by lia
  have hsh' : sh.toNat = 2 * c := by lia
  have hshl : sh.toNat < 64 := by lia
  -- `a1 * 2^sh` fits into a word
  have hfit : a1.toNat * 2 ^ (2 * c) < 2 ^ 64 := by
    calc a1.toNat * 2 ^ (2 * c) < 2 ^ (Nat.log2 a1.toNat + 1) * 2 ^ (2 * c) :=
          Nat.mul_lt_mul_of_pos_right hL2 (Nat.two_pow_pos _)
      _ = 2 ^ (Nat.log2 a1.toNat + 1 + 2 * c) := by rw [Nat.pow_add _ (Nat.log2 a1.toNat + 1)]
      _ ≤ 2 ^ 64 := Nat.pow_le_pow_right (by decide) (by lia)
  have hlow : ((a0 >>> 1) >>> (63 - sh)).toNat = a0.toNat / 2 ^ (64 - 2 * c) := by
    have h63 : (63 - sh).toNat = 63 - 2 * c := by
      rw [toNat_sub_of_le' _ _ (by simp; lia), hsh']; rfl
    rw [toNat_shiftRight' _ _ (by rw [h63]; lia), h63, toNat_shiftRight' _ _ (by decide)]
    simp only [UInt64.reduceToNat, Nat.pow_one, Nat.div_div_eq_div_mul, ← Nat.pow_succ']
    congr 2; lia
  have hlowlt : a0.toNat / 2 ^ (64 - 2 * c) < 2 ^ (2 * c) := by
    rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
    exact Nat.lt_of_lt_of_le ha0 (Nat.pow_le_pow_right (by decide) (by lia))
  have hhi : ((a1 <<< sh) ||| ((a0 >>> 1) >>> (63 - sh))).toNat =
      a1.toNat * 2 ^ (2 * c) + a0.toNat / 2 ^ (64 - 2 * c) := by
    rw [UInt64.toNat_or, toNat_shiftLeft' _ _ hshl, hsh', Nat.mod_eq_of_lt hfit, hlow,
      ByteArray.or_shift_eq_add _ _ _ hlowlt]
  have hlo : (a0 <<< sh).toNat = a0.toNat * 2 ^ (2 * c) % 2 ^ 64 := by
    rw [toNat_shiftLeft' _ _ hshl, hsh']
  have hsum : (a1.toNat * 2 ^ (2 * c) + a0.toNat / 2 ^ (64 - 2 * c)) * 2 ^ 64 +
      a0.toNat * 2 ^ (2 * c) % 2 ^ 64 = (a1.toNat * 2 ^ 64 + a0.toNat) * 2 ^ (2 * c) := by
    have e : a0.toNat * 2 ^ (2 * c) / 2 ^ 64 = a0.toNat / 2 ^ (64 - 2 * c) := by
      have : (2 : Nat) ^ 64 = 2 ^ (64 - 2 * c) * 2 ^ (2 * c) := by rw [← Nat.pow_add]; congr 1; lia
      rw [this, Nat.mul_div_mul_right _ _ (Nat.two_pow_pos _)]
    have := Nat.div_add_mod (a0.toNat * 2 ^ (2 * c)) (2 ^ 64)
    rw [e] at this
    rw [Nat.add_mul, Nat.add_mul]
    have : a1.toNat * 2 ^ (2 * c) * 2 ^ 64 = a1.toNat * 2 ^ 64 * 2 ^ (2 * c) := by
      rw [Nat.mul_assoc, Nat.mul_comm (2 ^ (2 * c)), ← Nat.mul_assoc]
    lia
  have hge : 2 ^ 62 ≤ a1.toNat * 2 ^ (2 * c) := by
    calc 2 ^ 62 ≤ 2 ^ (Nat.log2 a1.toNat + 2 * c) := Nat.pow_le_pow_right (by decide) hc1
      _ = 2 ^ Nat.log2 a1.toNat * 2 ^ (2 * c) := Nat.pow_add _ _ _
      _ ≤ a1.toNat * 2 ^ (2 * c) := Nat.mul_le_mul_right _ hL1
  have hs := (sqrtRem2_spec ((a1 <<< sh) ||| ((a0 >>> 1) >>> (63 - sh))) (a0 <<< sh)
    (by rw [hhi]; lia)).1
  rw [hhi, hlo, hsum] at hs
  have hsh2 : (sh >>> 1).toNat = c := by rw [toNat_shiftRight' _ _ (by decide), hsh']; simp
  rw [toNat_shiftRight' _ _ (by lia), hsh2, hs, sqrt_mul_four_pow]

public theorem val_ofWords2 (lo hi : UInt64) :
    (ofWords2 lo hi).val = lo.toNat + hi.toNat * 2 ^ 64 ∧ (ofWords2 lo hi).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofWords2
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, two_usize_toNat]

public theorem val_ofWords3 (d0 d1 d2 : UInt64) :
    (ofWords3 d0 d1 d2).val = d0.toNat + d1.toNat * 2 ^ 64 + d2.toNat * 2 ^ 128 ∧
      (ofWords3 d0 d1 d2).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofWords3
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, three_usize_toNat]

public theorem BigNat.n_of_joined (hi lo S : BigNat) (l k : Nat) (hk : k ≤ l) (hkn : k ≤ lo.n)
    (hS : S.bytes = lo.bytes.copySlice 0
      (hi.bytes.copySlice 0 (ByteArray.replicate ((hi.n + l) * 8) 0) (l * 8) (hi.n * 8)) 0 (k * 8)) :
    S.n = hi.n + l := by
  have h1 := hi.n_mul_eight_le; have h2 := lo.n_mul_eight_le
  show S.bytes.size / 8 = _
  rw [hS, size_copySlice_le _ _ _ _ (by
      rw [size_copySlice_le _ _ _ _ (by rw [BigNat.size_replicate]; lia) (by lia), BigNat.size_replicate]
      lia) (by lia),
    size_copySlice_le _ _ _ _ (by rw [BigNat.size_replicate]; lia) (by lia), BigNat.size_replicate]
  lia

public theorem BigNat.digit_of_joined (hi lo S : BigNat) (l k : Nat) (hk : k ≤ l) (hkn : k ≤ lo.n)
    (hS : S.bytes = lo.bytes.copySlice 0
      (hi.bytes.copySlice 0 (ByteArray.replicate ((hi.n + l) * 8) 0) (l * 8) (hi.n * 8)) 0 (k * 8))
    (p : Nat) :
    S.digit p = if p < k then lo.digit p else if l ≤ p ∧ p < l + hi.n then hi.digit (p - l) else 0 := by
  have h1 := hi.n_mul_eight_le; have h2 := lo.n_mul_eight_le
  have hn := BigNat.n_of_joined hi lo S l k hk hkn hS
  have hb : (hi.bytes.copySlice 0 (ByteArray.replicate ((hi.n + l) * 8) 0) (l * 8) (hi.n * 8)).size =
      (hi.n + l) * 8 := by
    rw [size_copySlice_le _ _ _ _ (by rw [BigNat.size_replicate]; lia) (by lia), BigNat.size_replicate]
  by_cases hpn : p < hi.n + l
  case neg =>
    have : ¬ p < k := by lia
    have : ¬ (l ≤ p ∧ p < l + hi.n) := by lia
    simp only [BigNat.digit, *, ↓reduceIte]
  simp only [BigNat.digit, hn, hpn, ↓reduceIte]
  simp only [hS, ByteArray.readU64]
  simp (disch := first | lia | (rw [hb]; lia) | (rw [BigNat.size_replicate]; lia)) only
    [ByteArray.getElem!_copySlice]
  by_cases hp : p < k
  · have hpl : p < lo.n := by lia
    simp only [hp, hpl, ↓reduceIte]
    have e : ∀ m, m < 8 → (0 ≤ p * 8 + m ∧ p * 8 + m < 0 + k * 8) := fun m _ => by lia
    have e0 : (0 ≤ p * 8 ∧ p * 8 < 0 + k * 8) := by lia
    have f : ∀ m, 0 + (p * 8 + m - 0) = p * 8 + m := fun m => by lia
    have f0 : 0 + (p * 8 - 0) = p * 8 := by lia
    simp (disch := lia) only [e, e0, f, f0, and_self, ite_true]
  · simp only [hp, ↓reduceIte]
    have e : ∀ m, m < 8 → ¬ (0 ≤ p * 8 + m ∧ p * 8 + m < 0 + k * 8) := fun m _ => by lia
    have e0 : ¬ (0 ≤ p * 8 ∧ p * 8 < 0 + k * 8) := by lia
    simp (disch := lia) only [e, e0, ite_false]
    by_cases hq : l ≤ p ∧ p < l + hi.n
    · have hql : p - l < hi.n := by lia
      simp only [hq, hql, and_self, ↓reduceIte]
      have g : ∀ m, m < 8 → (l * 8 ≤ p * 8 + m ∧ p * 8 + m < l * 8 + hi.n * 8) := fun m _ => by lia
      have g0 : (l * 8 ≤ p * 8 ∧ p * 8 < l * 8 + hi.n * 8) := by lia
      have f : ∀ m, m < 8 → 0 + (p * 8 + m - l * 8) = (p - l) * 8 + m := fun m _ => by lia
      have f0 : 0 + (p * 8 - l * 8) = (p - l) * 8 := by lia
      simp (disch := lia) only [g, g0, f, f0, and_self, ite_true]
    · simp only [hq, ↓reduceIte]
      have g : ∀ m, m < 8 → ¬ (l * 8 ≤ p * 8 + m ∧ p * 8 + m < l * 8 + hi.n * 8) := fun m _ => by lia
      have g0 : ¬ (l * 8 ≤ p * 8 ∧ p * 8 < l * 8 + hi.n * 8) := by lia
      simp (disch := lia) only [g, g0, ite_false, BigNat.getElem!_replicate]
      rfl

public theorem BigNat.valUpTo_eq_mod (a : BigNat) (k : Nat) : a.valUpTo k = a.val % 2 ^ (64 * k) := by
  by_cases hk : a.n ≤ k
  · rw [a.valUpTo_of_n_le k hk, Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le a.val_lt
      (Nat.pow_le_pow_right (by decide) (by lia)))]
  · rw [a.val_eq_valUpTo_add_valFrom k (by lia), Nat.add_mul_mod_self_left,
      Nat.mod_eq_of_lt (a.valUpTo_lt k)]

public theorem BigNat.val_eq_zero_of_n (a : BigNat) (h : a.n = 0) : a.val = 0 := by
  rw [BigNat.val, h]; rfl

public theorem BigNat.val_of_joined (hi lo S : BigNat) (l k : Nat) (hk : k = min l lo.n)
    (hS : S.bytes = lo.bytes.copySlice 0
      (hi.bytes.copySlice 0 (ByteArray.replicate ((hi.n + l) * 8) 0) (l * 8) (hi.n * 8)) 0 (k * 8)) :
    S.val = hi.val * 2 ^ (64 * l) + lo.val % 2 ^ (64 * l) := by
  have hn := BigNat.n_of_joined hi lo S l k (by lia) (by lia) hS
  have hd := BigNat.digit_of_joined hi lo S l k (by lia) (by lia) hS
  have hlow : S.valUpTo l = lo.valUpTo l := BigNat.valUpTo_congr fun p hp => by
    rw [hd]
    by_cases hpk : p < k
    · rw [ite_eq_left hpk]
    · rw [ite_eq_right hpk, ite_eq_right (by lia), BigNat.digit_of_n_le _ _ (by lia)]
  have hfrom : ∀ i, i ≤ hi.n → S.valFrom l i = hi.valUpTo i := by
    intro i hi'
    induction i with
    | zero => rfl
    | succ i ih =>
      rw [BigNat.valFrom, ih (by lia), BigNat.valUpTo, hd, ite_eq_right (by lia), ite_eq_left (by lia),
        show l + i - l = i by lia]
  rw [BigNat.val, hn, Nat.add_comm, BigNat.valUpTo_add, hlow, hfrom hi.n (Nat.le_refl _),
    BigNat.valUpTo_eq_mod, Nat.add_comm, Nat.mul_comm]
  rfl

public theorem val_joinDigits (hi lo : BigNat) (l : USize) (hok : (joinDigits hi lo l).ok) :
    (joinDigits hi lo l).get.val = hi.val * 2 ^ (64 * l.toNat) + lo.val % 2 ^ (64 * l.toNat) ∧
      (joinDigits hi lo l).get.IsNorm := by
  revert hok
  unfold joinDigits
  split
  · next h0 =>
    intro _
    have hn : hi.n = 0 := by
      have := hi.usize_toNat; simp at h0; rw [h0] at this; simpa using this.symm
    obtain ⟨v, nm⟩ := val_slice lo 0 l (by simp)
    refine ⟨?_, nm⟩
    rw [Res.pure_get, v, hi.val_eq_zero_of_n hn, Nat.zero_mul, Nat.zero_add]
    simp only [USize.toNat_zero, Nat.sub_zero, BigNat.valFrom_zero]
    rw [BigNat.valUpTo_eq_mod]
    by_cases hl : l.toNat ≤ lo.n
    · rw [Nat.min_eq_left hl]
    · rw [Nat.min_eq_right (by lia), Nat.mod_eq_of_lt lo.val_lt, Nat.mod_eq_of_lt
        (Nat.lt_of_lt_of_le lo.val_lt (Nat.pow_le_pow_right (by decide) (by lia)))]
  · split
    case isFalse => exact False.elim
    rename_i h
    intro _
    simp only [Res.pure_get]
    refine ⟨?_, BigNat.isNorm_normalize _⟩
    rw [BigNat.val_normalize]
    have := maxBytes_lt
    have hk := (clampHi lo l).2
    refine BigNat.val_of_joined hi lo _ l.toNat (clampHi lo l).1.toNat hk ?_
    have := lo.n_le
    simp only [BigNat.bytes_zeros, hi.usize_add_toNat' l h, BigNat.shiftLeft_toNat l (by lia),
      BigNat.shiftLeft_toNat hi.usize (by rw [hi.usize_toNat]; lia), hi.usize_toNat,
      BigNat.shiftLeft_toNat (clampHi lo l).1 (by lia)]

public theorem BigNat.valFrom_eq (a : BigNat) (q i : Nat) :
    a.valFrom q i = a.val / 2 ^ (64 * q) % 2 ^ (64 * i) := by
  have h1 := a.valUpTo_add (q + i) a.n
  have h2 := a.valUpTo_add q i
  rw [a.valUpTo_of_n_le _ (by lia), h2] at h1
  rw [h1]
  have hlo := a.valUpTo_lt q
  have hfr := a.valFrom_lt q i
  have e : 2 ^ (64 * (q + i)) = 2 ^ (64 * q) * 2 ^ (64 * i) := by
    rw [← Nat.pow_add]; congr 1; lia
  rw [e, Nat.mul_assoc, Nat.add_assoc, ← Nat.mul_add, Nat.add_comm,
    Nat.mul_add_div (Nat.two_pow_pos _), Nat.div_eq_of_lt hlo, Nat.add_zero, Nat.add_mul_mod_self_left,
    Nat.mod_eq_of_lt hfr]

public theorem val_slice' (a : BigNat) (lo hi : USize) (h : lo.toNat ≤ hi.toNat) :
    (slice a lo hi).val = a.val / 2 ^ (64 * lo.toNat) % 2 ^ (64 * (hi.toNat - lo.toNat)) ∧
      (slice a lo hi).IsNorm := by
  by_cases hn : lo.toNat ≤ a.n
  · obtain ⟨v, nm⟩ := val_slice a lo hi (by lia)
    refine ⟨?_, nm⟩
    rw [v, BigNat.valFrom_eq]
    by_cases hh : hi.toNat ≤ a.n
    · rw [Nat.min_eq_left hh]
    · rw [Nat.min_eq_right (by lia)]
      have : a.val / 2 ^ (64 * lo.toNat) < 2 ^ (64 * (a.n - lo.toNat)) := by
        rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
        exact Nat.lt_of_lt_of_le a.val_lt (Nat.pow_le_pow_right (by decide) (by lia))
      rw [Nat.mod_eq_of_lt this, Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le this
        (Nat.pow_le_pow_right (by decide) (by lia)))]
  · have hs := n_slice_le a lo hi
    have h0 : (slice a lo hi).n = 0 := by lia
    refine ⟨?_, Or.inl h0⟩
    rw [BigNat.val_eq_zero_of_n _ h0]
    have : a.val / 2 ^ (64 * lo.toNat) = 0 := Nat.div_eq_of_lt (Nat.lt_of_lt_of_le a.val_lt
      (Nat.pow_le_pow_right (by decide) (by lia)))
    rw [this, Nat.zero_mod]

public theorem shlLoopIn_spec (a : BigNat) (la q : USize) (s : UInt64) (hs0 : 0 < s.toNat)
    (hs1 : s.toNat < 64) (i : USize) (hla) (prev : UInt64) (c : BigNat) (hc) (hi)
    (hz : ∀ p, q.toNat + i.toNat ≤ p → c.digit p = 0)
    (hinv : c.valUpTo (q.toNat + i.toNat) + (prev >>> (64 - s)).toNat * 2 ^ (64 * (q.toNat + i.toNat)) =
      a.valUpTo i.toNat * 2 ^ s.toNat * 2 ^ (64 * q.toNat))
    (hfit : a.val * 2 ^ s.toNat * 2 ^ (64 * q.toNat) < 2 ^ (64 * c.n)) :
    (shlLoopIn a la q s i hla prev c hc hi).val = a.val * 2 ^ s.toNat * 2 ^ (64 * q.toNat) := by
  fun_induction shlLoopIn a la q s i hla prev c hc hi with
  | case1 i prev c hc hi h hi' hqi x ih =>
    have hsucc := toNat_succ_of_lt h
    have hg : x.toNat = a.digit i.toNat := BigNat.get_toNat _ _ _
    have hstep := shl_step x prev s hs0 hs1
    refine ih (fun p hp => by
        rw [BigNat.digit_set, ite_eq_right (by rw [hqi]; omega), hz p (by omega)]) ?_
      (by rw [show (c.set (q + i) (by omega) ((x <<< s) ||| (prev >>> (64 - s)))).n = c.n by simp]
          exact hfit)
    rw [hg] at hstep
    rw [hsucc, show q.toNat + (i.toNat + 1) = (q.toNat + i.toNat) + 1 by omega,
      BigNat.valUpTo_set_succ' _ _ _ _ _ hqi, BigNat.valUpTo,
      show 64 * (q.toNat + i.toNat + 1) = 64 * q.toNat + 64 * i.toNat + 64 by omega,
      show 64 * (q.toNat + i.toNat) = 64 * q.toNat + 64 * i.toNat by omega]
    simp only [Nat.pow_add]
    rw [show 64 * (q.toNat + i.toNat) = 64 * q.toNat + 64 * i.toNat by omega, Nat.pow_add] at hinv
    generalize (2 : Nat) ^ (64 * q.toNat) = Y at hinv ⊢
    generalize (2 : Nat) ^ (64 * i.toNat) = Z at hinv ⊢
    generalize (2 : Nat) ^ s.toNat = E at hinv hstep ⊢
    generalize (x <<< s ||| prev >>> (64 - s)).toNat = d at hstep ⊢
    generalize (x >>> (64 - s)).toNat = c' at hstep ⊢
    generalize (prev >>> (64 - s)).toNat = cr at hstep hinv ⊢
    have h1 := congrArg (· * (Y * Z)) hstep
    simp only [Nat.add_mul] at h1
    grind
  | case2 i prev c hc hi h h' hql =>
    have hle := not_lt_toNat h
    have hil : i.toNat = la.toNat := by omega
    rw [hil] at hz hinv
    rw [BigNat.val, show (c.set (q + la) (by omega) (prev >>> (64 - s))).n = c.n by simp,
      BigNat.valUpTo_eq_of_zero _ (q.toNat + la.toNat + 1) _ (by omega) (fun p hp _ => by
        rw [BigNat.digit_set, ite_eq_right (by rw [hql]; omega), hz p (by omega)]),
      BigNat.valUpTo_set_succ' _ _ _ _ _ hql, hinv, BigNat.valUpTo_of_n_le a la.toNat (by omega)]
  | case3 i prev c hc hi h h' =>
    have hle := not_lt_toNat h
    have hil : i.toNat = la.toNat := by omega
    rw [hil] at hz hinv
    have hcn : c.n = q.toNat + la.toNat := by omega
    rw [BigNat.valUpTo_of_n_le a la.toNat (by omega)] at hinv
    rw [hcn] at hfit
    have hlt := c.valUpTo_lt (q.toNat + la.toNat)
    have hcr : (prev >>> (64 - s)).toNat = 0 := by
      rcases Nat.eq_zero_or_pos (prev >>> (64 - s)).toNat with h0 | h0
      · exact h0
      · have := Nat.le_mul_of_pos_left (2 ^ (64 * (q.toNat + la.toNat))) h0
        lia
    rw [hcr, Nat.zero_mul, Nat.add_zero] at hinv
    rw [BigNat.val, hcn, hinv]

public theorem val_shiftLeftIn (a : BigNat) (sh m : USize)
    (hfit : a.val * 2 ^ sh.toNat < 2 ^ (64 * m.toNat)) (hok : (shiftLeftIn a sh m).ok) :
    (shiftLeftIn a sh m).get.val = a.val * 2 ^ sh.toNat ∧ (shiftLeftIn a sh m).get.IsNorm := by
  revert hok
  unfold shiftLeftIn
  dsimp only
  split
  case isFalse => exact False.elim
  rename_i h
  intro _
  rw [Res.pure_get]
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  rw [BigNat.val_normalize]
  have hq := shiftRight5_toNat sh
  have hs := and31_toNat sh
  have hsh : 2 ^ sh.toNat = 2 ^ (sh &&& 63).toUInt64.toNat * 2 ^ (64 * (sh >>> 6).toNat) := by
    rw [← Nat.pow_add, hq, hs]; congr 1; omega
  rw [hsh] at hfit ⊢
  have hcz := fun p => BigNat.digit_zeros m h.2 p
  have hcn : (BigNat.zeros m h.2).n = m.toNat := BigNat.n_zeros _ _
  split
  · next h0 =>
    have hs0 : (sh &&& 63).toUInt64.toNat = 0 := by simpa [← UInt64.toNat_inj] using h0
    rw [hs0, Nat.pow_zero, Nat.one_mul]
    obtain ⟨h1, h2, h3⟩ := copyLoop_spec a a.usize (sh >>> 6) 0 (BigNat.usize_toNat a) (BigNat.zeros m h.2)
      (by rw [hcn, BigNat.usize_toNat]; omega) (by simp) (fun p _ => hcz p) (by
        rw [show (0 : USize).toNat = 0 from rfl, Nat.add_zero,
          BigNat.valUpTo_eq_of_zero _ 0 _ (by omega) (fun p _ _ => hcz p)]; simp [BigNat.valUpTo])
    simp only [BigNat.usize_toNat] at h1 h2
    rw [BigNat.val, h3, hcn, BigNat.valUpTo_eq_of_zero _ ((sh >>> 6).toNat + a.n) _ (by omega)
      (fun p hp _ => h2 p hp)]
    exact h1
  · next h0 =>
    have hs0 : 0 < (sh &&& 63).toUInt64.toNat := by
      have : (sh &&& 63).toUInt64.toNat ≠ 0 := fun h' => h0 (by simpa [← UInt64.toNat_inj] using h')
      omega
    rw [← Nat.mul_assoc] at hfit ⊢
    exact shlLoopIn_spec a a.usize (sh >>> 6) _ hs0 (by rw [hs]; omega) 0 (BigNat.usize_toNat a) 0
      (BigNat.zeros m h.2) _ _ (fun p _ => hcz p) (by
        rw [show (0 : USize).toNat = 0 from rfl, Nat.add_zero,
          BigNat.valUpTo_eq_of_zero _ 0 _ (by omega) (fun p _ _ => hcz p)]; simp [BigNat.valUpTo])
      (by rw [hcn]; exact hfit)

public theorem shiftLeftIn_ok (a : BigNat) (sh m : USize) (h : a.n + sh.toNat / 64 ≤ m.toNat)
    (hm : m.toNat * 8 ≤ maxBytes) : (shiftLeftIn a sh m).ok := by
  unfold shiftLeftIn
  dsimp only
  rw [dite_eq_left ⟨by rw [shiftRight5_toNat]; exact h, hm⟩]
  trivial

public theorem joinDigits_ok (hi lo : BigNat) (l : USize) (h : (hi.n + l.toNat) * 8 ≤ maxBytes) :
    (joinDigits hi lo l).ok := by
  unfold joinDigits
  split
  · trivial
  · simp only
    trivial

public theorem sqrtDivMod_ok (x t : BigNat) (hx : x.IsNorm) (ht : t.IsNorm)
    (hfit : (x.n + 1) * 8 ≤ maxBytes) : (sqrtDivMod x t).ok := by
  unfold sqrtDivMod
  split
  · split
    · trivial
    · exact divModBasecase_ok x t hfit
  · next h =>
    simp only [not_or, Nat.not_lt] at h
    exact divMod_ok x t hx ht h.2


public theorem sqrtDivMod_spec (x t : BigNat) (hx : x.IsNorm) (ht : t.IsNorm) (hok : (sqrtDivMod x t).ok) :
    (sqrtDivMod x t).get.1.val = x.val / t.val ∧ (sqrtDivMod x t).get.2.val = x.val % t.val ∧
      (sqrtDivMod x t).get.1.IsNorm ∧ (sqrtDivMod x t).get.2.IsNorm := by
  revert hok
  unfold sqrtDivMod
  split
  · split
    · next h => intro _; exact knuth_spec x t h hx ht
    · exact divModBasecase_spec x t hx ht
  · exact divMod_spec x t hx ht

public theorem shiftLeft1_toNat' (l : USize) (hl : l.toNat * 2 < USize.size) : (l <<< 1).toNat = l.toNat * 2 := by
  have e1 : (1 : USize).toNat % System.Platform.numBits = 1 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [h]
  rw [USize.toNat_shiftLeft, e1, Nat.shiftLeft_eq, Nat.pow_one, Nat.mod_eq_of_lt (by
    rw [← USize.size_eq_two_pow]; exact hl)]

public theorem sqrtStep_tail (t q u : BigNat) (l : USize)
    (hok : (if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).ok) :
    (if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).get =
      ((if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).get.1, q, u) ∧
    (if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).get.1.val =
        t.val * 2 ^ (64 * l.toNat) + q.val ∧
    (if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).get.1.IsNorm := by
  by_cases h : q.usize ≤ l
  · simp only [h, ↓reduceIte, Res.bind_get, Res.bind_ok, Res.pure_get, Res.pure_ok, and_true] at hok ⊢
    obtain ⟨v, n⟩ := val_joinDigits t q l hok
    refine ⟨trivial, ?_, n⟩
    rw [v, Nat.mod_eq_of_lt]
    have hn : q.n ≤ l.toNat := by
      have := USize.le_iff_toNat_le.mp h; rw [q.usize_toNat] at this; exact this
    exact Nat.lt_of_lt_of_le q.val_lt (Nat.pow_le_pow_right (by decide) (by lia))
  · simp only [h, ↓reduceIte, Res.bind_get, Res.bind_ok, Res.pure_get, Res.pure_ok, and_true] at hok ⊢
    obtain ⟨v1, -⟩ := val_shiftDigits t l hok.1
    obtain ⟨v, n⟩ := val_add _ q hok.2
    exact ⟨trivial, by rw [v, v1], n⟩

public theorem sqrtStep_spec (N t r : BigNat) (l : USize) (ht : t.IsNorm)
    (htpos : 0 < t.val) (hl : l.toNat * 2 < USize.size) (hok : (sqrtStep N t r l).ok) :
    (sqrtStep N t r l).get.2.1.val =
        (r.val * 2 ^ (64 * l.toNat) + N.val / 2 ^ (64 * l.toNat) % 2 ^ (64 * l.toNat)) / (2 * t.val) ∧
      (sqrtStep N t r l).get.2.2.val =
        (r.val * 2 ^ (64 * l.toNat) + N.val / 2 ^ (64 * l.toNat) % 2 ^ (64 * l.toNat)) % (2 * t.val) ∧
      (sqrtStep N t r l).get.1.val = t.val * 2 ^ (64 * l.toNat) + (sqrtStep N t r l).get.2.1.val ∧
      (sqrtStep N t r l).get.1.IsNorm ∧ (sqrtStep N t r l).get.2.1.IsNorm ∧
      (sqrtStep N t r l).get.2.2.IsNorm := by
  revert hok
  unfold sqrtStep
  simp only [Res.bind_get, Res.bind_ok]
  intro ⟨hx, hd, hrest⟩
  have hl2 := shiftLeft1_toNat' l hl
  obtain ⟨vs, ns⟩ := val_slice' N l (l <<< 1) (by lia)
  rw [hl2, show l.toNat * 2 - l.toNat = l.toNat by lia] at vs
  obtain ⟨vx, nx⟩ := val_joinDigits _ _ _ hx
  rw [vs, Nat.mod_mod] at vx
  generalize (joinDigits r (slice N l (l <<< 1)) l).get = x at *
  obtain ⟨vq, vr, nq, nr⟩ := sqrtDivMod_spec x t nx ht hd
  generalize (sqrtDivMod x t).get = d at *
  obtain ⟨q1, q2⟩ := val_shiftRight d.1 1
  generalize shiftRight d.1 1 = q at *
  obtain ⟨e1, e2⟩ := divmod_two_mul x.val t.val htpos
  simp only [USize.toNat_one, Nat.pow_one] at q1
  rw [vx] at e1 e2 vq vr
  generalize r.val * 2 ^ (64 * l.toNat) + N.val / 2 ^ (64 * l.toNat) % 2 ^ (64 * l.toNat) = X at *
  have hodd : (low64 d.1 &&& 1 == 1) = true ↔ X / t.val % 2 = 1 := by
    rw [and1_eq_one, low64_spec, vq, Nat.mod_mod_of_dvd _ (by decide)]
  -- the remainder by `2 t`
  have hu : ∀ u : Res BigNat, u = (if (low64 d.1 &&& 1 == 1) = true then add d.2 t else pure d.2) →
      u.ok → u.get.val = X % (2 * t.val) ∧ u.get.IsNorm := by
    intro u hu hok
    subst hu
    by_cases h : (low64 d.1 &&& 1 == 1) = true
    · simp only [h, ↓reduceIte] at hok ⊢
      obtain ⟨v, n⟩ := val_add d.2 t hok
      refine ⟨?_, n⟩
      rw [v, vr, e2, hodd.mp h]; lia
    · simp only [h, Bool.false_eq_true, ↓reduceIte] at hok ⊢
      refine ⟨?_, nr⟩
      have : X / t.val % 2 = 0 := by have := fun e => h (hodd.mpr e); lia
      rw [Res.pure_get, vr, e2, this]; lia
  have hqv : q.val = X / (2 * t.val) := by rw [q1, vq, e1]
  by_cases ho : (low64 d.1 &&& 1 == 1) = true
  · simp only [ho, ↓reduceIte, Res.bind_get, Res.bind_ok] at hrest ⊢
    obtain ⟨hu1, hrest⟩ := hrest
    obtain ⟨vu, nu⟩ := hu _ (by simp [ho]) hu1
    generalize (add d.2 t).get = u at *
    obtain ⟨e, v, n⟩ := sqrtStep_tail t q u l hrest
    rw [e]
    exact ⟨hqv, vu, by rw [v], n, q2, nu⟩
  · simp only [ho, Bool.false_eq_true, ↓reduceIte, Res.bind_get, Res.bind_ok, Res.pure_get,
      Res.pure_ok, true_and] at hrest ⊢
    obtain ⟨vu, nu⟩ := hu (pure d.2) (by simp [ho]) trivial
    simp only [Res.pure_get] at vu nu
    generalize d.2 = u at vu nu hrest ⊢
    obtain ⟨e, v, n⟩ := sqrtStep_tail t q u l hrest
    rw [e]
    exact ⟨hqv, vu, by rw [v], n, q2, nu⟩

/-- Zimmermann's step on `N = M B² + a₁ B + a₀`, as `sqrtRemRec` and `sqrtTop` use it. -/
public theorem sqrt_step_arith {N B t X U : Nat} (hB : 0 < B) (ht : t = Nat.sqrt (N / (B * B)))
    (hX : X = (N / (B * B) - t * t) * B + N / B % B) (hU : U = X % (2 * t) * B + N % B)
    (hs : B ≤ 2 * t) :
    (X / (2 * t) * (X / (2 * t)) ≤ U →
      Nat.sqrt N = t * B + X / (2 * t) ∧ N - Nat.sqrt N * Nat.sqrt N = U - X / (2 * t) * (X / (2 * t))) ∧
    (U < X / (2 * t) * (X / (2 * t)) →
      Nat.sqrt N = t * B + X / (2 * t) - 1 ∧
      N - Nat.sqrt N * Nat.sqrt N = U + (2 * (t * B + X / (2 * t)) - 1) - X / (2 * t) * (X / (2 * t)) ∧
      1 ≤ X / (2 * t) ∧ X / (2 * t) * (X / (2 * t)) ≤ U + (2 * (t * B + X / (2 * t)) - 1)) ∧
    (B ≤ X % (2 * t) → X / (2 * t) * (X / (2 * t)) ≤ U) := by
  have hsp := split3 N B
  obtain ⟨hqB, -, k₁, k₂⟩ := karatsuba_sqrt (B := B) (N' := N / (B * B)) (a₁ := N / B % B)
    (a₀ := N % B) ht (Nat.mod_lt _ hB) (Nat.mod_lt _ hB) hs (q := X / (2 * t)) (u := X % (2 * t))
    (by rw [hX]) (by rw [hX])
  rw [← hsp, ← hU] at k₁ k₂
  refine ⟨fun h => ?_, fun h => ?_, fun h => ?_⟩
  · obtain ⟨e1, e2⟩ := k₁ h; exact ⟨e1, by rw [e1]; exact e2⟩
  · obtain ⟨e1, e2, e3⟩ := k₂ h; exact ⟨e1, by rw [e1]; exact e2, e3⟩
  have : X / (2 * t) * (X / (2 * t)) ≤ B * B := Nat.mul_le_mul hqB hqB
  have : B * B ≤ X % (2 * t) * B := Nat.mul_le_mul_right _ h
  lia

public theorem BigNat.val_two (a : BigNat) (h : a.n ≤ 2) : a.val = a.digit 0 + a.digit 1 * 2 ^ 64 := by
  rw [← a.valUpTo_of_n_le 2 h]; simp [BigNat.valUpTo]

public theorem BigNat.val_four (a : BigNat) (h : a.n ≤ 4) :
    a.val = a.digit 0 + a.digit 1 * 2 ^ 64 + a.digit 2 * 2 ^ 128 + a.digit 3 * 2 ^ 192 := by
  rw [← a.valUpTo_of_n_le 4 h]; simp [BigNat.valUpTo]

public theorem cmp_ne_gt_iff (x y : BigNat) (hx : x.IsNorm) (hy : y.IsNorm) :
    (cmp x y != .gt) = true ↔ x.val ≤ y.val := by
  have := cmp_gt_iff x y hx hy
  constructor
  · intro h; have : ¬ y.val < x.val := fun h' => by
      have := this.mpr h'; simp_all
    lia
  · intro h; have : ¬ (cmp x y == .gt) = true := fun h' => by have := this.mp h'; lia
    simpa using this

/-- The top part of `N` for the recursive call, and its bounds. -/
public theorem sqrt_top_bounds {N n l : Nat} (hl : l < n) (hlt : N < 2 ^ (128 * n))
    (hge : 2 ^ (128 * n) ≤ 4 * N) :
    N / 2 ^ (128 * l) < 2 ^ (128 * (n - l)) ∧ 2 ^ (128 * (n - l)) ≤ 4 * (N / 2 ^ (128 * l)) := by
  have e : 2 ^ (128 * n) = 2 ^ (128 * (n - l)) * 2 ^ (128 * l) := by
    rw [← Nat.pow_add]; congr 1; lia
  constructor
  · rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← e]; exact hlt
  · have e2 : 2 ^ (128 * (n - l)) = 4 * 2 ^ (128 * (n - l) - 2) := by
        rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
    rw [e2]
    apply Nat.mul_le_mul_left
    rw [Nat.le_div_iff_mul_le (Nat.two_pow_pos _)]
    have : 4 * (2 ^ (128 * (n - l) - 2) * 2 ^ (128 * l)) ≤ 4 * N := by
      rw [← Nat.mul_assoc, ← e2, ← e]; exact hge
    lia

/-! ## Fixed sizes -/

public theorem mulAdd_eq (a b c k : UInt64) :
    (mulAdd a b c k).1.toNat + (mulAdd a b c k).2.toNat * 2 ^ 64 =
      a.toNat * b.toNat + c.toNat + k.toNat := by
  obtain ⟨h1, h2⟩ := toNat_mulAdd a b c k
  rw [h1, h2]
  have := Nat.div_add_mod (a.toNat * b.toNat + c.toNat + k.toNat) (2 ^ 64)
  lia

public theorem u64_beq0 (x : UInt64) : (x == 0) = true ↔ x.toNat = 0 := by
  simp only [beq_iff_eq, ← UInt64.toNat_inj, UInt64.toNat_zero]

public theorem u64_bne0 (x : UInt64) : (x != 0) = true ↔ x.toNat ≠ 0 := by
  simp only [bne_iff_ne, ne_eq, ← UInt64.toNat_inj, UInt64.toNat_zero]

/-- The bounds of a trial quotient digit within one of `W / V`, by multiplication. -/
public theorem trial_mul_bounds {q W V : Nat} (hV : 0 < V) (hlo : W / V ≤ q) (hhi : q ≤ W / V + 1) :
    q * V ≤ W + V ∧ W < q * V + V := by
  have h1 := Nat.mul_le_mul_right V hhi
  have h2 := Nat.mul_le_mul_right V hlo
  have h3 := Nat.div_mul_le_self W V
  have h4 := Nat.div_add_mod W V
  have h5 := Nat.mod_lt W hV
  rw [Nat.add_mul, Nat.one_mul] at h1
  rw [Nat.mul_comm] at h4
  constructor <;> lia

public theorem div3by2_spec (x2 x1 x0 t1 t0 : UInt64) (ht : 2 ^ 63 ≤ t1.toNat)
    (hx : x2.toNat * 2 ^ 64 + x1.toNat < t1.toNat * 2 ^ 64 + t0.toNat) :
    (div3by2 x2 x1 x0 t1 t0).1.toNat * (t1.toNat * 2 ^ 64 + t0.toNat) +
        ((div3by2 x2 x1 x0 t1 t0).2.1.toNat * 2 ^ 64 + (div3by2 x2 x1 x0 t1 t0).2.2.toNat) =
      x2.toNat * 2 ^ 128 + x1.toNat * 2 ^ 64 + x0.toNat ∧
    (div3by2 x2 x1 x0 t1 t0).2.1.toNat * 2 ^ 64 + (div3by2 x2 x1 x0 t1 t0).2.2.toNat <
      t1.toNat * 2 ^ 64 + t0.toNat := by
  have hx0 := x0.toNat_lt; have hx1 := x1.toNat_lt; have hx2 := x2.toNat_lt
  have ht0 := t0.toNat_lt; have ht1 := t1.toNat_lt
  obtain ⟨hqB, hlo, hhi⟩ := trial_spec t1 t0 x0 x2 x1 0 0 0 (t1.toNat * 2 ^ 64 + t0.toNat)
    (x2.toNat * 2 ^ 128 + x1.toNat * 2 ^ 64 + x0.toNat) (by simp) (by simp) (by simp; lia)
    (by simp) (by rw [base_eq]; lia) (by simp; lia)
  obtain ⟨h1, h2⟩ := trial_mul_bounds (by lia) hlo hhi
  have hP : (trial x2 x1 x0 t1 t0).toNat * (t1.toNat * 2 ^ 64 + t0.toNat) =
      (trial x2 x1 x0 t1 t0).toNat * t1.toNat * 2 ^ 64 + (trial x2 x1 x0 t1 t0).toNat * t0.toNat := by
    rw [Nat.mul_add, ← Nat.mul_assoc]
  unfold div3by2
  dsimp only
  generalize trial x2 x1 x0 t1 t0 = q at *
  have m0 := mulAdd_eq q t0 0 0
  generalize mulAdd q t0 0 0 = p0 at *
  have m1 := mulAdd_eq q t1 p0.2 0
  generalize mulAdd q t1 p0.2 0 = p1 at *
  obtain ⟨s0, b0⟩ := subb_spec x0 p0.1 0 (by simp)
  generalize subb x0 p0.1 0 = d0 at *
  obtain ⟨s1, b1⟩ := subb_spec x1 p1.1 d0.2 b0
  generalize subb x1 p1.1 d0.2 = d1 at *
  obtain ⟨s2, b2⟩ := subb_spec x2 p1.2 d1.2 b1
  generalize subb x2 p1.2 d1.2 = d2 at *
  obtain ⟨a0, c0⟩ := addc_spec d0.1 t0 0 (by simp)
  generalize addc d0.1 t0 0 = e0 at *
  obtain ⟨a1, c1⟩ := addc_spec d1.1 t1 e0.2 c0
  generalize addc d1.1 t1 e0.2 = e1 at *
  simp only [UInt64.toNat_zero, Nat.add_zero] at *
  have := d0.1.toNat_lt; have := d1.1.toNat_lt; have := d2.1.toNat_lt
  have := e0.1.toNat_lt; have := e1.1.toNat_lt
  have := p0.1.toNat_lt; have := p0.2.toNat_lt; have := p1.1.toNat_lt; have := p1.2.toNat_lt
  by_cases hneg : d2.2.toNat = 0
  · have hb : (d2.2 != 0) = false := by
      rw [Bool.eq_false_iff]; exact fun h => (u64_bne0 _).mp h hneg
    simp only [hb, Bool.false_eq_true, ↓reduceIte]
    constructor <;> lia
  · have hb : (d2.2 != 0) = true := (u64_bne0 _).mpr hneg
    simp only [hb, ↓reduceIte]
    have hq1 : 1 ≤ q.toNat := by lia
    rw [toNat_sub_of_le' q 1 (by simpa using hq1), UInt64.toNat_one, Nat.sub_one_mul]
    have hPV : t1.toNat * 2 ^ 64 + t0.toNat ≤ q.toNat * (t1.toNat * 2 ^ 64 + t0.toNat) :=
      Nat.le_mul_of_pos_left _ hq1
    generalize q.toNat * (t1.toNat * 2 ^ 64 + t0.toNat) = P at *
    generalize q.toNat * t1.toNat = A at *
    generalize q.toNat * t0.toNat = C at *
    have hs : x2.toNat * 2 ^ 128 + x1.toNat * 2 ^ 64 + x0.toNat + d2.2.toNat * 2 ^ 192 =
        P + d0.1.toNat + d1.1.toNat * 2 ^ 64 + d2.1.toNat * 2 ^ 128 := by lia
    have h21 : d2.2.toNat = 1 := by lia
    have hd2 : d2.1.toNat = 2 ^ 64 - 1 := by lia
    have he : e1.2.toNat = 1 := by lia
    refine ⟨by lia, by lia⟩

public theorem div4by3_spec (x3 x2 x1 x0 t2 t1 t0 : UInt64) (ht : 2 ^ 63 ≤ t2.toNat)
    (hx : x3.toNat * 2 ^ 128 + x2.toNat * 2 ^ 64 + x1.toNat <
      t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) :
    (div4by3 x3 x2 x1 x0 t2 t1 t0).1.toNat * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) +
        ((div4by3 x3 x2 x1 x0 t2 t1 t0).2.1.toNat * 2 ^ 128 +
          (div4by3 x3 x2 x1 x0 t2 t1 t0).2.2.1.toNat * 2 ^ 64 +
          (div4by3 x3 x2 x1 x0 t2 t1 t0).2.2.2.toNat) =
      x3.toNat * 2 ^ 192 + x2.toNat * 2 ^ 128 + x1.toNat * 2 ^ 64 + x0.toNat ∧
    (div4by3 x3 x2 x1 x0 t2 t1 t0).2.1.toNat * 2 ^ 128 +
        (div4by3 x3 x2 x1 x0 t2 t1 t0).2.2.1.toNat * 2 ^ 64 +
        (div4by3 x3 x2 x1 x0 t2 t1 t0).2.2.2.toNat <
      t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat := by
  have hx0 := x0.toNat_lt; have hx1 := x1.toNat_lt; have hx2 := x2.toNat_lt
  have hx3 := x3.toNat_lt
  have ht0 := t0.toNat_lt; have ht1 := t1.toNat_lt; have ht2 := t2.toNat_lt
  obtain ⟨hqB, hlo, hhi⟩ := trial_spec t2 t1 x1 x3 x2 1 t0.toNat x0.toNat
    (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat)
    (x3.toNat * 2 ^ 192 + x2.toNat * 2 ^ 128 + x1.toNat * 2 ^ 64 + x0.toNat) (by simp; lia)
    (by simpa using ht0) (by simp; lia) (by simpa using hx0) (by rw [base_eq]; lia) (by simp; lia)
  obtain ⟨h1, h2⟩ := trial_mul_bounds (by lia) hlo hhi
  have hP : (trial x3 x2 x1 t2 t1).toNat * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) =
      (trial x3 x2 x1 t2 t1).toNat * t2.toNat * 2 ^ 128 +
        (trial x3 x2 x1 t2 t1).toNat * t1.toNat * 2 ^ 64 + (trial x3 x2 x1 t2 t1).toNat * t0.toNat := by
    rw [Nat.mul_add, Nat.mul_add, ← Nat.mul_assoc, ← Nat.mul_assoc]
  unfold div4by3
  dsimp only
  generalize trial x3 x2 x1 t2 t1 = q at *
  have m0 := mulAdd_eq q t0 0 0
  generalize mulAdd q t0 0 0 = p0 at *
  have m1 := mulAdd_eq q t1 p0.2 0
  generalize mulAdd q t1 p0.2 0 = p1 at *
  have m2 := mulAdd_eq q t2 p1.2 0
  generalize mulAdd q t2 p1.2 0 = p2 at *
  obtain ⟨s0, b0⟩ := subb_spec x0 p0.1 0 (by simp)
  generalize subb x0 p0.1 0 = d0 at *
  obtain ⟨s1, b1⟩ := subb_spec x1 p1.1 d0.2 b0
  generalize subb x1 p1.1 d0.2 = d1 at *
  obtain ⟨s2, b2⟩ := subb_spec x2 p2.1 d1.2 b1
  generalize subb x2 p2.1 d1.2 = d2 at *
  obtain ⟨s3, b3⟩ := subb_spec x3 p2.2 d2.2 b2
  generalize subb x3 p2.2 d2.2 = d3 at *
  obtain ⟨a0, c0⟩ := addc_spec d0.1 t0 0 (by simp)
  generalize addc d0.1 t0 0 = e0 at *
  obtain ⟨a1, c1⟩ := addc_spec d1.1 t1 e0.2 c0
  generalize addc d1.1 t1 e0.2 = e1 at *
  obtain ⟨a2, c2⟩ := addc_spec d2.1 t2 e1.2 c1
  generalize addc d2.1 t2 e1.2 = e2 at *
  simp only [UInt64.toNat_zero, Nat.add_zero] at *
  have := d0.1.toNat_lt; have := d1.1.toNat_lt; have := d2.1.toNat_lt; have := d3.1.toNat_lt
  have := e0.1.toNat_lt; have := e1.1.toNat_lt; have := e2.1.toNat_lt
  have := p0.1.toNat_lt; have := p0.2.toNat_lt; have := p1.1.toNat_lt; have := p1.2.toNat_lt
  have := p2.1.toNat_lt; have := p2.2.toNat_lt
  by_cases hneg : d3.2.toNat = 0
  · have hb : (d3.2 != 0) = false := by
      rw [Bool.eq_false_iff]; exact fun h => (u64_bne0 _).mp h hneg
    simp only [hb, Bool.false_eq_true, ↓reduceIte]
    generalize q.toNat * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) = P at *
    generalize q.toNat * t2.toNat = A2 at *
    generalize q.toNat * t1.toNat = A1 at *
    generalize q.toNat * t0.toNat = A0 at *
    constructor <;> lia
  · have hb : (d3.2 != 0) = true := (u64_bne0 _).mpr hneg
    simp only [hb, ↓reduceIte]
    have hq1 : 1 ≤ q.toNat := by
      refine Nat.pos_of_ne_zero fun h0 => ?_
      rw [h0] at m0 m1 m2
      lia
    rw [toNat_sub_of_le' q 1 (by simpa using hq1), UInt64.toNat_one, Nat.sub_one_mul]
    have hPV : t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat ≤
        q.toNat * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) :=
      Nat.le_mul_of_pos_left _ hq1
    generalize q.toNat * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat) = P at *
    generalize q.toNat * t2.toNat = A2 at *
    generalize q.toNat * t1.toNat = A1 at *
    generalize q.toNat * t0.toNat = A0 at *
    have h31 : d3.2.toNat = 1 := by lia
    have hd3 : d3.1.toNat = 2 ^ 64 - 1 := by lia
    have he : e2.2.toNat = 1 := by lia
    constructor <;> lia

public theorem reduce2_spec (r2 r1 r0 t1 t0 : UInt64)
    (hr : r2.toNat * 2 ^ 128 + r1.toNat * 2 ^ 64 + r0.toNat ≤ 2 * (t1.toNat * 2 ^ 64 + t0.toNat))
    (hbad : (reduce2 r2 r1 r0 t1 t0).2.1 = false) :
    (reduce2 r2 r1 r0 t1 t0).2.2.1.toNat * 2 ^ 64 + (reduce2 r2 r1 r0 t1 t0).2.2.2.toNat <
        t1.toNat * 2 ^ 64 + t0.toNat ∧
      r2.toNat * 2 ^ 128 + r1.toNat * 2 ^ 64 + r0.toNat =
        (if (reduce2 r2 r1 r0 t1 t0).1 = true then t1.toNat * 2 ^ 64 + t0.toNat else 0) +
          ((reduce2 r2 r1 r0 t1 t0).2.2.1.toNat * 2 ^ 64 + (reduce2 r2 r1 r0 t1 t0).2.2.2.toNat) := by
  have := r0.toNat_lt; have := r1.toNat_lt; have := r2.toNat_lt
  have := t0.toNat_lt; have := t1.toNat_lt
  unfold reduce2 at hbad ⊢
  dsimp only at hbad ⊢
  obtain ⟨s0, b0⟩ := subb_spec r0 t0 0 (by simp)
  obtain ⟨s1, b1⟩ := subb_spec r1 t1 (subb r0 t0 0).2 b0
  obtain ⟨s2, b2⟩ := subb_spec r2 0 (subb r1 t1 (subb r0 t0 0).2).2 b1
  simp only [UInt64.toNat_zero, Nat.add_zero, Nat.zero_add] at s0 s2
  have := (subb r0 t0 0).1.toNat_lt; have := (subb r1 t1 (subb r0 t0 0).2).1.toNat_lt
  have := (subb r2 0 (subb r1 t1 (subb r0 t0 0).2).2).1.toNat_lt
  by_cases hg : ((subb r2 0 (subb r1 t1 (subb r0 t0 0).2).2).2 == 0) = true
  · have hge := (u64_beq0 _).mp hg
    simp only [hg, ↓reduceIte, Bool.true_and] at hbad ⊢
    obtain ⟨w0s, w0b⟩ := subb_spec (subb r0 t0 0).1 t0 0 (by simp)
    obtain ⟨w1s, w1b⟩ := subb_spec (subb r1 t1 (subb r0 t0 0).2).1 t1
      (subb (subb r0 t0 0).1 t0 0).2 w0b
    have hw := fun h => (Bool.eq_false_iff.mp hbad) ((u64_beq0 _).mpr h)
    simp only [UInt64.toNat_zero, Nat.add_zero] at w0s
    constructor <;> lia
  · have hge : (subb r2 0 (subb r1 t1 (subb r0 t0 0).2).2).2.toNat ≠ 0 :=
      fun h => hg ((u64_beq0 _).mpr h)
    simp only [hg, Bool.false_eq_true, ↓reduceIte, Nat.zero_add]
    constructor <;> lia

public theorem reduce3_spec (r3 r2 r1 r0 t2 t1 t0 : UInt64)
    (hr : r3.toNat * 2 ^ 192 + r2.toNat * 2 ^ 128 + r1.toNat * 2 ^ 64 + r0.toNat ≤
      2 * (t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat))
    (hbad : (reduce3 r3 r2 r1 r0 t2 t1 t0).2.1 = false) :
    (reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.1.toNat * 2 ^ 128 +
        (reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.2.1.toNat * 2 ^ 64 +
        (reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.2.2.toNat <
        t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat ∧
      r3.toNat * 2 ^ 192 + r2.toNat * 2 ^ 128 + r1.toNat * 2 ^ 64 + r0.toNat =
        (if (reduce3 r3 r2 r1 r0 t2 t1 t0).1 = true then
          t2.toNat * 2 ^ 128 + t1.toNat * 2 ^ 64 + t0.toNat else 0) +
          ((reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.1.toNat * 2 ^ 128 +
            (reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.2.1.toNat * 2 ^ 64 +
            (reduce3 r3 r2 r1 r0 t2 t1 t0).2.2.2.2.toNat) := by
  have := r0.toNat_lt; have := r1.toNat_lt; have := r2.toNat_lt; have := r3.toNat_lt
  have := t0.toNat_lt; have := t1.toNat_lt; have := t2.toNat_lt
  unfold reduce3 at hbad ⊢
  dsimp only at hbad ⊢
  obtain ⟨s0, b0⟩ := subb_spec r0 t0 0 (by simp)
  obtain ⟨s1, b1⟩ := subb_spec r1 t1 (subb r0 t0 0).2 b0
  obtain ⟨s2, b2⟩ := subb_spec r2 t2 (subb r1 t1 (subb r0 t0 0).2).2 b1
  obtain ⟨s3, b3⟩ := subb_spec r3 0 (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).2 b2
  simp only [UInt64.toNat_zero, Nat.add_zero, Nat.zero_add] at s0 s3
  have := (subb r0 t0 0).1.toNat_lt; have := (subb r1 t1 (subb r0 t0 0).2).1.toNat_lt
  have := (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).1.toNat_lt
  have := (subb r3 0 (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).2).1.toNat_lt
  by_cases hg : ((subb r3 0 (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).2).2 == 0) = true
  · have hge := (u64_beq0 _).mp hg
    simp only [hg, ↓reduceIte, Bool.true_and] at hbad ⊢
    obtain ⟨w0s, w0b⟩ := subb_spec (subb r0 t0 0).1 t0 0 (by simp)
    obtain ⟨w1s, w1b⟩ := subb_spec (subb r1 t1 (subb r0 t0 0).2).1 t1
      (subb (subb r0 t0 0).1 t0 0).2 w0b
    obtain ⟨w2s, w2b⟩ := subb_spec (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).1 t2
      (subb (subb r1 t1 (subb r0 t0 0).2).1 t1 (subb (subb r0 t0 0).1 t0 0).2).2 w1b
    have hw := fun h => (Bool.eq_false_iff.mp hbad) ((u64_beq0 _).mpr h)
    simp only [UInt64.toNat_zero, Nat.add_zero] at w0s
    constructor <;> lia
  · have hge : (subb r3 0 (subb r2 t2 (subb r1 t1 (subb r0 t0 0).2).2).2).2.toNat ≠ 0 :=
      fun h => hg ((u64_beq0 _).mpr h)
    simp only [hg, Bool.false_eq_true, ↓reduceIte, Nat.zero_add]
    constructor <;> lia

public theorem toNat_topBit_or (g : Bool) (x : UInt64) :
    (topBit g ||| (x >>> 1)).toNat = (if g then 2 ^ 63 else 0) + x.toNat / 2 := by
  cases g <;> simp only [topBit] <;> rw [or_shift63 _ _ (by decide)] <;> simp

public theorem toNat_and1 (x : UInt64) : (x &&& 1).toNat = x.toNat % 2 := by
  rw [UInt64.toNat_and]; exact Nat.and_one_is_mod _

public theorem toNat_low_or (x y : UInt64) :
    (((x &&& 1) <<< 63) ||| (y >>> 1)).toNat = x.toNat % 2 * 2 ^ 63 + y.toNat / 2 := by
  rw [or_shift63 _ _ (UInt64.le_iff_toNat_le.mpr (by rw [toNat_and1]; simp; lia)), toNat_and1]

/--
The quotient and remainder by `2 t` of Zimmermann's step from those by `t`: for `r = g t + b` with
`g ∈ {0, 1}` and `b < t`, and `b B + a₁ = Q t + c` with `c < t`.
-/
public theorem zstep_arith {N' t B H a₁ b Q c : Nat} (g : Bool) (htpos : 0 < t) (hB : B = 2 * H)
    (hrb : N' - t * t = (if g then t else 0) + b) (hdiv : Q * t + c = b * B + a₁) (hc : c < t) :
    ((N' - t * t) * B + a₁) / (2 * t) = (if g then H else 0) + Q / 2 ∧
      ((N' - t * t) * B + a₁) % (2 * t) = c + Q % 2 * t := by
  have hX : (N' - t * t) * B + a₁ = ((if g then B else 0) + Q) * t + c := by
    rw [hrb]; cases g <;> simp only [↓reduceIte, Bool.false_eq_true] <;> grind
  obtain ⟨hd, hm⟩ := div_mod_of_eq htpos hX hc
  obtain ⟨d1, d2⟩ := divmod_two_mul _ t htpos
  rw [d1, d2, hd, hm]
  have e1 : ((if g then B else 0) + Q) / 2 = (if g then H else 0) + Q / 2 := by
    cases g <;> simp only [↓reduceIte, Bool.false_eq_true] <;> lia
  have e2 : ((if g then B else 0) + Q) % 2 = Q % 2 := by
    cases g <;> simp only [↓reduceIte, Bool.false_eq_true] <;> lia
  rw [e1, e2]; exact ⟨rfl, rfl⟩

theorem sqrtRem6_eq (n5 n4 n3 n2 n1 n0 : UInt64) {p : UInt64 × UInt64 × UInt64 × UInt64 × UInt64}
    {b : Bool × Bool × UInt64 × UInt64} {d : UInt64 × UInt64 × UInt64} {q : UInt64} {odd : Bool}
    {u0' u1' qq e0 e1 e2 e3 : UInt64 × UInt64} {u0 u1 u2 : UInt64}
    (hp : sqrtRem4 n5 n4 n3 n2 = p) (hb : reduce2 p.2.2.1 p.2.2.2.1 p.2.2.2.2 p.1 p.2.1 = b)
    (hd : div3by2 b.2.2.1 b.2.2.2 n1 p.1 p.2.1 = d) (hq : topBit b.1 ||| (d.1 >>> 1) = q)
    (hodd : (d.1 &&& 1 == 1) = odd) (hu0' : addc d.2.2 p.2.1 0 = u0')
    (hu1' : addc d.2.1 p.1 u0'.2 = u1') (hu0 : (if odd then u0'.1 else d.2.2) = u0)
    (hu1 : (if odd then u1'.1 else d.2.1) = u1) (hu2 : (if odd then u1'.2 else 0) = u2)
    (hqq : mulAdd q q 0 0 = qq) (he0 : subb n0 qq.1 0 = e0) (he1 : subb u0 qq.2 e0.2 = e1)
    (he2 : subb u1 0 e1.2 = e2) (he3 : subb u2 0 e2.2 = e3) :
    sqrtRem6 n5 n4 n3 n2 n1 n0 = (!b.2.1 && e3.2 == 0, p.1, p.2.1, q, e3.1, e2.1, e1.1, e0.1) := by
  subst_vars; rfl

public theorem sqrtRem6_spec (n5 n4 n3 n2 n1 n0 : UInt64) (h : 2 ^ 62 ≤ n5.toNat)
    (hok : (sqrtRem6 n5 n4 n3 n2 n1 n0).1 = true) {N : Nat}
    (hN : (n5.toNat * 2 ^ 192 + n4.toNat * 2 ^ 128 + n3.toNat * 2 ^ 64 + n2.toNat) * 2 ^ 128 +
      n1.toNat * 2 ^ 64 + n0.toNat = N) :
    (sqrtRem6 n5 n4 n3 n2 n1 n0).2.1.toNat * 2 ^ 128 +
        (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.1.toNat * 2 ^ 64 +
        (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.2.1.toNat = Nat.sqrt N ∧
    (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.2.2.1.toNat * 2 ^ 192 +
        (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.1.toNat * 2 ^ 128 +
        (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.1.toNat * 2 ^ 64 +
        (sqrtRem6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.toNat = N - Nat.sqrt N * Nat.sqrt N := by
  have hn5 := n5.toNat_lt; have hn4 := n4.toNat_lt; have hn3 := n3.toNat_lt
  have hn2 := n2.toNat_lt; have hn1 := n1.toNat_lt; have hn0 := n0.toNat_lt
  obtain ⟨N', hN'⟩ : ∃ N', n5.toNat * 2 ^ 192 + n4.toNat * 2 ^ 128 + n3.toNat * 2 ^ 64 +
      n2.toNat = N' := ⟨_, rfl⟩
  have hsplit : N = N' * 2 ^ 64 * 2 ^ 64 + n1.toNat * 2 ^ 64 + n0.toNat := by
    rw [← hN, hN', Nat.mul_assoc N']
  obtain ⟨p, hp⟩ : ∃ p, sqrtRem4 n5 n4 n3 n2 = p := ⟨_, rfl⟩
  obtain ⟨b, hb⟩ : ∃ b, reduce2 p.2.2.1 p.2.2.2.1 p.2.2.2.2 p.1 p.2.1 = b := ⟨_, rfl⟩
  obtain ⟨d, hd⟩ : ∃ d, div3by2 b.2.2.1 b.2.2.2 n1 p.1 p.2.1 = d := ⟨_, rfl⟩
  obtain ⟨q, hq⟩ : ∃ q, topBit b.1 ||| (d.1 >>> 1) = q := ⟨_, rfl⟩
  obtain ⟨odd, hodd⟩ : ∃ odd, (d.1 &&& 1 == 1) = odd := ⟨_, rfl⟩
  obtain ⟨u0', hu0'⟩ : ∃ u, addc d.2.2 p.2.1 0 = u := ⟨_, rfl⟩
  obtain ⟨u1', hu1'⟩ : ∃ u, addc d.2.1 p.1 u0'.2 = u := ⟨_, rfl⟩
  obtain ⟨u0, hu0⟩ : ∃ u, (if odd then u0'.1 else d.2.2) = u := ⟨_, rfl⟩
  obtain ⟨u1, hu1⟩ : ∃ u, (if odd then u1'.1 else d.2.1) = u := ⟨_, rfl⟩
  obtain ⟨u2, hu2⟩ : ∃ u, (if odd then u1'.2 else 0) = u := ⟨_, rfl⟩
  obtain ⟨qq, hqq⟩ : ∃ x, mulAdd q q 0 0 = x := ⟨_, rfl⟩
  obtain ⟨e0, he0⟩ : ∃ x, subb n0 qq.1 0 = x := ⟨_, rfl⟩
  obtain ⟨e1, he1⟩ : ∃ x, subb u0 qq.2 e0.2 = x := ⟨_, rfl⟩
  obtain ⟨e2, he2⟩ : ∃ x, subb u1 0 e1.2 = x := ⟨_, rfl⟩
  obtain ⟨e3, he3⟩ : ∃ x, subb u2 0 e2.2 = x := ⟨_, rfl⟩
  rw [sqrtRem6_eq n5 n4 n3 n2 n1 n0 hp hb hd hq hodd hu0' hu1' hu0 hu1 hu2 hqq he0 he1 he2 he3]
    at hok ⊢
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at hok
  obtain ⟨hbad, he3z⟩ := hok
  have he3z := (u64_beq0 _).mp he3z
  dsimp only
  -- the top half
  obtain ⟨hs4, hr4⟩ := sqrtRem4_spec n5 n4 n3 n2 h hN'
  rw [hp] at hs4 hr4
  obtain ⟨T, hT⟩ : ∃ T, p.1.toNat * 2 ^ 64 + p.2.1.toNat = T := ⟨_, rfl⟩
  rw [hT] at hs4
  have hTlo : 2 ^ 127 ≤ T := by rw [hs4]; exact le_sqrt_of (by lia)
  have hThi : T < 2 ^ 128 := by rw [hs4]; exact sqrt_lt_of (by lia)
  have hRT := sqrt_rem_le N'
  rw [← hr4, ← hs4] at hRT
  rw [← hs4] at hr4
  have hp1 := p.1.toNat_lt; have hp0 := p.2.1.toNat_lt
  have ht1 : 2 ^ 63 ≤ p.1.toNat := by lia
  -- the remainder reduced below `T`
  obtain ⟨hb1, hb2⟩ := reduce2_spec p.2.2.1 p.2.2.2.1 p.2.2.2.2 p.1 p.2.1 (by lia)
    (by rw [hb]; exact hbad)
  rw [hb] at hb1 hb2
  -- the division by `T`
  obtain ⟨hd1, hd2⟩ := div3by2_spec b.2.2.1 b.2.2.2 n1 p.1 p.2.1 ht1 (by lia)
  rw [hd] at hd1 hd2
  obtain ⟨hz1, hz2⟩ := zstep_arith (N' := N') (t := T) (B := 2 ^ 64) (H := 2 ^ 63)
    (a₁ := n1.toNat) (b := b.2.2.1.toNat * 2 ^ 64 + b.2.2.2.toNat) (Q := d.1.toNat)
    (c := d.2.1.toNat * 2 ^ 64 + d.2.2.toNat) b.1 (by lia) (by decide) (by lia) (by lia) (by lia)
  have hqv := toNat_topBit_or b.1 d.1
  rw [hq] at hqv
  rw [← hqv] at hz1
  -- the remainder by `2 T`
  obtain ⟨U, hU⟩ : ∃ U, u2.toNat * 2 ^ 128 + u1.toNat * 2 ^ 64 + u0.toNat = U := ⟨_, rfl⟩
  have hUv : U = d.2.1.toNat * 2 ^ 64 + d.2.2.toNat + d.1.toNat % 2 * T := by
    obtain ⟨a0, a0b⟩ := addc_spec d.2.2 p.2.1 0 (by simp)
    rw [hu0'] at a0 a0b
    obtain ⟨a1, -⟩ := addc_spec d.2.1 p.1 u0'.2 (by rw [hu0'] at *; exact a0b)
    rw [hu1'] at a1
    simp only [UInt64.toNat_zero, Nat.add_zero] at a0
    cases hodd' : odd
    · have : d.1.toNat % 2 = 0 := by
        have h2 := Nat.mod_lt d.1.toNat (show 0 < 2 by decide)
        refine Nat.lt_one_iff.mp (Nat.lt_of_le_of_ne (Nat.le_of_lt_succ h2) fun h' => ?_)
        have := (and1_eq_one d.1).mpr h'
        rw [hodd, hodd'] at this; exact Bool.false_ne_true this
      simp only [hodd', Bool.false_eq_true, ↓reduceIte] at hu0 hu1 hu2
      subst hu0 hu1 hu2
      rw [this]; simp only [UInt64.toNat_zero] at hU; lia
    · have : d.1.toNat % 2 = 1 := (and1_eq_one d.1).mp (by rw [hodd, hodd'])
      simp only [hodd', ↓reduceIte] at hu0 hu1 hu2
      subst hu0 hu1 hu2
      rw [this]; lia
  have hn1' := n1.toNat_lt
  obtain ⟨-, -, k1, -⟩ := karatsuba_sqrt (B := 2 ^ 64) (N' := N') (a₁ := n1.toNat)
    (a₀ := n0.toNat) (t := T) (q := q.toNat) (u := U) hs4 hn1' hn0 (by lia) hz1.symm
    (by rw [hz2, hUv])
  -- the test `q² ≤ U 2^64 + n0` and the final remainder
  have hqq' := mulAdd_eq q q 0 0
  rw [hqq] at hqq'
  simp only [UInt64.toNat_zero, Nat.add_zero] at hqq'
  obtain ⟨f0, f0b⟩ := subb_spec n0 qq.1 0 (by simp)
  rw [he0] at f0 f0b
  obtain ⟨f1, f1b⟩ := subb_spec u0 qq.2 e0.2 f0b
  rw [he1] at f1 f1b
  obtain ⟨f2, f2b⟩ := subb_spec u1 0 e1.2 f1b
  rw [he2] at f2 f2b
  obtain ⟨f3, -⟩ := subb_spec u2 0 e2.2 f2b
  rw [he3] at f3
  simp only [UInt64.toNat_zero, Nat.add_zero, Nat.zero_add] at f0 f2 f3
  rw [he3z] at f3
  have hle : q.toNat * q.toNat ≤ U * 2 ^ 64 + n0.toNat := by lia
  obtain ⟨k1a, k1b⟩ := k1 hle
  rw [← hsplit] at k1a k1b
  rw [k1a, k1b]
  constructor <;> lia

theorem sqrt8_eq (n7 n6 n5 n4 n3 n2 n1 n0 : UInt64)
    {p : Bool × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64}
    {b : Bool × Bool × UInt64 × UInt64 × UInt64} {d : UInt64 × UInt64 × UInt64 × UInt64}
    {q : UInt64} {odd big : Bool} {u0' u1' u2' qq f0 f1 : UInt64 × UInt64} {u0 : UInt64}
    (hp : sqrtRem6 n7 n6 n5 n4 n3 n2 = p)
    (hb : reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2 p.2.1 p.2.2.1 p.2.2.2.1 = b)
    (hd : div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n1 p.2.1 p.2.2.1 p.2.2.2.1 = d)
    (hq : topBit b.1 ||| (d.1 >>> 1) = q) (hodd : (d.1 &&& 1 == 1) = odd)
    (hu0' : addc d.2.2.2 p.2.2.2.1 0 = u0') (hu1' : addc d.2.2.1 p.2.2.1 u0'.2 = u1')
    (hu2' : addc d.2.1 p.2.1 u1'.2 = u2')
    (hbig : (if odd then u2'.2 != 0 || u2'.1 != 0 || u1'.1 != 0 else d.2.1 != 0 || d.2.2.1 != 0) = big)
    (hu0 : (if odd then u0'.1 else d.2.2.2) = u0)
    (hqq : mulAdd q q 0 0 = qq) (hf0 : subb n0 qq.1 0 = f0) (hf1 : subb u0 qq.2 f0.2 = f1) :
    sqrt8 n7 n6 n5 n4 n3 n2 n1 n0 =
      (p.1 && !b.2.1, p.2.1, p.2.2.1, p.2.2.2.1, if !big && f1.2 != 0 then q - 1 else q) := by
  subst_vars; rfl

public theorem sqrt8_spec (n7 n6 n5 n4 n3 n2 n1 n0 : UInt64) (h : 2 ^ 62 ≤ n7.toNat)
    (hok : (sqrt8 n7 n6 n5 n4 n3 n2 n1 n0).1 = true) {N : Nat}
    (hN : ((n7.toNat * 2 ^ 192 + n6.toNat * 2 ^ 128 + n5.toNat * 2 ^ 64 + n4.toNat) * 2 ^ 128 +
      n3.toNat * 2 ^ 64 + n2.toNat) * 2 ^ 128 + n1.toNat * 2 ^ 64 + n0.toNat = N) :
    (sqrt8 n7 n6 n5 n4 n3 n2 n1 n0).2.1.toNat * 2 ^ 192 +
        (sqrt8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.1.toNat * 2 ^ 128 +
        (sqrt8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.1.toNat * 2 ^ 64 +
        (sqrt8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.toNat = Nat.sqrt N := by
  have hn1 := n1.toNat_lt; have hn0 := n0.toNat_lt
  obtain ⟨N', hN'⟩ : ∃ N', (n7.toNat * 2 ^ 192 + n6.toNat * 2 ^ 128 + n5.toNat * 2 ^ 64 +
      n4.toNat) * 2 ^ 128 + n3.toNat * 2 ^ 64 + n2.toNat = N' := ⟨_, rfl⟩
  have hN'lo : 2 ^ 191 * 2 ^ 191 ≤ N' := by have := n6.toNat_lt; rw [← hN']; lia
  have hN'hi : N' < 2 ^ 192 * 2 ^ 192 := by
    have := n7.toNat_lt; have := n6.toNat_lt; have := n5.toNat_lt; have := n4.toNat_lt
    have := n3.toNat_lt; have := n2.toNat_lt; rw [← hN']; lia
  have hsplit : N = N' * 2 ^ 64 * 2 ^ 64 + n1.toNat * 2 ^ 64 + n0.toNat := by
    rw [← hN, hN', Nat.mul_assoc N']
  obtain ⟨p, hp⟩ : ∃ p, sqrtRem6 n7 n6 n5 n4 n3 n2 = p := ⟨_, rfl⟩
  obtain ⟨b, hb⟩ : ∃ b, reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2
    p.2.1 p.2.2.1 p.2.2.2.1 = b := ⟨_, rfl⟩
  obtain ⟨d, hd⟩ : ∃ d, div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n1 p.2.1 p.2.2.1 p.2.2.2.1 = d :=
    ⟨_, rfl⟩
  obtain ⟨q, hq⟩ : ∃ q, topBit b.1 ||| (d.1 >>> 1) = q := ⟨_, rfl⟩
  obtain ⟨odd, hodd⟩ : ∃ odd, (d.1 &&& 1 == 1) = odd := ⟨_, rfl⟩
  obtain ⟨u0', hu0'⟩ : ∃ u, addc d.2.2.2 p.2.2.2.1 0 = u := ⟨_, rfl⟩
  obtain ⟨u1', hu1'⟩ : ∃ u, addc d.2.2.1 p.2.2.1 u0'.2 = u := ⟨_, rfl⟩
  obtain ⟨u2', hu2'⟩ : ∃ u, addc d.2.1 p.2.1 u1'.2 = u := ⟨_, rfl⟩
  obtain ⟨big, hbig⟩ : ∃ x, (if odd then u2'.2 != 0 || u2'.1 != 0 || u1'.1 != 0
    else d.2.1 != 0 || d.2.2.1 != 0) = x := ⟨_, rfl⟩
  obtain ⟨u0, hu0⟩ : ∃ u, (if odd then u0'.1 else d.2.2.2) = u := ⟨_, rfl⟩
  obtain ⟨qq, hqq⟩ : ∃ x, mulAdd q q 0 0 = x := ⟨_, rfl⟩
  obtain ⟨f0, hf0⟩ : ∃ x, subb n0 qq.1 0 = x := ⟨_, rfl⟩
  obtain ⟨f1, hf1⟩ : ∃ x, subb u0 qq.2 f0.2 = x := ⟨_, rfl⟩
  rw [sqrt8_eq n7 n6 n5 n4 n3 n2 n1 n0 hp hb hd hq hodd hu0' hu1' hu2' hbig hu0 hqq hf0 hf1]
    at hok ⊢
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at hok
  obtain ⟨hpok, hbad⟩ := hok
  dsimp only
  -- the top half
  obtain ⟨hs6, hr6⟩ := sqrtRem6_spec n7 n6 n5 n4 n3 n2 h (by rw [hp]; exact hpok) hN'
  rw [hp] at hs6 hr6
  obtain ⟨T, hT⟩ : ∃ T, p.2.1.toNat * 2 ^ 128 + p.2.2.1.toNat * 2 ^ 64 + p.2.2.2.1.toNat = T :=
    ⟨_, rfl⟩
  rw [hT] at hs6
  have hTlo : 2 ^ 191 ≤ T := by rw [hs6]; exact le_sqrt_of hN'lo
  have hThi : T < 2 ^ 192 := by rw [hs6]; exact sqrt_lt_of hN'hi
  have hRT := sqrt_rem_le N'
  rw [← hr6, ← hs6] at hRT
  rw [← hs6] at hr6
  have hp2 := p.2.1.toNat_lt; have hp1 := p.2.2.1.toNat_lt; have hp0 := p.2.2.2.1.toNat_lt
  have ht2 : 2 ^ 63 ≤ p.2.1.toNat := by lia
  -- the remainder reduced below `T`
  obtain ⟨hb1, hb2⟩ := reduce3_spec p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2
    p.2.1 p.2.2.1 p.2.2.2.1 (by lia) (by rw [hb]; exact hbad)
  rw [hb] at hb1 hb2
  -- the division by `T`
  obtain ⟨hd1, hd2⟩ := div4by3_spec b.2.2.1 b.2.2.2.1 b.2.2.2.2 n1 p.2.1 p.2.2.1 p.2.2.2.1 ht2
    (by lia)
  rw [hd] at hd1 hd2
  obtain ⟨hz1, hz2⟩ := zstep_arith (N' := N') (t := T) (B := 2 ^ 64) (H := 2 ^ 63)
    (a₁ := n1.toNat) (b := b.2.2.1.toNat * 2 ^ 128 + b.2.2.2.1.toNat * 2 ^ 64 + b.2.2.2.2.toNat)
    (Q := d.1.toNat) (c := d.2.1.toNat * 2 ^ 128 + d.2.2.1.toNat * 2 ^ 64 + d.2.2.2.toNat)
    b.1 (by lia) (by decide) (by lia) (by lia) (by lia)
  have hqv := toNat_topBit_or b.1 d.1
  rw [hq] at hqv
  rw [← hqv] at hz1
  -- the remainder `U` by `2 T`, and whether it has more than one word
  obtain ⟨U, hU⟩ : ∃ U, d.2.1.toNat * 2 ^ 128 + d.2.2.1.toNat * 2 ^ 64 + d.2.2.2.toNat +
      d.1.toNat % 2 * T = U := ⟨_, rfl⟩
  have hUb : (big = true → 2 ^ 64 ≤ U) ∧ (big = false → U = u0.toNat) := by
    obtain ⟨a0, a0b⟩ := addc_spec d.2.2.2 p.2.2.2.1 0 (by simp)
    rw [hu0'] at a0 a0b
    obtain ⟨a1, a1b⟩ := addc_spec d.2.2.1 p.2.2.1 u0'.2 (by rw [hu0'] at *; exact a0b)
    rw [hu1'] at a1 a1b
    obtain ⟨a2, -⟩ := addc_spec d.2.1 p.2.1 u1'.2 (by rw [hu1'] at *; exact a1b)
    rw [hu2'] at a2
    simp only [UInt64.toNat_zero, Nat.add_zero] at a0
    cases hodd' : odd
    · have : d.1.toNat % 2 = 0 := by
        have h2 := Nat.mod_lt d.1.toNat (show 0 < 2 by decide)
        refine Nat.lt_one_iff.mp (Nat.lt_of_le_of_ne (Nat.le_of_lt_succ h2) fun h' => ?_)
        have := (and1_eq_one d.1).mpr h'
        rw [hodd, hodd'] at this; exact Bool.false_ne_true this
      simp only [hodd', Bool.false_eq_true, ↓reduceIte] at hu0 hbig
      subst hu0 hbig
      rw [this] at hU
      simp only [Bool.or_eq_true, u64_bne0, Bool.or_eq_false_iff, bne_eq_false_iff_eq,
        ← UInt64.toNat_inj, UInt64.toNat_zero]
      constructor
      · intro h; rcases h with h | h <;> lia
      · intro h; lia
    · have : d.1.toNat % 2 = 1 := (and1_eq_one d.1).mp (by rw [hodd, hodd'])
      simp only [hodd', ↓reduceIte] at hu0 hbig
      subst hu0 hbig
      rw [this] at hU
      simp only [Bool.or_eq_true, u64_bne0, Bool.or_eq_false_iff, bne_eq_false_iff_eq,
        ← UInt64.toNat_inj, UInt64.toNat_zero]
      constructor
      · intro h; rcases h with (h | h) | h <;> lia
      · intro h; lia
  obtain ⟨-, -, k1, k2⟩ := karatsuba_sqrt (B := 2 ^ 64) (N' := N') (a₁ := n1.toNat)
    (a₀ := n0.toNat) (t := T) (q := q.toNat) (u := U) hs6 hn1 hn0 (by lia) hz1.symm
    (by rw [hz2, hU])
  rw [← hsplit] at k1 k2
  -- the test `q² ≤ U 2^64 + n0`
  have hqq' := mulAdd_eq q q 0 0
  rw [hqq] at hqq'
  simp only [UInt64.toNat_zero, Nat.add_zero] at hqq'
  obtain ⟨g0, g0b⟩ := subb_spec n0 qq.1 0 (by simp)
  rw [hf0] at g0 g0b
  obtain ⟨g1, g1b⟩ := subb_spec u0 qq.2 f0.2 g0b
  rw [hf1] at g1 g1b
  simp only [UInt64.toNat_zero, Nat.add_zero] at g0
  have hu0l := u0.toNat_lt; have hf0l := f0.1.toNat_lt; have hf1l := f1.1.toNat_lt
  have hql := q.toNat_lt
  have hqsq : q.toNat * q.toNat ≤ 2 ^ 64 * 2 ^ 64 := Nat.mul_le_mul (by lia) (by lia)
  by_cases hc : (!big && f1.2 != 0) = true
  · simp only [hc, ↓reduceIte]
    simp only [Bool.and_eq_true, Bool.not_eq_true', u64_bne0] at hc
    have hlt : U * 2 ^ 64 + n0.toNat < q.toNat * q.toNat := by
      rw [hUb.2 hc.1]; lia
    obtain ⟨k2a, -, k2c, -⟩ := k2 hlt
    rw [k2a, toNat_sub_of_le' _ _ (by simp; lia)]
    simp only [UInt64.toNat_one]
    lia
  · simp only [Bool.not_eq_true] at hc
    simp only [hc, Bool.false_eq_true, ↓reduceIte]
    have hle : q.toNat * q.toNat ≤ U * 2 ^ 64 + n0.toNat := by
      cases hbig' : big
      · have : f1.2.toNat = 0 := by
          simp only [hbig', Bool.not_false, Bool.true_and, bne_eq_false_iff_eq, ← UInt64.toNat_inj,
            UInt64.toNat_zero] at hc; lia
        rw [hUb.2 hbig']; lia
      · have := hUb.1 hbig'; lia
    rw [(k1 hle).1]
    lia

/-- The square of the two words `q1, q0` as in `sqrtRem10`. -/
public theorem sq2_spec {q1 q0 : UInt64} {a0 m x0 x1 a2 x2 : UInt64 × UInt64}
    (ha0 : mulAdd q0 q0 0 0 = a0) (hm : mulAdd q0 q1 0 0 = m) (hx0 : addc a0.2 m.1 0 = x0)
    (hx1 : addc x0.1 m.1 0 = x1) (ha2 : mulAdd q1 q1 m.2 (x0.2 + x1.2) = a2)
    (hx2 : addc a2.1 m.2 0 = x2) :
    (a2.2 + x2.2).toNat * 2 ^ 192 + x2.1.toNat * 2 ^ 128 + x1.1.toNat * 2 ^ 64 + a0.1.toNat =
      (q1.toNat * 2 ^ 64 + q0.toNat) * (q1.toNat * 2 ^ 64 + q0.toNat) := by
  have e0 := mulAdd_eq q0 q0 0 0; rw [ha0] at e0
  have e1 := mulAdd_eq q0 q1 0 0; rw [hm] at e1
  obtain ⟨c0, c0b⟩ := addc_spec a0.2 m.1 0 (by simp); rw [hx0] at c0 c0b
  obtain ⟨c1, c1b⟩ := addc_spec x0.1 m.1 0 (by simp); rw [hx1] at c1 c1b
  have hs : (x0.2 + x1.2).toNat = x0.2.toNat + x1.2.toNat := by
    rw [UInt64.toNat_add]; exact Nat.mod_eq_of_lt (by lia)
  have e2 := mulAdd_eq q1 q1 m.2 (x0.2 + x1.2); rw [ha2, hs] at e2
  obtain ⟨c2, -⟩ := addc_spec a2.1 m.2 0 (by simp); rw [hx2] at c2
  simp only [UInt64.toNat_zero, Nat.add_zero] at e0 e1 c0 c1 c2
  have hq0 := q0.toNat_lt; have hq1 := q1.toNat_lt
  have hsq : (q1.toNat * 2 ^ 64 + q0.toNat) * (q1.toNat * 2 ^ 64 + q0.toNat) =
      q1.toNat * q1.toNat * 2 ^ 128 + 2 * (q0.toNat * q1.toNat) * 2 ^ 64 + q0.toNat * q0.toNat := by
    rw [Nat.add_mul, Nat.mul_add, Nat.mul_add]
    rw [Nat.mul_comm (q1.toNat * 2 ^ 64) q0.toNat]; lia
  have hlt : (q1.toNat * 2 ^ 64 + q0.toNat) * (q1.toNat * 2 ^ 64 + q0.toNat) < 2 ^ 128 * 2 ^ 128 :=
    Nat.mul_lt_mul'' (by lia) (by lia)
  have hw : (a2.2 + x2.2).toNat = a2.2.toNat + x2.2.toNat := by
    rw [UInt64.toNat_add]; exact Nat.mod_eq_of_lt (by lia)
  rw [hw]; lia

theorem sqrtRem10_eq (n9 n8 n7 n6 n5 n4 n3 n2 n1 n0 : UInt64)
    {p : Bool × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64 × UInt64}
    {b : Bool × Bool × UInt64 × UInt64 × UInt64} {d e : UInt64 × UInt64 × UInt64 × UInt64}
    {q1 q0 : UInt64} {odd : Bool}
    {u0' u1' u2' a0 m x0 x1 a2 x2 f0 f1 f2 f3 f4 f5 : UInt64 × UInt64} {u0 u1 u2 u3 : UInt64}
    (hp : sqrtRem6 n9 n8 n7 n6 n5 n4 = p)
    (hb : reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2 p.2.1 p.2.2.1 p.2.2.2.1 = b)
    (hd : div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n3 p.2.1 p.2.2.1 p.2.2.2.1 = d)
    (he : div4by3 d.2.1 d.2.2.1 d.2.2.2 n2 p.2.1 p.2.2.1 p.2.2.2.1 = e)
    (hq1 : topBit b.1 ||| (d.1 >>> 1) = q1) (hq0 : ((d.1 &&& 1) <<< 63) ||| (e.1 >>> 1) = q0)
    (hodd : (e.1 &&& 1 == 1) = odd)
    (hu0' : addc e.2.2.2 p.2.2.2.1 0 = u0') (hu1' : addc e.2.2.1 p.2.2.1 u0'.2 = u1')
    (hu2' : addc e.2.1 p.2.1 u1'.2 = u2')
    (hu0 : (if odd then u0'.1 else e.2.2.2) = u0) (hu1 : (if odd then u1'.1 else e.2.2.1) = u1)
    (hu2 : (if odd then u2'.1 else e.2.1) = u2) (hu3 : (if odd then u2'.2 else 0) = u3)
    (ha0 : mulAdd q0 q0 0 0 = a0) (hm : mulAdd q0 q1 0 0 = m) (hx0 : addc a0.2 m.1 0 = x0)
    (hx1 : addc x0.1 m.1 0 = x1) (ha2 : mulAdd q1 q1 m.2 (x0.2 + x1.2) = a2)
    (hx2 : addc a2.1 m.2 0 = x2)
    (hf0 : subb n0 a0.1 0 = f0) (hf1 : subb n1 x1.1 f0.2 = f1) (hf2 : subb u0 x2.1 f1.2 = f2)
    (hf3 : subb u1 (a2.2 + x2.2) f2.2 = f3) (hf4 : subb u2 0 f3.2 = f4)
    (hf5 : subb u3 0 f4.2 = f5) :
    sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0 =
      (p.1 && !b.2.1 && f5.2 == 0, p.2.1, p.2.2.1, p.2.2.2.1, q1, q0,
        f5.1, f4.1, f3.1, f2.1, f1.1, f0.1) := by
  subst_vars; rfl

public theorem sqrtRem10_spec (n9 n8 n7 n6 n5 n4 n3 n2 n1 n0 : UInt64) (h : 2 ^ 62 ≤ n9.toNat)
    (hok : (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).1 = true) {N : Nat}
    (hN : (((n9.toNat * 2 ^ 192 + n8.toNat * 2 ^ 128 + n7.toNat * 2 ^ 64 + n6.toNat) * 2 ^ 128 +
      n5.toNat * 2 ^ 64 + n4.toNat) * 2 ^ 128 + n3.toNat * 2 ^ 64 + n2.toNat) * 2 ^ 128 +
      n1.toNat * 2 ^ 64 + n0.toNat = N) :
    ((sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.1.toNat * 2 ^ 128 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.1.toNat * 2 ^ 64 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.1.toNat) * 2 ^ 128 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.1.toNat * 2 ^ 64 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.1.toNat = Nat.sqrt N ∧
    ((sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.1.toNat * 2 ^ 192 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.1.toNat * 2 ^ 128 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.2.1.toNat * 2 ^ 64 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.2.2.1.toNat) * 2 ^ 128 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.2.2.2.1.toNat * 2 ^ 64 +
        (sqrtRem10 n9 n8 n7 n6 n5 n4 n3 n2 n1 n0).2.2.2.2.2.2.2.2.2.2.2.toNat =
      N - Nat.sqrt N * Nat.sqrt N := by
  have hn3 := n3.toNat_lt; have hn2 := n2.toNat_lt; have hn1 := n1.toNat_lt; have hn0 := n0.toNat_lt
  obtain ⟨N', hN'⟩ : ∃ N', (n9.toNat * 2 ^ 192 + n8.toNat * 2 ^ 128 + n7.toNat * 2 ^ 64 +
      n6.toNat) * 2 ^ 128 + n5.toNat * 2 ^ 64 + n4.toNat = N' := ⟨_, rfl⟩
  have hN'lo : 2 ^ 191 * 2 ^ 191 ≤ N' := by have := n8.toNat_lt; rw [← hN']; lia
  have hN'hi : N' < 2 ^ 192 * 2 ^ 192 := by
    have := n9.toNat_lt; have := n8.toNat_lt; have := n7.toNat_lt; have := n6.toNat_lt
    have := n5.toNat_lt; have := n4.toNat_lt; rw [← hN']; lia
  have hsplit : N = N' * 2 ^ 128 * 2 ^ 128 + (n3.toNat * 2 ^ 64 + n2.toNat) * 2 ^ 128 +
      (n1.toNat * 2 ^ 64 + n0.toNat) := by
    rw [← hN, hN']; lia
  obtain ⟨p, hp⟩ : ∃ p, sqrtRem6 n9 n8 n7 n6 n5 n4 = p := ⟨_, rfl⟩
  obtain ⟨b, hb⟩ : ∃ b, reduce3 p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2
    p.2.1 p.2.2.1 p.2.2.2.1 = b := ⟨_, rfl⟩
  obtain ⟨d, hd⟩ : ∃ d, div4by3 b.2.2.1 b.2.2.2.1 b.2.2.2.2 n3 p.2.1 p.2.2.1 p.2.2.2.1 = d :=
    ⟨_, rfl⟩
  obtain ⟨e, he⟩ : ∃ e, div4by3 d.2.1 d.2.2.1 d.2.2.2 n2 p.2.1 p.2.2.1 p.2.2.2.1 = e := ⟨_, rfl⟩
  obtain ⟨q1, hq1⟩ : ∃ q, topBit b.1 ||| (d.1 >>> 1) = q := ⟨_, rfl⟩
  obtain ⟨q0, hq0⟩ : ∃ q, ((d.1 &&& 1) <<< 63) ||| (e.1 >>> 1) = q := ⟨_, rfl⟩
  obtain ⟨odd, hodd⟩ : ∃ odd, (e.1 &&& 1 == 1) = odd := ⟨_, rfl⟩
  obtain ⟨u0', hu0'⟩ : ∃ u, addc e.2.2.2 p.2.2.2.1 0 = u := ⟨_, rfl⟩
  obtain ⟨u1', hu1'⟩ : ∃ u, addc e.2.2.1 p.2.2.1 u0'.2 = u := ⟨_, rfl⟩
  obtain ⟨u2', hu2'⟩ : ∃ u, addc e.2.1 p.2.1 u1'.2 = u := ⟨_, rfl⟩
  obtain ⟨u0, hu0⟩ : ∃ u, (if odd then u0'.1 else e.2.2.2) = u := ⟨_, rfl⟩
  obtain ⟨u1, hu1⟩ : ∃ u, (if odd then u1'.1 else e.2.2.1) = u := ⟨_, rfl⟩
  obtain ⟨u2, hu2⟩ : ∃ u, (if odd then u2'.1 else e.2.1) = u := ⟨_, rfl⟩
  obtain ⟨u3, hu3⟩ : ∃ u, (if odd then u2'.2 else 0) = u := ⟨_, rfl⟩
  obtain ⟨a0, ha0⟩ : ∃ x, mulAdd q0 q0 0 0 = x := ⟨_, rfl⟩
  obtain ⟨m, hm⟩ : ∃ x, mulAdd q0 q1 0 0 = x := ⟨_, rfl⟩
  obtain ⟨x0, hx0⟩ : ∃ x, addc a0.2 m.1 0 = x := ⟨_, rfl⟩
  obtain ⟨x1, hx1⟩ : ∃ x, addc x0.1 m.1 0 = x := ⟨_, rfl⟩
  obtain ⟨a2, ha2⟩ : ∃ x, mulAdd q1 q1 m.2 (x0.2 + x1.2) = x := ⟨_, rfl⟩
  obtain ⟨x2, hx2⟩ : ∃ x, addc a2.1 m.2 0 = x := ⟨_, rfl⟩
  obtain ⟨f0, hf0⟩ : ∃ x, subb n0 a0.1 0 = x := ⟨_, rfl⟩
  obtain ⟨f1, hf1⟩ : ∃ x, subb n1 x1.1 f0.2 = x := ⟨_, rfl⟩
  obtain ⟨f2, hf2⟩ : ∃ x, subb u0 x2.1 f1.2 = x := ⟨_, rfl⟩
  obtain ⟨f3, hf3⟩ : ∃ x, subb u1 (a2.2 + x2.2) f2.2 = x := ⟨_, rfl⟩
  obtain ⟨f4, hf4⟩ : ∃ x, subb u2 0 f3.2 = x := ⟨_, rfl⟩
  obtain ⟨f5, hf5⟩ : ∃ x, subb u3 0 f4.2 = x := ⟨_, rfl⟩
  have hsq := sq2_spec ha0 hm hx0 hx1 ha2 hx2
  rw [sqrtRem10_eq n9 n8 n7 n6 n5 n4 n3 n2 n1 n0 hp hb hd he hq1 hq0 hodd hu0' hu1' hu2' hu0 hu1
    hu2 hu3 ha0 hm hx0 hx1 ha2 hx2 hf0 hf1 hf2 hf3 hf4 hf5] at hok ⊢
  simp only [Bool.and_eq_true, Bool.not_eq_true'] at hok
  obtain ⟨⟨hpok, hbad⟩, hf5z⟩ := hok
  have hf5z := (u64_beq0 _).mp hf5z
  dsimp only
  -- the top half
  obtain ⟨hs6, hr6⟩ := sqrtRem6_spec n9 n8 n7 n6 n5 n4 h (by rw [hp]; exact hpok) hN'
  rw [hp] at hs6 hr6
  obtain ⟨T, hT⟩ : ∃ T, p.2.1.toNat * 2 ^ 128 + p.2.2.1.toNat * 2 ^ 64 + p.2.2.2.1.toNat = T :=
    ⟨_, rfl⟩
  rw [hT] at hs6
  have hTlo : 2 ^ 191 ≤ T := by rw [hs6]; exact le_sqrt_of hN'lo
  have hThi : T < 2 ^ 192 := by rw [hs6]; exact sqrt_lt_of hN'hi
  have hRT := sqrt_rem_le N'
  rw [← hr6, ← hs6] at hRT
  rw [← hs6] at hr6
  have hp2 := p.2.1.toNat_lt; have hp1 := p.2.2.1.toNat_lt; have hp0 := p.2.2.2.1.toNat_lt
  have ht2 : 2 ^ 63 ≤ p.2.1.toNat := by lia
  obtain ⟨hb1, hb2⟩ := reduce3_spec p.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2
    p.2.1 p.2.2.1 p.2.2.2.1 (by lia) (by rw [hb]; exact hbad)
  rw [hb] at hb1 hb2
  -- two divisions by `T`
  obtain ⟨hd1, hd2⟩ := div4by3_spec b.2.2.1 b.2.2.2.1 b.2.2.2.2 n3 p.2.1 p.2.2.1 p.2.2.2.1 ht2
    (by lia)
  rw [hd] at hd1 hd2
  obtain ⟨he1, he2⟩ := div4by3_spec d.2.1 d.2.2.1 d.2.2.2 n2 p.2.1 p.2.2.1 p.2.2.2.1 ht2
    (by lia)
  rw [he] at he1 he2
  rw [hT] at hd1 hd2 he1 he2
  have hd0 := d.1.toNat_lt; have he0 := e.1.toNat_lt
  have hQT : (d.1.toNat * 2 ^ 64 + e.1.toNat) * T = d.1.toNat * T * 2 ^ 64 + e.1.toNat * T := by
    rw [Nat.add_mul, Nat.mul_right_comm]
  obtain ⟨hz1, hz2⟩ := zstep_arith (N' := N') (t := T) (B := 2 ^ 128) (H := 2 ^ 127)
    (a₁ := n3.toNat * 2 ^ 64 + n2.toNat)
    (b := b.2.2.1.toNat * 2 ^ 128 + b.2.2.2.1.toNat * 2 ^ 64 + b.2.2.2.2.toNat)
    (Q := d.1.toNat * 2 ^ 64 + e.1.toNat)
    (c := e.2.1.toNat * 2 ^ 128 + e.2.2.1.toNat * 2 ^ 64 + e.2.2.2.toNat)
    b.1 (by lia) (by decide) (by lia) (by rw [hQT]; lia) (by lia)
  have hq1v := toNat_topBit_or b.1 d.1
  rw [hq1] at hq1v
  have hq0v := toNat_low_or d.1 e.1
  rw [hq0] at hq0v
  have hQ : q1.toNat * 2 ^ 64 + q0.toNat =
      (if b.1 = true then 2 ^ 127 else 0) + (d.1.toNat * 2 ^ 64 + e.1.toNat) / 2 := by
    rw [hq1v, hq0v]; cases b.1 <;> simp only [↓reduceIte, Bool.false_eq_true] <;> lia
  rw [← hQ] at hz1
  have hQ2 : (d.1.toNat * 2 ^ 64 + e.1.toNat) % 2 = e.1.toNat % 2 := by lia
  rw [hQ2] at hz2
  -- the remainder `U` by `2 T`
  obtain ⟨U, hU⟩ : ∃ U, u3.toNat * 2 ^ 192 + u2.toNat * 2 ^ 128 + u1.toNat * 2 ^ 64 + u0.toNat = U :=
    ⟨_, rfl⟩
  have hUv : U = e.2.1.toNat * 2 ^ 128 + e.2.2.1.toNat * 2 ^ 64 + e.2.2.2.toNat +
      e.1.toNat % 2 * T := by
    obtain ⟨a0, a0b⟩ := addc_spec e.2.2.2 p.2.2.2.1 0 (by simp)
    rw [hu0'] at a0 a0b
    obtain ⟨a1, a1b⟩ := addc_spec e.2.2.1 p.2.2.1 u0'.2 (by rw [hu0'] at *; exact a0b)
    rw [hu1'] at a1 a1b
    obtain ⟨a2, -⟩ := addc_spec e.2.1 p.2.1 u1'.2 (by rw [hu1'] at *; exact a1b)
    rw [hu2'] at a2
    simp only [UInt64.toNat_zero, Nat.add_zero] at a0
    cases hodd' : odd
    · have : e.1.toNat % 2 = 0 := by
        have h2 := Nat.mod_lt e.1.toNat (show 0 < 2 by decide)
        refine Nat.lt_one_iff.mp (Nat.lt_of_le_of_ne (Nat.le_of_lt_succ h2) fun h' => ?_)
        have := (and1_eq_one e.1).mpr h'
        rw [hodd, hodd'] at this; exact Bool.false_ne_true this
      simp only [hodd', Bool.false_eq_true, ↓reduceIte] at hu0 hu1 hu2 hu3
      subst hu0 hu1 hu2 hu3
      rw [this]; simp only [UInt64.toNat_zero] at hU; lia
    · have : e.1.toNat % 2 = 1 := (and1_eq_one e.1).mp (by rw [hodd, hodd'])
      simp only [hodd', ↓reduceIte] at hu0 hu1 hu2 hu3
      subst hu0 hu1 hu2 hu3
      rw [this]; lia
  obtain ⟨-, -, k1, -⟩ := karatsuba_sqrt (B := 2 ^ 128) (N' := N')
    (a₁ := n3.toNat * 2 ^ 64 + n2.toNat) (a₀ := n1.toNat * 2 ^ 64 + n0.toNat) (t := T)
    (q := q1.toNat * 2 ^ 64 + q0.toNat) (u := U) hs6 (by lia) (by lia) (by lia) hz1.symm
    (by rw [hz2, hUv])
  rw [← hsplit] at k1
  -- the test `q² ≤ U 2^128 + a₀` and the final remainder
  obtain ⟨g0, g0b⟩ := subb_spec n0 a0.1 0 (by simp)
  rw [hf0] at g0 g0b
  obtain ⟨g1, g1b⟩ := subb_spec n1 x1.1 f0.2 g0b
  rw [hf1] at g1 g1b
  obtain ⟨g2, g2b⟩ := subb_spec u0 x2.1 f1.2 g1b
  rw [hf2] at g2 g2b
  obtain ⟨g3, g3b⟩ := subb_spec u1 (a2.2 + x2.2) f2.2 g2b
  rw [hf3] at g3 g3b
  obtain ⟨g4, g4b⟩ := subb_spec u2 0 f3.2 g3b
  rw [hf4] at g4 g4b
  obtain ⟨g5, -⟩ := subb_spec u3 0 f4.2 g4b
  rw [hf5] at g5
  simp only [UInt64.toNat_zero, Nat.add_zero, Nat.zero_add] at g0 g4 g5
  rw [hf5z] at g5
  have hle : (q1.toNat * 2 ^ 64 + q0.toNat) * (q1.toNat * 2 ^ 64 + q0.toNat) ≤
      U * 2 ^ 128 + (n1.toNat * 2 ^ 64 + n0.toNat) := by lia
  obtain ⟨k1a, k1b⟩ := k1 hle
  rw [k1a, k1b]
  constructor <;> lia

public theorem val_ofWords4 (d0 d1 d2 d3 : UInt64) :
    (ofWords4 d0 d1 d2 d3).val = d0.toNat + d1.toNat * 2 ^ 64 + d2.toNat * 2 ^ 128 + d3.toNat * 2 ^ 192 ∧
      (ofWords4 d0 d1 d2 d3).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofWords4
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, four_usize_toNat]

set_option exponentiation.threshold 640 in
public theorem val_ofWords5 (d0 d1 d2 d3 d4 : UInt64) :
    (ofWords5 d0 d1 d2 d3 d4).val =
      (d4.toNat * 2 ^ 128 + d3.toNat * 2 ^ 64 + d2.toNat) * 2 ^ 128 + d1.toNat * 2 ^ 64 + d0.toNat ∧
      (ofWords5 d0 d1 d2 d3 d4).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofWords5
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, five_usize_toNat]
  lia

set_option exponentiation.threshold 640 in
public theorem val_ofWords6 (d0 d1 d2 d3 d4 d5 : UInt64) :
    (ofWords6 d0 d1 d2 d3 d4 d5).val =
      (d5.toNat * 2 ^ 192 + d4.toNat * 2 ^ 128 + d3.toNat * 2 ^ 64 + d2.toNat) * 2 ^ 128 +
        d1.toNat * 2 ^ 64 + d0.toNat ∧
      (ofWords6 d0 d1 d2 d3 d4 d5).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofWords6
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, six_usize_toNat]
  lia

public theorem seven_usize_toNat : (7 : USize).toNat = 7 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

public theorem eight_usize_toNat : (8 : USize).toNat = 8 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

public theorem nine_usize_toNat : (9 : USize).toNat = 9 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]

set_option exponentiation.threshold 640 in
public theorem BigNat.val_six (a : BigNat) (h : a.n ≤ 6) :
    a.val = (a.digit 5 * 2 ^ 192 + a.digit 4 * 2 ^ 128 + a.digit 3 * 2 ^ 64 + a.digit 2) * 2 ^ 128 +
      a.digit 1 * 2 ^ 64 + a.digit 0 := by
  rw [← a.valUpTo_of_n_le 6 h]
  simp only [BigNat.valUpTo, Nat.reduceMul]
  lia

set_option exponentiation.threshold 640 in
public theorem BigNat.val_eight (a : BigNat) (h : a.n ≤ 8) :
    a.val = ((a.digit 7 * 2 ^ 192 + a.digit 6 * 2 ^ 128 + a.digit 5 * 2 ^ 64 + a.digit 4) * 2 ^ 128 +
      a.digit 3 * 2 ^ 64 + a.digit 2) * 2 ^ 128 + a.digit 1 * 2 ^ 64 + a.digit 0 := by
  rw [← a.valUpTo_of_n_le 8 h]
  simp only [BigNat.valUpTo, Nat.reduceMul]
  lia

set_option exponentiation.threshold 640 in
public theorem BigNat.val_ten (a : BigNat) (h : a.n ≤ 10) :
    a.val = (((a.digit 9 * 2 ^ 192 + a.digit 8 * 2 ^ 128 + a.digit 7 * 2 ^ 64 + a.digit 6) * 2 ^ 128 +
      a.digit 5 * 2 ^ 64 + a.digit 4) * 2 ^ 128 + a.digit 3 * 2 ^ 64 + a.digit 2) * 2 ^ 128 +
      a.digit 1 * 2 ^ 64 + a.digit 0 := by
  rw [← a.valUpTo_of_n_le 10 h]
  simp only [BigNat.valUpTo, Nat.reduceMul]
  lia

set_option exponentiation.threshold 640 in
public theorem sqrtRemFast_spec (N : BigNat) (n : USize) (hN : N.IsNorm)
    (hlt : N.val < 2 ^ (128 * n.toNat)) (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val)
    {r : BigNat × BigNat} (h : sqrtRemFast N n = some r) :
    r.1.val = Nat.sqrt N.val ∧ r.2.val = N.val - Nat.sqrt N.val * Nat.sqrt N.val ∧
      r.1.IsNorm ∧ r.2.IsNorm := by
  have hd := N.digit_lt
  unfold sqrtRemFast at h
  split at h
  · next h3 =>
    have hn : n.toNat = 3 := by rw [eq_of_beq h3]; exact three_usize_toNat
    rw [hn] at hlt hge
    have hv := N.val_six (N.n_le_of_val_lt hN 6 hlt)
    have hd4 := hd 4; have hd3 := hd 3; have hd2 := hd 2; have hd1 := hd 1; have hd0 := hd 0
    dsimp only at h
    split at h
    · next hp1 =>
      cases Option.some.inj h
      obtain ⟨s1, s2⟩ := sqrtRem6_spec (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2)
        (getOr0 N 1) (getOr0 N 0) (by simp only [getOr0_toNat, five_usize_toNat]; lia) hp1
        (N := N.val) (by
          simp only [getOr0_toNat, five_usize_toNat, four_usize_toNat, three_usize_toNat,
            two_usize_toNat, USize.toNat_one, USize.toNat_zero]; lia)
      generalize sqrtRem6 (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1)
        (getOr0 N 0) = p at s1 s2 ⊢
      obtain ⟨v1, n1⟩ := val_ofWords3 p.2.2.2.1 p.2.2.1 p.2.1
      obtain ⟨v2, n2⟩ := val_ofWords4 p.2.2.2.2.2.2.2 p.2.2.2.2.2.2.1 p.2.2.2.2.2.1 p.2.2.2.2.1
      exact ⟨by rw [v1, ← s1]; lia, by rw [v2, ← s2]; lia, n1, n2⟩
    · cases h
  · split at h
    · next h5 =>
      have hn : n.toNat = 5 := by rw [eq_of_beq h5]; exact five_usize_toNat
      rw [hn] at hlt hge
      have hv := N.val_ten (N.n_le_of_val_lt hN 10 hlt)
      have hd8 := hd 8; have hd7 := hd 7; have hd6 := hd 6; have hd5 := hd 5
      have hd4 := hd 4; have hd3 := hd 3; have hd2 := hd 2; have hd1 := hd 1; have hd0 := hd 0
      dsimp only at h
      split at h
      · next hp1 =>
        cases Option.some.inj h
        obtain ⟨s1, s2⟩ := sqrtRem10_spec (getOr0 N 9) (getOr0 N 8) (getOr0 N 7) (getOr0 N 6)
          (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
          (by simp only [getOr0_toNat, nine_usize_toNat]; lia) hp1 (N := N.val) (by
            simp only [getOr0_toNat, nine_usize_toNat, eight_usize_toNat, seven_usize_toNat,
              six_usize_toNat, five_usize_toNat, four_usize_toNat, three_usize_toNat,
              two_usize_toNat, USize.toNat_one, USize.toNat_zero]; lia)
        generalize sqrtRem10 (getOr0 N 9) (getOr0 N 8) (getOr0 N 7) (getOr0 N 6) (getOr0 N 5)
          (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0) = p at s1 s2 ⊢
        obtain ⟨v1, n1⟩ := val_ofWords5 p.2.2.2.2.2.1 p.2.2.2.2.1 p.2.2.2.1 p.2.2.1 p.2.1
        obtain ⟨v2, n2⟩ := val_ofWords6 p.2.2.2.2.2.2.2.2.2.2.2 p.2.2.2.2.2.2.2.2.2.2.1
          p.2.2.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.2.1 p.2.2.2.2.2.2.1
        exact ⟨by rw [v1, ← s1], by rw [v2, ← s2], n1, n2⟩
      · cases h
    · cases h

set_option exponentiation.threshold 640 in
public theorem sqrtTopFast_spec (N : BigNat) (n : USize) (hN : N.IsNorm)
    (hlt : N.val < 2 ^ (128 * n.toNat)) (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val)
    {r : BigNat} (h : sqrtTopFast N n = some r) : r.val = Nat.sqrt N.val ∧ r.IsNorm := by
  have hd := N.digit_lt
  unfold sqrtTopFast at h
  split at h
  · next h3 =>
    have hn : n.toNat = 3 := by rw [eq_of_beq h3]; exact three_usize_toNat
    rw [hn] at hlt hge
    have hv := N.val_six (N.n_le_of_val_lt hN 6 hlt)
    have hd4 := hd 4; have hd3 := hd 3; have hd2 := hd 2; have hd1 := hd 1; have hd0 := hd 0
    dsimp only at h
    split at h
    · next hp1 =>
      cases Option.some.inj h
      obtain ⟨s1, -⟩ := sqrtRem6_spec (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2)
        (getOr0 N 1) (getOr0 N 0) (by simp only [getOr0_toNat, five_usize_toNat]; lia) hp1
        (N := N.val) (by
          simp only [getOr0_toNat, five_usize_toNat, four_usize_toNat, three_usize_toNat,
            two_usize_toNat, USize.toNat_one, USize.toNat_zero]; lia)
      generalize sqrtRem6 (getOr0 N 5) (getOr0 N 4) (getOr0 N 3) (getOr0 N 2) (getOr0 N 1)
        (getOr0 N 0) = p at s1 ⊢
      obtain ⟨v1, n1⟩ := val_ofWords3 p.2.2.2.1 p.2.2.1 p.2.1
      exact ⟨by rw [v1, ← s1]; lia, n1⟩
    · cases h
  · split at h
    · next h4 =>
      have hn : n.toNat = 4 := by rw [eq_of_beq h4]; exact four_usize_toNat
      rw [hn] at hlt hge
      have hv := N.val_eight (N.n_le_of_val_lt hN 8 hlt)
      have hd6 := hd 6; have hd5 := hd 5
      have hd4 := hd 4; have hd3 := hd 3; have hd2 := hd 2; have hd1 := hd 1; have hd0 := hd 0
      dsimp only at h
      split at h
      · next hp1 =>
        cases Option.some.inj h
        have s1 := sqrt8_spec (getOr0 N 7) (getOr0 N 6) (getOr0 N 5) (getOr0 N 4)
          (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0)
          (by simp only [getOr0_toNat, seven_usize_toNat]; lia) hp1 (N := N.val) (by
            simp only [getOr0_toNat, seven_usize_toNat, six_usize_toNat, five_usize_toNat,
              four_usize_toNat, three_usize_toNat, two_usize_toNat, USize.toNat_one,
              USize.toNat_zero]; lia)
        generalize sqrt8 (getOr0 N 7) (getOr0 N 6) (getOr0 N 5) (getOr0 N 4) (getOr0 N 3)
          (getOr0 N 2) (getOr0 N 1) (getOr0 N 0) = p at s1 ⊢
        obtain ⟨v1, n1⟩ := val_ofWords4 p.2.2.2.2 p.2.2.2.1 p.2.2.1 p.2.1
        exact ⟨by rw [v1, ← s1]; lia, n1⟩
      · cases h
    · cases h

/-! ## The recursion -/

public theorem sqrtRemRec_spec (N : BigNat) (n : USize) (hN : N.IsNorm) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hok : (sqrtRemRec N n).ok) :
    (sqrtRemRec N n).get.1.val = Nat.sqrt N.val ∧
      (sqrtRemRec N n).get.2.val = N.val - Nat.sqrt N.val * Nat.sqrt N.val ∧
      (sqrtRemRec N n).get.1.IsNorm ∧ (sqrtRemRec N n).get.2.IsNorm := by
  fun_induction sqrtRemRec N n
  case case1 N n hn p =>
    have hn1 : n.toNat = 1 := by
      have := USize.le_iff_toNat_le.mp hn
      simp only [USize.toNat_one] at this
      rcases Nat.lt_or_eq_of_le this with h | h
      · have h0 : n.toNat = 0 := by lia
        rw [h0] at hlt hge; simp at hlt; lia
      · exact h
    rw [hn1] at hlt hge
    have hNn : N.n ≤ 2 := N.n_le_of_val_lt hN 2 (by simpa using hlt)
    have hv := N.val_two hNn
    have hd0 := N.digit_lt 0
    have hg1 : 2 ^ 62 ≤ (getOr0 N 1).toNat := by
      rw [getOr0_toNat, USize.toNat_one]; lia
    obtain ⟨s1, s2⟩ := sqrtRem2_spec (getOr0 N 1) (getOr0 N 0) hg1
    have hv' : (getOr0 N 1).toNat * 2 ^ 64 + (getOr0 N 0).toNat = N.val := by
      rw [getOr0_toNat, getOr0_toNat, USize.toNat_one, USize.toNat_zero]; lia
    rw [hv'] at s1 s2
    simp only [Res.pure_get]
    obtain ⟨v1, n1⟩ := val_ofUInt64 p.1
    obtain ⟨v2, n2⟩ := val_ofWords2 p.2.1 p.2.2
    exact ⟨by rw [v1]; exact s1, by rw [v2]; exact s2, n1, n2⟩
  case case2 N n hn1 hn p =>
    have hn2 : n.toNat = 2 := by
      have := USize.le_iff_toNat_le.mp hn
      have := not_le_toNat hn1
      rw [two_usize_toNat] at *
      simp only [USize.toNat_one] at *
      lia
    rw [hn2] at hlt hge
    have hNn : N.n ≤ 4 := N.n_le_of_val_lt hN 4 (by simpa using hlt)
    have hv := N.val_four hNn
    have hd0 := N.digit_lt 0; have hd1 := N.digit_lt 1; have hd2 := N.digit_lt 2
    have e3 := three_usize_toNat
    have hg1 : 2 ^ 62 ≤ (getOr0 N 3).toNat := by
      rw [getOr0_toNat, e3]; lia
    have hv' : (getOr0 N 3).toNat * 2 ^ 192 + (getOr0 N 2).toNat * 2 ^ 128 +
        (getOr0 N 1).toNat * 2 ^ 64 + (getOr0 N 0).toNat = N.val := by
      rw [getOr0_toNat, getOr0_toNat, getOr0_toNat, getOr0_toNat, USize.toNat_one, USize.toNat_zero,
        e3, two_usize_toNat]; lia
    obtain ⟨s1, s2⟩ := sqrtRem4_spec (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0) hg1 hv'
    simp only [Res.pure_get]
    obtain ⟨v1, n1⟩ := val_ofWords2 p.2.1 p.1
    obtain ⟨v2, n2⟩ := val_ofWords3 p.2.2.2.2 p.2.2.2.1 p.2.2.1
    exact ⟨by rw [v1, ← s1]; lia, by rw [v2, ← s2], n1, n2⟩
  case case3 N n hn1 hn2 r hr =>
    simp only [Res.pure_get]
    exact sqrtRemFast_spec N n hN hlt hge hr
  case case4 N n hn1 hn2 hnone l ih =>
    have hn3 : 3 ≤ n.toNat := by
      have := not_le_toNat hn2; rw [two_usize_toNat] at this; lia
    have hlv : l.toNat = n.toNat / 2 := shr1_toNat n
    have hpos : 0 < N.val := by
      have := Nat.two_pow_pos (128 * n.toNat); lia
    have hNn : 2 * n.toNat ≤ N.n := by
      have h1 : 2 ^ (128 * n.toNat - 2) ≤ N.val := by
        have e2 : 2 ^ (128 * n.toNat) = 4 * 2 ^ (128 * n.toNat - 2) := by
          rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
        lia
      have h2 := Nat.lt_of_le_of_lt h1 N.val_lt
      have := (Nat.pow_lt_pow_iff_right (by decide)).mp h2
      lia
    have hmax := maxBytes_lt
    have hNb := N.n_le
    have hn2' := shiftLeft1_toNat' n (by lia)
    have hl2 := shiftLeft1_toNat' l (by lia)
    have hh : (n - l).toNat = n.toNat - l.toNat :=
      USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by lia))
    obtain ⟨vM, nM⟩ := val_slice' N (l <<< 1) (n <<< 1) (by lia)
    rw [hl2, hn2'] at vM
    have hMv : (slice N (l <<< 1) (n <<< 1)).val = N.val / 2 ^ (128 * l.toNat) := by
      rw [vM, show 64 * (l.toNat * 2) = 128 * l.toNat by lia, Nat.mod_eq_of_lt]
      rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
      exact Nat.lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) (by lia))
    obtain ⟨b1, b2⟩ := sqrt_top_bounds (N := N.val) (n := n.toNat) (l := l.toNat) (by lia) hlt hge
    rw [← hh, ← hMv] at b1 b2
    simp only [Res.bind_get, Res.bind_ok] at hok ⊢
    obtain ⟨hp, hst, hU, hq2, hrest⟩ := hok
    obtain ⟨vt, vr, nt, nr⟩ := ih nM b1 b2 hp
    generalize (sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)).get = p at *
    clear ih
    rw [hMv] at vt vr b2
    rw [hh] at b2
    generalize hM : N.val / 2 ^ (128 * l.toNat) = M at vt vr b2
    have hh1 : 1 ≤ n.toNat - l.toNat := by lia
    -- the root of the top part has at least `64 (n - l)` bits
    have hsq : 2 ^ (64 * (n.toNat - l.toNat) - 1) ≤ p.1.val := by
      rw [vt]; apply le_sqrt_of
      rw [← Nat.pow_add]
      have e2 : 2 ^ (128 * (n.toNat - l.toNat)) = 4 * 2 ^ (128 * (n.toNat - l.toNat) - 2) := by
        rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
      rw [show 64 * (n.toNat - l.toNat) - 1 + (64 * (n.toNat - l.toNat) - 1) =
        128 * (n.toNat - l.toNat) - 2 by lia]
      lia
    have hB : 2 ^ (64 * l.toNat) ≤ 2 * p.1.val := by
      have : 2 ^ (64 * l.toNat) ≤ 2 ^ (64 * (n.toNat - l.toNat) - 1 + 1) :=
        Nat.pow_le_pow_right (by decide) (by lia)
      rw [Nat.pow_succ] at this; lia
    have htpos : 0 < p.1.val := by have := Nat.two_pow_pos (64 * l.toNat); lia
    obtain ⟨sq, su, ss, ns, nq, nu⟩ := sqrtStep_spec N p.1 p.2 l nt htpos (by lia) hst
    generalize (sqrtStep N p.1 p.2 l).get = st at *
    obtain ⟨vU, nU⟩ := val_joinDigits st.2.2 N l hU
    generalize (joinDigits st.2.2 N l).get = U at *
    obtain ⟨vq2, nq2⟩ := val_mul st.2.1 st.2.1 nq nq hq2
    generalize (mul st.2.1 st.2.1).get = q2 at *
    have hBB : 2 ^ (128 * l.toNat) = 2 ^ (64 * l.toNat) * 2 ^ (64 * l.toNat) := by
      rw [← Nat.pow_add]; congr 1; lia
    rw [hBB] at hM
    rw [su] at vU
    obtain ⟨k₁, k₂, -⟩ := sqrt_step_arith (N := N.val) (B := 2 ^ (64 * l.toNat)) (t := p.1.val)
      (X := p.2.val * 2 ^ (64 * l.toNat) + N.val / 2 ^ (64 * l.toNat) % 2 ^ (64 * l.toNat))
      (U := U.val) (Nat.two_pow_pos _) (by rw [hM]; exact vt) (by rw [hM, vr, vt]) vU hB
    rw [← sq, ← vq2] at k₁ k₂
    by_cases hc : (cmp q2 U != .gt) = true
    · simp only [hc, ↓reduceIte, Res.pure_get]
      obtain ⟨e1, e2⟩ := k₁ ((cmp_ne_gt_iff q2 U nq2 nU).mp hc)
      obtain ⟨vs, nsub⟩ := val_sub U q2 nU nq2
      exact ⟨by rw [ss, e1, sq], by rw [vs, e2], ns, nsub⟩
    · simp only [hc, Bool.false_eq_true, ↓reduceIte, Res.bind_get, Res.bind_ok, Res.pure_get,
        Res.pure_ok, and_true] at hrest ⊢
      have hlt' : U.val < q2.val := by
        have := fun h => hc ((cmp_ne_gt_iff q2 U nq2 nU).mpr h); lia
      obtain ⟨e1, e2, e3, e4⟩ := k₂ hlt'
      obtain ⟨v1, n1⟩ := val_one
      obtain ⟨vss, nss⟩ := val_add st.1 st.1 hrest.1
      obtain ⟨vd, nd⟩ := val_sub _ (ofUInt64 1) nss n1
      obtain ⟨va, na⟩ := val_add U _ hrest.2
      obtain ⟨vr', nr'⟩ := val_sub _ q2 na nq2
      obtain ⟨vs1, ns1⟩ := val_sub st.1 (ofUInt64 1) ns n1
      refine ⟨by rw [vs1, v1, ss, e1, sq], ?_, ns1, nr'⟩
      rw [vr', va, vd, vss, v1, ss, e2, sq]
      lia

public theorem sqrt_base1 (N : BigNat) (n : USize) (hN : N.IsNorm) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hn : n ≤ 1) :
    2 ^ 62 ≤ (getOr0 N 1).toNat ∧ (getOr0 N 1).toNat * 2 ^ 64 + (getOr0 N 0).toNat = N.val := by
  have hn1 : n.toNat = 1 := by
    have := USize.le_iff_toNat_le.mp hn
    simp only [USize.toNat_one] at this
    rcases Nat.lt_or_eq_of_le this with h | h
    · have h0 : n.toNat = 0 := by lia
      rw [h0] at hlt hge; simp at hlt; lia
    · exact h
  rw [hn1] at hlt hge
  have hNn : N.n ≤ 2 := N.n_le_of_val_lt hN 2 (by simpa using hlt)
  have hv := N.val_two hNn
  have hd0 := N.digit_lt 0
  rw [getOr0_toNat, getOr0_toNat, USize.toNat_one, USize.toNat_zero]
  lia

public theorem sqrt_base2 (N : BigNat) (n : USize) (hN : N.IsNorm) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hn1 : ¬ n ≤ 1) (hn : n ≤ 2) :
    2 ^ 62 ≤ (getOr0 N 3).toNat ∧ (getOr0 N 3).toNat * 2 ^ 192 + (getOr0 N 2).toNat * 2 ^ 128 +
        (getOr0 N 1).toNat * 2 ^ 64 + (getOr0 N 0).toNat = N.val := by
  have hn2 : n.toNat = 2 := by
    have := USize.le_iff_toNat_le.mp hn
    have := not_le_toNat hn1
    rw [two_usize_toNat] at *
    simp only [USize.toNat_one] at *
    lia
  rw [hn2] at hlt hge
  have hNn : N.n ≤ 4 := N.n_le_of_val_lt hN 4 (by simpa using hlt)
  have hv := N.val_four hNn
  have hd0 := N.digit_lt 0; have hd1 := N.digit_lt 1; have hd2 := N.digit_lt 2
  rw [getOr0_toNat, getOr0_toNat, getOr0_toNat, getOr0_toNat, USize.toNat_one, USize.toNat_zero,
    three_usize_toNat, two_usize_toNat]
  lia

public theorem sqrtTop_spec (N : BigNat) (n : USize) (hN : N.IsNorm) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hok : (sqrtTop N n).ok) :
    (sqrtTop N n).get.val = Nat.sqrt N.val ∧ (sqrtTop N n).get.IsNorm := by
  revert hok
  unfold sqrtTop
  split
  · next hn =>
    intro _
    obtain ⟨hg, hv⟩ := sqrt_base1 N n hN hlt hge hn
    obtain ⟨s1, -⟩ := sqrtRem2_spec _ _ hg
    rw [hv] at s1
    obtain ⟨v1, n1⟩ := val_ofUInt64 (sqrtRem2 (getOr0 N 1) (getOr0 N 0)).1
    exact ⟨by rw [Res.pure_get, v1, s1], n1⟩
  · split
    · next hn1 hn =>
      intro _
      obtain ⟨hg, hv⟩ := sqrt_base2 N n hN hlt hge hn1 hn
      obtain ⟨s1, -⟩ := sqrtRem4_spec _ _ _ _ hg hv
      simp only [Res.pure_get]
      generalize sqrtRem4 (getOr0 N 3) (getOr0 N 2) (getOr0 N 1) (getOr0 N 0) = p at s1 ⊢
      obtain ⟨v1, n1⟩ := val_ofWords2 p.2.1 p.1
      exact ⟨by rw [v1, ← s1]; lia, n1⟩
    · next hn1 hn2 =>
      split
      · next r hr =>
        intro _
        simp only [Res.pure_get]
        exact sqrtTopFast_spec N n hN hlt hge hr
      · next hnone =>
        simp only [Res.bind_get, Res.bind_ok]
        intro ⟨hp, hst, hrest⟩
        have hn3 : 3 ≤ n.toNat := by
          have := not_le_toNat hn2; rw [two_usize_toNat] at this; lia
        have hn1' : (n - 1).toNat = n.toNat - 1 := toNat_pred (by lia)
        have hlv : ((n - 1) >>> 1).toNat = (n.toNat - 1) / 2 := by rw [shr1_toNat, hn1']
        generalize (n - 1) >>> 1 = l at *
        have hpos : 0 < N.val := by
          have := Nat.two_pow_pos (128 * n.toNat); lia
        have hNn : 2 * n.toNat ≤ N.n := by
          have h1 : 2 ^ (128 * n.toNat - 2) ≤ N.val := by
            have e2 : 2 ^ (128 * n.toNat) = 4 * 2 ^ (128 * n.toNat - 2) := by
              rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
            lia
          have h2 := Nat.lt_of_le_of_lt h1 N.val_lt
          have := (Nat.pow_lt_pow_iff_right (by decide)).mp h2
          lia
        have hmax := maxBytes_lt
        have hNb := N.n_le
        have hn2' := shiftLeft1_toNat' n (by lia)
        have hl2 := shiftLeft1_toNat' l (by lia)
        have hh : (n - l).toNat = n.toNat - l.toNat :=
          USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by lia))
        obtain ⟨vM, nM⟩ := val_slice' N (l <<< 1) (n <<< 1) (by lia)
        rw [hl2, hn2'] at vM
        have hMv : (slice N (l <<< 1) (n <<< 1)).val = N.val / 2 ^ (128 * l.toNat) := by
          rw [vM, show 64 * (l.toNat * 2) = 128 * l.toNat by lia, Nat.mod_eq_of_lt]
          rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
          exact Nat.lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) (by lia))
        obtain ⟨b1, b2⟩ := sqrt_top_bounds (N := N.val) (n := n.toNat) (l := l.toNat) (by lia) hlt hge
        rw [← hh, ← hMv] at b1 b2
        obtain ⟨vt, vr, nt, nr⟩ := sqrtRemRec_spec _ _ nM b1 b2 hp
        generalize (sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)).get = p at *
        rw [hMv] at vt vr b2
        rw [hh] at b2
        generalize hM : N.val / 2 ^ (128 * l.toNat) = M at vt vr b2
        have hh1 : 1 ≤ n.toNat - l.toNat := by lia
        have hsq : 2 ^ (64 * (n.toNat - l.toNat) - 1) ≤ p.1.val := by
          rw [vt]; apply le_sqrt_of
          rw [← Nat.pow_add]
          have e2 : 2 ^ (128 * (n.toNat - l.toNat)) = 4 * 2 ^ (128 * (n.toNat - l.toNat) - 2) := by
            rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
          rw [show 64 * (n.toNat - l.toNat) - 1 + (64 * (n.toNat - l.toNat) - 1) =
            128 * (n.toNat - l.toNat) - 2 by lia]
          lia
        have hB : 2 ^ (64 * l.toNat) ≤ 2 * p.1.val := by
          have : 2 ^ (64 * l.toNat) ≤ 2 ^ (64 * (n.toNat - l.toNat) - 1 + 1) :=
            Nat.pow_le_pow_right (by decide) (by lia)
          rw [Nat.pow_succ] at this; lia
        have htpos : 0 < p.1.val := by have := Nat.two_pow_pos (64 * l.toNat); lia
        obtain ⟨sq, su, ss, ns, nq, nu⟩ := sqrtStep_spec N p.1 p.2 l nt htpos (by lia) hst
        generalize (sqrtStep N p.1 p.2 l).get = st at *
        have hBB : 2 ^ (128 * l.toNat) = 2 ^ (64 * l.toNat) * 2 ^ (64 * l.toNat) := by
          rw [← Nat.pow_add]; congr 1; lia
        rw [hBB] at hM
        obtain ⟨k₁, k₂, k₃⟩ := sqrt_step_arith (N := N.val) (B := 2 ^ (64 * l.toNat)) (t := p.1.val)
          (X := p.2.val * 2 ^ (64 * l.toNat) + N.val / 2 ^ (64 * l.toNat) % 2 ^ (64 * l.toNat))
          (U := st.2.2.val * 2 ^ (64 * l.toNat) + N.val % 2 ^ (64 * l.toNat)) (Nat.two_pow_pos _)
          (by rw [hM]; exact vt) (by rw [hM, vr, vt]) (by rw [su]) hB
        rw [← sq] at k₁ k₂ k₃
        rw [← su] at k₃
        by_cases hc : l < st.2.2.usize
        · simp only [hc, ↓reduceIte, Res.pure_get]
          have hun : l.toNat + 1 ≤ st.2.2.n := by
            have := USize.lt_iff_toNat_lt.mp hc; rw [st.2.2.usize_toNat] at this; lia
          have hu := st.2.2.pow_le_val nu (by lia)
          have : 2 ^ (64 * l.toNat) ≤ 2 ^ (64 * (st.2.2.n - 1)) := Nat.pow_le_pow_right (by decide) (by lia)
          exact ⟨by rw [ss, (k₁ (k₃ (by lia))).1, sq], ns⟩
        · simp only [hc, ↓reduceIte, Res.bind_get, Res.bind_ok, Res.pure_get, Res.pure_ok, and_true]
            at hrest ⊢
          obtain ⟨hU, hq2⟩ := hrest
          obtain ⟨vU, nU⟩ := val_joinDigits st.2.2 N l hU
          generalize (joinDigits st.2.2 N l).get = U at *
          obtain ⟨vq2, nq2⟩ := val_mul st.2.1 st.2.1 nq nq hq2
          generalize (mul st.2.1 st.2.1).get = q2 at *
          rw [← vU, ← vq2] at k₁ k₂
          by_cases hc2 : (cmp q2 U != .gt) = true
          · simp only [hc2, ↓reduceIte]
            exact ⟨by rw [ss, (k₁ ((cmp_ne_gt_iff q2 U nq2 nU).mp hc2)).1, sq], ns⟩
          · simp only [hc2, Bool.false_eq_true, ↓reduceIte]
            have hlt' : U.val < q2.val := by
              have := fun h => hc2 ((cmp_ne_gt_iff q2 U nq2 nU).mpr h); lia
            obtain ⟨e1, -⟩ := k₂ hlt'
            obtain ⟨v1, n1⟩ := val_one
            obtain ⟨vs1, ns1⟩ := val_sub st.1 (ofUInt64 1) ns n1
            exact ⟨by rw [vs1, v1, ss, e1, sq], ns1⟩

public theorem seven_usize_mod : (7 : USize).toNat % System.Platform.numBits = 7 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [h]

public theorem usize_shr7 (x : USize) : (x >>> 7).toNat = x.toNat / 128 := by
  rw [USize.toNat_shiftRight, seven_usize_mod, Nat.shiftRight_eq_div_pow]

public theorem usize_shl7 (x : USize) (h : x.toNat * 128 < USize.size) : (x <<< 7).toNat = x.toNat * 128 := by
  rw [USize.toNat_shiftLeft, seven_usize_mod, Nat.shiftLeft_eq, ← USize.size_eq_two_pow,
    Nat.mod_eq_of_lt h]

public theorem usize_add127 (x : USize) (h : x.toNat + 127 < USize.size) : (x + 127).toNat = x.toNat + 127 := by
  have e : (127 : USize).toNat = 127 := by
    rcases System.Platform.numBits_eq with h | h <;> simp [USize.toNat_ofNat, h]
  rw [USize.toNat_add, e, ← USize.size_eq_two_pow, Nat.mod_eq_of_lt h]

/-! ## Memory -/

public theorem one_le_n_of_pos (t : BigNat) (h : 0 < t.val) : 1 ≤ t.n := by
  rcases Nat.eq_zero_or_pos t.n with h0 | h0
  · have := t.val_lt; rw [h0] at this; simp at this; lia
  · exact h0

/-- `r B + m < 2 T B` for `r ≤ 2 t`, `t < T` and `m < B`. -/
public theorem join_bound {r t m B T : Nat} (hrt : r ≤ 2 * t) (htT : t < T) (hm : m < B) :
    r * B + m < 2 * T * B :=
  calc r * B + m < (r + 1) * B := by rw [Nat.add_mul, Nat.one_mul]; lia
    _ ≤ 2 * T * B := Nat.mul_le_mul_right B (by lia)

/-- `joinDigits` of `hi ≤ 2 t` has at most `t.n + l + 1` digits. -/
public theorem n_joinDigits_le (hi lo t : BigNat) (l : USize) (hhi : hi.val ≤ 2 * t.val)
    (hok : (joinDigits hi lo l).ok) : (joinDigits hi lo l).get.n ≤ t.n + l.toNat + 1 := by
  obtain ⟨v, n⟩ := val_joinDigits hi lo l hok
  refine BigNat.n_le_of_val_lt _ n _ ?_
  rw [v]
  refine Nat.lt_of_lt_of_le
    (join_bound hhi t.val_lt (Nat.mod_lt _ (Nat.two_pow_pos (64 * l.toNat)))) ?_
  rw [show 64 * (t.n + l.toNat + 1) = 1 + 64 * t.n + 64 * l.toNat + 63 by lia, Nat.pow_add,
    Nat.pow_add, Nat.pow_add, Nat.pow_one]
  exact Nat.le_mul_of_pos_right _ (Nat.two_pow_pos _)

/-- `x / t / 2 < 2 B` for `x < (2 t + 1) B`. -/
public theorem quot_bound {x t B : Nat} (ht : 0 < t) (hx : x < (2 * t + 1) * B) : x / t / 2 < 2 * B := by
  rw [Nat.div_div_eq_div_mul, Nat.div_lt_iff_lt_mul (by lia)]
  have : (2 * t + 1) * B ≤ (4 * t) * B := Nat.mul_le_mul_right B (by lia)
  have e : 2 * B * (t * 2) = (4 * t) * B := by grind
  lia

public theorem sqrtStep_tail_ok (t q u : BigNat) (l : USize) (hq : q.n ≤ l.toNat + 1) (ht1 : 1 ≤ t.n)
    (hfit : (t.n + l.toNat + 1) * 8 ≤ maxBytes) :
    (if q.usize ≤ l then (do let s ← joinDigits t q l; pure (s, q, u))
      else (do let z ← shiftDigits t l; let s ← add z q; pure (s, q, u)) : Res _).ok := by
  split
  · simp only [Res.bind_ok, Res.pure_ok, and_true]
    exact joinDigits_ok t q l (by lia)
  · simp only [Res.bind_ok, Res.pure_ok, and_true]
    have hz := shiftDigits_ok t l (by lia)
    refine ⟨hz, add_ok _ _ ?_⟩
    have := (val_shiftDigits t l hz).2
    have : max (shiftDigits t l).get.n q.n ≤ t.n + l.toNat := Nat.max_le.mpr ⟨by lia, by lia⟩
    lia

/-- The quotient, remainder and root of `sqrtStep` for `r ≤ 2 t`. -/
public theorem sqrtStep_sizes (N t r : BigNat) (l : USize) (ht : t.IsNorm) (htpos : 0 < t.val)
    (hrt : r.val ≤ 2 * t.val) (hl : l.toNat * 2 < USize.size) (hok : (sqrtStep N t r l).ok) :
    (sqrtStep N t r l).get.2.1.n ≤ l.toNat + 1 ∧ (sqrtStep N t r l).get.2.2.val < 2 * t.val ∧
      (sqrtStep N t r l).get.1.val < 2 * 2 ^ (64 * (t.n + l.toNat)) := by
  obtain ⟨sq, su, ss, -, nq, -⟩ := sqrtStep_spec N t r l ht htpos hl hok
  generalize (sqrtStep N t r l).get = st at *
  have hTB : 2 ^ (64 * (t.n + l.toNat)) = 2 ^ (64 * t.n) * 2 ^ (64 * l.toNat) := by
    rw [Nat.mul_add, Nat.pow_add]
  have htT := t.val_lt
  have ht1 := one_le_n_of_pos t htpos
  have hT1 : 1 ≤ 2 ^ (64 * t.n) := Nat.one_le_two_pow
  rw [hTB]
  generalize 2 ^ (64 * t.n) = T at *
  have hlq : 2 * 2 ^ (64 * l.toNat) ≤ 2 ^ (64 * (l.toNat + 1)) := by
    rw [Nat.mul_add, Nat.pow_add, Nat.mul_comm]; exact Nat.mul_le_mul_left _ (by decide)
  generalize hB : 2 ^ (64 * l.toNat) = B at *
  have hBpos : 0 < B := by rw [← hB]; exact Nat.two_pow_pos _
  have hm := Nat.mod_lt (N.val / B) hBpos
  generalize N.val / B % B = m at *
  have hX : r.val * B + m < (2 * t.val + 1) * B :=
    calc r.val * B + m < (r.val + 1) * B := by rw [Nat.add_mul, Nat.one_mul]; lia
      _ ≤ (2 * t.val + 1) * B := Nat.mul_le_mul_right B (by lia)
  have hq : st.2.1.val < 2 * B := by
    rw [sq, (divmod_two_mul _ _ htpos).1]
    exact quot_bound htpos hX
  refine ⟨st.2.1.n_le_of_val_lt nq _ (by lia), by rw [su]; exact Nat.mod_lt _ (by lia), ?_⟩
  rw [ss]
  have h1 : (t.val + 1) * B ≤ T * B := Nat.mul_le_mul_right B htT
  have h2 : B ≤ T * B := Nat.le_mul_of_pos_left B (by lia)
  rw [Nat.add_mul, Nat.one_mul] at h1
  have e : 2 * (T * B) = 2 * T * B := by rw [Nat.mul_assoc]
  lia

/-- `sqrtStep` does not run out of memory for `r ≤ 2 t` if `t.n + l + 2` digits fit. -/
public theorem sqrtStep_ok (N t r : BigNat) (l : USize) (ht : t.IsNorm) (hr : r.IsNorm)
    (htpos : 0 < t.val) (hrt : r.val ≤ 2 * t.val)
    (hfit : (t.n + l.toNat + 2) * 8 ≤ maxBytes) : (sqrtStep N t r l).ok := by
  have ht1 := one_le_n_of_pos t htpos
  have hrn : r.n ≤ t.n + 1 := r.n_le_of_val_lt hr _ (by
    rw [Nat.mul_add, Nat.pow_add]
    have := t.val_lt
    have : 2 * 2 ^ (64 * t.n) ≤ 2 ^ (64 * t.n) * 2 ^ 64 := by
      rw [Nat.mul_comm]; exact Nat.mul_le_mul_left _ (by decide)
    lia)
  unfold sqrtStep
  simp only [Res.bind_ok]
  have hx := joinDigits_ok r (slice N l (l <<< 1)) l (by lia)
  refine ⟨hx, ?_⟩
  have hxn := n_joinDigits_le r (slice N l (l <<< 1)) t l hrt hx
  obtain ⟨vx, nx⟩ := val_joinDigits _ _ _ hx
  generalize (joinDigits r (slice N l (l <<< 1)) l).get = x at *
  have hd := sqrtDivMod_ok x t nx ht (by lia)
  refine ⟨hd, ?_⟩
  obtain ⟨vq, vr, nq, nr⟩ := sqrtDivMod_spec x t nx ht hd
  generalize (sqrtDivMod x t).get = d at *
  have hX : x.val < (2 * t.val + 1) * 2 ^ (64 * l.toNat) := by
    rw [vx]
    have := Nat.mod_lt (slice N l (l <<< 1)).val (Nat.two_pow_pos (64 * l.toNat))
    calc r.val * 2 ^ (64 * l.toNat) + _ < (r.val + 1) * 2 ^ (64 * l.toNat) := by
          rw [Nat.add_mul, Nat.one_mul]; lia
      _ ≤ (2 * t.val + 1) * 2 ^ (64 * l.toNat) := Nat.mul_le_mul_right _ (by lia)
  obtain ⟨q1, q2⟩ := val_shiftRight d.1 1
  simp only [USize.toNat_one, Nat.pow_one] at q1
  have hqn : (shiftRight d.1 1).n ≤ l.toNat + 1 := (shiftRight d.1 1).n_le_of_val_lt q2 _ (by
    rw [q1, vq]
    have := quot_bound htpos hX
    have : 2 * 2 ^ (64 * l.toNat) ≤ 2 ^ (64 * (l.toNat + 1)) := by
      rw [Nat.mul_add, Nat.pow_add, Nat.mul_comm]; exact Nat.mul_le_mul_left _ (by decide)
    lia)
  have hd2 : d.2.n ≤ t.n := BigNat.n_le_of_val_le t d.2 nr (by
    rw [vr]; exact Nat.le_of_lt (Nat.mod_lt _ htpos))
  by_cases ho : (low64 d.1 &&& 1 == 1) = true
  · simp only [ho, ↓reduceIte, Res.bind_ok]
    have : max d.2.n t.n ≤ t.n := Nat.max_le.mpr ⟨hd2, Nat.le_refl _⟩
    exact ⟨add_ok _ _ (by lia), sqrtStep_tail_ok _ _ _ _ hqn ht1 (by lia)⟩
  · simp only [ho, Bool.false_eq_true, ↓reduceIte, Res.bind_ok, Res.pure_get, Res.pure_ok, true_and]
    exact sqrtStep_tail_ok _ _ _ _ hqn ht1 (by lia)

/-- A root of `M < 2^(128 h)` has at most `h` digits. -/
public theorem sqrt_n_le (t : BigNat) (ht : t.IsNorm) {M h : Nat} (hv : t.val = Nat.sqrt M)
    (hM : M < 2 ^ (128 * h)) : t.n ≤ h := by
  refine t.n_le_of_val_lt ht h (Nat.lt_of_not_le fun hle => ?_)
  have h1 := Nat.mul_le_mul hle hle
  have h2 := Nat.sqrt_le M
  rw [← Nat.pow_add, show 64 * h + 64 * h = 128 * h by lia, hv] at h1
  lia

/-- One level `n`, `l` of the recursion, on the root `t` and remainder `r` of `M`: `sqrtStep` does
not run out of memory, and the sizes of its results. -/
public theorem sqrt_level_ok (N t r : BigNat) (n l : USize) (ht : t.IsNorm) (hr : r.IsNorm)
    {M : Nat} (hvt : t.val = Nat.sqrt M) (hvr : r.val = M - Nat.sqrt M * Nat.sqrt M)
    (hM : M < 2 ^ (128 * (n.toNat - l.toNat))) (htpos : 0 < t.val) (hln : l.toNat * 2 ≤ n.toNat)
    (hn3 : 3 ≤ n.toNat) (hfit : n.toNat * 16 ≤ maxBytes) :
    (sqrtStep N t r l).ok ∧ (sqrtStep N t r l).get.2.2.n + l.toNat ≤ n.toNat + 1 ∧
      (sqrtStep N t r l).get.2.1.n ≤ l.toNat + 1 ∧
      (sqrtStep N t r l).get.1.val < 2 * 2 ^ (64 * n.toNat) ∧
      (sqrtStep N t r l).get.2.2.val ≤ 2 * t.val ∧ t.n + l.toNat ≤ n.toNat := by
  have hmax := maxBytes_lt
  have htn := sqrt_n_le t ht hvt hM
  have hrt : r.val ≤ 2 * t.val := by rw [hvr, hvt]; exact sqrt_rem_le M
  have hst := sqrtStep_ok N t r l ht hr htpos hrt (by lia)
  obtain ⟨-, -, -, -, -, nu⟩ := sqrtStep_spec N t r l ht htpos (by lia) hst
  obtain ⟨hq, hu, hs⟩ := sqrtStep_sizes N t r l ht htpos hrt (by lia) hst
  have hun : (sqrtStep N t r l).get.2.2.n ≤ t.n + 1 := BigNat.n_le_of_val_lt _ nu _ (by
    have := t.val_lt
    have : 2 * 2 ^ (64 * t.n) ≤ 2 ^ (64 * (t.n + 1)) := by
      rw [Nat.mul_add, Nat.pow_add, Nat.mul_comm]; exact Nat.mul_le_mul_left _ (by decide)
    lia)
  have hs' : (sqrtStep N t r l).get.1.val < 2 * 2 ^ (64 * n.toNat) :=
    Nat.lt_of_lt_of_le hs (Nat.mul_le_mul_left _ (Nat.pow_le_pow_right (by decide) (by lia)))
  exact ⟨hst, by lia, hq, hs', by lia, by lia⟩

public theorem two_pow_succ_le (k : Nat) : 2 * 2 ^ (64 * k) ≤ 2 ^ (64 * (k + 1)) := by
  rw [Nat.mul_add, Nat.pow_add, Nat.mul_comm]; exact Nat.mul_le_mul_left _ (by decide)

/-- `sqrtRemRec` does not run out of memory if `2 n` digits fit. -/
public theorem sqrtRemRec_ok (N : BigNat) (n : USize) (hN : N.IsNorm) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hfit : n.toNat * 16 ≤ maxBytes) : (sqrtRemRec N n).ok := by
  fun_induction sqrtRemRec N n
  case case1 => trivial
  case case2 => trivial
  case case3 => trivial
  case case4 N n hn1 hn2 hnone l ih =>
    have hn3 : 3 ≤ n.toNat := by
      have := not_le_toNat hn2; rw [two_usize_toNat] at this; lia
    have hlv : l.toNat = n.toNat / 2 := shr1_toNat n
    have hmax := maxBytes_lt
    have hNb := N.n_le
    have hn2' := shiftLeft1_toNat' n (by lia)
    have hl2 := shiftLeft1_toNat' l (by lia)
    have hh : (n - l).toNat = n.toNat - l.toNat :=
      USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by lia))
    obtain ⟨vM, nM⟩ := val_slice' N (l <<< 1) (n <<< 1) (by lia)
    rw [hl2, hn2'] at vM
    have hMv : (slice N (l <<< 1) (n <<< 1)).val = N.val / 2 ^ (128 * l.toNat) := by
      rw [vM, show 64 * (l.toNat * 2) = 128 * l.toNat by lia, Nat.mod_eq_of_lt]
      rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
      exact Nat.lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) (by lia))
    obtain ⟨b1, b2⟩ := sqrt_top_bounds (N := N.val) (n := n.toNat) (l := l.toNat) (by lia) hlt hge
    rw [← hh, ← hMv] at b1 b2
    simp only [Res.bind_ok]
    have hp := ih nM b1 b2 (by rw [hh]; lia)
    refine ⟨hp, ?_⟩
    obtain ⟨vt, vr, nt, nr⟩ := sqrtRemRec_spec _ _ nM b1 b2 hp
    generalize (sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)).get = p at *
    clear ih
    rw [hMv] at vt vr b1 b2
    rw [hh] at b1 b2
    generalize hM : N.val / 2 ^ (128 * l.toNat) = M at vt vr b1 b2
    have hh1 : 1 ≤ n.toNat - l.toNat := by lia
    have hsq : 2 ^ (64 * (n.toNat - l.toNat) - 1) ≤ p.1.val := by
      rw [vt]; apply le_sqrt_of
      rw [← Nat.pow_add]
      have e2 : 2 ^ (128 * (n.toNat - l.toNat)) = 4 * 2 ^ (128 * (n.toNat - l.toNat) - 2) := by
        rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
      rw [show 64 * (n.toNat - l.toNat) - 1 + (64 * (n.toNat - l.toNat) - 1) =
        128 * (n.toNat - l.toNat) - 2 by lia]
      lia
    have htpos : 0 < p.1.val := by
      have := Nat.two_pow_pos (64 * (n.toNat - l.toNat) - 1); lia
    obtain ⟨hst, hun, hqn, hs, hut, -⟩ :=
      sqrt_level_ok N p.1 p.2 n l nt nr vt vr b1 htpos (by lia) hn3 hfit
    refine ⟨hst, ?_⟩
    obtain ⟨-, -, -, ns, nq, -⟩ := sqrtStep_spec N p.1 p.2 l nt htpos (by lia) hst
    generalize (sqrtStep N p.1 p.2 l).get = st at *
    have hU := joinDigits_ok st.2.2 N l (by lia)
    refine ⟨hU, ?_⟩
    have hUn := n_joinDigits_le st.2.2 N p.1 l hut hU
    have := sqrt_n_le p.1 nt vt b1
    generalize (joinDigits st.2.2 N l).get = U at *
    have hq2 := mul_ok st.2.1 st.2.1 nq nq (by lia)
    refine ⟨hq2, ?_⟩
    generalize (mul st.2.1 st.2.1).get = q2 at *
    split
    · trivial
    · simp only [Res.bind_ok, Res.pure_ok, and_true]
      have hk := two_pow_succ_le n.toNat
      have hsn : st.1.n ≤ n.toNat + 1 := st.1.n_le_of_val_lt ns _ (by lia)
      have ha1 := add_ok st.1 st.1 (by rw [Nat.max_self]; lia)
      refine ⟨ha1, ?_⟩
      obtain ⟨vss, nss⟩ := val_add st.1 st.1 ha1
      have hk2 := two_pow_succ_le (n.toNat + 1)
      have hssn : (add st.1 st.1).get.n ≤ n.toNat + 1 :=
        BigNat.n_le_of_val_lt _ nss _ (by rw [vss]; lia)
      obtain ⟨vsub, nsub⟩ := val_sub (add st.1 st.1).get (ofUInt64 1) nss val_one.2
      have hsubn := BigNat.n_le_of_val_le (add st.1 st.1).get _ nsub (by rw [vsub]; lia)
      have : max U.n (sub (add st.1 st.1).get (ofUInt64 1)).n ≤ n.toNat + 1 :=
        Nat.max_le.mpr ⟨by lia, by lia⟩
      exact add_ok _ _ (by lia)

/-- `sqrtTop` does not run out of memory if `2 n` digits fit. -/
public theorem sqrtTop_ok (N : BigNat) (n : USize) (hlt : N.val < 2 ^ (128 * n.toNat))
    (hge : 2 ^ (128 * n.toNat) ≤ 4 * N.val) (hfit : n.toNat * 16 ≤ maxBytes) : (sqrtTop N n).ok := by
  unfold sqrtTop
  split
  · trivial
  · split
    · trivial
    · next hn1 hn2 =>
      split
      · trivial
      · next hnone =>
        simp only [Res.bind_ok]
        have hn3 : 3 ≤ n.toNat := by
          have := not_le_toNat hn2; rw [two_usize_toNat] at this; lia
        have hn1' : (n - 1).toNat = n.toNat - 1 := toNat_pred (by lia)
        have hlv : ((n - 1) >>> 1).toNat = (n.toNat - 1) / 2 := by rw [shr1_toNat, hn1']
        generalize (n - 1) >>> 1 = l at *
        have hmax := maxBytes_lt
        have hNb := N.n_le
        have hn2' := shiftLeft1_toNat' n (by lia)
        have hl2 := shiftLeft1_toNat' l (by lia)
        have hh : (n - l).toNat = n.toNat - l.toNat :=
          USize.toNat_sub_of_le _ _ (USize.le_iff_toNat_le.mpr (by lia))
        obtain ⟨vM, nM⟩ := val_slice' N (l <<< 1) (n <<< 1) (by lia)
        rw [hl2, hn2'] at vM
        have hMv : (slice N (l <<< 1) (n <<< 1)).val = N.val / 2 ^ (128 * l.toNat) := by
          rw [vM, show 64 * (l.toNat * 2) = 128 * l.toNat by lia, Nat.mod_eq_of_lt]
          rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← Nat.pow_add]
          exact Nat.lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) (by lia))
        obtain ⟨b1, b2⟩ := sqrt_top_bounds (N := N.val) (n := n.toNat) (l := l.toNat) (by lia) hlt hge
        rw [← hh, ← hMv] at b1 b2
        have hp := sqrtRemRec_ok _ _ nM b1 b2 (by rw [hh]; lia)
        refine ⟨hp, ?_⟩
        obtain ⟨vt, vr, nt, nr⟩ := sqrtRemRec_spec _ _ nM b1 b2 hp
        generalize (sqrtRemRec (slice N (l <<< 1) (n <<< 1)) (n - l)).get = p at *
        rw [hMv] at vt vr b1 b2
        rw [hh] at b1 b2
        generalize hM : N.val / 2 ^ (128 * l.toNat) = M at vt vr b1 b2
        have hh1 : 1 ≤ n.toNat - l.toNat := by lia
        have hsq : 2 ^ (64 * (n.toNat - l.toNat) - 1) ≤ p.1.val := by
          rw [vt]; apply le_sqrt_of
          rw [← Nat.pow_add]
          have e2 : 2 ^ (128 * (n.toNat - l.toNat)) = 4 * 2 ^ (128 * (n.toNat - l.toNat) - 2) := by
            rw [show 4 = 2 ^ 2 by rfl, ← Nat.pow_add]; congr 1; lia
          rw [show 64 * (n.toNat - l.toNat) - 1 + (64 * (n.toNat - l.toNat) - 1) =
            128 * (n.toNat - l.toNat) - 2 by lia]
          lia
        have htpos : 0 < p.1.val := by
          have := Nat.two_pow_pos (64 * (n.toNat - l.toNat) - 1); lia
        obtain ⟨hst, hun, hqn, -, -, -⟩ :=
          sqrt_level_ok N p.1 p.2 n l nt nr vt vr b1 htpos (by lia) hn3 hfit
        refine ⟨hst, ?_⟩
        obtain ⟨-, -, -, -, nq, -⟩ := sqrtStep_spec N p.1 p.2 l nt htpos (by lia) hst
        generalize (sqrtStep N p.1 p.2 l).get = st at *
        split
        · trivial
        · simp only [Res.bind_ok, Res.pure_ok, and_true]
          exact ⟨joinDigits_ok _ _ _ (by lia), mul_ok _ _ nq nq (by lia)⟩

public theorem maxBytes_mod_sixteen : maxBytes % 16 = 0 := by
  rcases System.Platform.numBits_eq with h | h <;> simp [maxBytes, h]

/-- The facts about the normalizing shift of `sqrtBig`: `a * 4^c` has `2 n` digits, with one of
the top two bits set, and fits into a buffer of `2 n` digits. -/
public theorem sqrtBig_shift (a : BigNat) (ha : a.IsNorm) (hn3 : 3 ≤ a.n) :
    ((((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1 <<< 1).toNat =
        ((((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1).toNat * 2 ∧
      (((bitLen a + 127) >>> 7) <<< 1).toNat = ((bitLen a + 127) >>> 7).toNat * 2 ∧
      a.n + ((((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1 <<< 1).toNat / 64 ≤
        (((bitLen a + 127) >>> 7) <<< 1).toNat ∧
      (((bitLen a + 127) >>> 7) <<< 1).toNat * 8 ≤ maxBytes ∧
      a.val * 2 ^ (((((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1).toNat * 2) <
        2 ^ (128 * ((bitLen a + 127) >>> 7).toNat) ∧
      2 ^ (128 * ((bitLen a + 127) >>> 7).toNat) ≤
        4 * (a.val * 2 ^ (((((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1).toNat * 2)) := by
  have hpos : 0 < a.val := by
    have := a.pow_le_val ha (by lia); have := Nat.two_pow_pos (64 * (a.n - 1)); lia
  obtain ⟨b1, b2, b3, b4⟩ := bitLen_facts a ha hpos
  have b5 : 64 * (a.n - 1) < (bitLen a).toNat := by
    have := Nat.lt_of_le_of_lt (a.pow_le_val ha (by lia)) b3
    exact (Nat.pow_lt_pow_iff_right (by decide)).mp this
  have hmax := maxBytes_lt'
  have hna := a.n_le
  have h16 := maxBytes_mod_sixteen
  generalize bitLen a = bits at *
  have hb127 := usize_add127 bits (by lia)
  have hn : ((bits + 127) >>> 7).toNat = (bits.toNat + 127) / 128 := by rw [usize_shr7, hb127]
  generalize (bits + 127) >>> 7 = n at *
  have hn7 := usize_shl7 n (by lia)
  have hsub : (n <<< 7 - bits).toNat = n.toNat * 128 - bits.toNat := by
    rw [USize.toNat_sub_of_le (n <<< 7) bits (USize.le_iff_toNat_le.mpr (by rw [hn7]; lia)), hn7]
  have hc : ((n <<< 7 - bits) >>> 1).toNat = (n.toNat * 128 - bits.toNat) / 2 := by
    rw [shr1_toNat, hsub]
  generalize (n <<< 7 - bits) >>> 1 = c at *
  have hc2 := shiftLeft1_toNat' c (by lia)
  have hn2 := shiftLeft1_toNat' n (by lia)
  refine ⟨hc2, hn2, by rw [hc2, hn2]; lia, by rw [hn2]; lia, ?_, ?_⟩
  · calc a.val * 2 ^ (c.toNat * 2) < 2 ^ bits.toNat * 2 ^ (c.toNat * 2) :=
          Nat.mul_lt_mul_of_pos_right b3 (Nat.two_pow_pos _)
      _ = 2 ^ (bits.toNat + c.toNat * 2) := (Nat.pow_add _ _ _).symm
      _ ≤ 2 ^ (128 * n.toNat) := Nat.pow_le_pow_right (by decide) (by lia)
  · calc 2 ^ (128 * n.toNat) ≤ 2 ^ (2 + (bits.toNat - 1 + c.toNat * 2)) :=
          Nat.pow_le_pow_right (by decide) (by lia)
      _ = 4 * (2 ^ (bits.toNat - 1) * 2 ^ (c.toNat * 2)) := by
          rw [Nat.pow_add, Nat.pow_add]
      _ ≤ 4 * (a.val * 2 ^ (c.toNat * 2)) :=
          Nat.mul_le_mul_left _ (Nat.mul_le_mul_right _ b4)

public theorem sqrtBig_spec (a : BigNat) (ha : a.IsNorm) (hok : (sqrtBig a).ok) :
    (sqrtBig a).get.val = Nat.sqrt a.val ∧ (sqrtBig a).get.IsNorm := by
  revert hok
  unfold sqrtBig
  have hau := a.usize_toNat
  split
  · next h =>
    intro _
    have hn : a.n ≤ 1 := by have := USize.le_iff_toNat_le.mp h; simp at this; lia
    have hv : a.val < 2 ^ 64 := Nat.lt_of_lt_of_le a.val_lt (Nat.pow_le_pow_right (by decide) (by lia))
    obtain ⟨v, n⟩ := val_ofUInt64 (isqrtWord (low64 a))
    exact ⟨by rw [Res.pure_get, v, isqrtWord_spec, low64_spec, Nat.mod_eq_of_lt hv], n⟩
  split
  · next h1 h =>
    intro _
    have hn : a.n = 2 := by
      have := USize.le_iff_toNat_le.mp h; have := not_le_toNat h1
      rw [two_usize_toNat] at *; simp at *; lia
    have hv := a.val_two (by lia)
    have hd1 : a.digit 1 ≠ 0 := by
      rcases ha with h0 | h0
      · lia
      · rw [hn] at h0; exact h0
    have hg : getOr0 a 1 ≠ 0 := by
      intro e; apply hd1; rw [← USize.toNat_one, ← getOr0_toNat, e]; rfl
    obtain ⟨v, n⟩ := val_ofUInt64 (sqrtWords2 (getOr0 a 1) (getOr0 a 0))
    refine ⟨?_, n⟩
    rw [Res.pure_get, v, sqrtWords2_spec _ _ hg, getOr0_toNat, getOr0_toNat, USize.toNat_one,
      USize.toNat_zero, hv]
    congr 1; lia
  · next h1 h2 =>
    simp only [Res.bind_get, Res.bind_ok, Res.pure_get, Res.pure_ok, and_true]
    intro ⟨hsl, htop⟩
    have hn3 : 3 ≤ a.n := by have := not_le_toNat h2; rw [two_usize_toNat] at this; lia
    obtain ⟨hc2, hn2, -, -, hA1, hA2⟩ := sqrtBig_shift a ha hn3
    generalize (((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1 = c at *
    generalize (bitLen a + 127) >>> 7 = n at *
    obtain ⟨vA, nA⟩ := val_shiftLeftIn a (c <<< 1) (n <<< 1) (by
      rw [hc2, hn2, show 64 * (n.toNat * 2) = 128 * n.toNat by lia]; exact hA1) hsl
    rw [hc2] at vA
    generalize (shiftLeftIn a (c <<< 1) (n <<< 1)).get = A at *
    rw [← vA] at hA1 hA2
    obtain ⟨vt, nt⟩ := sqrtTop_spec A n nA hA1 hA2 htop
    obtain ⟨vs, ns⟩ := val_shiftRight (sqrtTop A n).get c
    refine ⟨?_, ns⟩
    rw [vs, vt, vA, Nat.mul_comm c.toNat 2, sqrt_mul_four_pow]

/-- `sqrtBig` never runs out of memory. -/
public theorem sqrtBig_ok (a : BigNat) (ha : a.IsNorm) : (sqrtBig a).ok := by
  unfold sqrtBig
  have hau := a.usize_toNat
  split
  · trivial
  split
  · trivial
  · next h1 h2 =>
    simp only [Res.bind_ok, Res.pure_ok, and_true]
    have hn3 : 3 ≤ a.n := by have := not_le_toNat h2; rw [two_usize_toNat] at this; lia
    obtain ⟨hc2, hn2, hfit1, hfit2, hA1, hA2⟩ := sqrtBig_shift a ha hn3
    generalize (((bitLen a + 127) >>> 7) <<< 7 - bitLen a) >>> 1 = c at *
    generalize (bitLen a + 127) >>> 7 = n at *
    have hsl := shiftLeftIn_ok a (c <<< 1) (n <<< 1) hfit1 hfit2
    refine ⟨hsl, ?_⟩
    obtain ⟨vA, nA⟩ := val_shiftLeftIn a (c <<< 1) (n <<< 1) (by
      rw [hc2, hn2, show 64 * (n.toNat * 2) = 128 * n.toNat by lia]; exact hA1) hsl
    rw [hc2] at vA
    generalize (shiftLeftIn a (c <<< 1) (n <<< 1)).get = A at *
    rw [← vA] at hA1 hA2
    exact sqrtTop_ok A n hA1 hA2 (by rw [hn2] at hfit2; lia)

end Lean.Runtime.Big
