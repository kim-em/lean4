module

/-! The error bound of Barrett's estimate of a block of quotient digits, as `muBlock` computes it. -/

namespace Lean.Runtime.Big

theorem barrett_abs (blk v x vh S H D β rt qq : Nat)
    (hH2 : 2 ≤ H) (hHβ : 2 * H + 1 ≤ H * β) (hSH : S * H = D * β)
    (hvlo : S * H ≤ 2 * v) (hvhi : v < S * H) (hvh1 : vh * S ≤ v) (hvh2 : v < (vh + 1) * S)
    (hvhH : H ≤ 2 * vh)
    (hx1 : x * vh ≤ H * H) (hx2 : H * H < (x + 1) * vh) (hblk : blk < v * H)
    (hrt1 : rt * D ≤ blk) (hrt2 : blk < (rt + 1) * D)
    (hq1 : qq * (H * β) ≤ rt * x) (hq2 : rt * x < (qq + 1) * (H * β)) :
    qq * v ≤ blk + 4 * v ∧ blk < qq * v + 4 * v := by
  have hH0 : 0 < H := by lia
  have hHH : 0 < H * H := Nat.mul_pos hH0 hH0
  have hvh0 : 0 < vh := by lia
  -- upper bound
  have u1 : qq * vh * S * (H * H) ≤ blk * (H * H) := by
    calc qq * vh * S * (H * H) = qq * (H * β) * (D * vh) := by
          grind
      _ ≤ rt * x * (D * vh) := Nat.mul_le_mul_right _ hq1
      _ = (rt * D) * (x * vh) := by grind
      _ ≤ blk * (H * H) := Nat.mul_le_mul hrt1 hx1
  have u2 : qq * vh * S ≤ blk := Nat.le_of_mul_le_mul_right u1 hHH
  have u3 : qq < H + 2 := by
    have h1 : qq * vh * S < (vh + 1) * H * S := by
      calc qq * vh * S ≤ blk := u2
        _ < v * H := hblk
        _ ≤ (vh + 1) * S * H := Nat.mul_le_mul_right _ (Nat.le_of_lt hvh2)
        _ = (vh + 1) * H * S := by grind
    have h2 := Nat.lt_of_mul_lt_mul_right h1
    have h3 : (vh + 1) * H ≤ (H + 2) * vh := by grind
    exact Nat.lt_of_mul_lt_mul_right (a := vh) (by lia)
  have u4 : qq * v ≤ qq * vh * S + qq * S := by
    have : qq * v ≤ qq * ((vh + 1) * S) := Nat.mul_le_mul_left _ (Nat.le_of_lt hvh2)
    grind
  have u5 : qq * S ≤ (H + 1) * S := Nat.mul_le_mul_right _ (by lia)
  have u6 : 2 * S ≤ S * H := by
    have := Nat.mul_le_mul_left S hH2
    grind
  refine ⟨by grind, ?_⟩
  -- lower bound
  have l1 : blk * (H * H) < (rt + 1) * D * ((x + 1) * vh) := Nat.mul_lt_mul'' hrt2 hx2
  have hvhlt : vh < H := Nat.lt_of_mul_lt_mul_right (a := S) (by grind)
  have hrt : rt < H * β := by
    refine Nat.lt_of_mul_lt_mul_right (a := D) ?_
    calc rt * D ≤ blk := hrt1
      _ < v * H := hblk
      _ ≤ S * H * H := Nat.mul_le_mul_right _ (Nat.le_of_lt hvhi)
      _ = H * β * D := by rw [hSH]; grind
  have hx : x ≤ 2 * H := by
    have : x * H ≤ 2 * H * H := by
      have := Nat.mul_le_mul_left x hvhH
      grind
    exact Nat.le_of_mul_le_mul_right (by grind) hH0
  have l2 : (rt + 1) * (x + 1) < (qq + 3) * (H * β) := by grind
  have l3 : blk * (H * H) < (qq + 3) * vh * S * (H * H) := by
    calc blk * (H * H) < (rt + 1) * D * ((x + 1) * vh) := l1
      _ = (rt + 1) * (x + 1) * (D * vh) := by grind
      _ ≤ (qq + 3) * (H * β) * (D * vh) :=
          Nat.mul_le_mul_right _ (Nat.le_of_lt l2)
      _ = (qq + 3) * vh * S * (H * H) := by
          grind
  have l4 := Nat.lt_of_mul_lt_mul_right l3
  have l5 : (qq + 3) * vh * S ≤ (qq + 3) * v := by
    rw [Nat.mul_assoc]; exact Nat.mul_le_mul_left _ hvh1
  grind

/--
Barrett's estimate `⌊⌊blk / 2^(64 (n - 1))⌋ x / 2^(64 (h + 1))⌋` of `⌊blk / v⌋`, with
`x = ⌊2^(128 h) / vh⌋` for the top `h` digits `vh` of `v`, is within `4` of it.
-/
public theorem barrett_bound (blk v x n h : Nat) (hh : 1 ≤ h) (hhn : h ≤ n)
    (hvlo : 2 ^ (64 * n - 1) ≤ v) (hvhi : v < 2 ^ (64 * n))
    (hx1 : x * (v / 2 ^ (64 * (n - h))) ≤ 2 ^ (128 * h))
    (hx2 : 2 ^ (128 * h) < (x + 1) * (v / 2 ^ (64 * (n - h))))
    (hblk : blk < v * 2 ^ (64 * h)) :
    (blk / 2 ^ (64 * (n - 1)) * x / 2 ^ (64 * (h + 1))) * v ≤ blk + 4 * v ∧
      blk < (blk / 2 ^ (64 * (n - 1)) * x / 2 ^ (64 * (h + 1))) * v + 4 * v := by
  have eN : 2 ^ (64 * n) = 2 ^ (64 * (n - h)) * 2 ^ (64 * h) := by
    rw [← Nat.pow_add]; congr 1; lia
  have eN1 : 2 ^ (64 * n) = 2 ^ (64 * (n - 1)) * 2 ^ 64 := by
    rw [← Nat.pow_add]; congr 1; lia
  have eN2 : 2 ^ (64 * n) = 2 * 2 ^ (64 * n - 1) := by
    rw [← Nat.pow_succ']; congr 1; lia
  have eH : 2 ^ (64 * h) = 2 * 2 ^ (64 * h - 1) := by
    rw [← Nat.pow_succ']; congr 1; lia
  have e2h : 2 ^ (128 * h) = 2 ^ (64 * h) * 2 ^ (64 * h) := by
    rw [← Nat.pow_add]; congr 1; lia
  have eh1 : 2 ^ (64 * (h + 1)) = 2 ^ (64 * h) * 2 ^ 64 := by
    rw [← Nat.pow_add]; congr 1
  have hS := Nat.two_pow_pos (64 * (n - h))
  have hD := Nat.two_pow_pos (64 * (n - 1))
  have hH' := Nat.two_pow_pos (64 * h - 1)
  have hHβ := Nat.two_pow_pos (64 * h + 64)
  rw [e2h] at hx1 hx2
  rw [eh1]
  generalize hS' : 2 ^ (64 * (n - h)) = S at *
  generalize hD' : 2 ^ (64 * (n - 1)) = D at *
  generalize hH'' : 2 ^ (64 * h - 1) = H' at *
  generalize 2 ^ (64 * h) = H at *
  subst eH
  have hb : (2 : Nat) ^ 64 = 18446744073709551616 := by decide
  rw [hb] at eN1 ⊢
  have hvh1 : v / S * S ≤ v := Nat.div_mul_le_self v S
  have hvh2 : v < (v / S + 1) * S := by
    have := Nat.div_add_mod v S
    have := Nat.mod_lt v hS
    grind
  have hvhH : 2 * H' ≤ 2 * (v / S) := by
    have : H' ≤ v / S := (Nat.le_div_iff_mul_le hS).mpr (by grind)
    lia
  have hrt1 : blk / D * D ≤ blk := Nat.div_mul_le_self blk D
  have hrt2 : blk < (blk / D + 1) * D := by
    have := Nat.div_add_mod blk D
    have := Nat.mod_lt blk hD
    grind
  have hP : 0 < 2 * H' * 18446744073709551616 := by lia
  have hq1 : blk / D * x / (2 * H' * 18446744073709551616) * (2 * H' * 18446744073709551616) ≤
      blk / D * x := Nat.div_mul_le_self _ _
  have hq2 : blk / D * x < (blk / D * x / (2 * H' * 18446744073709551616) + 1) *
      (2 * H' * 18446744073709551616) := by
    have := Nat.div_add_mod (blk / D * x) (2 * H' * 18446744073709551616)
    have := Nat.mod_lt (blk / D * x) hP
    grind
  exact barrett_abs blk v x (v / S) S (2 * H') D 18446744073709551616 (blk / D) _ (by lia)
    (by lia) (by grind) (by grind) (by grind) hvh1 hvh2 hvhH hx1 hx2 hblk hrt1 hrt2 hq1 hq2

end Lean.Runtime.Big
