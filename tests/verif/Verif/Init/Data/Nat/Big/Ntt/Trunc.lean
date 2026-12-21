module

public import Verif.Init.Data.Nat.Big.Ntt.Horner
import all Init.Data.Nat.Big.Ntt

/-! The truncated transform of length `3 2^(k-2)`. -/

namespace Lean.Runtime.Big

open BigNat

section
variable {q : Nat} [NeZero q]

/--
The residues modulo `x^Q - 1`, `x^Q + 1` and `x^Q - ι` of the coefficients `A` below `3Q`, from the
coefficients `t < i` of each block.
-/
@[expose] public def s3F (A : Nat → Fin q) (ι : Fin q) (Q i y : Nat) : Fin q :=
  if y < Q then (if y < i then A y + A (y + 2 * Q) + A (y + Q) else 0)
  else if y < 2 * Q then (if y - Q < i then A (y - Q) + A (y - Q + 2 * Q) - A (y - Q + Q) else 0)
  else (if y - 2 * Q < i then A (y - 2 * Q) - A (y - 2 * Q + 2 * Q) + A (y - 2 * Q + Q) * ι else 0)

public theorem s3F_eq (z : Nat → Fin q) (hz0 : z 0 = 1) (A : Nat → Fin q) (Q : Nat) (hQ : 0 < Q)
    (hA : ∀ u, 3 * Q ≤ u → A u = 0) (y : Nat) (hy : y < 3 * Q) :
    s3F A (z 1) Q Q y = lvlF z (2 * Q) (lvlF z (4 * Q) A) y := by
  simp only [s3F, lvlF, show 2 * Q / 2 = Q by lia, show 4 * Q / 2 = 2 * Q by lia]
  by_cases h1 : y < Q
  · simp only [h1, ite_true, Nat.mod_eq_of_lt (show y < 2 * Q by lia),
      Nat.mod_eq_of_lt (show y < 4 * Q by lia), Nat.mod_eq_of_lt (show y + Q < 4 * Q by lia),
      show y < 2 * Q by lia, show y + Q < 2 * Q by lia, Nat.div_eq_of_lt (show y < 2 * Q by lia),
      Nat.div_eq_of_lt (show y < 4 * Q by lia), Nat.div_eq_of_lt (show y + Q < 4 * Q by lia), hz0]
    rw [hA (y + Q + 2 * Q) (by lia)]
    grind
  by_cases h2 : y < 2 * Q
  · simp only [h1, h2, ite_true, ite_false, Nat.mod_eq_of_lt (show y < 2 * Q by lia),
      Nat.mod_eq_of_lt (show y < 4 * Q by lia), Nat.mod_eq_of_lt (show y - Q < 4 * Q by lia),
      show y - Q < 2 * Q by lia, show y - Q < Q by lia,
      Nat.div_eq_of_lt (show y < 2 * Q by lia), Nat.div_eq_of_lt (show y < 4 * Q by lia),
      Nat.div_eq_of_lt (show y - Q < 4 * Q by lia), hz0]
    rw [hA (y + 2 * Q) (by lia), show y - Q + 2 * Q = y - Q + 2 * Q from rfl,
      show y - Q + Q = y by lia]
    grind
  · obtain ⟨d1, d2⟩ := blk_divmod 1 (2 * Q) y (by lia) (by lia)
    simp only [h1, h2, ite_false, d1, d2, show y - 1 * (2 * Q) < Q by lia, ite_true,
      show y - 2 * Q < Q by lia, Nat.mod_eq_of_lt (show y < 4 * Q by lia),
      Nat.mod_eq_of_lt (show y + Q < 4 * Q by lia), Nat.div_eq_of_lt (show y < 4 * Q by lia),
      Nat.div_eq_of_lt (show y + Q < 4 * Q by lia), show ¬ y + Q < 2 * Q by lia, hz0]
    rw [show y - 2 * Q + 2 * Q = y by lia, show y + Q - 2 * Q = y - 2 * Q + Q by lia,
      hA (y + Q) (by lia)]
    grind

/-- The coefficients of a polynomial of degree below `3Q` from `R`, a multiple of `s3F`. -/
@[expose] public def crt0 (R : Nat → Fin q) (ι : Fin q) (Q t : Nat) : Fin q :=
  (R t + R (Q + t)) + (R (2 * Q + t) + R (2 * Q + t)) - (R t - R (Q + t)) * ι

@[expose] public def crt1 (R : Nat → Fin q) (Q t : Nat) : Fin q :=
  (R t - R (Q + t)) + (R t - R (Q + t))

@[expose] public def crt2 (R : Nat → Fin q) (ι : Fin q) (Q t : Nat) : Fin q :=
  ((R t + R (Q + t)) - (R (2 * Q + t) + R (2 * Q + t))) + (R t - R (Q + t)) * ι

/-- The state of the recombination after the coefficients `t < i` of each block. -/
@[expose] public def crtF (R : Nat → Fin q) (ι : Fin q) (Q i y : Nat) : Fin q :=
  if y < Q then (if y < i then crt0 R ι Q y else R y)
  else if y < 2 * Q then (if y - Q < i then crt1 R Q (y - Q) else R y)
  else (if y - 2 * Q < i then crt2 R ι Q (y - 2 * Q) else R y)

public theorem crtF_s3F (A : Nat → Fin q) (ι E : Fin q) (Q : Nat) (R : Nat → Fin q)
    (hR : ∀ y, y < 3 * Q → R y = E * s3F A ι Q Q y) (y : Nat) (hy : y < 3 * Q) :
    crtF R ι Q Q y = E * 2 * 2 * A y := by
  simp only [crtF]
  by_cases h1 : y < Q
  · simp only [h1, ite_true, crt0]
    rw [hR y (by lia), hR (Q + y) (by lia), hR (2 * Q + y) (by lia)]
    simp only [s3F, h1, ite_true, show ¬ Q + y < Q by lia, show Q + y < 2 * Q by lia,
      show ¬ 2 * Q + y < Q by lia, show ¬ 2 * Q + y < 2 * Q by lia, ite_false, show Q + y - Q = y by lia,
      show 2 * Q + y - 2 * Q = y by lia]
    grind
  by_cases h2 : y < 2 * Q
  · simp only [h1, h2, ite_true, ite_false, crt1, show y - Q < Q by lia]
    rw [hR (y - Q) (by lia), hR (Q + (y - Q)) (by lia)]
    simp only [s3F, show y - Q < Q by lia, ite_true, show ¬ Q + (y - Q) < Q by lia,
      show Q + (y - Q) < 2 * Q by lia, show Q + (y - Q) - Q = y - Q by lia, ite_false,
      show y - Q + Q = y by lia]
    grind
  · simp only [h1, h2, ite_false, crt2, show y - 2 * Q < Q by lia, ite_true]
    rw [hR (y - 2 * Q) (by lia), hR (Q + (y - 2 * Q)) (by lia), hR (2 * Q + (y - 2 * Q)) (by lia)]
    simp only [s3F, show y - 2 * Q < Q by lia, ite_true, show ¬ Q + (y - 2 * Q) < Q by lia,
      show Q + (y - 2 * Q) < 2 * Q by lia, show Q + (y - 2 * Q) - Q = y - 2 * Q by lia, ite_false,
      show ¬ 2 * Q + (y - 2 * Q) < Q by lia, show ¬ 2 * Q + (y - 2 * Q) < 2 * Q by lia,
      show 2 * Q + (y - 2 * Q) - 2 * Q = y - 2 * Q by lia, show y - 2 * Q + 2 * Q = y by lia]
    grind

end

public theorem pconv_zero_high {α : Type} [Lean.Grind.CommSemiring α] (A B : Nat → α) (n : Nat)
    (hA : ∀ t, n ≤ t → A t = 0) : ∀ m t, n + m ≤ t + 1 → pconv A B m t = 0 := by
  intro m
  induction m with
  | zero => intro t _; rfl
  | succ m ih =>
    intro t ht
    simp only [pconv, ih t (by lia)]
    rw [ite_eq_left (by lia), hA (t - m) (by lia)]
    grind


section
variable {p pinv : UInt64} (hP : NttPrime p pinv) [NeZero p.toNat]
include hP
set_option linter.unusedSectionVars false

public theorem NttPrime.rsub (o c : UInt64) (ho : o.toNat < 2 * p.toNat) (hc : c.toNat < 2 * p.toNat) :
    (o - c + (p + p)).toNat < 4 * p.toNat ∧
      fp p.toNat (o - c + (p + p)).toNat = fp p.toNat o.toNat - fp p.toNat c.toNat := by
  have hlt := hP.lt
  have e : (o - c + (p + p)).toNat = o.toNat + 2 * p.toNat - c.toNat := by
    rw [UInt64.toNat_add, UInt64.toNat_sub, hP.p2_toNat]; lia
  refine ⟨by lia, ?_⟩
  rw [e, fp_sub _ _ (by lia), show 2 * p.toNat = p.toNat + p.toNat by lia, ← Nat.add_assoc, fp_add,
    fp_add, fp_self]; grind

/-- The coefficient `u` of `b` bits of `X`, as a residue `c 2^-64`. -/
@[expose] public def cfA (p pinv : UInt64) [NeZero p.toNat] (X b : Nat) (u : Nat) : Fin p.toNat :=
  mv p pinv (X / 2 ^ (b * u) % 2 ^ b)

public theorem split3Loop_spec (iw : UInt64) (hiw : iw.toNat < p.toNat) (x : BigNat) (xo nx : USize) (hx)
    (bits : UInt64) (bw Q qb : USize)
    (hb0 : 0 < bits.toNat) (hb : bits.toNat ≤ 124) (hp60 : 2 ^ 60 ≤ p.toNat) (hbw : bw.toNat = bits.toNat)
    (hqb : qb.toNat = Q.toNat * bw.toNat) (hsz : 3 * Q.toNat * bw.toNat < USize.size)
    (out : BigNat) (hout) (t pos : USize) :
    out.n = 3 * Q.toNat → pos.toNat = bw.toNat * t.toNat → t.toNat ≤ Q.toNat →
    Sem p.toNat (4 * p.toNat) out
      (s3F (cfA p pinv (x.valFrom xo.toNat nx.toNat) bits.toNat) (mv p pinv iw.toNat) Q.toNat t.toNat) →
    Sem p.toNat (4 * p.toNat) (split3Loop p pinv iw x xo nx hx bits bw Q qb out hout t pos)
      (s3F (cfA p pinv (x.valFrom xo.toNat nx.toNat) bits.toNat) (mv p pinv iw.toNat) Q.toNat Q.toNat) := by
  fun_induction split3Loop p pinv iw x xo nx hx bits bw Q qb out hout t pos with
  | case1 out hout t pos h ht e1 e0 e2 p2 c0 c1 c2 e f m ih =>
    intro hn hpos hi hS
    have hlt := hP.lt
    have hbt : bw.toNat * t.toNat ≤ Q.toNat * bw.toNat := by
      rw [Nat.mul_comm]; exact Nat.mul_le_mul_right _ (by lia)
    have hq1 : (pos + qb).toNat = bits.toNat * (t.toNat + Q.toNat) := by
      rw [toNat_add_of_lt_size (by lia), hpos, hqb, hbw, Nat.mul_add, Nat.mul_comm Q.toNat]
    have hq2 : (pos + qb + qb).toNat = bits.toNat * (t.toNat + 2 * Q.toNat) := by
      rw [toNat_add_of_lt_size (by rw [hq1, hqb, ← hbw]; rw [Nat.mul_add]; lia), hq1, hqb, hbw,
        Nat.mul_add, Nat.mul_add, Nat.mul_comm Q.toNat]; lia
    have hc0 := coeffAt_spec hP x xo nx hx bits pos hb0 hb hp60
    have hc1 := coeffAt_spec hP x xo nx hx bits (pos + qb) hb0 hb hp60
    have hc2 := coeffAt_spec hP x xo nx hx bits (pos + qb + qb) hb0 hb hp60
    rw [hpos, hbw] at hc0
    rw [hq1] at hc1
    rw [hq2] at hc2
    generalize hA : cfA p pinv (x.valFrom xo.toNat nx.toNat) bits.toNat = A at hS ih ⊢
    have hA0 : fp p.toNat c0.toNat = A t.toNat := by rw [← hA]; exact hc0.2
    have hA1 : fp p.toNat c1.toNat = A (t.toNat + Q.toNat) := by rw [← hA]; exact hc1.2
    have hA2 : fp p.toNat c2.toNat = A (t.toNat + 2 * Q.toNat) := by rw [← hA]; exact hc2.2
    have ee : e.toNat < 2 * p.toNat ∧ fp p.toNat e.toNat = fp p.toNat c0.toNat + fp p.toNat c2.toNat :=
      hP.ibLo c0 c2 hc0.1 hc2.1
    have ff0 := hP.rsub c0 c2 hc0.1 hc2.1
    have ff : f.toNat < 2 * p.toNat ∧ fp p.toNat f.toNat = fp p.toNat c0.toNat - fp p.toNat c2.toNat :=
      ⟨hP.red2_lt _ ff0.1, by rw [← ff0.2]; exact hP.fp_red2' _⟩
    have hmb := hP.mont_lt_2p c1 iw hc1.1 (by lia)
    have mm : m.toNat < 2 * p.toNat ∧ fp p.toNat m.toNat = fp p.toNat c1.toNat * mv p pinv iw.toNat :=
      ⟨hP.mont_lt _ _ hmb, hP.mv_mont _ _ hmb⟩
    have v0 := hP.addpp e c1 ee.1 hc1.1
    have v1 : (e - c1 + p2).toNat < 4 * p.toNat ∧
        fp p.toNat (e - c1 + p2).toNat = fp p.toNat e.toNat - fp p.toNat c1.toNat := hP.rsub e c1 ee.1 hc1.1
    have v2 := hP.addpp f m ff.1 mm.1
    have hS3 := ((hS.set t (by lia) _ _ v0.1 rfl).set (Q + t) (by simp only [n_set]; lia) _ _ v1.1 rfl).set
      (Q + Q + t) (by simp only [n_set]; lia) _ _ v2.1 rfl
    have hi1 : (t + 1).toNat = t.toNat + 1 := toNat_succ_of_lt h
    refine ih (by simp only [n_set]; exact hn) ?_ (by rw [hi1]; lia) (hS3.congr fun y hy => ?_)
    · have hbt2 : bw.toNat * (t.toNat + 1) ≤ Q.toNat * bw.toNat := by
        rw [Nat.mul_comm]; exact Nat.mul_le_mul_right _ (by lia)
      rw [Nat.mul_succ] at hbt2
      rw [toNat_add_of_lt_size (by lia), hpos, hi1, hbw, Nat.mul_succ]
    · simp only [n_set] at hy
      rw [v0.2, v1.2, v2.2, ee.2, ff.2, mm.2, hA0, hA1, hA2, e1, e2, hi1]
      simp only [upd]
      by_cases y2 : y = Q.toNat + Q.toNat + t.toNat
      · subst y2
        simp only [ite_true, s3F, show ¬ Q.toNat + Q.toNat + t.toNat < Q.toNat by lia,
          show ¬ Q.toNat + Q.toNat + t.toNat < 2 * Q.toNat by lia, ite_false,
          show Q.toNat + Q.toNat + t.toNat - 2 * Q.toNat = t.toNat by lia, show t.toNat < t.toNat + 1 by lia]
      by_cases y1 : y = Q.toNat + t.toNat
      · subst y1
        simp only [ite_true, y2, ite_false, s3F, show ¬ Q.toNat + t.toNat < Q.toNat by lia,
          show Q.toNat + t.toNat < 2 * Q.toNat by lia,
          show Q.toNat + t.toNat - Q.toNat = t.toNat by lia, show t.toNat < t.toNat + 1 by lia]
      by_cases y0 : y = t.toNat
      · subst y0
        simp only [ite_true, y2, y1, ite_false, s3F, ht, show t.toNat < t.toNat + 1 by lia]
      simp only [y0, y1, y2, ite_false, s3F]
      by_cases b1 : y < Q.toNat
      · simp only [b1, ite_true, show (y < t.toNat) = (y < t.toNat + 1) from propext (by lia)]
      by_cases b2 : y < 2 * Q.toNat
      · simp only [b1, b2, ite_true, ite_false,
          show (y - Q.toNat < t.toNat) = (y - Q.toNat < t.toNat + 1) from propext (by lia)]
      · simp only [b1, b2, ite_false,
          show (y - 2 * Q.toNat < t.toNat) = (y - 2 * Q.toNat < t.toNat + 1) from propext (by lia)]
  | case2 out hout t pos h =>
    intro hn hpos hi hS
    have : t.toNat = Q.toNat := by
      have := not_lt_toNat h; lia
    rw [this] at hS; exact hS


public theorem crt3Loop_spec (iw : UInt64) (hiw : iw.toNat < p.toNat) (R : Nat → Fin p.toNat) (a : BigNat)
    (Q : USize) (ha) (t : USize) :
    a.n = 3 * Q.toNat → t.toNat ≤ Q.toNat →
    Sem p.toNat (2 * p.toNat) a (crtF R (mv p pinv iw.toNat) Q.toNat t.toNat) →
    Sem p.toNat (2 * p.toNat) (crt3Loop p pinv iw a Q ha t) (crtF R (mv p pinv iw.toNat) Q.toNat Q.toNat) := by
  fun_induction crt3Loop p pinv iw a Q ha t with
  | case1 a ha t h ht e1 e0 e2 p2 r0 r1 r2 s d id w u v ih =>
    intro hn hi hS
    have hlt := hP.lt
    have g0 : r0.toNat < 2 * p.toNat ∧ fp p.toNat r0.toNat = R t.toNat := by
      refine ⟨hS.digit_lt _ _, ?_⟩
      show fp p.toNat (a.get t _).toNat = _
      rw [hS.fp_get]; simp only [crtF, ht, ite_true, Nat.lt_irrefl, ite_false]
    have g1 : r1.toNat < 2 * p.toNat ∧ fp p.toNat r1.toNat = R (Q.toNat + t.toNat) := by
      refine ⟨hS.digit_lt _ _, ?_⟩
      show fp p.toNat (a.get (Q + t) _).toNat = _
      rw [hS.fp_get, e1]
      simp only [crtF, show ¬ Q.toNat + t.toNat < Q.toNat by lia, show Q.toNat + t.toNat < 2 * Q.toNat by lia,
        show Q.toNat + t.toNat - Q.toNat = t.toNat by lia, Nat.lt_irrefl, ite_true, ite_false]
    have g2 : r2.toNat < 2 * p.toNat ∧ fp p.toNat r2.toNat = R (2 * Q.toNat + t.toNat) := by
      refine ⟨hS.digit_lt _ _, ?_⟩
      show fp p.toNat (a.get (Q + Q + t) _).toNat = _
      rw [hS.fp_get, e2, show Q.toNat + Q.toNat + t.toNat = 2 * Q.toNat + t.toNat by lia]
      simp only [crtF, show ¬ 2 * Q.toNat + t.toNat < Q.toNat by lia,
        show ¬ 2 * Q.toNat + t.toNat < 2 * Q.toNat by lia,
        show 2 * Q.toNat + t.toNat - 2 * Q.toNat = t.toNat by lia, Nat.lt_irrefl, ite_false]
    have hs : s.toNat < 2 * p.toNat ∧ fp p.toNat s.toNat = fp p.toNat r0.toNat + fp p.toNat r1.toNat :=
      hP.ibLo r0 r1 g0.1 g1.1
    have hd0 := hP.rsub r0 r1 g0.1 g1.1
    have hd : d.toNat < 2 * p.toNat ∧ fp p.toNat d.toNat = fp p.toNat r0.toNat - fp p.toNat r1.toNat :=
      ⟨hP.red2_lt _ hd0.1, by rw [← hd0.2]; exact hP.fp_red2' _⟩
    have hmb := hP.mont_lt_2p d iw hd.1 (by lia)
    have hid : id.toNat < 2 * p.toNat ∧ fp p.toNat id.toNat = fp p.toNat d.toNat * mv p pinv iw.toNat :=
      ⟨hP.mont_lt _ _ hmb, hP.mv_mont _ _ hmb⟩
    have hw : w.toNat < 2 * p.toNat ∧ fp p.toNat w.toNat = fp p.toNat r2.toNat + fp p.toNat r2.toNat :=
      hP.ibLo r2 r2 g2.1 g2.1
    have hu : u.toNat < 2 * p.toNat ∧ fp p.toNat u.toNat = fp p.toNat s.toNat + fp p.toNat w.toNat :=
      hP.ibLo s w hs.1 hw.1
    have hv0 := hP.rsub s w hs.1 hw.1
    have hv : v.toNat < 2 * p.toNat ∧ fp p.toNat v.toNat = fp p.toNat s.toNat - fp p.toNat w.toNat :=
      ⟨hP.red2_lt _ hv0.1, by rw [← hv0.2]; exact hP.fp_red2' _⟩
    have o00 := hP.rsub u id hu.1 hid.1
    have o0 : (red p2 (u - id + p2)).toNat < 2 * p.toNat ∧
        fp p.toNat (red p2 (u - id + p2)).toNat = fp p.toNat u.toNat - fp p.toNat id.toNat :=
      ⟨hP.red2_lt _ o00.1, by rw [← o00.2]; exact hP.fp_red2' _⟩
    have o1 : (red p2 (d + d)).toNat < 2 * p.toNat ∧
        fp p.toNat (red p2 (d + d)).toNat = fp p.toNat d.toNat + fp p.toNat d.toNat := hP.ibLo d d hd.1 hd.1
    have o2 : (red p2 (v + id)).toNat < 2 * p.toNat ∧
        fp p.toNat (red p2 (v + id)).toNat = fp p.toNat v.toNat + fp p.toNat id.toNat := hP.ibLo v id hv.1 hid.1
    have hS3 := ((hS.set t (by lia) _ _ o0.1 rfl).set (Q + t) (by simp only [n_set]; lia) _ _ o1.1 rfl).set
      (Q + Q + t) (by simp only [n_set]; lia) _ _ o2.1 rfl
    have hi1 : (t + 1).toNat = t.toNat + 1 := toNat_succ_of_lt h
    refine ih (by simp only [n_set]; exact hn) (by rw [hi1]; lia) (hS3.congr fun y hy => ?_)
    simp only [n_set] at hy
    rw [o0.2, o1.2, o2.2, hu.2, hv.2, hid.2, hd.2, hs.2, hw.2, g0.2, g1.2, g2.2, e1, e2, hi1]
    simp only [upd]
    by_cases y2 : y = Q.toNat + Q.toNat + t.toNat
    · subst y2
      simp only [ite_true, crtF, crt2, show ¬ Q.toNat + Q.toNat + t.toNat < Q.toNat by lia,
        show ¬ Q.toNat + Q.toNat + t.toNat < 2 * Q.toNat by lia, ite_false,
        show Q.toNat + Q.toNat + t.toNat - 2 * Q.toNat = t.toNat by lia, show t.toNat < t.toNat + 1 by lia]
    by_cases y1 : y = Q.toNat + t.toNat
    · subst y1
      simp only [ite_true, y2, ite_false, crtF, crt1, show ¬ Q.toNat + t.toNat < Q.toNat by lia,
        show Q.toNat + t.toNat < 2 * Q.toNat by lia,
        show Q.toNat + t.toNat - Q.toNat = t.toNat by lia, show t.toNat < t.toNat + 1 by lia]
    by_cases y0 : y = t.toNat
    · subst y0
      simp only [ite_true, y2, y1, ite_false, crtF, crt0, ht, show t.toNat < t.toNat + 1 by lia]
    simp only [y0, y1, y2, ite_false, crtF]
    by_cases b1 : y < Q.toNat
    · simp only [b1, ite_true, show (y < t.toNat) = (y < t.toNat + 1) from propext (by lia)]
    by_cases b2 : y < 2 * Q.toNat
    · simp only [b1, b2, ite_true, ite_false,
        show (y - Q.toNat < t.toNat) = (y - Q.toNat < t.toNat + 1) from propext (by lia)]
    · simp only [b1, b2, ite_false,
        show (y - 2 * Q.toNat < t.toNat) = (y - 2 * Q.toNat < t.toNat + 1) from propext (by lia)]
  | case2 a ha t h =>
    intro hn hi hS
    have : t.toNat = Q.toNat := by
      have := not_lt_toNat h; lia
    rw [this] at hS; exact hS

end


public theorem maxBytes_mul16 : maxBytes * 16 = USize.size := by
  have : USize.size = 2 ^ System.Platform.numBits := rfl
  rcases System.Platform.numBits_eq with h | h <;> simp [maxBytes, this, h]

public theorem fwdF_two {q : Nat} [NeZero q] (z : Nat → Fin q) (e j : Nat) (he : e = j + 2) (f : Nat → Fin q) :
    fwdF z e f = fwdF z j (lvlF z (2 ^ (j + 1)) (lvlF z (2 ^ (j + 2)) f)) := by
  subst he; rfl

public theorem cfA_eq {p pinv : UInt64} [NeZero p.toNat] (X b c : Nat) (hX : X < 2 ^ (b * c)) :
    cfA p pinv X b = cfv p pinv X b c := by
  funext u
  simp only [cfA, cfv]
  split
  · rfl
  · rw [Nat.div_eq_of_lt (Nat.lt_of_lt_of_le hX (Nat.pow_le_pow_right (by decide)
      (Nat.mul_le_mul_left _ (by lia)))), Nat.zero_mod]
    simp only [mv, fp_zero]; grind

/-- The forward transform of the coefficients evaluates them at the leaves. -/
public theorem fwd_ev {q : Nat} [NeZero q] (z : Nat → Fin q) (k : Nat) (hk : 1 ≤ k)
    (hz : TwOK z (2 ^ (k - 1))) (A : Nat → Fin q) (cnt : Nat) (hA : ∀ u, cnt ≤ u → A u = 0)
    (hc : cnt ≤ 2 ^ k) (l : Nat) (hl : l < 2 ^ k) :
    fwdF z k A l = pev A (kap z l) cnt := by
  have hk2 : 2 ^ k = 2 * 2 ^ (k - 1) := by
    rw [show k = k - 1 + 1 by lia, Nat.pow_succ]; simp only [Nat.add_sub_cancel]; lia
  have hT := evInv_top z (2 * 2 ^ (k - 1)) A
  rw [← hk2] at hT
  have := fwdF_ev z (2 ^ (k - 1)) hz A k A (by rw [← hk2]; exact hT) l (by lia)
  rw [this, ev_eq_pev, ← hk2, show 2 ^ k = cnt + (2 ^ k - cnt) by lia, pev_zero_tail A _ cnt _ hA]

set_option maxHeartbeats 2000000 in
public theorem convPrime3_spec (i : Nat) (hi : i < 4) [NeZero (nttP i).toNat]
    (x : BigNat) (xo nx : USize) (hx) (y : BigNat) (yo ny : USize) (hy) (sq : Bool) (bits : UInt64)
    (bw : USize) (k : Nat) (half : USize) (hL h1) (cx cy : Nat)
    (hk4 : 4 ≤ k) (hk : k ≤ 32) (hhalf : half.toNat = 2 ^ (k - 1))
    (hb0 : 0 < bits.toNat) (hb : bits.toNat ≤ 124) (hbw : bw.toNat = bits.toNat)
    (hcxy : cx + cy ≤ 3 * 2 ^ (k - 2) + 1) (hcx : cx ≤ 3 * 2 ^ (k - 2)) (hcy : cy ≤ 3 * 2 ^ (k - 2))
    (hX : x.valFrom xo.toNat nx.toNat < 2 ^ (bits.toNat * cx))
    (hY : y.valFrom yo.toNat ny.toNat < 2 ^ (bits.toNat * cy))
    (hsq : sq = true → x.valFrom xo.toNat nx.toNat = y.valFrom yo.toNat ny.toNat ∧ cx = cy) :
    (convPrime3 i x xo nx hx y yo ny hy sq bits bw k half hL h1).n = 3 * 2 ^ (k - 2) ∧
    ∀ t, t < 3 * 2 ^ (k - 2) →
      (convPrime3 i x xo nx hx y yo ny hy sq bits bw k half hL h1).digit t < 2 * (nttP i).toNat ∧
      fp (nttP i).toNat ((convPrime3 i x xo nx hx y yo ny hy sq bits bw k half hL h1).digit t) =
        fp (nttP i).toNat (pconv (coefN (x.valFrom xo.toNat nx.toNat) bits.toNat cx)
          (coefN (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t) := by
  have hC := nttConsts i hi
  have hP := hC.prime
  have hp60 := hC.big
  have hr := hP.r_rinv
  obtain ⟨hmr2, hr2, hw31, hwwi⟩ := prime_fin i hi
  have hp := hP.pos
  have hlt := hP.lt
  have hm16 := maxBytes_mul16
  have hL2 : 2 * half.toNat = 2 ^ k := by
    rw [hhalf, show k = k - 1 + 1 by lia, Nat.pow_succ]; simp only [Nat.add_sub_cancel]; lia
  have hQ2 : 2 ^ (k - 1) = 2 * 2 ^ (k - 2) := by
    rw [show k - 1 = k - 2 + 1 by lia, Nat.pow_succ]; lia
  have eQ : (half >>> 1).toNat = 2 ^ (k - 2) := by
    rw [show half >>> 1 = half >>> USize.ofNat 1 from rfl, usize_shr_toNat half 1 (by decide), hhalf, hQ2]; lia
  have hQpos : 0 < 2 ^ (k - 2) := Nat.two_pow_pos _
  -- constants
  have hone := hP.mont_one (nttR2 i) hr2
  rw [hmr2, hr] at hone
  have hwL := hP.sqrN_spec (nttW i) hC.w_lt (32 - k)
  have hwLi := hP.sqrN_spec (nttWi i) hC.wi_lt (32 - k)
  have hh : half.toNat * 8 ≤ maxBytes := by lia
  have htwS := twTable_spec hP _ _ k half hh (by lia) (k - 1) hhalf hone.1 hone.2 hwL.1
  have htwiS := twTable_spec hP _ _ k half hh (by lia) (k - 1) hhalf hone.1 hone.2 hwLi.1
  have hlinv := linv_spec i hi k hk
  rw [fp_two] at hlinv
  have m3 := hP.mulR _ _ hr2 hr2
  have m4 := hP.mulR _ _ m3.1 hr2
  have m5 := hP.mulR _ _ m4.1 hr2
  have mK := hP.mulR _ _ m5.1 hlinv.1
  rw [m5.2, m4.2, m3.2, hmr2] at mK
  -- twiddles
  have hTw : TwOK (Tf (fun l => mv (nttP i) (nttPinv i) (sqrN (nttP i) (nttPinv i) (nttW i) (32 - k)).toNat ^
      (2 ^ (k - 2 - l)))) (2 ^ (k - 1)) := by
    apply Tf_twOK _ (k - 1)
    · rw [hwL.2, ← fpow_mul, ← fpow_mul,
        show 2 ^ (32 - k) * (2 ^ (k - 2 - 0) * 2) = 2 ^ 31 by
          rw [← Nat.pow_succ, ← Nat.pow_add]; congr 1; lia, hw31]
    · intro l hl
      rw [← fpow_mul, show 2 ^ (k - 2 - (l + 1)) * 2 = 2 ^ (k - 2 - l) by
        rw [← Nat.pow_succ]; congr 1; lia]
  have hzz : ∀ l, (fun l => mv (nttP i) (nttPinv i) (sqrN (nttP i) (nttPinv i) (nttW i) (32 - k)).toNat ^
      (2 ^ (k - 2 - l))) l * (fun l => mv (nttP i) (nttPinv i) (sqrN (nttP i) (nttPinv i) (nttWi i) (32 - k)).toNat ^
      (2 ^ (k - 2 - l))) l = 1 := by
    intro l
    simp only
    rw [← fpow_mul_distrib, hwL.2, hwLi.2, ← fpow_mul_distrib, hwwi, Lean.Grind.Semiring.one_pow,
      Lean.Grind.Semiring.one_pow]
  have hzi := Tf_mul_inv _ _ hzz
  generalize Tf (fun l => mv (nttP i) (nttPinv i) (sqrN (nttP i) (nttPinv i) (nttW i) (32 - k)).toNat ^
      (2 ^ (k - 2 - l))) = zT at hTw hzi htwS
  generalize Tf (fun l => mv (nttP i) (nttPinv i) (sqrN (nttP i) (nttPinv i) (nttWi i) (32 - k)).toNat ^
      (2 ^ (k - 2 - l))) = zTi at hzi htwiS
  simp only [convPrime3]
  obtain ⟨tw, htw⟩ : ∃ tw, twTable (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) 1 (nttR2 i)))
    (sqrN (nttP i) (nttPinv i) (nttW i) (32 - k)) k half hh (by lia) = tw := ⟨_, rfl⟩
  rw [htw] at htwS
  obtain ⟨twi, htwi⟩ : ∃ twi, twTable (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) 1 (nttR2 i)))
    (sqrN (nttP i) (nttPinv i) (nttWi i) (32 - k)) k half hh (by lia) = twi := ⟨_, rfl⟩
  rw [htwi] at htwiS
  have htwB : TwB (nttP i) tw := fun j hj => (htwS.2 j hj).1
  have htwiB : TwB (nttP i) twi := fun j hj => (htwiS.2 j hj).1
  have hzt : ∀ j, j < tw.n → twv (nttP i) (nttPinv i) tw j = zT j :=
    fun j hj => (htwS.2 j hj).2 (by rw [← hhalf, ← htwS.1]; exact hj)
  have hzti : ∀ j, j < twi.n → twv (nttP i) (nttPinv i) twi j = zTi j :=
    fun j hj => (htwiS.2 j hj).2 (by rw [← hhalf, ← htwiS.1]; exact hj)
  -- the square root of `-1`
  have h1tw' : 1 < tw.n := by rw [htwS.1]; lia
  have h1tw : (1 : USize).toNat < tw.n := by simpa using h1tw'
  obtain ⟨iw, hiw⟩ : ∃ iw, (if h : (1 : USize).toNat < tw.n then tw.get 1 h else 0) = iw := ⟨_, rfl⟩
  have hiwv : iw.toNat < (nttP i).toNat ∧ mv (nttP i) (nttPinv i) iw.toNat = zT 1 := by
    rw [← hiw, dite_eq_left h1tw, get_toNat]
    simp only [USize.toNat_one]
    exact ⟨htwB _ h1tw', hzt 1 h1tw'⟩
  -- the coefficient functions
  have hcfx : ∀ u, cx ≤ u → cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx u = 0 :=
    fun u hu => by simp only [cfv, show ¬ u < cx by lia, ite_false]
  have hcfy : ∀ u, cy ≤ u → cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy u = 0 :=
    fun u hu => by simp only [cfv, show ¬ u < cy by lia, ite_false]
  -- sizes
  have e2 : (half >>> 1 + half >>> 1).toNat = (half >>> 1).toNat + (half >>> 1).toNat :=
    toNat_add_of_lt_size (by have := maxBytes_lt; lia)
  have e3 : (half >>> 1 + half >>> 1 + half >>> 1).toNat =
      (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat := by
    rw [toNat_add_of_lt_size (by have := maxBytes_lt; lia), e2]
  have hz : (half >>> 1 + half >>> 1 + half >>> 1).toNat * 8 ≤ maxBytes := by lia
  have hzn : (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat ≤ (zeros _ hz).n := by
    rw [n_zeros, e3]; exact Nat.le_refl _
  have hsz : 3 * (half >>> 1).toNat * bw.toNat < USize.size := by
    have : 3 * (half >>> 1).toNat * bw.toNat ≤ 3 * 2 ^ (k - 2) * 124 := by
      rw [eQ]; exact Nat.mul_le_mul_left _ (by lia)
    lia
  have hqb : (half >>> 1 * bw).toNat = (half >>> 1).toNat * bw.toNat := by
    rw [USize.toNat_mul, Nat.mod_eq_of_lt (by rw [← USize.size_eq_two_pow]; lia)]
  -- the forward transforms
  have hfwd : ∀ (z : BigNat) (zo nz : USize) (hzz) (c : Nat), c ≤ 3 * 2 ^ (k - 2) →
      z.valFrom zo.toNat nz.toNat < 2 ^ (bits.toNat * c) →
      (fwdTop (nttP i) (nttPinv i) (split3Loop (nttP i) (nttPinv i) iw z zo nz hzz bits bw (half >>> 1)
        (half >>> 1 * bw) (zeros _ hz) hzn 0 0) tw (half >>> 1 >>> 1) (k % 2 == 1)).n = 3 * 2 ^ (k - 2) ∧
      Sem (nttP i).toNat (4 * (nttP i).toNat)
        (fwdTop (nttP i) (nttPinv i) (split3Loop (nttP i) (nttPinv i) iw z zo nz hzz bits bw (half >>> 1)
          (half >>> 1 * bw) (zeros _ hz) hzn 0 0) tw (half >>> 1 >>> 1) (k % 2 == 1))
        (fwdF zT k (cfv (nttP i) (nttPinv i) (z.valFrom zo.toNat nz.toNat) bits.toNat c)) := by
    intro z zo nz hzz c hc hZ
    have hn : (zeros _ hz).n = 3 * (half >>> 1).toNat := by rw [n_zeros, e3]; lia
    have hsp := split3Loop_spec hP iw hiwv.1 z zo nz hzz bits bw (half >>> 1) (half >>> 1 * bw) hb0 hb hp60
      hbw hqb hsz (zeros _ hz) hzn 0 0 hn (by simp) (by simp)
      ((Sem.zeros _ _ (by lia) _ _).congr fun y _ => by simp [s3F])
    rw [cfA_eq _ _ _ hZ, hiwv.2, eQ] at hsp
    have hsp2 : Sem (nttP i).toNat (4 * (nttP i).toNat) (split3Loop (nttP i) (nttPinv i) iw z zo nz hzz bits bw
        (half >>> 1) (half >>> 1 * bw) (zeros _ hz) hzn 0 0) (lvlF zT (2 * 2 ^ (k - 2))
          (lvlF zT (4 * 2 ^ (k - 2)) (cfv (nttP i) (nttPinv i) (z.valFrom zo.toNat nz.toNat) bits.toNat c))) :=
      hsp.congr fun y hy => by
      rw [n_split3Loop, hn, eQ] at hy
      exact s3F_eq zT hTw.1 _ _ hQpos (fun u hu => by simp only [cfv, show ¬ u < c by lia, ite_false]) y hy
    refine ⟨by simp only [n_fwdTop, n_split3Loop, hn, eQ], ?_⟩
    have := fwdTop_sem hP _ tw (half >>> 1 >>> 1) (k % 2 == 1) htwB zT hzt
      (by rw [n_split3Loop, hn, htwS.1, eQ, hhalf, hQ2]; lia) (k - 2) _
      (by rw [show half >>> 1 >>> 1 = (half >>> 1) >>> USize.ofNat 1 from rfl,
        usize_shr_toNat _ 1 (by decide), eQ])
      (by rw [n_split3Loop, hn, eQ]; simp) hsp2
    rw [fwdF_two zT k (k - 2) (by lia), show 2 ^ (k - 2 + 1) = 2 * 2 ^ (k - 2) by rw [Nat.pow_succ]; lia,
      show 2 ^ (k - 2 + 2) = 4 * 2 ^ (k - 2) by rw [Nat.pow_succ, Nat.pow_succ]; lia]
    exact this
  have hev : ∀ (Z c : Nat), c ≤ 3 * 2 ^ (k - 2) → ∀ l, l < 2 ^ k →
      fwdF zT k (cfv (nttP i) (nttPinv i) Z bits.toNat c) l =
        pev (cfv (nttP i) (nttPinv i) Z bits.toNat c) (kap zT l) c := by
    intro Z c hc l hl
    exact fwd_ev zT k (by lia) hTw _ c (fun u hu => by simp only [cfv, show ¬ u < c by lia, ite_false])
      (by lia) l hl
  -- the inverse transform and the recombination
  have hfin : ∀ (P : BigNat) (g : Nat → Fin (nttP i).toNat), P.n = 3 * 2 ^ (k - 2) →
      Sem (nttP i).toNat (2 * (nttP i).toNat) P g →
      (∀ l, l < 3 * 2 ^ (k - 2) → g l =
        pev (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx) (kap zT l) cx * pev (cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy) (kap zT l) cy *
        rinv (nttP i) (nttPinv i) * mv (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
            (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
              (nttR2 i) (nttR2 i))) (nttR2 i))) (nttR2 i))) (nttP i - (nttP i - 1) >>> k.toUInt64))).toNat) →
      (if h : (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat ≤
          (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n then
        crt3Loop (nttP i) (nttPinv i) iw (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp))
          (half >>> 1) h 0
      else invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n = 3 * 2 ^ (k - 2) ∧
      ∀ t, t < 3 * 2 ^ (k - 2) →
        (if h : (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat ≤
            (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n then
          crt3Loop (nttP i) (nttPinv i) iw (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp))
            (half >>> 1) h 0
        else invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).digit t < 2 * (nttP i).toNat ∧
        fp (nttP i).toNat ((if h : (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat ≤
            (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n then
          crt3Loop (nttP i) (nttPinv i) iw (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp))
            (half >>> 1) h 0
        else invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).digit t) =
        fp (nttP i).toNat (pconv (coefN (x.valFrom xo.toNat nx.toNat) bits.toNat cx)
          (coefN (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t) := by
    intro P g hPn hS hg
    have hI := invLevelsTo_sem hP twi htwiB zTi hzti P (half >>> 1).toNat 1 (by simp)
      (by rw [hPn, htwiS.1, hhalf, hQ2]; lia) 0 (k - 2) g (by simp) eQ (by rw [hPn]; simp)
      (by rw [hPn, eQ]; lia) (by lia) hS
    have hGn : (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n = 3 * 2 ^ (k - 2) := by
      rw [n_invLevelsTo, hPn]
    have hcnd : (half >>> 1).toNat + (half >>> 1).toNat + (half >>> 1).toNat ≤
        (invLevelsTo (nttP i) (nttPinv i) P twi (half >>> 1).toNat 1 (by simp)).n := by rw [hGn, eQ]; lia
    rw [dite_eq_left hcnd]
    have hc := crt3Loop_spec hP iw hiwv.1 (invF zTi (k - 2) g) _ (half >>> 1) hcnd 0 (by rw [hGn, eQ]) (by simp)
      (hI.congr fun y _ => by simp [crtF])
    refine ⟨by rw [n_crt3Loop, hGn], fun t ht => ?_⟩
    have hct := hc t (by rw [n_crt3Loop, hGn]; exact ht)
    refine ⟨hct.1, ?_⟩
    rw [hct.2, hiwv.2, eQ]
    have hCs0 : ∀ u, 3 * 2 ^ (k - 2) ≤ u → (fun t => pconv (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx) (cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t *
        (rinv (nttP i) (nttPinv i) * mv (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
            (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
              (nttR2 i) (nttR2 i))) (nttR2 i))) (nttR2 i))) (nttP i - (nttP i - 1) >>> k.toUInt64))).toNat)) u = 0 := by
      intro u hu
      simp only
      rw [pconv_zero_high _ _ cx hcfx cy u (by lia)]; grind
    have hgC : ∀ l, l < 3 * 2 ^ (k - 2) → g l = fwdF zT k (fun t => pconv (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx) (cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t *
        (rinv (nttP i) (nttPinv i) * mv (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
            (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
              (nttR2 i) (nttR2 i))) (nttR2 i))) (nttR2 i))) (nttP i - (nttP i - 1) >>> k.toUInt64))).toNat)) l := by
      intro l hl
      have hk2 : 3 * 2 ^ (k - 2) ≤ 2 ^ k := by
        rw [show 2 ^ k = 2 ^ (k - 2) * 2 * 2 by rw [← Nat.pow_succ, ← Nat.pow_succ]; congr 1; lia]; lia
      rw [fwd_ev zT k (by lia) hTw _ (3 * 2 ^ (k - 2)) hCs0 hk2 l (by lia), pev_smul,
        ← pev_pconv _ _ _ cx _ hcfx cy (by lia), hg l hl]
      grind
    have hR : ∀ w, w < 3 * 2 ^ (k - 2) → invF zTi (k - 2) g w = 2 ^ (k - 2) *
        s3F (fun t => pconv (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx) (cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t *
          (rinv (nttP i) (nttPinv i) * mv (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
            (red (nttP i) (mont (nttP i) (nttPinv i) (red (nttP i) (mont (nttP i) (nttPinv i)
              (nttR2 i) (nttR2 i))) (nttR2 i))) (nttR2 i))) (nttP i - (nttP i - 1) >>> k.toUInt64))).toNat)) (zT 1) (2 ^ (k - 2)) (2 ^ (k - 2)) w := by
      intro w hw
      rw [invF_congr_lt zTi (3 * 2 ^ (k - 2)) (k - 2) (by simp) g _ hgC w hw, fwdF_two zT k (k - 2) (by lia),
        invF_fwdF zT zTi hzi (k - 2) _ w, show 2 ^ (k - 2 + 1) = 2 * 2 ^ (k - 2) by rw [Nat.pow_succ]; lia,
        show 2 ^ (k - 2 + 2) = 4 * 2 ^ (k - 2) by rw [Nat.pow_succ, Nat.pow_succ]; lia,
        s3F_eq zT hTw.1 _ _ hQpos hCs0 w hw]
    rw [crtF_s3F _ _ _ _ _ hR t ht]
    have h2k : (2 : Fin (nttP i).toNat) ^ (k - 2) * 2 * 2 = 2 ^ k := by
      rw [← fpow_succ, ← fpow_succ]; congr 1; lia
    rw [h2k]
    rw [show cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx =
        fun u => fp (nttP i).toNat (coefN (x.valFrom xo.toNat nx.toNat) bits.toNat cx u) *
          rinv (nttP i) (nttPinv i) from funext fun u => cfv_eq _ _ _ u,
      show cfv (nttP i) (nttPinv i) (y.valFrom yo.toNat ny.toNat) bits.toNat cy =
        fun u => fp (nttP i).toNat (coefN (y.valFrom yo.toNat ny.toNat) bits.toNat cy u) *
          rinv (nttP i) (nttPinv i) from funext fun u => cfv_eq _ _ _ u,
      pconv_scale, ← fp_pconv, mK.2]
    simp only [mv]
    have h2 := hlinv.2
    generalize fp (nttP i).toNat (pconv (coefN (x.valFrom xo.toNat nx.toNat) bits.toNat cx)
      (coefN (y.valFrom yo.toNat ny.toNat) bits.toNat cy) cy t) = C
    generalize fp (nttP i).toNat (nttP i - (nttP i - 1) >>> k.toUInt64).toNat = li at h2 ⊢
    generalize fp (nttP i).toNat (2 ^ 64) = R at hr ⊢
    generalize rinv (nttP i) (nttPinv i) = ri at hr ⊢
    generalize (2 : Fin (nttP i).toNat) ^ k = E at h2 ⊢
    grind
  subst hiw htwi htw
  cases sq with
  | false =>
    simp only [Bool.false_eq_true, ite_false]
    obtain ⟨hna, hfa⟩ := hfwd x xo nx hx cx hcx hX
    obtain ⟨hnb, hfb⟩ := hfwd y yo ny hy cy hcy hY
    have hpm := pointMul_sem hP _ mK.1 _ _ hfb _ (by lia) 0
      (fwdF zT k (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx)) (hfa.congr fun _ _ => by simp) (fun _ h _ => by simp at h)
    exact hfin _ _ (by simp only [n_pointMul]; exact hna) hpm
      (fun l hl => by rw [hev _ _ hcx l (by lia), hev _ _ hcy l (by lia)])
  | true =>
    obtain ⟨hXY, hc⟩ := hsq rfl
    simp only [ite_true]
    obtain ⟨hna, hfa⟩ := hfwd x xo nx hx cx hcx hX
    have hps := pointSqr_sem hP _ mK.1 _ 0
      (fwdF zT k (cfv (nttP i) (nttPinv i) (x.valFrom xo.toNat nx.toNat) bits.toNat cx)) (hfa.congr fun _ _ => by simp) (fun _ h _ => by simp at h)
    refine hfin _ _ (by simp only [n_pointSqr]; exact hna) hps (fun l hl => ?_)
    rw [hev _ _ hcx l (by lia), ← hXY, ← hc]


public theorem convAll3_digit (x : BigNat) (xo nx : USize) (hx) (y : BigNat) (yo ny : USize) (hy)
    (sq : Bool) (bits : UInt64) (bw : USize) (k : Nat) (half : USize) (hL h1) (r : Nat) (L3 : USize)
    (hL0 : 0 < L3.toNat)
    (hcn : ∀ i < r, (convPrime3 i x xo nx hx y yo ny hy sq bits bw k half hL h1).n = L3.toNat) (m : Nat) :
    ∀ res, m ≤ r → r * L3.toNat ≤ res.n → ∀ z,
      (convAll3 x xo nx hx y yo ny hy sq bits bw k half hL h1 r L3 res m).digit z =
        if (r - m) * L3.toNat ≤ z ∧ z < r * L3.toNat then
          (convPrime3 (z / L3.toNat) x xo nx hx y yo ny hy sq bits bw k half hL h1).digit (z % L3.toNat)
        else res.digit z := by
  induction m with
  | zero =>
    intro res _ _ z
    simp only [convAll3, Nat.sub_zero]
    rw [ite_eq_right (by lia)]
  | succ m ih =>
    intro res hm hn z
    have hsz := res.n_lt_size'
    generalize hLd : L3.toNat = L at *
    have hq : (r - (m + 1) + 1) * L = (r - (m + 1)) * L + L := Nat.succ_mul _ _
    rw [show r - (m + 1) + 1 = r - m by lia] at hq
    have hrq : (r - m) * L ≤ r * L := Nat.mul_le_mul_right _ (by lia)
    have ho : (USize.ofNat (r - (m + 1)) * L3).toNat = (r - (m + 1)) * L := by
      rw [usize_ofNat_mul _ _ (by rw [hLd]; lia), hLd]
    have hcp := hcn (r - (m + 1)) (by lia)
    simp only [convAll3]
    rw [ih _ (by lia) (by simp only [n_copyInto]; lia) z,
      copyInto_digit _ _ _ _ (by rw [ho, hcp]; lia), ho, hcp, USize.toNat_zero, Nat.add_zero]
    by_cases h1 : (r - m) * L ≤ z ∧ z < r * L
    · rw [ite_eq_left h1, ite_eq_left (by lia)]
    · rw [ite_eq_right h1]
      by_cases h2 : (r - (m + 1)) * L ≤ z ∧ z < (r - (m + 1)) * L + L
      · rw [ite_eq_left h2, ite_eq_left (by lia)]
        have hd : z / L = r - (m + 1) := by
          apply Nat.div_eq_of_lt_le h2.1; rw [Nat.succ_mul]; exact h2.2
        rw [hd, Nat.mod_def, hd, Nat.mul_comm]
      · rw [ite_eq_right h2, ite_eq_right (by lia)]

public theorem n_convAll3 (x : BigNat) (xo nx : USize) (hx) (y : BigNat) (yo ny : USize) (hy)
    (sq : Bool) (bits : UInt64) (bw : USize) (k : Nat) (half : USize) (hL h1) (r : Nat) (L3 : USize)
    (res : BigNat) (m : Nat) :
    (convAll3 x xo nx hx y yo ny hy sq bits bw k half hL h1 r L3 res m).n = res.n := by
  induction m generalizing res with
  | zero => rfl
  | succ m ih => simp only [convAll3, ih, n_copyInto]

end Lean.Runtime.Big
