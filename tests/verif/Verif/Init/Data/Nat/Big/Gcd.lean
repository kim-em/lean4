module

import all Init.Data.ByteArray.Basic
import all Init.Data.ByteArray.Extra
import all Init.Data.UInt.Log2
import all Init.Data.Fin.Log2
public import Verif.Init.Data.Nat.Big.Algo

/-! Correctness of `gcd`, Lehmer's algorithm. -/

namespace Lean.Runtime.Big

/-! ## Signed words -/

/-- The value of a word in two's complement. -/
@[expose] public def sval (s : UInt64) : Int :=
  if s.toNat < 2 ^ 63 then s.toNat else (s.toNat : Int) - 2 ^ 64

public theorem sval_zero : sval 0 = 0 := rfl

public theorem shr63_iff (k : UInt64) : (k >>> 63 == 1) = true ↔ 2 ^ 63 ≤ k.toNat := by
  have h : (k >>> 63).toNat = k.toNat / 2 ^ 63 := by
    rw [UInt64.toNat_shiftRight, Nat.shiftRight_eq_div_pow]; rfl
  have := k.toNat_lt
  rw [beq_iff_eq, ← UInt64.toNat_inj, h, UInt64.toNat_one]
  omega

public theorem prod_le (u x : UInt64) (hu : u.toNat < 2 ^ 63) :
    u.toNat * x.toNat ≤ (2 ^ 63 - 1) * (2 ^ 64 - 1) :=
  Nat.mul_le_mul (by omega) (by have := x.toNat_lt; omega)

/-- One digit of `u * x - v * y + k` with its signed carry, as in `mulSubMul2`. -/
public theorem mulSubMul2_word (u v x y k : UInt64) (hu : u.toNat < 2 ^ 63)
    (hv : v.toNat < 2 ^ 63) :
    ((u * x - v * y + k).toNat : Int) +
        sval (u.mulHi x - v.mulHi y - (if u * x < v * y then 1 else 0) +
          (if k >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) +
          (if u * x - v * y + k < u * x - v * y then 1 else 0)) * 2 ^ 64 =
      (u.toNat * x.toNat : Int) - v.toNat * y.toNat + sval k := by
  have hP := UInt64.toNat_mulHi_mul_add u x
  have hQ := UInt64.toNat_mulHi_mul_add v y
  have hPb := prod_le u x hu
  have hQb := prod_le v y hv
  have hk : (k >>> 63 == 1) = decide (2 ^ 63 ≤ k.toNat) := by
    rw [Bool.eq_iff_iff, shr63_iff]; simp
  rw [hk]
  have hF : (0xFFFFFFFFFFFFFFFF : UInt64).toNat = 2 ^ 64 - 1 := rfl
  rw [← Int.natCast_mul, ← Int.natCast_mul]
  generalize u.toNat * x.toNat = P at *
  generalize v.toNat * y.toNat = Q at *
  generalize u * x = Pl at *
  generalize v * y = Ql at *
  generalize u.mulHi x = Ph at *
  generalize v.mulHi y = Qh at *
  have := k.toNat_lt; have := Pl.toNat_lt; have := Ql.toNat_lt
  have := Ph.toNat_lt; have := Qh.toNat_lt
  simp only [sval, UInt64.lt_iff_toNat_lt, UInt64.toNat_add, UInt64.toNat_sub, hF] at *
  split <;> split <;> split <;> rename_i h1 h2 h3 <;>
    simp only [UInt64.toNat_zero, UInt64.toNat_one, UInt64.reduceToNat, decide_eq_true_eq] at * <;>
    split <;> split <;> omega

/-! ## Linear combinations -/

/-- One digit of the invariant of `mulSubMul2`. -/
public theorem mulSubMul2_inv_succ (c : BigNat) (x y : BigNat) (i : USize) (h) (u v k : UInt64)
    (hu : u.toNat < 2 ^ 63) (hv : v.toNat < 2 ^ 63)
    (hinv : (c.valUpTo i.toNat : Int) + sval k * 2 ^ (64 * i.toNat) =
      u.toNat * x.valUpTo i.toNat - v.toNat * y.valUpTo i.toNat) :
    let xi := getOr0 x i
    let yi := getOr0 y i
    let sl := u * xi - v * yi + k
    let sh := u.mulHi xi - v.mulHi yi - (if u * xi < v * yi then 1 else 0) +
      (if k >>> 63 == 1 then 0xFFFFFFFFFFFFFFFF else 0) +
      (if sl < u * xi - v * yi then 1 else 0)
    ((c.set i h sl).valUpTo (i.toNat + 1) : Int) + sval sh * 2 ^ (64 * (i.toNat + 1)) =
      u.toNat * x.valUpTo (i.toNat + 1) - v.toNat * y.valUpTo (i.toNat + 1) := by
  intro xi yi sl sh
  have hs := mulSubMul2_word u v xi yi k hu hv
  rw [BigNat.valUpTo_set_succ]
  simp only [BigNat.valUpTo]
  rw [show 64 * (i.toNat + 1) = 64 * i.toNat + 64 by omega, Int.pow_add]
  have hx : xi.toNat = x.digit i.toNat := getOr0_toNat x i
  have hy : yi.toNat = y.digit i.toNat := getOr0_toNat y i
  rw [← hx, ← hy]
  push_cast
  generalize ((2 : Nat) ^ (64 * i.toNat) : Int) = T at *
  generalize sval sh = S at *
  generalize sval k = K at *
  generalize (sl.toNat : Int) = L at *
  grind

public theorem mulSubMul2_spec (x y : BigNat) (n : USize) (u v w z : UInt64)
    (hu : u.toNat < 2 ^ 63) (hv : v.toNat < 2 ^ 63) (hw : w.toNat < 2 ^ 63)
    (hz : z.toNat < 2 ^ 63) (i : USize) (k1 k2 : UInt64) (c d : BigNat) (hc hd hi)
    (h1 : (c.valUpTo i.toNat : Int) + sval k1 * 2 ^ (64 * i.toNat) =
      u.toNat * x.valUpTo i.toNat - v.toNat * y.valUpTo i.toNat)
    (h2 : (d.valUpTo i.toNat : Int) + sval k2 * 2 ^ (64 * i.toNat) =
      w.toNat * y.valUpTo i.toNat - z.toNat * x.valUpTo i.toNat) :
    (mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi).1.n = c.n ∧
      (mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi).2.1.n = d.n ∧
      ((mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi).2.2 = true →
        ((mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi).1.valUpTo n.toNat : Int) =
            u.toNat * x.valUpTo n.toNat - v.toNat * y.valUpTo n.toNat ∧
          ((mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi).2.1.valUpTo n.toNat : Int) =
            w.toNat * y.valUpTo n.toNat - z.toNat * x.valUpTo n.toNat) := by
  fun_induction mulSubMul2 x y n u v w z i k1 k2 c d hc hd hi with
  | case1 i k1 k2 c d hc hd hi h hi' xi yi dl dh sl sh el eh fl fh ih =>
    have e := toNat_succ_of_lt h
    obtain ⟨r1, r2, r3⟩ := ih (by rw [e]; exact mulSubMul2_inv_succ c x y i _ u v k1 hu hv h1)
      (by rw [e]; exact mulSubMul2_inv_succ d y x i _ w z k2 hw hz h2)
    exact ⟨by simpa using r1, by simpa using r2, r3⟩
  | case2 i k1 k2 c d hc hd hi h =>
    refine ⟨rfl, rfl, fun hok => ?_⟩
    have hin : i.toNat = n.toNat := by have := not_lt_toNat h; omega
    simp only [Bool.and_eq_true, beq_iff_eq] at hok
    obtain ⟨rfl, rfl⟩ := hok
    rw [sval_zero] at h1 h2
    rw [← hin]
    exact ⟨by simpa using h1, by simpa using h2⟩

/-! ## Checked matrices -/

public theorem eqPlusOne_spec (a d b c : UInt64) (hb : b.toNat < 2 ^ 63) (hc : c.toNat < 2 ^ 63)
    (h : eqPlusOne a d b c = true) : a.toNat * d.toNat = b.toNat * c.toNat + 1 := by
  simp only [eqPlusOne, Bool.and_eq_true, beq_iff_eq] at h
  obtain ⟨h₁, h₂⟩ := h
  have e₁ := congrArg UInt64.toNat h₁
  have e₂ := congrArg UInt64.toNat h₂
  have hbc : b.toNat * c.toNat < 2 ^ 63 * 2 ^ 63 :=
    Nat.mul_lt_mul_of_lt_of_le hb (Nat.le_of_lt hc) (by decide)
  rw [UInt64.toNat_mulHi, UInt64.toNat_add, UInt64.toNat_mulHi] at e₁
  rw [UInt64.toNat_mul, UInt64.toNat_add, UInt64.toNat_mul] at e₂
  have hd₁ := Nat.div_add_mod (a.toNat * d.toNat) (2 ^ 64)
  have hd₂ := Nat.div_add_mod (b.toNat * c.toNat) (2 ^ 64)
  have hm₂ := Nat.mod_lt (b.toNat * c.toNat) (show 0 < 2 ^ 64 by decide)
  have hq : b.toNat * c.toNat / 2 ^ 64 < 2 ^ 62 := by
    rw [Nat.div_lt_iff_lt_mul (by decide)]; omega
  generalize a.toNat * d.toNat = P at *
  generalize hQd : b.toNat * c.toNat = Q at *
  have hq1 : Q / 2 ^ 64 + 1 < 2 ^ 64 := by omega
  have hq0 : Q / 2 ^ 64 < 2 ^ 64 := by omega
  split at e₁
  · rename_i hl
    have hl' := congrArg UInt64.toNat hl
    rw [UInt64.toNat_add, UInt64.toNat_mul, hQd] at hl'
    simp only [UInt64.toNat_one, UInt64.toNat_zero] at hl' e₁ e₂
    rw [Nat.mod_eq_of_lt hq1] at e₁
    have hL : Q % 2 ^ 64 + 1 = 2 ^ 64 := by
      apply Classical.byContradiction; intro hne
      rw [Nat.mod_eq_of_lt (by omega)] at hl'; omega
    rw [hL, Nat.mod_self] at e₂
    omega
  · rename_i hl
    have hl' : (b * c + 1).toNat ≠ 0 := fun e => hl (UInt64.toNat_inj.1 (by rw [e]; rfl))
    rw [UInt64.toNat_add, UInt64.toNat_mul, hQd] at hl'
    simp only [UInt64.toNat_one, UInt64.toNat_zero, Nat.add_zero] at hl' e₁ e₂
    rw [Nat.mod_eq_of_lt hq0] at e₁
    have hL : Q % 2 ^ 64 + 1 < 2 ^ 64 := by
      apply Classical.byContradiction; intro hne
      rw [show Q % 2 ^ 64 + 1 = 2 ^ 64 by omega, Nat.mod_self] at hl'; exact hl' rfl
    rw [Nat.mod_eq_of_lt hL] at e₂ hl'
    omega

public theorem lt_of_or_shr (a b c d : UInt64) (h : ((a ||| b ||| c ||| d) >>> 63 == 0) = true) :
    a.toNat < 2 ^ 63 ∧ b.toNat < 2 ^ 63 ∧ c.toNat < 2 ^ 63 ∧ d.toNat < 2 ^ 63 := by
  rw [beq_iff_eq, ← UInt64.toNat_inj, UInt64.toNat_shiftRight, Nat.shiftRight_eq_div_pow,
    UInt64.toNat_zero, UInt64.toNat_or, UInt64.toNat_or, UInt64.toNat_or] at h
  have h' : a.toNat ||| b.toNat ||| c.toNat ||| d.toNat < 2 ^ 63 := by
    have : (2 : Nat) ^ (UInt64.toNat 63 % 64) = 2 ^ 63 := rfl
    rw [this] at h
    have := Nat.two_pow_pos 63
    exact (Nat.div_eq_zero_iff_lt this).mp h
  have h2 := Nat.le_trans (Nat.left_le_or (n := a.toNat ||| b.toNat) (m := c.toNat))
    (Nat.left_le_or (m := d.toNat))
  have h3 := Nat.right_le_or (n := a.toNat ||| b.toNat) (m := c.toNat)
  have h4 := Nat.right_le_or (n := a.toNat ||| b.toNat ||| c.toNat) (m := d.toNat)
  have h5 := Nat.left_le_or (n := a.toNat) (m := b.toNat)
  have h6 := Nat.right_le_or (n := a.toNat) (m := b.toNat)
  have h7 := Nat.left_le_or (n := a.toNat ||| b.toNat ||| c.toNat) (m := d.toNat)
  omega

/-- The entries of a checked matrix are below `2^63`, and its determinant is `1`. -/
@[expose] public def WMat.OK (S : WMat) : Prop :=
  S.s11.toNat < 2 ^ 63 ∧ S.s12.toNat < 2 ^ 63 ∧ S.s21.toNat < 2 ^ 63 ∧ S.s22.toNat < 2 ^ 63 ∧
    S.s11.toNat * S.s22.toNat = S.s12.toNat * S.s21.toNat + 1

public theorem wmatOf_spec (m : Cofactors) (S : WMat) (h : wmatOf m = some S) : S.OK := by
  unfold wmatOf at h
  split at h
  case isFalse => exact absurd h (by simp)
  rename_i hb
  simp only [Bool.and_eq_true] at hb
  obtain ⟨⟨hlt, -⟩, he⟩ := hb
  obtain ⟨h00, h01, h10, h11⟩ := lt_of_or_shr _ _ _ _ hlt
  cases h
  exact ⟨h00, h01, h10, h11, eqPlusOne_spec _ _ _ _ h01 h10 he⟩

/-- A unimodular change of variables keeps the greatest common divisor. -/
public theorem gcd_of_unimodular (p q r s a b X Y : Nat)
    (ha : a = p * X + q * Y) (hb : b = r * X + s * Y)
    (hX : X + q * b = s * a ∨ X + s * a = q * b) (hY : Y + r * a = p * b ∨ Y + p * b = r * a) :
    Nat.gcd X Y = Nat.gcd a b := by
  apply Nat.dvd_antisymm
  · apply Nat.dvd_gcd
    · rw [ha]; exact Nat.dvd_add (Nat.dvd_mul_left_of_dvd (Nat.gcd_dvd_left _ _) _)
        (Nat.dvd_mul_left_of_dvd (Nat.gcd_dvd_right _ _) _)
    · rw [hb]; exact Nat.dvd_add (Nat.dvd_mul_left_of_dvd (Nat.gcd_dvd_left _ _) _)
        (Nat.dvd_mul_left_of_dvd (Nat.gcd_dvd_right _ _) _)
  · have da := Nat.gcd_dvd_left a b
    have db := Nat.gcd_dvd_right a b
    apply Nat.dvd_gcd
    · rcases hX with hX | hX
      · exact (Nat.dvd_add_right (Nat.dvd_mul_left_of_dvd db q)).mp
          (by rw [Nat.add_comm, hX]; exact Nat.dvd_mul_left_of_dvd da s)
      · exact (Nat.dvd_add_right (Nat.dvd_mul_left_of_dvd da s)).mp
          (by rw [Nat.add_comm, hX]; exact Nat.dvd_mul_left_of_dvd db q)
    · rcases hY with hY | hY
      · exact (Nat.dvd_add_right (Nat.dvd_mul_left_of_dvd da r)).mp
          (by rw [Nat.add_comm, hY]; exact Nat.dvd_mul_left_of_dvd db p)
      · exact (Nat.dvd_add_right (Nat.dvd_mul_left_of_dvd db p)).mp
          (by rw [Nat.add_comm, hY]; exact Nat.dvd_mul_left_of_dvd da r)

/-- What a step of Lehmer's algorithm guarantees of its result. -/
@[expose] public def StepOK (a b x y : BigNat) : Prop :=
  x.IsNorm ∧ y.IsNorm ∧ Nat.gcd x.val y.val = Nat.gcd a.val b.val ∧
    x.val ≤ max a.val b.val ∧ y.val ≤ max a.val b.val

/-- The pass of `applyW`: `x + s12 * b = s22 * a` and `y + s21 * a = s11 * b`. -/
public theorem applyW_vals (S : WMat) (hS : S.OK) (a b : BigNat) (p : BigNat × BigNat)
    (h : applyW S a b = some p) :
    p.1.IsNorm ∧ p.2.IsNorm ∧ p.1.val + S.s12.toNat * b.val = S.s22.toNat * a.val ∧
      p.2.val + S.s21.toNat * a.val = S.s11.toNat * b.val := by
  obtain ⟨h11, h12, h21, h22, -⟩ := hS
  unfold applyW at h
  have hn := maxUsize_toNat a b
  obtain ⟨n1, n2, hv⟩ := mulSubMul2_spec a b (maxUsize a b) S.s22 S.s12 S.s11 S.s21 h22 h12 h11
    h21 0 0 0 (BigNat.zeros (maxUsize a b) (maxUsize_le a b))
    (BigNat.zeros (maxUsize a b) (maxUsize_le a b)) (by simp) (by simp) (by simp)
    (by simp [BigNat.valUpTo, sval_zero]) (by simp [BigNat.valUpTo, sval_zero])
  dsimp only at h
  generalize mulSubMul2 _ _ _ _ _ _ _ _ _ _ _ _ _ _ _ = r at h n1 n2 hv
  split at h
  case isFalse => exact absurd h (by simp)
  rename_i hok
  obtain ⟨hc, hd⟩ := hv hok
  cases h
  simp only [BigNat.n_zeros] at n1 n2
  have va : a.valUpTo (maxUsize a b).toNat = a.val := BigNat.valUpTo_of_n_le _ _ (by omega)
  have vb : b.valUpTo (maxUsize a b).toNat = b.val := BigNat.valUpTo_of_n_le _ _ (by omega)
  have vc : r.1.valUpTo (maxUsize a b).toNat = r.1.val := by rw [BigNat.val, n1]
  have vd : r.2.1.valUpTo (maxUsize a b).toNat = r.2.1.val := by rw [BigNat.val, n2]
  rw [va, vb, vc] at hc
  rw [va, vb, vd] at hd
  refine ⟨BigNat.isNorm_normalize _, BigNat.isNorm_normalize _, ?_, ?_⟩ <;>
    simp only [BigNat.val_normalize]
  · have := congrArg (· + (S.s12.toNat * b.val : Int)) hc
    simp only [Int.sub_add_cancel] at this
    exact_mod_cast this
  · have := congrArg (· + (S.s21.toNat * a.val : Int)) hd
    simp only [Int.sub_add_cancel] at this
    exact_mod_cast this

public theorem applyW_spec (S : WMat) (hS : S.OK) (a b : BigNat) (p : BigNat × BigNat)
    (h : applyW S a b = some p) : StepOK a b p.1 p.2 := by
  obtain ⟨nx, ny, vx, vy⟩ := applyW_vals S hS a b p h
  obtain ⟨-, -, -, -, hd⟩ := hS
  generalize p.1 = x at *
  generalize p.2 = y at *
  have ha : a.val = S.s11.toNat * x.val + S.s12.toNat * y.val := by grind
  have hb : b.val = S.s21.toNat * x.val + S.s22.toNat * y.val := by grind
  refine ⟨nx, ny, gcd_of_unimodular _ _ _ _ _ _ _ _ ha hb (.inl vx) (.inl vy), ?_, ?_⟩
  · have : 1 ≤ S.s11.toNat := Nat.pos_of_ne_zero fun h0 => by rw [h0] at hd; omega
    have := Nat.le_mul_of_pos_left x.val this
    omega
  · have : 1 ≤ S.s22.toNat := Nat.pos_of_ne_zero fun h0 => by rw [h0] at hd; simp at hd
    have := Nat.le_mul_of_pos_left y.val this
    omega

public theorem lehmerStep_spec (a b : BigNat) (p : BigNat × BigNat)
    (h : lehmerStep a b = some p) : StepOK a b p.1 p.2 := by
  unfold lehmerStep at h
  dsimp only at h
  split at h
  · rename_i S hS; exact applyW_spec S (wmatOf_spec _ S hS) a b p h
  · exact absurd h (by simp)

/-! ## Two digits -/

public theorem toNat_gcdUInt64 (a b : UInt64) :
    (gcdUInt64 a b).toNat = Nat.gcd a.toNat b.toNat := by
  induction a, b using gcdUInt64.induct with
  | case1 a => rw [gcdUInt64]; simp
  | case2 a b h ih =>
    rw [gcdUInt64, dite_eq_right h, ih, UInt64.toNat_mod, Nat.gcd_comm a.toNat b.toNat,
      Nat.gcd_rec b.toNat a.toNat, Nat.gcd_comm]

/-- The number `h * 2^64 + l`. -/
@[expose] public def v2 (h l : UInt64) : Nat := h.toNat * 2 ^ 64 + l.toNat

public theorem v2_lt (h l : UInt64) : v2 h l < 2 ^ (64 * 2) := by
  unfold v2; have := h.toNat_lt; have := l.toNat_lt; simp only [two_pow_64] at *; omega

public theorem val_ofUInt64x2 (h l : UInt64) :
    (ofUInt64x2 h l).val = v2 h l ∧ (ofUInt64x2 h l).IsNorm := by
  refine ⟨?_, BigNat.isNorm_normalize _⟩
  unfold ofUInt64x2
  rw [BigNat.val_normalize, BigNat.val]
  simp [BigNat.valUpTo, BigNat.digit_set, two_usize_toNat, v2]
  omega

public theorem toNat_rem2 (ah al d : UInt64) (hd : 0 < d.toNat) :
    (rem2 ah al d).toNat = v2 ah al % d.toNat := by
  unfold rem2 v2
  have hr : (ah % d).toNat < d.toNat := by rw [UInt64.toNat_mod]; exact Nat.mod_lt _ hd
  rw [toNat_divStep_snd _ _ _ hr, UInt64.toNat_mod, Nat.add_mod, Nat.mul_mod, Nat.mod_mod,
    ← Nat.mul_mod, ← Nat.add_mod]

public theorem lt2_iff (ah al bh bl : UInt64) : lt2 ah al bh bl = true ↔ v2 ah al < v2 bh bl := by
  unfold lt2 v2
  have := al.toNat_lt; have := bl.toNat_lt
  simp only [Bool.or_eq_true, decide_eq_true_eq, Bool.and_eq_true, beq_iff_eq,
    UInt64.lt_iff_toNat_lt, ← UInt64.toNat_inj]
  constructor
  · rintro (h | ⟨h₁, h₂⟩)
    · have : (ah.toNat + 1) * 2 ^ 64 ≤ bh.toNat * 2 ^ 64 := Nat.mul_le_mul_right _ h
      rw [Nat.add_mul] at this; omega
    · rw [h₁]; omega
  · intro h
    rcases Nat.lt_or_ge ah.toNat bh.toNat with h' | h'
    · exact .inl h'
    · refine .inr ⟨?_, ?_⟩
      · apply Classical.byContradiction; intro hne
        have : (bh.toNat + 1) * 2 ^ 64 ≤ ah.toNat * 2 ^ 64 := Nat.mul_le_mul_right _ (by omega)
        rw [Nat.add_mul] at this; omega
      · have : bh.toNat * 2 ^ 64 ≤ ah.toNat * 2 ^ 64 := Nat.mul_le_mul_right _ h'
        omega

/-- A step of `gcd2`: `a = (a - q * b) + q * b` with `q ≥ 1`. -/
public theorem v2_step (ah al bh bl : UInt64) (h : ¬lt2 ah al bh bl = true) :
    v2 (ah - (q2 ah bh * bh + (q2 ah bh).mulHi bl) - (if al < q2 ah bh * bl then 1 else 0))
        (al - q2 ah bh * bl) + (q2 ah bh).toNat * v2 bh bl = v2 ah al ∧
      1 ≤ (q2 ah bh).toNat := by
  rw [lt2_iff] at h
  have hle : v2 bh bl ≤ v2 ah al := Nat.le_of_not_lt h
  -- the estimate is at least `1` and never too large
  have hq : (q2 ah bh).toNat * v2 bh bl ≤ v2 ah al ∧ 1 ≤ (q2 ah bh).toNat := by
    unfold q2
    dsimp only
    split
    · simp only [UInt64.toNat_one]; omega
    · rename_i hq
      have hq' : (ah / (bh + 1)).toNat ≠ 0 := fun e => hq (UInt64.toNat_inj.1 (by rw [e]; rfl))
      rw [UInt64.toNat_div] at hq' ⊢
      have hb1 : (bh + 1).toNat = bh.toNat + 1 := by
        rw [UInt64.toNat_add, UInt64.toNat_one]
        rcases Nat.lt_or_ge (bh.toNat + 1) (2 ^ 64) with e | e
        · exact Nat.mod_eq_of_lt e
        · exfalso; apply hq'
          rw [UInt64.toNat_add, UInt64.toNat_one,
            show bh.toNat + 1 = 2 ^ 64 by have := bh.toNat_lt; omega]
          simp
      rw [hb1] at hq' ⊢
      have hd := Nat.div_mul_le_self ah.toNat (bh.toNat + 1)
      have := bl.toNat_lt
      unfold v2
      refine ⟨?_, Nat.pos_of_ne_zero hq'⟩
      have : ah.toNat / (bh.toNat + 1) * (bh.toNat * 2 ^ 64 + bl.toNat) ≤
          ah.toNat / (bh.toNat + 1) * ((bh.toNat + 1) * 2 ^ 64) :=
        Nat.mul_le_mul_left _ (by rw [Nat.add_mul]; omega)
      have : ah.toNat / (bh.toNat + 1) * ((bh.toNat + 1) * 2 ^ 64) ≤ ah.toNat * 2 ^ 64 := by
        rw [← Nat.mul_assoc]; exact Nat.mul_le_mul_right _ hd
      omega
  obtain ⟨hq, h1⟩ := hq
  generalize q2 ah bh = q at *
  have h128 : v2 ah al < 2 ^ 128 := v2_lt ah al
  -- the product `q * b` in two words
  have hm : v2 (q * bh + q.mulHi bl) (q * bl) = q.toNat * v2 bh bl := by
    unfold v2 at *
    have hlt : q.toNat * (bh.toNat * 2 ^ 64 + bl.toNat) < 2 ^ 128 := by omega
    have hm := Nat.div_add_mod (q.toNat * bl.toNat) (2 ^ 64)
    rw [UInt64.toNat_add, UInt64.toNat_mul, UInt64.toNat_mulHi, UInt64.toNat_mul]
    rw [Nat.mul_add, ← Nat.mul_assoc] at hlt
    have : q.toNat * bh.toNat < 2 ^ 64 := by
      apply Classical.byContradiction; intro hc
      have := Nat.mul_le_mul_right (2 ^ 64) (Nat.le_of_not_lt hc)
      simp only [two_pow_64] at *; omega
    rw [Nat.mod_eq_of_lt (a := q.toNat * bh.toNat) this]
    have : q.toNat * bh.toNat + q.toNat * bl.toNat / 2 ^ 64 < 2 ^ 64 := by
      apply Classical.byContradiction; intro hc
      have := Nat.mul_le_mul_right (2 ^ 64) (Nat.le_of_not_lt hc)
      rw [Nat.add_mul] at this
      simp only [two_pow_64] at *; omega
    rw [Nat.mod_eq_of_lt this, Nat.add_mul, Nat.mul_add, ← Nat.mul_assoc]
    simp only [two_pow_64] at *; omega
  have hle' : v2 (q * bh + q.mulHi bl) (q * bl) ≤ v2 ah al := by rw [hm]; exact hq
  generalize q * bh + q.mulHi bl = mh at *
  generalize q * bl = ml at *
  refine ⟨?_, h1⟩
  rw [← hm]
  clear hm hq h128 h hle
  -- subtraction in two words
  unfold v2 at *
  have := al.toNat_lt; have := ml.toNat_lt; have := ah.toNat_lt; have := mh.toNat_lt
  by_cases hl : al < ml
  · have hl' := UInt64.lt_iff_toNat_lt.1 hl
    simp only [hl, ↓reduceIte]
    have hm1 : mh.toNat + 1 ≤ ah.toNat := by simp only [two_pow_64] at *; omega
    have e1 : (ah - mh).toNat = ah.toNat - mh.toNat :=
      UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.2 (by omega))
    have e2 : (ah - mh - 1).toNat = ah.toNat - mh.toNat - 1 := by
      rw [UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.2 (by rw [e1]; simp; omega)), e1]
      simp
    have e3 : (al - ml).toNat = al.toNat + 2 ^ 64 - ml.toNat := by
      rw [UInt64.toNat_sub]; simp only [two_pow_64] at *; omega
    rw [e2, e3]
    simp only [two_pow_64] at *
    omega
  · have hl' := Nat.le_of_not_lt (mt UInt64.lt_iff_toNat_lt.2 hl)
    simp only [hl, ↓reduceIte]
    have hm1 : mh.toNat ≤ ah.toNat := by simp only [two_pow_64] at *; omega
    have e1 : (ah - mh - 0).toNat = ah.toNat - mh.toNat := by
      rw [UInt64.sub_zero]; exact UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.2 hm1)
    have e3 : (al - ml).toNat = al.toNat - ml.toNat :=
      UInt64.toNat_sub_of_le _ _ (UInt64.le_iff_toNat_le.2 hl')
    rw [e1, e3]
    simp only [two_pow_64] at *
    omega

public theorem ofUInt64x2_n (h l : UInt64) : (ofUInt64x2 h l).n ≤ 2 :=
  BigNat.n_le_of_val_lt _ (val_ofUInt64x2 h l).2 2 (by rw [(val_ofUInt64x2 h l).1]; exact v2_lt h l)

public theorem gcd2_ok (f : Nat) (ah al bh bl : UInt64) : (gcd2 f ah al bh bl).ok := by
  induction f generalizing ah al bh bl with
  | zero =>
    unfold gcd2
    have h1 := ofUInt64x2_n ah al
    have h2 := ofUInt64x2_n bh bl
    exact gcdEuclid_ok _ _ (val_ofUInt64x2 ah al).2 (val_ofUInt64x2 bh bl).2 (by
      have : 2 ^ 28 ≤ maxBytes := by
        rcases System.Platform.numBits_eq with e | e <;> simp [maxBytes, e]
      omega)
  | succ f ih =>
    unfold gcd2
    split
    · split <;> trivial
    · split
      · exact ih _ _ _ _
      · exact ih _ _ _ _

/-- `gcd2` computes the greatest common divisor of two numbers of two words. -/
public theorem gcd2_spec (f : Nat) (ah al bh bl : UInt64) :
    (gcd2 f ah al bh bl).get.val = Nat.gcd (v2 ah al) (v2 bh bl) ∧
      (gcd2 f ah al bh bl).get.IsNorm := by
  induction f generalizing ah al bh bl with
  | zero =>
    unfold gcd2
    have := gcdEuclid_spec _ _ (val_ofUInt64x2 ah al).2 (val_ofUInt64x2 bh bl).2 (by
      have := gcd2_ok 0 ah al bh bl; unfold gcd2 at this; exact this)
    rw [(val_ofUInt64x2 ah al).1, (val_ofUInt64x2 bh bl).1] at this
    exact this
  | succ f ih =>
    unfold gcd2
    split
    · rename_i hb
      split
      · rename_i hl
        rw [Res.pure_get, (val_ofUInt64x2 ah al).1]
        refine ⟨?_, (val_ofUInt64x2 ah al).2⟩
        subst hb hl
        simp [v2]
      · rename_i hl
        rw [Res.pure_get, (val_ofUInt64 _).1]
        refine ⟨?_, (val_ofUInt64 _).2⟩
        have hl' : 0 < bl.toNat :=
          Nat.pos_of_ne_zero fun e => hl (UInt64.toNat_inj.1 (by rw [e]; rfl))
        subst hb
        rw [toNat_gcdUInt64, toNat_rem2 _ _ _ hl', show v2 0 bl = bl.toNat by simp [v2],
          Nat.gcd_comm, ← Nat.gcd_rec, Nat.gcd_comm]
    · rename_i hb
      split
      · rename_i h
        rw [(ih _ _ _ _).1, Nat.gcd_comm]
        exact ⟨rfl, (ih _ _ _ _).2⟩
      · rename_i h
        refine ⟨?_, (ih _ _ _ _).2⟩
        rw [(ih _ _ _ _).1]
        obtain ⟨e, -⟩ := v2_step ah al bh bl h
        rw [← e, Nat.gcd_comm (_ + _), Nat.gcd_add_mul_right_right]

/-! ## Lehmer's algorithm -/

public theorem cmp_lt_iff (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm) :
    (cmp a b == .lt) = true ↔ a.val < b.val := by
  rw [cmp_spec a b ha hb]
  simp only [beq_iff_eq, Nat.compare_eq_lt]

/-- What a step of `gcd` guarantees. -/
@[expose] public def GcdStepOK (a b : BigNat) (r : BigNat × BigNat) : Prop :=
  r.1.IsNorm ∧ r.2.IsNorm ∧ Nat.gcd r.1.val r.2.val = Nat.gcd a.val b.val ∧ r.2.val < b.val ∧
    r.1.val ≤ max a.val b.val ∧ r.2.val ≤ max a.val b.val

public theorem gcdStep_spec (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm) (hb0 : 0 < b.val)
    (hok : (gcdStep a b).ok) : GcdStepOK a b (gcdStep a b).get := by
  have euclid : (divMod a b).ok → GcdStepOK a b (b, (divMod a b).get.2) := fun hd => by
    obtain ⟨-, v, -, n⟩ := divMod_spec a b ha hb hd
    refine ⟨hb, n, ?_, ?_, ?_, ?_⟩ <;> simp only [v]
    · rw [Nat.gcd_comm a.val, Nat.gcd_rec b.val a.val, Nat.gcd_comm]
    · exact Nat.mod_lt _ hb0
    · omega
    · have := Nat.mod_le a.val b.val; omega
  revert hok
  unfold gcdStep
  split
  · rename_i hlt
    rw [cmp_lt_iff a b ha hb] at hlt
    intro _
    exact ⟨hb, ha, Nat.gcd_comm _ _, hlt, by simp; omega, by simp; omega⟩
  · split
    · rename_i x y hl
      obtain ⟨nx, ny, g, lx, ly⟩ := lehmerStep_spec a b (x, y) hl
      dsimp only at nx ny g lx ly
      split
      · rename_i hy
        rw [cmp_lt_iff _ _ ny hb] at hy
        intro _
        rw [Res.pure_get]
        split
        · rename_i hxy
          rw [cmp_lt_iff _ _ nx ny] at hxy
          exact ⟨ny, nx, by rw [Nat.gcd_comm]; exact g, show x.val < b.val by omega, ly, lx⟩
        · exact ⟨nx, ny, g, hy, lx, ly⟩
      · intro hok
        exact euclid hok.1
    · intro hok
      exact euclid hok.1

public theorem gcdStep_ok (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm)
    (hfit : (2 * a.n + 8) * 8 ≤ maxBytes) : (gcdStep a b).ok := by
  unfold gcdStep
  split
  · trivial
  · split
    · split
      · trivial
      · exact ⟨divMod_ok a b ha hb hfit, trivial⟩
    · exact ⟨divMod_ok a b ha hb hfit, trivial⟩

open Std.WP in
public theorem gcdStep_triple (a b : BigNat) (E : Unit → Prop) :
    ⦃ a.IsNorm ∧ b.IsNorm ∧ 0 < b.val ∧ (¬(gcdStep a b).ok → E ()) ⦄ gcdStep a b
    ⦃ fun r => GcdStepOK a b r; E ⦄ :=
  ⟨fun ⟨ha, hb, hb0, hE⟩ => (Res.wp_apply_eq ..).mpr ⟨gcdStep_spec a b ha hb hb0, hE⟩⟩

open Std.WP in
public theorem gcd2_triple (f : Nat) (ah al bh bl : UInt64) (E : Unit → Prop) :
    ⦃ True ⦄ gcd2 f ah al bh bl
    ⦃ fun r => r.val = Nat.gcd (v2 ah al) (v2 bh bl) ∧ r.IsNorm; E ⦄ :=
  ⟨fun _ => (Res.wp_apply_eq ..).mpr ⟨fun _ => gcd2_spec f ah al bh bl,
    fun h => absurd (gcd2_ok f ah al bh bl) h⟩⟩

/-- A number of at most two digits, as two words. -/
public theorem val_two_digits (b : BigNat) (hb : b.n ≤ 2) : b.val = v2 (getOr0 b 1) (getOr0 b 0) := by
  rw [v2, getOr0_toNat, getOr0_toNat, ← BigNat.valUpTo_of_n_le b 2 hb]
  simp [BigNat.valUpTo]
  omega

public theorem usize_gt_two_iff (b : BigNat) : 2 < b.usize ↔ 2 < b.n := by
  rw [← b.usize_toNat, USize.lt_iff_toNat_lt, two_usize_toNat]

public theorem pos_of_usize_gt_two (b : BigNat) (hb : b.IsNorm) (h : 2 < b.usize) : 0 < b.val := by
  rw [usize_gt_two_iff] at h
  exact Nat.lt_of_lt_of_le (Nat.two_pow_pos _) (b.pow_le_val hb (by omega))

public theorem n_le_two_of_not (b : BigNat) (h : ¬ 2 < b.usize) : b.n ≤ 2 := by
  rw [usize_gt_two_iff] at h; omega

public theorem usize_beq_zero_iff (b : BigNat) (hb : b.IsNorm) : (b.usize == 0) = true ↔ b.val = 0 := by
  have h := usize_bne_zero_iff b hb
  rw [bne] at h
  cases hz : (b.usize == 0) <;> simp only [hz, Bool.not_false, Bool.not_true] at h <;>
    simp only [Bool.false_eq_true, false_iff, true_iff] at h ⊢ <;> omega

/-- The last step: `gcd2` on `b` and `a % b`, both of at most two digits. -/
public theorem gcd_tail (a b r : BigNat) (hb : b.IsNorm) (hbn : b.n ≤ 2) (hr : r.IsNorm)
    (hrv : r.val = a.val % b.val) (hb0 : ¬(b.usize == 0) = true) :
    Nat.gcd (v2 (getOr0 b 1) (getOr0 b 0)) (v2 (getOr0 r 1) (getOr0 r 0)) = Nat.gcd a.val b.val := by
  have hb0' : 0 < b.val := by rw [usize_beq_zero_iff b hb] at hb0; omega
  have hrn : r.n ≤ 2 := Nat.le_trans (BigNat.n_le_of_val_le b r hr
    (by rw [hrv]; exact Nat.le_of_lt (Nat.mod_lt _ hb0'))) hbn
  rw [← val_two_digits b hbn, ← val_two_digits r hrn, hrv, Nat.gcd_comm a.val,
    Nat.gcd_rec b.val a.val, Nat.gcd_comm]

public theorem usize_le_two_iff (a : BigNat) : a.usize ≤ 2 ↔ a.n ≤ 2 := by
  rw [← a.usize_toNat, USize.le_iff_toNat_le, two_usize_toNat]

/-- The last step when both numbers have at most two digits: `gcd2` on them directly. -/
public theorem gcd_tail2 (a b : BigNat) (ha : a.usize ≤ 2) (hb : b.n ≤ 2) :
    Nat.gcd (v2 (getOr0 a 1) (getOr0 a 0)) (v2 (getOr0 b 1) (getOr0 b 0)) =
      Nat.gcd a.val b.val := by
  rw [← val_two_digits a ((usize_le_two_iff a).mp ha), ← val_two_digits b hb]

set_option experimental.vcgen true

open Std.WP in
/-- `gcd` computes `Nat.gcd` unless it runs out of memory. -/
public theorem gcd_spec (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm) (hok : (gcd a b).ok) :
    (gcd a b).get.val = Nat.gcd a.val b.val ∧ (gcd a b).get.IsNorm := by
  refine Res.of_triple (P := fun r => r.val = Nat.gcd a.val b.val ∧ r.IsNorm) ?_ hok
  vcgen [gcd, gcdStep_triple, divMod_triple, gcd2_triple] invariants
  | inv1 => WhileInvariant.mk fun exit (s : BigNat × BigNat) =>
      s.1.IsNorm ∧ s.2.IsNorm ∧ Nat.gcd s.1.val s.2.val = Nat.gcd a.val b.val ∧
        (exit → s.2.n ≤ 2)
  | inv2 => .ofMeasure fun (s : BigNat × BigNat) => s.2.val
  with finish [GcdStepOK, pos_of_usize_gt_two, n_le_two_of_not, usize_beq_zero_iff, gcd_tail,
    gcd_tail2, Nat.gcd_zero_right]

public theorem n_le_max_of_val_le (a b x : BigNat) (hx : x.IsNorm)
    (h : x.val ≤ max a.val b.val) : x.n ≤ max a.n b.n := by
  rcases Nat.le_total a.val b.val with hab | hab
  · have := BigNat.n_le_of_val_le b x hx (by omega); omega
  · have := BigNat.n_le_of_val_le a x hx (by omega); omega

public theorem gcdStep_ok_of_le (a b x y : BigNat) (hx : x.IsNorm)
    (hy : y.IsNorm) (hfit : (2 * max a.n b.n + 8) * 8 ≤ maxBytes) (h : x.val ≤ max a.val b.val) :
    (gcdStep x y).ok := by
  have := n_le_max_of_val_le a b x hx h
  exact gcdStep_ok x y hx hy (by omega)

public theorem divMod_ok_of_le (a b x y : BigNat) (hx : x.IsNorm)
    (hy : y.IsNorm) (hfit : (2 * max a.n b.n + 8) * 8 ≤ maxBytes) (h : x.val ≤ max a.val b.val) :
    (divMod x y).ok := by
  have := n_le_max_of_val_le a b x hx h
  exact divMod_ok x y hx hy (by omega)

open Std.WP in
/-- `gcd` does not run out of memory if twice the larger operand fits into `maxBytes`. -/
public theorem gcd_ok (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm)
    (hfit : (2 * max a.n b.n + 8) * 8 ≤ maxBytes) : (gcd a b).ok := by
  apply Res.ok_of_triple
  vcgen [gcd, gcdStep_triple, divMod_triple, gcd2_triple] invariants
  | inv1 => WhileInvariant.mk fun _ (s : BigNat × BigNat) =>
      s.1.IsNorm ∧ s.2.IsNorm ∧ s.1.val ≤ max a.val b.val ∧ s.2.val ≤ max a.val b.val
  | inv2 => .ofMeasure fun (s : BigNat × BigNat) => s.2.val
  with finish [GcdStepOK, pos_of_usize_gt_two, gcdStep_ok_of_le, divMod_ok_of_le]

end Lean.Runtime.Big
