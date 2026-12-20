module

import all Init.Data.ByteArray.Basic
import all Init.Data.ByteArray.Extra
import all Init.Data.UInt.Log2
import all Init.Data.Fin.Log2
public import Verif.Init.Data.Nat.Big.Karatsuba
import Init.Internal.Order.While
public import Std.WP

/-! Correctness of divide-and-conquer division and `divMod`. -/

namespace Lean.Runtime.Big

/--
The flat order on `Res β` with an invalid bottom element, under which `>>=` is monotone in the
continuation. It makes `while` loops in `Res` unfoldable.
-/
public instance : Lean.Order.MonadTail Res where
  instCCPO β := inferInstanceAs
    (Lean.Order.CCPO (Lean.Order.FlatOrder (b := (⟨Classical.ofNonempty, False⟩ : Res β))))
  bind_mono_right {_ _ a f₁ f₂} _ h := by
    have h' := h a.get
    change Lean.Order.FlatOrder.rel _ _ at h'
    change Lean.Order.FlatOrder.rel _ _
    generalize hf : f₁ a.get = r at h'
    cases h' with
    | bot =>
      have : a >>= f₁ = ⟨Classical.ofNonempty, False⟩ := by
        change Res.mk _ _ = _
        rw [hf]
        simp only [and_false]
      rw [this]
      exact .bot
    | refl =>
      have : a >>= f₁ = a >>= f₂ := by
        change Res.mk _ _ = Res.mk _ _
        rw [hf, ← hf]
      rw [this]
      exact .refl

open Std.WP Lean.Order in
/--
Interprets `Res` for `vcgen`: a valid result satisfies the normal postcondition, and an invalid one
(out of memory) the exception postcondition. The exception postcondition `True` gives partial
correctness, and `False` additionally requires that the program stays valid.
-/
public instance Res.wpInst {α : Type} : WP (Res α) α Prop (Unit → Prop) where
  trans x := PredTrans.mk (fun post eposts => (x.ok → post x.get) ∧ (¬x.ok → eposts ()))
    fun hpost heposts h => ⟨fun hok => hpost _ (h.1 hok), fun hok => heposts () (h.2 hok)⟩

open Std.WP in
public instance : MonadicWP Res Prop (Unit → Prop) := ⟨fun _ => Res.wpInst⟩

open Std.WP Lean.Order in
public theorem Res.wp_apply_eq {α : Type} (x : Res α) (post : α → Prop) (eposts : Unit → Prop) :
    wp x post eposts = ((x.ok → post x.get) ∧ (¬x.ok → eposts ())) := by
  simp only [WP.wp, WP.trans, PredTrans.apply_mk]

open Std.WP Lean.Order in
public instance : MonadicWP.IsLaxDistrib Res where
  pure_le _ _ _ h := by
    rw [PredTrans.apply_Pure_pure] at h
    rw [WP.trans_apply_eq, Res.wp_apply_eq]
    exact ⟨fun _ => h, fun h' => absurd trivial h'⟩
  bind_le x _ _ _ h := by
    simp only [PredTrans.apply_Bind_bind, WP.trans_apply_eq, Res.wp_apply_eq] at h ⊢
    exact ⟨fun hok => (h.1 hok.1).1 hok.2, fun hok => Classical.byCases (p := x.ok)
      (fun h1 => (h.1 h1).2 fun h2 => hok ⟨h1, h2⟩) h.2⟩

open Std.WP in
/-- A partial correctness triple gives the property of a result that does not run out of memory. -/
public theorem Res.of_triple {α : Type} {x : Res α} {P : α → Prop}
    (h : ⦃ True ⦄ x ⦃ P; fun _ => True ⦄) : x.ok → P x.get :=
  ((Res.wp_apply_eq ..).mp (h.le_wp trivial)).1

open Std.WP in
/--
A triple with the exception postcondition `False` shows that a program does not run out of memory.
-/
public theorem Res.ok_of_triple {α : Type} {x : Res α}
    (h : ⦃ True ⦄ x ⦃ fun _ => True; fun _ => False ⦄) : x.ok :=
  Classical.byContradiction ((Res.wp_apply_eq ..).mp (h.le_wp trivial)).2

open Std.WP in
public theorem Id.of_triple {α : Type} {x : Id α} {P : α → Prop} (h : ⦃ True ⦄ x ⦃ P ⦄) :
    P x.run :=
  (Id.wp_apply_eq x P _).mp (h.le_wp trivial)

public theorem usize_bne_zero_iff (m : BigNat) (h : m.IsNorm) :
    (m.usize != 0) = true ↔ 0 < m.val := by
  have hn : (m.usize != 0) = true ↔ 0 < m.n := by
    rw [bne_iff_ne, ne_eq, ← USize.toNat_inj, m.usize_toNat]; simp; omega
  rw [hn]
  refine ⟨fun h0 => Nat.lt_of_lt_of_le (Nat.two_pow_pos _) (m.pow_le_val h h0), fun hv => ?_⟩
  refine Nat.pos_of_ne_zero fun h0 => ?_
  rw [BigNat.val, h0] at hv
  simp [BigNat.valUpTo] at hv

public theorem val_mod_lt (x y : BigNat) (hy : y.IsNorm) (hc : (y.usize != 0) = true) :
    x.val % y.val < y.val :=
  Nat.mod_lt _ ((usize_bne_zero_iff y hy).mp hc)

grind_pattern val_mod_lt => x.val % y.val, y.usize

grind_pattern BigNat.n_le_of_val_le => a.n, b.n

public theorem le_of_mul_add_eq {q b r a : Nat} (hb : 0 < b) (h : q * b + r = a) : q ≤ a := by
  have := Nat.le_mul_of_pos_right q hb
  omega

public theorem val_one : (ofUInt64 1).val = 1 ∧ (ofUInt64 1).IsNorm := by
  have := val_ofUInt64 1
  simpa using this

open Std.WP in
public theorem add_one_triple (x : BigNat) (E : Unit → Prop) :
    ⦃ ¬(add x (ofUInt64 1)).ok → E () ⦄ add x (ofUInt64 1)
    ⦃ fun r => r.val = x.val + 1 ∧ r.IsNorm; E ⦄ :=
  ⟨fun hE => (Res.wp_apply_eq ..).mpr ⟨fun hok => val_one.1 ▸ val_add x _ hok, hE⟩⟩

public theorem div_mod_of_eq {a b Q R : Nat} (hb : 0 < b) (h : a = Q * b + R) (hR : R < b) :
    a / b = Q ∧ a % b = R := by
  subst h
  refine ⟨?_, ?_⟩
  · rw [Nat.add_comm, Nat.add_mul_div_right _ _ hb, Nat.div_eq_of_lt hR, Nat.zero_add]
  · rw [Nat.add_comm, Nat.add_mul_mod_self_right, Nat.mod_eq_of_lt hR]

public theorem cmp_gt_iff (x y : BigNat) (hx : x.IsNorm) (hy : y.IsNorm) :
    (cmp x y == .gt) = true ↔ y.val < x.val := by
  rw [cmp_spec x y hx hy]
  constructor
  · intro h; exact Nat.compare_eq_gt.mp (by simpa using h)
  · intro h; simp [Nat.compare_eq_gt.mpr h]

public theorem cmp_ne_lt_iff (x y : BigNat) (hx : x.IsNorm) (hy : y.IsNorm) :
    (cmp x y != .lt) = true ↔ y.val ≤ x.val := by
  rw [cmp_spec x y hx hy]
  constructor
  · intro h
    have : compare x.val y.val ≠ .lt := by simpa using h
    exact Nat.not_lt.mp (fun h' => this (Nat.compare_eq_lt.mpr h'))
  · intro h
    have : compare x.val y.val ≠ .lt := fun h' => Nat.not_lt.mpr h (Nat.compare_eq_lt.mp h')
    simpa using this

public theorem div_mod_of_le_lt {a b q : Nat} (hb : 0 < b) (h1 : q * b ≤ a) (h2 : a < q * b + b) :
    a / b = q ∧ a % b = a - q * b :=
  div_mod_of_eq hb (by omega) (by omega)

/-! ## Results that may run out of memory -/

/-- The quotient and remainder of `a` by `b`, normalized. -/
@[expose] public def DivSpec (a b : Nat) (r : BigNat × BigNat) : Prop :=
  r.1.val = a / b ∧ r.2.val = a % b ∧ r.1.IsNorm ∧ r.2.IsNorm

/-- Sequencing for results that are valid, or for which a memory bound `F` holds. -/
public theorem Res.bind_spec {α β : Type} {x : Res α} {f : α → Res β} {F : Prop} {P : α → Prop}
    {Q : β → Prop} (hx : x.ok ∨ F → x.ok ∧ P x.get)
    (hf : ∀ a, P a → (f a).ok ∨ F → (f a).ok ∧ Q (f a).get)
    (h : (x >>= f).ok ∨ F) : (x >>= f).ok ∧ Q (x >>= f).get := by
  simp only [Res.bind_ok, Res.bind_get] at h ⊢
  obtain ⟨ok1, p1⟩ := hx (h.imp (fun h => h.1) id)
  obtain ⟨ok2, q2⟩ := hf _ p1 (h.imp (fun h => h.2) id)
  exact ⟨⟨ok1, ok2⟩, q2⟩

public theorem Res.spec_of {α : Type} {x : Res α} {F : Prop} {P : α → Prop} (hF : F → x.ok)
    (hP : x.ok → P x.get) : x.ok ∨ F → x.ok ∧ P x.get := fun h =>
  have hok : x.ok := h.elim id hF
  ⟨hok, hP hok⟩

/-! ## Digit ranges -/

public theorem pow64_split (a b c : Nat) (h : a = b + c) : 2 ^ (64 * a) = 2 ^ (64 * b) * 2 ^ (64 * c) := by
  rw [h, Nat.mul_add, Nat.pow_add]

public theorem BigNat.valUpTo_eq_mod (a : BigNat) (m : Nat) : a.valUpTo m = a.val % 2 ^ (64 * m) := by
  by_cases hm : m ≤ a.n
  · rw [a.val_eq_valUpTo_add_valFrom m hm, Nat.add_mul_mod_self_left,
      Nat.mod_eq_of_lt (a.valUpTo_lt m)]
  · rw [a.valUpTo_of_n_le m (by omega), Nat.mod_eq_of_lt (Nat.lt_of_lt_of_le a.val_lt
      (Nat.pow_le_pow_right (by decide) (by omega)))]

public theorem BigNat.valFrom_eq (a : BigNat) (m i : Nat) :
    a.valFrom m i = a.val / 2 ^ (64 * m) % 2 ^ (64 * i) := by
  have h := a.valUpTo_add m i
  rw [a.valUpTo_eq_mod, a.valUpTo_eq_mod, pow64_split (m + i) m i rfl] at h
  rw [← Nat.mod_mul_right_div_self, h, Nat.add_mul_div_left _ _ (Nat.two_pow_pos _),
    Nat.div_eq_of_lt (Nat.mod_lt _ (Nat.two_pow_pos _)), Nat.zero_add]

public theorem val_digitsBetween (a : BigNat) (lo hi : Nat) (hlo : lo < USize.size)
    (hhi : hi < USize.size) :
    (digitsBetween a lo hi).val = a.val / 2 ^ (64 * lo) % 2 ^ (64 * (hi - lo)) ∧
      (digitsBetween a lo hi).IsNorm := by
  have elo : lo.toUSize.toNat = lo := USize.toNat_ofNat_of_lt' hlo
  have ehi : hi.toUSize.toNat = hi := USize.toNat_ofNat_of_lt' hhi
  have hlt := a.val_lt
  unfold digitsBetween
  by_cases h : lo ≤ min hi a.n
  · obtain ⟨hv, hn⟩ := val_slice a lo.toUSize hi.toUSize (by rw [elo, ehi]; exact h)
    refine ⟨?_, hn⟩
    rw [hv, elo, ehi, BigNat.valFrom_eq]
    by_cases hh : hi ≤ a.n
    · rw [Nat.min_eq_left hh]
    · rw [Nat.min_eq_right (by omega)]
      have hq : a.val / 2 ^ (64 * lo) < 2 ^ (64 * (a.n - lo)) := by
        rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← pow64_split a.n (a.n - lo) lo (by omega)]
        exact hlt
      rw [Nat.mod_eq_of_lt hq, Nat.mod_eq_of_lt
        (Nat.lt_of_lt_of_le hq (Nat.pow_le_pow_right (by decide) (by omega)))]
  · have hc := (clampHi a hi.toUSize).2
    unfold slice
    dsimp only
    split
    · refine ⟨?_, BigNat.isNorm_empty⟩
      rw [BigNat.val_empty]
      by_cases hh : hi ≤ lo
      · rw [show hi - lo = 0 by omega, Nat.mul_zero, Nat.pow_zero, Nat.mod_one]
      · rw [Nat.div_eq_of_lt (Nat.lt_of_lt_of_le hlt (Nat.pow_le_pow_right (by decide) (by omega)))]
        simp
    · next h' =>
      have := not_le_toNat h'
      rw [hc, elo, ehi] at this
      omega

public theorem val_digitsBetween_top (a : BigNat) (lo : Nat) (hlo : lo < USize.size) :
    (digitsBetween a lo a.n).val = a.val / 2 ^ (64 * lo) ∧ (digitsBetween a lo a.n).IsNorm := by
  obtain ⟨hv, hn⟩ := val_digitsBetween a lo a.n hlo a.n_lt_size
  refine ⟨?_, hn⟩
  rw [hv]
  apply Nat.mod_eq_of_lt
  by_cases h : lo ≤ a.n
  · rw [Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _), ← pow64_split a.n (a.n - lo) lo (by omega)]
    exact a.val_lt
  · rw [Nat.div_eq_of_lt (Nat.lt_of_lt_of_le a.val_lt (Nat.pow_le_pow_right (by decide) (by omega)))]
    exact Nat.two_pow_pos _

public theorem BigNat.isNorm_of_pow_le (x : BigNat) (h : 0 < x.n → 2 ^ (64 * (x.n - 1)) ≤ x.val) :
    x.IsNorm := by
  unfold BigNat.IsNorm
  rcases Nat.eq_zero_or_pos x.n with h0 | h0
  · exact Or.inl h0
  · refine Or.inr fun hd => ?_
    have hle := h h0
    obtain ⟨m, hm⟩ : ∃ m, x.n = m + 1 := ⟨x.n - 1, by omega⟩
    rw [hm, Nat.add_sub_cancel] at hd hle
    have hv : x.val = x.valUpTo m := by rw [BigNat.val, hm, BigNat.valUpTo, hd]; simp
    have := x.valUpTo_lt m
    omega

public theorem BigNat.n_pos_of_val_pos (b : BigNat) (hpos : 0 < b.val) : 0 < b.n := by
  rcases Nat.eq_zero_or_pos b.n with h0 | h0
  · rw [BigNat.val, h0] at hpos; exact absurd hpos (Nat.lt_irrefl 0)
  · exact h0

public theorem cmp_eq_lt_iff (x y : BigNat) (hx : x.IsNorm) (hy : y.IsNorm) :
    (cmp x y == .lt) = true ↔ x.val < y.val := by
  rw [cmp_spec x y hx hy]
  constructor
  · intro h; exact Nat.compare_eq_lt.mp (by simpa using h)
  · intro h; simp [Nat.compare_eq_lt.mpr h]

/-! ## Concatenation -/

theorem readU64_congr (X Y : ByteArray) (i i' : Nat) (h : ∀ m, m < 8 → X[i + m]! = Y[i' + m]!) :
    X.readU64 i = Y.readU64 i' := by
  have h0 := h 0 (by decide)
  simp only [Nat.add_zero] at h0
  unfold ByteArray.readU64
  rw [h0, h 1 (by decide), h 2 (by decide), h 3 (by decide), h 4 (by decide), h 5 (by decide),
    h 6 (by decide), h 7 (by decide)]

theorem readU64_zero (X : ByteArray) (i : Nat) (h : ∀ m, m < 8 → X[i + m]! = 0) :
    X.readU64 i = 0 := by
  have h0 := h 0 (by decide)
  simp only [Nat.add_zero] at h0
  unfold ByteArray.readU64
  rw [h0, h 1 (by decide), h 2 (by decide), h 3 (by decide), h 4 (by decide), h 5 (by decide),
    h 6 (by decide), h 7 (by decide)]
  rfl

public theorem BigNat.val_of_concat (lo hi S : BigNat) (j : Nat)
    (hS : S.bytes = hi.bytes.copySlice 0 (lo.bytes.copySlice 0
      ((ByteArray.replicate ((j + hi.n) * 8 + 1) 0).shrink ((j + hi.n) * 8)) 0 (min lo.n j * 8))
      (j * 8) (hi.n * 8)) :
    S.val = lo.val % 2 ^ (64 * j) + hi.val * 2 ^ (64 * j) := by
  have hlo := lo.n_mul_eight_le
  have hhi := hi.n_mul_eight_le
  generalize hc0 : (ByteArray.replicate ((j + hi.n) * 8 + 1) 0).shrink ((j + hi.n) * 8) = c0 at hS
  have hc0s : c0.size = (j + hi.n) * 8 := by rw [← hc0, size_shrink, size_replicate]; omega
  have hc0z : ∀ x, x < (j + hi.n) * 8 → c0[x]! = 0 := by
    intro x hx; rw [← hc0, BigNat.getElem!_shrink _ _ _ hx, BigNat.getElem!_replicate]
  generalize hc1 : lo.bytes.copySlice 0 c0 0 (min lo.n j * 8) = c1 at hS
  have hc1s : c1.size = (j + hi.n) * 8 := by
    rw [← hc1]
    simp only [ByteArray.copySlice_eq_append, ByteArray.size_append, ByteArray.size_extract,
      ByteArray.size_data, hc0s]
    omega
  have hc1v : ∀ x, x < (j + hi.n) * 8 → c1[x]! = if x < min lo.n j * 8 then lo.bytes[x]! else 0 := by
    intro x hx
    rw [← hc1, ByteArray.getElem!_copySlice _ _ _ _ _ (by omega) (by omega)]
    by_cases h : x < min lo.n j * 8
    · rw [ite_eq_left ⟨Nat.zero_le _, by omega⟩, ite_eq_left h, Nat.zero_add, Nat.sub_zero]
    · rw [ite_eq_right (by omega), ite_eq_right h, hc0z x hx]
  have hn : S.n = j + hi.n := by
    show S.bytes.size / 8 = _
    rw [hS]
    simp only [ByteArray.copySlice_eq_append, ByteArray.size_append, ByteArray.size_extract,
      ByteArray.size_data, hc1s]
    omega
  have hSv : ∀ x, x < (j + hi.n) * 8 →
      S.bytes[x]! = if j * 8 ≤ x then hi.bytes[x - j * 8]! else c1[x]! := by
    intro x hx
    rw [hS, ByteArray.getElem!_copySlice _ _ _ _ _ (by omega) (by omega)]
    by_cases h : j * 8 ≤ x
    · rw [ite_eq_left ⟨h, by omega⟩, ite_eq_left h, Nat.zero_add]
    · rw [ite_eq_right (by omega), ite_eq_right h]
  have hd : ∀ p, S.digit p = if p < j then lo.digit p else hi.digit (p - j) := by
    intro p
    by_cases hp : p < j + hi.n
    · rw [BigNat.digit, ite_eq_left (by rw [hn]; exact hp)]
      by_cases hpj : p < j
      · rw [ite_eq_left hpj]
        by_cases hpl : p < lo.n
        · rw [BigNat.digit, ite_eq_left hpl]
          congr 1
          apply readU64_congr
          intro m hm
          rw [hSv _ (by omega), ite_eq_right (by omega), hc1v _ (by omega), ite_eq_left (by omega)]
        · rw [BigNat.digit_of_n_le _ _ (by omega), readU64_zero]
          · rfl
          intro m hm
          rw [hSv _ (by omega), ite_eq_right (by omega), hc1v _ (by omega), ite_eq_right (by omega)]
      · rw [ite_eq_right hpj, BigNat.digit, ite_eq_left (by omega)]
        congr 1
        apply readU64_congr
        intro m hm
        rw [hSv _ (by omega), ite_eq_left (by omega)]
        congr 1
        omega
    · rw [BigNat.digit_of_n_le _ _ (by omega), ite_eq_right (by omega), BigNat.digit_of_n_le _ _ (by omega)]
  have h1 : S.valUpTo j = lo.valUpTo j := BigNat.valUpTo_congr fun p hp => by rw [hd, ite_eq_left hp]
  have h2 : ∀ i, i ≤ hi.n → S.valFrom j i = hi.valUpTo i := by
    intro i hi
    induction i with
    | zero => rfl
    | succ i ih =>
      rw [BigNat.valFrom, ih (by omega), BigNat.valUpTo, hd, ite_eq_right (by omega),
        show j + i - j = i by omega]
  rw [BigNat.val, hn, BigNat.valUpTo_add, h1, h2 _ (Nat.le_refl _), lo.valUpTo_eq_mod,
    Nat.mul_comm (2 ^ (64 * j))]
  rfl

public theorem concatDigits_ok (lo hi : BigNat) (j : Nat) (h : (j + hi.n) * 8 ≤ maxBytes) :
    (concatDigits lo j hi).ok := by
  unfold concatDigits
  rw [dite_eq_left h]
  trivial

public theorem val_concatDigits (lo hi : BigNat) (j : Nat) (hok : (concatDigits lo j hi).ok) :
    (concatDigits lo j hi).get.val = lo.val % 2 ^ (64 * j) + hi.val * 2 ^ (64 * j) ∧
      (concatDigits lo j hi).get.IsNorm := by
  revert hok
  unfold concatDigits
  split
  · intro _
    exact ⟨by rw [Res.pure_get, BigNat.val_normalize]; exact BigNat.val_of_concat lo hi _ j rfl,
      BigNat.isNorm_normalize _⟩
  · exact False.elim

public theorem concatDigits_spec (lo hi : BigNat) (j : Nat) (F : Prop)
    (hF : F → (j + hi.n) * 8 ≤ maxBytes) :
    (concatDigits lo j hi).ok ∨ F → (concatDigits lo j hi).ok ∧
      ((concatDigits lo j hi).get.val = lo.val % 2 ^ (64 * j) + hi.val * 2 ^ (64 * j) ∧
        (concatDigits lo j hi).get.IsNorm) :=
  Res.spec_of (P := fun x => x.val = lo.val % 2 ^ (64 * j) + hi.val * 2 ^ (64 * j) ∧ x.IsNorm)
    (fun h => concatDigits_ok lo hi j (hF h)) (val_concatDigits lo hi j)

/-! ## Pieces of `divDC` -/

public theorem dcOnes_spec (s : Nat) (hs : 64 * s < USize.size) (F : Prop)
    (hF : F → (s + 2) * 8 ≤ maxBytes) :
    (dcOnes s).ok ∨ F → (dcOnes s).ok ∧ ((dcOnes s).get.val = 2 ^ (64 * s) - 1 ∧ (dcOnes s).get.IsNorm) := by
  obtain ⟨v1, n1⟩ := val_one
  have s1 : (ofUInt64 1).n ≤ 1 := (ofUInt64 1).n_le_of_val_lt n1 1 (by rw [v1]; decide)
  have e : (64 * s).toUSize.toNat = 64 * s := USize.toNat_ofNat_of_lt' hs
  unfold dcOnes
  refine Res.bind_spec (P := fun x : BigNat => x.val = 2 ^ (64 * s) ∧ x.IsNorm)
    (Q := fun x : BigNat => x.val = 2 ^ (64 * s) - 1 ∧ x.IsNorm) ?_ ?_
  · refine Res.spec_of (P := fun x : BigNat => x.val = 2 ^ (64 * s) ∧ x.IsNorm)
      (fun h => shiftLeft_ok _ _ (by have := hF h; rw [e]; omega)) fun hok => ?_
    obtain ⟨hv, hn⟩ := val_shiftLeft _ _ hok
    exact ⟨by rw [hv, v1, e, Nat.one_mul], hn⟩
  · intro x ⟨xv, xn⟩ _
    obtain ⟨sv, sn⟩ := val_sub x (ofUInt64 1) xn n1
    exact ⟨trivial, by rw [Res.pure_get, sv, xv, v1], sn⟩

public theorem dcEstTop_spec (wh vh : BigNat) (s : Nat) (hwh : wh.IsNorm) (hvh : vh.IsNorm)
    (hs : 64 * s < USize.size) (hvpos : 0 < vh.val) (hvhs : vh.n ≤ s)
    (hle : vh.val * 2 ^ (64 * s) ≤ wh.val) (hlt : wh.val < (vh.val + 1) * 2 ^ (64 * s))
    (F : Prop) (hF : F → (2 * s + 2) * 8 ≤ maxBytes) :
    (dcEstTop wh vh s).ok ∨ F → (dcEstTop wh vh s).ok ∧
      ((dcEstTop wh vh s).get.1.val = 2 ^ (64 * s) - 1 ∧
        (dcEstTop wh vh s).get.2.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧
        (dcEstTop wh vh s).get.1.IsNorm ∧ (dcEstTop wh vh s).get.2.IsNorm) := by
  have es : s.toUSize.toNat = s := USize.toNat_ofNat_of_lt' (by omega)
  unfold dcEstTop
  refine Res.bind_spec (P := fun x : BigNat => x.val = 2 ^ (64 * s) - 1 ∧ x.IsNorm)
    (Q := fun e : BigNat × BigNat => e.1.val = 2 ^ (64 * s) - 1 ∧
      e.2.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧ e.1.IsNorm ∧ e.2.IsNorm)
    (dcOnes_spec s hs F (fun h => by have := hF h; omega)) ?_
  intro a ⟨av, an⟩
  refine Res.bind_spec (P := fun x : BigNat => x.val = vh.val * 2 ^ (64 * s) ∧ x.IsNorm)
    (Q := fun e : BigNat × BigNat => e.1.val = 2 ^ (64 * s) - 1 ∧
      e.2.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧ e.1.IsNorm ∧ e.2.IsNorm) ?_ ?_
  · refine Res.spec_of (P := fun x : BigNat => x.val = vh.val * 2 ^ (64 * s) ∧ x.IsNorm)
      (fun h => shiftDigits_ok _ _ (by have := hF h; rw [es]; omega)) fun hok => ?_
    obtain ⟨hv, hn⟩ := val_shiftDigits _ _ hok
    rw [es] at hv hn
    refine ⟨hv, BigNat.isNorm_of_pow_le _ fun hpos => ?_⟩
    have hvn : 0 < vh.n := BigNat.n_pos_of_val_pos vh hvpos
    have := vh.pow_le_val hvh hvn
    rw [hv]
    refine Nat.le_trans ?_ (Nat.mul_le_mul_right _ this)
    rw [← pow64_split (vh.n - 1 + s) (vh.n - 1) s rfl]
    exact Nat.pow_le_pow_right (by decide) (by omega)
  intro b ⟨bv, bn⟩
  refine Res.bind_spec (P := fun x : BigNat => x.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧ x.IsNorm)
    (Q := fun e : BigNat × BigNat => e.1.val = 2 ^ (64 * s) - 1 ∧
      e.2.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧ e.1.IsNorm ∧ e.2.IsNorm) ?_ ?_
  · obtain ⟨sv, sn⟩ := val_sub wh b hwh bn
    refine Res.spec_of (P := fun x : BigNat => x.val = wh.val - vh.val * 2 ^ (64 * s) + vh.val ∧ x.IsNorm)
      (fun h => add_ok _ _ ?_) fun hok => ?_
    · have := hF h
      have h1 : (sub wh b).n ≤ s := (sub wh b).n_le_of_val_lt sn s (by
        rw [sv, bv]; rw [Nat.add_mul, Nat.one_mul] at hlt; omega)
      omega
    · obtain ⟨cv, cn⟩ := val_add _ _ hok
      exact ⟨by rw [cv, sv, bv], cn⟩
  intro c ⟨cv, cn⟩ _
  exact ⟨trivial, av, cv, an, cn⟩

public theorem dcFix_spec (v p : BigNat) (_hv : v.IsNorm) (hp : p.IsNorm) (hvpos : 0 < v.val)
    (W N : Nat) (F : Prop) (hF : F → p.val < 2 ^ (64 * N) ∧ v.n ≤ N ∧ (N + 1) * 8 ≤ maxBytes) :
    ∀ fuel q t, q.IsNorm → t.IsNorm → t.val + q.val * v.val = W + p.val → W / v.val ≤ q.val →
      (dcFix v p q t fuel).ok ∨ F →
      (dcFix v p q t fuel).ok ∧ ∀ x, (dcFix v p q t fuel).get = some x →
        x.1.val = W / v.val ∧ x.2.val = W % v.val + p.val ∧ x.1.IsNorm ∧ x.2.IsNorm := by
  obtain ⟨v1, n1⟩ := val_one
  have hdone : ∀ q t : BigNat, q.IsNorm → t.IsNorm → t.val + q.val * v.val = W + p.val →
      W / v.val ≤ q.val → p.val ≤ t.val →
      q.val = W / v.val ∧ t.val = W % v.val + p.val ∧ q.IsNorm ∧ t.IsNorm := by
    intro q t hq ht hinv hle htp
    have hq' : q.val ≤ W / v.val := (Nat.le_div_iff_mul_le hvpos).mpr (by omega)
    have hqe : q.val = W / v.val := by omega
    refine ⟨hqe, ?_, hq, ht⟩
    have := Nat.div_add_mod W v.val
    rw [hqe, Nat.mul_comm] at hinv
    omega
  intro fuel
  induction fuel with
  | zero =>
    intro q t hq ht hinv hle _
    simp only [dcFix]
    refine ⟨trivial, ?_⟩
    split
    · intro x hx; simp at hx
    · next hc =>
      intro x hx
      simp only [Res.pure_get, Option.some.injEq] at hx
      subst hx
      exact hdone q t hq ht hinv hle (Nat.not_lt.mp fun h => hc ((cmp_eq_lt_iff _ _ ht hp).mpr h))
  | succ fuel ih =>
    intro q t hq ht hinv hle hok
    simp only [dcFix] at hok ⊢
    split
    · next hc =>
      rw [ite_eq_left hc] at hok
      have htp := (cmp_eq_lt_iff _ _ ht hp).mp hc
      have hW : W < q.val * v.val := by omega
      have hq1 : 1 ≤ q.val := by
        rcases Nat.eq_zero_or_pos q.val with h | h
        · rw [h, Nat.zero_mul] at hW; omega
        · exact h
      refine Res.bind_spec (P := fun x : BigNat => x.val = t.val + v.val ∧ x.IsNorm)
        (Q := fun f => ∀ x, f = some x →
          x.1.val = W / v.val ∧ x.2.val = W % v.val + p.val ∧ x.1.IsNorm ∧ x.2.IsNorm) ?_ ?_ hok
      · refine Res.spec_of (P := fun x : BigNat => x.val = t.val + v.val ∧ x.IsNorm)
          (fun h => ?_) (val_add t v)
        obtain ⟨h1, h2, h3⟩ := hF h
        have := t.n_le_of_val_lt ht N (by omega)
        exact add_ok t v (by omega)
      · intro x ⟨xv, xn⟩ hok'
        obtain ⟨sv, sn⟩ := val_sub q (ofUInt64 1) hq n1
        rw [v1] at sv
        have e1 : (q.val - 1) * v.val = q.val * v.val - v.val := Nat.sub_one_mul _ _
        have e2 : v.val ≤ q.val * v.val := Nat.le_mul_of_pos_left _ hq1
        refine ih _ x sn xn ?_ ?_ hok'
        · rw [xv, sv, e1]; omega
        · rw [sv]
          have := (Nat.div_lt_iff_lt_mul hvpos).mpr hW
          omega
    · next hc =>
      refine ⟨trivial, ?_⟩
      intro x hx
      simp only [Res.pure_get, Option.some.injEq] at hx
      subst hx
      exact hdone q t hq ht hinv hle (Nat.not_lt.mp fun h => hc ((cmp_eq_lt_iff _ _ ht hp).mpr h))

theorem dc_inv (W X v e1 e2 : Nat) (he : e1 * (v / X) + e2 = W / X) :
    W % X + e2 * X + e1 * v = W + e1 * (v % X) := by
  have h1 := Nat.div_add_mod W X
  have h2 := Nat.div_add_mod v X
  rw [← he] at h1
  generalize v / X = a at *
  generalize v % X = b at *
  subst h2
  grind

theorem dc_assemble (u v Z : Nat) (hv : 0 < v) :
    u / v = (u % Z + u / Z % v * Z) / v + u / Z / v * Z ∧ u % v = (u % Z + u / Z % v * Z) % v := by
  apply div_mod_of_eq hv _ (Nat.mod_lt _ hv)
  have e1 := Nat.div_add_mod u Z
  have e2 := Nat.div_add_mod (u / Z) v
  have e3 := Nat.div_add_mod (u % Z + u / Z % v * Z) v
  generalize (u % Z + u / Z % v * Z) / v = c at *
  generalize (u % Z + u / Z % v * Z) % v = d at *
  generalize u / Z / v = a at *
  generalize u / Z % v = b at *
  generalize u / Z = W at *
  generalize u % Z = m at *
  subst e1 e2
  grind

/-- The quotient and remainder of `⌊u / 2^(64 j)⌋` by `v` from an estimate `e`. -/
public theorem dcCorrect_spec (u v : BigNat) (n s j : Nat) (e : BigNat × BigNat)
    (hu : u.IsNorm) (hv : v.IsNorm) (hs1 : 1 ≤ s) (hsn : s ≤ n)
    (hvlo : 2 ^ (64 * (n - 1)) ≤ v.val) (hvhi : v.val < 2 ^ (64 * n))
    (hsz : 64 * (n + j + s) < USize.size)
    (he : e.1.val * (v.val / 2 ^ (64 * (n - s))) + e.2.val =
      u.val / 2 ^ (64 * j) / 2 ^ (64 * (n - s)))
    (hle : u.val / 2 ^ (64 * j) / v.val ≤ e.1.val) (he1 : e.1.val < 2 ^ (64 * s))
    (he2 : e.2.val < 2 * 2 ^ (64 * s)) (hn1 : e.1.IsNorm) (hn2 : e.2.IsNorm)
    (hW : u.val / 2 ^ (64 * j) < v.val * 2 ^ (64 * s))
    (F : Prop) (hF : F → (n + j + s + 2) * 8 ≤ maxBytes) :
    (dcCorrect u v n s j e).ok ∨ F →
      (dcCorrect u v n s j e).ok ∧ DivSpec (u.val / 2 ^ (64 * j)) v.val (dcCorrect u v n s j e).get := by
  have _hu := hu
  have hvpos : 0 < v.val := Nat.lt_of_lt_of_le (Nat.two_pow_pos _) hvlo
  have hvn : v.n ≤ n := v.n_le_of_val_lt hv n hvhi
  have hX := Nat.two_pow_pos (64 * (n - s))
  have hnXY := pow64_split n s (n - s) (by omega)
  obtain ⟨vlov, vlon⟩ := val_digitsBetween v 0 (n - s) (by omega) (by omega)
  simp only [Nat.mul_zero, Nat.pow_zero, Nat.div_one, Nat.sub_zero] at vlov
  obtain ⟨wlov, wlon⟩ := val_digitsBetween u j (j + n - s) (by omega) (by omega)
  rw [show j + n - s - j = n - s by omega] at wlov
  obtain ⟨Wv, Wn⟩ := val_digitsBetween_top u j (by omega)
  have he1n : e.1.n ≤ s := e.1.n_le_of_val_lt hn1 s he1
  have he2n : e.2.n ≤ s + 1 := e.2.n_le_of_val_lt hn2 (s + 1) (by
    rw [pow64_split (s + 1) s 1 rfl, Nat.mul_comm (2 ^ (64 * s))]
    exact Nat.lt_of_lt_of_le he2 (Nat.mul_le_mul_right _ (by decide)))
  unfold dcCorrect
  generalize digitsBetween v 0 (n - s) = vlo at *
  generalize digitsBetween u j (j + n - s) = wlo at *
  generalize digitsBetween u j u.n = Wb at *
  generalize u.val / 2 ^ (64 * j) = W at *
  have hvlon : vlo.n ≤ n - s := vlo.n_le_of_val_lt vlon (n - s) (by rw [vlov]; exact Nat.mod_lt _ hX)
  refine Res.bind_spec (P := fun p : BigNat => p.val = e.1.val * vlo.val ∧ p.IsNorm)
    (Q := DivSpec W v.val) ?_ ?_
  · exact Res.spec_of (P := fun p : BigNat => p.val = e.1.val * vlo.val ∧ p.IsNorm)
      (fun h => mul_ok _ _ hn1 vlon (by have := hF h; omega)) (val_mul _ _ hn1 vlon)
  intro p ⟨pv, pn⟩
  refine Res.bind_spec (P := fun t : BigNat => t.val = W % 2 ^ (64 * (n - s)) + e.2.val * 2 ^ (64 * (n - s)) ∧
      t.IsNorm) (Q := DivSpec W v.val) ?_ ?_
  · refine Res.spec_of (P := fun t : BigNat => t.val = W % 2 ^ (64 * (n - s)) +
        e.2.val * 2 ^ (64 * (n - s)) ∧ t.IsNorm)
      (fun h => concatDigits_ok _ _ _ (by have := hF h; omega)) fun hok => ?_
    obtain ⟨tv, tn⟩ := val_concatDigits _ _ _ hok
    exact ⟨by rw [tv, wlov, Nat.mod_mod], tn⟩
  intro t ⟨tv, tn⟩
  have hinv : t.val + e.1.val * v.val = W + p.val := by
    rw [tv, pv, vlov]; exact dc_inv W _ v.val e.1.val e.2.val he
  have hp : p.val < 2 ^ (64 * n) := by
    rw [pv, vlov, hnXY]; exact Nat.mul_lt_mul'' he1 (Nat.mod_lt _ hX)
  refine Res.bind_spec (P := fun f => ∀ x, f = some x →
      x.1.val = W / v.val ∧ x.2.val = W % v.val + p.val ∧ x.1.IsNorm ∧ x.2.IsNorm)
    (Q := DivSpec W v.val)
    (dcFix_spec v p hv pn hvpos W n F (fun h => ⟨hp, hvn, by have := hF h; omega⟩) 4 e.1 t hn1 tn
      hinv hle) ?_
  intro f hf hok
  cases f with
  | none =>
    refine Res.spec_of (P := DivSpec W v.val) (fun h => divModBasecase_ok _ _ ?_) (fun hok => ?_) hok
    · have := Wb.n_le_of_val_lt Wn (n + s) (by
        rw [Wv, pow64_split (n + s) n s rfl]
        exact Nat.lt_of_lt_of_le hW (Nat.mul_le_mul_right _ (Nat.le_of_lt hvhi)))
      have := hF h
      omega
    · have := divModBasecase_spec Wb v Wn hv hok
      rw [Wv] at this
      exact this
  | some x =>
    obtain ⟨q, t'⟩ := x
    obtain ⟨qv, tv', qn, tn'⟩ := hf (q, t') rfl
    obtain ⟨sv, sn⟩ := val_sub t' p tn' pn
    refine ⟨trivial, ?_⟩
    simp only [Res.pure_get, DivSpec]
    exact ⟨qv, by rw [sv, tv']; omega, qn, sn⟩

/-- `divDC` divides correctly, and stays within memory if `n + k + 2` digits fit. -/
public theorem divDC_spec : ∀ (n k : Nat) (u v : BigNat), u.IsNorm → v.IsNorm →
    2 ^ (64 * (n - 1)) ≤ v.val → v.val < 2 ^ (64 * n) → u.val < v.val * 2 ^ (64 * k) →
    64 * (n + k) < USize.size → ((divDC u v n k).ok ∨ (n + k + 2) * 8 ≤ maxBytes) →
    (divDC u v n k).ok ∧ DivSpec u.val v.val (divDC u v n k).get := by
  intro n
  induction n using Nat.strongRecOn with
  | _ n ihn =>
  intro k
  induction k using Nat.strongRecOn with
  | _ k ihk =>
  intro u v hu hv hvlo hvhi huv hsz hok
  have hvpos : 0 < v.val := Nat.lt_of_lt_of_le (Nat.two_pow_pos _) hvlo
  have hun : u.n ≤ n + k := u.n_le_of_val_lt hu (n + k) (by
    rw [pow64_split (n + k) n k rfl]
    exact Nat.lt_of_lt_of_le huv (Nat.mul_le_mul_right _ (Nat.le_of_lt hvhi)))
  by_cases hb : n < dcBaseDigits ∨ k < dcQuotDigits
  · rw [divDC, dite_eq_left hb] at hok ⊢
    exact Res.spec_of (P := DivSpec u.val v.val) (fun _ => divModBasecase_ok u v (by omega))
      (divModBasecase_spec u v hu hv) hok
  rw [divDC, dite_eq_right hb] at hok ⊢
  have hn : 128 ≤ n := by simp only [dcBaseDigits, dcQuotDigits] at hb; omega
  have hk : 64 ≤ k := by simp only [dcBaseDigits, dcQuotDigits] at hb; omega
  dsimp only at hok ⊢
  obtain ⟨hs1, hs2, hs3⟩ : 1 ≤ (if k % (n / 2) = 0 then n / 2 else k % (n / 2)) ∧
      (if k % (n / 2) = 0 then n / 2 else k % (n / 2)) ≤ n / 2 ∧
      (if k % (n / 2) = 0 then n / 2 else k % (n / 2)) ≤ k := by
    have hm : 0 < n / 2 := by omega
    have := Nat.mod_lt k hm
    have := Nat.mod_le k (n / 2)
    split
    · next h =>
      have := Nat.le_of_dvd (by omega) (Nat.dvd_of_mod_eq_zero h)
      omega
    · next h => have := Nat.pos_of_ne_zero h; omega
  generalize (if k % (n / 2) = 0 then n / 2 else k % (n / 2)) = s at hs1 hs2 hs3 hok ⊢
  obtain ⟨j, rfl⟩ : ∃ j, k = j + s := ⟨k - s, by omega⟩
  simp only [show j + s - s = j by omega] at hok ⊢
  have hX := Nat.two_pow_pos (64 * (n - s))
  have hY := Nat.two_pow_pos (64 * s)
  have hZ := Nat.two_pow_pos (64 * j)
  have hnXY : 2 ^ (64 * n) = 2 ^ (64 * s) * 2 ^ (64 * (n - s)) := pow64_split n s (n - s) (by omega)
  have hvhY : v.val / 2 ^ (64 * (n - s)) < 2 ^ (64 * s) :=
    (Nat.div_lt_iff_lt_mul hX).mpr (hnXY ▸ hvhi)
  have hvhlo : 2 ^ (64 * (s - 1)) ≤ v.val / 2 ^ (64 * (n - s)) :=
    (Nat.le_div_iff_mul_le hX).mpr (by rw [← pow64_split (n - 1) (s - 1) (n - s) (by omega)]; exact hvlo)
  have hW : u.val / 2 ^ (64 * j) < v.val * 2 ^ (64 * s) := (Nat.div_lt_iff_lt_mul hZ).mpr (by
    rw [Nat.mul_assoc, ← pow64_split (j + s) s j (by omega)]; exact huv)
  obtain ⟨vwh, nwh⟩ := val_digitsBetween_top u (j + n - s) (by omega)
  obtain ⟨vvh, nvh⟩ := val_digitsBetween v (n - s) n (by omega) (by omega)
  rw [show n - (n - s) = s by omega, Nat.mod_eq_of_lt hvhY] at vvh
  rw [show 64 * (j + n - s) = 64 * j + 64 * (n - s) by omega, Nat.pow_add,
    ← Nat.div_div_eq_div_mul] at vwh
  generalize digitsBetween u (j + n - s) u.n = wh at *
  generalize digitsBetween v (n - s) n = vh at *
  have hvhpos : 0 < vh.val := by rw [vvh]; exact Nat.lt_of_lt_of_le (Nat.two_pow_pos _) hvhlo
  refine Res.bind_spec (P := fun e : BigNat × BigNat =>
      e.1.val * vh.val + e.2.val = u.val / 2 ^ (64 * j) / 2 ^ (64 * (n - s)) ∧
      u.val / 2 ^ (64 * j) / v.val ≤ e.1.val ∧ e.1.val < 2 ^ (64 * s) ∧
      e.2.val < 2 * 2 ^ (64 * s) ∧ e.1.IsNorm ∧ e.2.IsNorm) (Q := DivSpec u.val v.val) ?_ ?_ hok
  · -- the estimate
    intro hokE
    have hv1 : v.val < (vh.val + 1) * 2 ^ (64 * (n - s)) := by
      have h1 := Nat.div_add_mod v.val (2 ^ (64 * (n - s)))
      have h2 := Nat.mod_lt v.val hX
      rw [← vvh] at h1
      rw [Nat.add_mul, Nat.one_mul, Nat.mul_comm vh.val]
      omega
    have hwhlt : wh.val < (vh.val + 1) * 2 ^ (64 * s) := by
      rw [vwh, Nat.div_lt_iff_lt_mul hX]
      calc u.val / 2 ^ (64 * j) < v.val * 2 ^ (64 * s) := hW
        _ ≤ (vh.val + 1) * 2 ^ (64 * (n - s)) * 2 ^ (64 * s) :=
          Nat.mul_le_mul_right _ (Nat.le_of_lt hv1)
        _ = (vh.val + 1) * 2 ^ (64 * s) * 2 ^ (64 * (n - s)) := by rw [Nat.mul_right_comm]
    have htop : wh.val / 2 ^ (64 * s) ≤ vh.val :=
      Nat.le_of_lt_succ ((Nat.div_lt_iff_lt_mul hY).mpr hwhlt)
    obtain ⟨vtop, ntop⟩ := val_digitsBetween wh s (2 * s) (by omega) (by omega)
    rw [show 2 * s - s = s by omega,
      Nat.mod_eq_of_lt (Nat.lt_of_le_of_lt htop (by rw [vvh]; exact hvhY))] at vtop
    have hvhs : vh.n ≤ s := vh.n_le_of_val_lt nvh s (by rw [vvh]; exact hvhY)
    split
    · next hc =>
      simp only [hc, ↓reduceIte] at hokE
      have hge := (cmp_ne_lt_iff _ _ ntop nvh).mp hc
      rw [vtop] at hge
      have hle : vh.val * 2 ^ (64 * s) ≤ wh.val := (Nat.le_div_iff_mul_le hY).mp hge
      obtain ⟨okE, e1v, e2v, e1n, e2n⟩ := dcEstTop_spec wh vh s nwh nvh (by omega) hvhpos hvhs hle
        hwhlt _ (fun h => by omega) hokE
      refine ⟨okE, ?_, ?_, ?_, ?_, e1n, e2n⟩
      · rw [e1v, e2v, ← vwh]
        have e1 : (2 ^ (64 * s) - 1) * vh.val = 2 ^ (64 * s) * vh.val - vh.val := Nat.sub_one_mul _ _
        have e2 : vh.val ≤ 2 ^ (64 * s) * vh.val := Nat.le_mul_of_pos_left _ hY
        rw [e1, Nat.mul_comm (2 ^ (64 * s))] at *
        omega
      · rw [e1v]
        have := (Nat.div_lt_iff_lt_mul hvpos).mpr (Nat.lt_of_lt_of_eq hW (Nat.mul_comm _ _))
        omega
      · rw [e1v]; omega
      · rw [e2v]
        rw [Nat.add_mul, Nat.one_mul] at hwhlt
        have : vh.val < 2 ^ (64 * s) := by rw [vvh]; exact hvhY
        omega
    · next hc =>
      simp only [hc, Bool.false_eq_true, ↓reduceIte] at hokE
      have hlt : wh.val / 2 ^ (64 * s) < vh.val := by
        rw [← vtop]
        exact Nat.not_le.mp fun h => hc ((cmp_ne_lt_iff _ _ ntop nvh).mpr h)
      have hwh : wh.val < vh.val * 2 ^ (64 * s) := (Nat.div_lt_iff_lt_mul hY).mp hlt
      obtain ⟨okE, qv, rv, qn, rn⟩ := ihn s (by omega) s wh vh nwh nvh (by rw [vvh]; exact hvhlo)
        (by rw [vvh]; exact hvhY) hwh (by omega) (hokE.imp_right fun h => by omega)
      refine ⟨okE, ?_, ?_, ?_, ?_, qn, rn⟩
      · rw [qv, rv, ← vwh, Nat.div_add_mod']
      · rw [qv, vwh, Nat.div_div_eq_div_mul (u.val / 2 ^ (64 * j)) (2 ^ (64 * (n - s))) vh.val]
        apply Nat.div_le_div_left _ (Nat.mul_pos hX hvhpos)
        rw [vvh]; exact Nat.mul_div_le _ _
      · rw [qv]; exact (Nat.div_lt_iff_lt_mul hvhpos).mpr (Nat.lt_of_lt_of_eq hwh (Nat.mul_comm _ _))
      · rw [rv]
        have := Nat.mod_lt wh.val hvhpos
        have : vh.val < 2 ^ (64 * s) := by rw [vvh]; exact hvhY
        omega
  intro e ⟨he, hle, he1, he2, hn1, hn2⟩
  refine Res.bind_spec (P := DivSpec (u.val / 2 ^ (64 * j)) v.val) (Q := DivSpec u.val v.val)
    (dcCorrect_spec u v n s j e hu hv hs1 (by omega) hvlo hvhi (by omega) (by rw [← vvh]; exact he)
      hle he1 he2 hn1 hn2 hW _ (fun h => by omega)) ?_
  intro d hd
  obtain ⟨dq, dr, dqn, drn⟩ := hd
  have hdrn : d.2.n ≤ n :=
    d.2.n_le_of_val_lt drn n (by rw [dr]; exact Nat.lt_trans (Nat.mod_lt _ hvpos) hvhi)
  refine Res.bind_spec (P := fun U : BigNat =>
      U.val = u.val % 2 ^ (64 * j) + u.val / 2 ^ (64 * j) % v.val * 2 ^ (64 * j) ∧ U.IsNorm)
    (Q := DivSpec u.val v.val) ?_ ?_
  · refine Res.spec_of (P := fun U : BigNat =>
        U.val = u.val % 2 ^ (64 * j) + u.val / 2 ^ (64 * j) % v.val * 2 ^ (64 * j) ∧ U.IsNorm)
      (fun h => concatDigits_ok _ _ _ (by omega)) fun hok => ?_
    obtain ⟨Uv, Un⟩ := val_concatDigits _ _ _ hok
    exact ⟨by rw [Uv, dr], Un⟩
  intro U ⟨Uv, Un⟩
  have hUlt : U.val < v.val * 2 ^ (64 * j) := by
    rw [Uv]
    have h1 := Nat.mod_lt u.val hZ
    have h2 : u.val / 2 ^ (64 * j) % v.val + 1 ≤ v.val := Nat.mod_lt _ hvpos
    have h3 := Nat.mul_le_mul_right (2 ^ (64 * j)) h2
    rw [Nat.add_mul, Nat.one_mul] at h3
    omega
  refine Res.bind_spec (P := DivSpec U.val v.val) (Q := DivSpec u.val v.val)
    (fun h => ihk j (by omega) U v Un hv hvlo hvhi hUlt (by omega) (h.imp_right fun h => by omega)) ?_
  intro r hr
  obtain ⟨rq, rr, rqn, rrn⟩ := hr
  have hrq : r.1.val < 2 ^ (64 * j) := by
    rw [rq]; exact (Nat.div_lt_iff_lt_mul hvpos).mpr (Nat.lt_of_lt_of_eq hUlt (Nat.mul_comm _ _))
  have hdqn : d.1.n ≤ s := d.1.n_le_of_val_lt dqn s (by
    rw [dq]; exact (Nat.div_lt_iff_lt_mul hvpos).mpr (Nat.lt_of_lt_of_eq hW (Nat.mul_comm _ _)))
  refine Res.bind_spec (P := fun q : BigNat => q.val = r.1.val + d.1.val * 2 ^ (64 * j) ∧ q.IsNorm)
    (Q := DivSpec u.val v.val) ?_ ?_
  · refine Res.spec_of (P := fun q : BigNat => q.val = r.1.val + d.1.val * 2 ^ (64 * j) ∧ q.IsNorm)
      (fun h => concatDigits_ok _ _ _ (by omega)) fun hok => ?_
    obtain ⟨qv, qn⟩ := val_concatDigits _ _ _ hok
    exact ⟨by rw [qv, Nat.mod_eq_of_lt hrq], qn⟩
  intro q ⟨qv, qn⟩ _
  refine ⟨trivial, ?_⟩
  simp only [Res.pure_get, DivSpec]
  obtain ⟨h1, h2⟩ := dc_assemble u.val v.val (2 ^ (64 * j)) hvpos
  refine ⟨?_, ?_, qn, rrn⟩
  · rw [qv, rq, dq, Uv, h1]
  · rw [rr, Uv, h2]

public theorem maxBytes_mul_lt : maxBytes * 8 + 128 < USize.size := by
  have : USize.size = 2 ^ System.Platform.numBits := rfl
  rcases System.Platform.numBits_eq with h | h <;> simp [maxBytes, this, h]

public theorem divModDC_spec (a b : BigNat) (hb0 : 0 < b.n) (_ha : a.IsNorm) (hb : b.IsNorm)
    (F : Prop) (hF : F → b.n ≤ a.n ∧ (a.n + 4) * 8 ≤ maxBytes) :
    (divModDC a b hb0).ok ∨ F → (divModDC a b hb0).ok ∧ DivSpec a.val b.val (divModDC a b hb0).get := by
  have hbpos : 0 < b.val := Nat.lt_of_lt_of_le (Nat.two_pow_pos _) (b.pow_le_val hb hb0)
  have hlast : (b.usize - 1).toNat < b.n := by
    rw [toNat_pred (by rw [b.usize_toNat]; omega), b.usize_toNat]; omega
  have hsh : (63 - (b.get (b.usize - 1) hlast).log2).toUSize.toNat < 64 := by
    have h63 : (63 - (b.get (b.usize - 1) hlast).log2).toNat < 64 := by rw [toNat_shift31]; omega
    rw [UInt64.toNat_toUSize, Nat.mod_eq_of_lt]
    · exact h63
    · have : 64 ≤ 2 ^ System.Platform.numBits := by
        rcases System.Platform.numBits_eq with e | e <;> rw [e] <;> decide
      omega
  unfold divModDC
  dsimp only
  generalize (63 - (b.get (b.usize - 1) hlast).log2).toUSize = sh at *
  have hsh64 : sh.toNat / 64 = 0 := by omega
  have hmb := maxBytes_mul_lt
  have han := a.n_le
  have hbn := b.n_le
  refine Res.bind_spec (P := fun v : BigNat => v.val = b.val * 2 ^ sh.toNat ∧ v.IsNorm)
    (Q := DivSpec a.val b.val) ?_ ?_
  · exact Res.spec_of (P := fun v : BigNat => v.val = b.val * 2 ^ sh.toNat ∧ v.IsNorm)
      (fun h => shiftLeft_ok b sh (by have := hF h; omega)) (val_shiftLeft b sh)
  intro v ⟨vv, vn⟩
  refine Res.bind_spec (P := fun u : BigNat => u.val = a.val * 2 ^ sh.toNat ∧ u.IsNorm)
    (Q := DivSpec a.val b.val) ?_ ?_
  · exact Res.spec_of (P := fun u : BigNat => u.val = a.val * 2 ^ sh.toNat ∧ u.IsNorm)
      (fun h => shiftLeft_ok a sh (by have := hF h; omega)) (val_shiftLeft a sh)
  intro u ⟨uv, un⟩ hok
  have hP := Nat.two_pow_pos sh.toNat
  have hPle : 2 ^ sh.toNat < 2 ^ 64 := Nat.pow_lt_pow_right (by decide) hsh
  have hvn : v.n ≤ b.n + 1 := v.n_le_of_val_lt vn (b.n + 1) (by
    rw [vv, pow64_split (b.n + 1) b.n 1 rfl, Nat.mul_one]
    exact Nat.mul_lt_mul'' b.val_lt hPle)
  have hun : u.n ≤ a.n + 1 := u.n_le_of_val_lt un (a.n + 1) (by
    rw [uv, pow64_split (a.n + 1) a.n 1 rfl, Nat.mul_one]
    exact Nat.mul_lt_mul'' a.val_lt hPle)
  have hvpos : 0 < v.val := by rw [vv]; exact Nat.mul_pos hbpos hP
  have hvn0 : 0 < v.n := BigNat.n_pos_of_val_pos v hvpos
  have hvlo := v.pow_le_val vn hvn0
  obtain ⟨vt, nt⟩ := val_digitsBetween_top u (u.n - v.n) (by have := u.n_le; omega)
  have hkspec : u.val < v.val * 2 ^ (64 * (if cmp (digitsBetween u (u.n - v.n) u.n) v == .lt
      then u.n - v.n else u.n - v.n + 1)) ∧
      (if cmp (digitsBetween u (u.n - v.n) u.n) v == .lt then u.n - v.n else u.n - v.n + 1) ≤
        u.n - v.n + 1 := by
    split
    · next hc =>
      have := (cmp_eq_lt_iff _ _ nt vn).mp hc
      rw [vt] at this
      exact ⟨(Nat.div_lt_iff_lt_mul (Nat.two_pow_pos _)).mp this,
        by omega⟩
    · refine ⟨?_, Nat.le_refl _⟩
      calc u.val < 2 ^ (64 * u.n) := u.val_lt
        _ ≤ 2 ^ (64 * (v.n - 1)) * 2 ^ (64 * (u.n - v.n + 1)) := by
          rw [← pow64_split _ _ _ rfl]; exact Nat.pow_le_pow_right (by decide) (by omega)
        _ ≤ v.val * 2 ^ (64 * (u.n - v.n + 1)) := Nat.mul_le_mul_right _ hvlo
  generalize (if cmp (digitsBetween u (u.n - v.n) u.n) v == .lt then u.n - v.n else u.n - v.n + 1)
    = k at hkspec hok ⊢
  have hun' := u.n_le
  have hvn' := v.n_le
  refine Res.bind_spec (P := DivSpec u.val v.val) (Q := DivSpec a.val b.val)
    (fun h => divDC_spec v.n k u v un vn hvlo v.val_lt hkspec.1 (by omega)
      (h.imp_right fun h => by have := hF h; omega)) ?_ hok
  intro r ⟨rq, rr, rqn, rrn⟩ _
  refine ⟨trivial, ?_⟩
  simp only [Res.pure_get, DivSpec]
  obtain ⟨sv, sn⟩ := val_shiftRight r.2 sh
  refine ⟨?_, ?_, BigNat.isNorm_normalize _, sn⟩
  · rw [BigNat.val_normalize, rq, uv, vv, Nat.mul_div_mul_right _ _ hP]
  · rw [sv, rr, uv, vv, Nat.mul_mod_mul_right, Nat.mul_div_cancel _ hP]

/--
`divMod` computes quotient and remainder (with `a / 0 = 0` and `a % 0 = a`) unless it runs out of
memory.
-/
public theorem divMod_spec (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm) (hok : (divMod a b).ok) :
    (divMod a b).get.1.val = a.val / b.val ∧ (divMod a b).get.2.val = a.val % b.val ∧
      (divMod a b).get.1.IsNorm ∧ (divMod a b).get.2.IsNorm := by
  revert hok
  unfold divMod
  split
  · exact fun hok => (divModDC_spec a b _ ha hb False False.elim (Or.inl hok)).2
  · exact divModBasecase_spec a b ha hb

/-- `divMod` does not run out of memory if twice the dividend fits into `maxBytes`. -/
public theorem divMod_ok (a b : BigNat) (ha : a.IsNorm) (hb : b.IsNorm)
    (hfit : (2 * a.n + 8) * 8 ≤ maxBytes) : (divMod a b).ok := by
  unfold divMod
  split
  · next h => exact (divModDC_spec a b _ ha hb True (fun _ => ⟨by omega, by omega⟩) (Or.inr trivial)).1
  · exact divModBasecase_ok a b (by omega)

open Std.WP in
public theorem divMod_triple (x y : BigNat) (E : Unit → Prop) :
    ⦃ x.IsNorm ∧ y.IsNorm ∧ (¬(divMod x y).ok → E ()) ⦄ divMod x y
    ⦃ fun r => r.1.val = x.val / y.val ∧ r.2.val = x.val % y.val ∧ r.1.IsNorm ∧ r.2.IsNorm;
      E ⦄ :=
  ⟨fun ⟨hx, hy, hE⟩ => (Res.wp_apply_eq ..).mpr ⟨divMod_spec x y hx hy, hE⟩⟩

end Lean.Runtime.Big
