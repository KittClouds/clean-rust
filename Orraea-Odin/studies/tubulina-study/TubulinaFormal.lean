/-
  TUBULINA Formal Verification Suite (`TubulinaFormal.lean`)
  Pure Lean 4 (Init core only; zero Mathlib imports, zero sorry, zero extra axioms).
  Formalizes core topological, algebraic, informational, and scaling invariants
  of `Orraea-Odin/tubulina` (v1) and `Orraea-Odin/tubulina-v2` (v2).
-/

namespace TubulinaStudy

/-! ## 1. Helical 3-Start Seam Bipartite Coloring Theorem -/

/-- Bipartite group index `(p + z) % 2` on a cylinder of protofilaments `p` and height `z`. -/
def helixGroup (p z : Nat) : Nat := (p + z) % 2

/-- Across the seam `p = 12 → 0` with `Δz = +3` mod `64`, the bipartite color strictly flips. -/
theorem tubulina_seam_flips_color (z : Nat) :
    helixGroup 0 ((z + 3) % 64) ≠ helixGroup 12 z := by
  unfold helixGroup
  omega

/-- Without the seam shift (`Δz = 0`), `p = 12` and `p = 0` share the SAME bipartite color. -/
theorem no_seam_breaks_bipartite (z : Nat) :
    helixGroup 0 z = helixGroup 12 z := by
  unfold helixGroup
  omega

private theorem mod_two_m_mod_two (x m : Nat) : (x % (2 * m)) % 2 = x % 2 := by
  have hdiv : 2 ∣ 2 * m := ⟨m, rfl⟩
  exact Nat.mod_mod_of_dvd x hdiv

/-- Generalized Cylinder Helical Seam Bipartite Criterion:
    On any `N`-protofilament cylinder (`N ≥ 1`) with even circumference `H = 2 * m > 0`
    and seam shift `s`, the seam edge `(N - 1, z) ↔ (0, (z + s) % H)` flips `(p + z) % 2`
    if and only if `N % 2 = s % 2`. -/
theorem general_helix_bipartite_iff (N s m z : Nat) (hN : N ≥ 1) (_hm : m > 0) :
    (helixGroup 0 ((z + s) % (2 * m)) ≠ helixGroup (N - 1) z) ↔ (N % 2 = s % 2) := by
  unfold helixGroup
  rw [Nat.zero_add, mod_two_m_mod_two (z + s) m]
  omega

/-! ## 2. Universal Checkerboard Feistel Involution (All 65,536 Rules Reversible) -/

section FeistelCA

def substep {α : Type} (color : α → Bool)
    (rule : α → (α → Bool) → Bool) (phase : Bool) (S : α → Bool) : α → Bool :=
  fun c => if color c == phase then Bool.xor (S c) (rule c S) else S c

theorem checkerboard_substep_involution {α : Type} (color : α → Bool)
    (rule : α → (α → Bool) → Bool)
    (h_bipartite : ∀ c S T, (∀ d, color d ≠ color c → S d = T d) → rule c S = rule c T)
    (phase : Bool) (S : α → Bool) :
    substep color rule phase (substep color rule phase S) = S := by
  funext c
  unfold substep
  by_cases hc : color c == phase
  · simp only [hc, ↓reduceIte]
    have h_rule_eq :
        rule c (fun d => if (color d == phase) = true then Bool.xor (S d) (rule d S) else S d) = rule c S := by
      apply h_bipartite
      intro d hd
      have hphase : (color d == phase) = false := by
        cases hcd : color d <;> cases hcp : color c <;> cases hp : phase <;> simp_all
      simp [hphase]
    rw [h_rule_eq]
    cases S c <;> cases rule c S <;> rfl
  · simp only [hc, Bool.false_eq_true, ↓reduceIte]

def caRun {α : Type} (color : α → Bool) (rule : α → (α → Bool) → Bool) : Nat → (α → Bool) → (α → Bool)
  | 0, S => S
  | t + 1, S => substep color rule true (substep color rule false (caRun color rule t S))

def caUnrun {α : Type} (color : α → Bool) (rule : α → (α → Bool) → Bool) : Nat → (α → Bool) → (α → Bool)
  | 0, S => S
  | t + 1, S => caUnrun color rule t (substep color rule false (substep color rule true S))

theorem ca_run_unrun_exact {α : Type} (color : α → Bool)
    (rule : α → (α → Bool) → Bool)
    (h_bipartite : ∀ c S T, (∀ d, color d ≠ color c → S d = T d) → rule c S = rule c T) :
    ∀ (t : Nat) (S : α → Bool), caUnrun color rule t (caRun color rule t S) = S := by
  intro t
  induction t with
  | zero => intro S; rfl
  | succ t ih =>
    intro S
    simp only [caRun, caUnrun]
    rw [checkerboard_substep_involution color rule h_bipartite true]
    rw [checkerboard_substep_involution color rule h_bipartite false]
    exact ih S

end FeistelCA

/-! ## 3. Exact 2 B/tick Syndrome Decoding & Same-Tick Collision Rejection (`tb2.note_of`) -/

section SyndromeLog

def latticeNoteAux (S : Nat → Bool) : Nat → (Nat × Bool)
  | 0 => (0, false)
  | n + 1 =>
    let (px, par) := latticeNoteAux S n
    if S n then (px ^^^ n, !par) else (px, par)

def flipCell (k : Nat) (S : Nat → Bool) : Nat → Bool :=
  fun i => if i = k then !S i else S i

private theorem nat_xor_cancel_right (a b : Nat) : (a ^^^ b) ^^^ b = a := by
  rw [Nat.xor_assoc, Nat.xor_self, Nat.xor_zero]

theorem syndrome_flip_prefix (S : Nat → Bool) (k n : Nat) :
    latticeNoteAux (flipCell k S) n =
      let (px, par) := latticeNoteAux S n
      if k < n then (px ^^^ k, !par) else (px, par) := by
  induction n with
  | zero => simp [latticeNoteAux]
  | succ n ih =>
    simp only [latticeNoteAux, ih]
    by_cases hkn : k < n
    · have hkn1 : k < n + 1 := Nat.lt_trans hkn (Nat.lt_succ_self n)
      have hne : n ≠ k := Nat.ne_of_gt hkn
      have hf : flipCell k S n = S n := by simp [flipCell, hne]
      rw [hf]
      cases hSn : S n <;> simp [hkn, hkn1]
      · rw [← Nat.xor_assoc, Nat.xor_comm (latticeNoteAux S n).fst k, Nat.xor_assoc,
            Nat.xor_comm k n, ← Nat.xor_assoc, Nat.xor_comm _ k]
    · by_cases heq : k = n
      · subst heq
        have hf : flipCell k S k = !S k := by simp [flipCell]
        rw [hf]
        have hnotlt : ¬ (k < k) := Nat.lt_irrefl k
        have hlt1 : k < k + 1 := Nat.lt_succ_self k
        simp only [hnotlt, ↓reduceIte, hlt1]
        cases hSk : S k <;> simp [nat_xor_cancel_right]
      · have hnot1 : ¬ (k < n + 1) := by omega
        have hf : flipCell k S n = S n := by simp [flipCell, Ne.symm heq]
        rw [hf]
        simp [hkn, hnot1]

theorem syndrome_single_flip_exact (S : Nat → Bool) (k : Nat) (hk : k < 832) :
    let (px0, par0) := latticeNoteAux S 832
    let (px1, par1) := latticeNoteAux (flipCell k S) 832
    (par0 != par1) = true ∧ (px0 ^^^ px1) = k := by
  have h := syndrome_flip_prefix S k 832
  simp only [hk, ↓reduceIte] at h
  generalize hnote : latticeNoteAux S 832 = p0 at h ⊢
  rcases p0 with ⟨px0, par0⟩
  rw [h]
  constructor
  · cases par0 <;> rfl
  · rw [Nat.xor_comm, nat_xor_cancel_right]

theorem syndrome_double_flip_parity_blocked (S : Nat → Bool) (k1 k2 : Nat)
    (hk1 : k1 < 832) (hk2 : k2 < 832) :
    let (_, par0) := latticeNoteAux S 832
    let (_, par2) := latticeNoteAux (flipCell k2 (flipCell k1 S)) 832
    (par0 != par2) = false := by
  have h1 := syndrome_flip_prefix S k1 832
  have h2 := syndrome_flip_prefix (flipCell k1 S) k2 832
  simp only [hk1, hk2, ↓reduceIte] at h1 h2
  generalize hnote0 : latticeNoteAux S 832 = p0 at h1 ⊢
  rcases p0 with ⟨px0, par0⟩
  rw [h2, h1]
  cases par0 <;> rfl

end SyndromeLog

/-! ## 4. Universal SSH Seam Zero Mode (`tb2.seam_mode`) for ALL Integer Bonds -/

section SSHZeroMode

abbrev Gauss := Int × Int

def gAdd (x y : Gauss) : Gauss := (x.1 + y.1, x.2 + y.2)
def gMul (x y : Gauss) : Gauss := (x.1 * y.1 - x.2 * y.2, x.1 * y.2 + x.2 * y.1)
def gConj (x : Gauss) : Gauss := (x.1, -x.2)

def seamPsi (b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s : Int) (j : Nat) : Gauss :=
  match j with
  | 0  => ( b1 * b3 * b5 * b7 * b9 * b11, 0)
  | 1  => (0,  s * b2 * b4 * b6 * b8 * b10)
  | 2  => (-b0 * b3 * b5 * b7 * b9 * b11, 0)
  | 3  => (0, -s * b1 * b4 * b6 * b8 * b10)
  | 4  => ( b0 * b2 * b5 * b7 * b9 * b11, 0)
  | 5  => (0,  s * b1 * b3 * b6 * b8 * b10)
  | 6  => (-b0 * b2 * b4 * b7 * b9 * b11, 0)
  | 7  => (0, -s * b1 * b3 * b5 * b8 * b10)
  | 8  => ( b0 * b2 * b4 * b6 * b9 * b11, 0)
  | 9  => (0,  s * b1 * b3 * b5 * b7 * b10)
  | 10 => (-b0 * b2 * b4 * b6 * b8 * b11, 0)
  | 11 => (0, -s * b1 * b3 * b5 * b7 * b9)
  | 12 => ( b0 * b2 * b4 * b6 * b8 * b10, 0)
  | _  => (0, 0)

def sshBond (b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s : Int) (j : Nat) : Gauss :=
  match j with
  | 0 => (b0, 0) | 1 => (b1, 0) | 2 => (b2, 0) | 3 => (b3, 0)
  | 4 => (b4, 0) | 5 => (b5, 0) | 6 => (b6, 0) | 7 => (b7, 0)
  | 8 => (b8, 0) | 9 => (b9, 0) | 10 => (b10, 0) | 11 => (b11, 0)
  | _ => (0, -s)

def sshApplySite (b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s : Int) (j : Nat) : Gauss :=
  let prev := (j + 12) % 13
  let next := (j + 1) % 13
  let bond := sshBond b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s
  let psi  := seamPsi b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s
  gAdd (gMul (bond prev) (psi prev)) (gMul (gConj (bond j)) (psi next))

private theorem int_neg_mul_add_eq_zero (x y : Int) (h : x = y) : -x + y = 0 := by omega
private theorem int_add_neg_mul_eq_zero (x y : Int) (h : x = y) : x + -y = 0 := by omega

/-- Universal SSH Seam Zero Mode Theorem:
    For EVERY integer bond sequence `(b0..b11) ∈ ℤ¹²` and EVERY seam imaginary weight `i*s`,
    `tb2.seam_mode` is annihilated identically on ALL 13 ring sites (`j : Fin 13`). -/
theorem ssh13_zero_mode_all_sites (b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s : Int)
    (j : Fin 13) :
    sshApplySite b0 b1 b2 b3 b4 b5 b6 b7 b8 b9 b10 b11 s j.val = (0, 0) := by
  rcases j with ⟨j, hj⟩
  rcases (show j = 0 ∨ j = 1 ∨ j = 2 ∨ j = 3 ∨ j = 4 ∨ j = 5 ∨ j = 6 ∨
               j = 7 ∨ j = 8 ∨ j = 9 ∨ j = 10 ∨ j = 11 ∨ j = 12 by omega) with
    rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl | rfl
  all_goals
    simp only [sshApplySite, sshBond, seamPsi, gAdd, gMul, gConj]
    simp only [Int.mul_zero, Int.zero_mul, Int.zero_sub, Int.sub_zero, Int.add_zero, Int.zero_add,
               Int.neg_zero, Int.neg_neg, Int.neg_mul, Int.mul_neg]
    first
    | (apply congrArg (Prod.mk 0); first | (apply int_neg_mul_add_eq_zero; ac_rfl) | (apply int_add_neg_mul_eq_zero; ac_rfl))
    | (apply congrArg (fun t => (t, (0 : Int))); first | (apply int_neg_mul_add_eq_zero; ac_rfl) | (apply int_add_neg_mul_eq_zero; ac_rfl))

end SSHZeroMode

/-! ## 5. Exact `ℤ[ζ₈, 1/√2]` Waveguide Coin & Phase-Shift Norm Invariance -/

section WaveguideNorm

abbrev Octava := Int × Int × Int × Int

def octNormU (x : Octava) : Int :=
  x.1 * x.1 + x.2.1 * x.2.1 + x.2.2.1 * x.2.2.1 + x.2.2.2 * x.2.2.2

def octNormV (x : Octava) : Int :=
  x.1 * x.2.1 - x.1 * x.2.2.2 + x.2.1 * x.2.2.1 + x.2.2.1 * x.2.2.2

def octAdd (x y : Octava) : Octava :=
  (x.1 + y.1, x.2.1 + y.2.1, x.2.2.1 + y.2.2.1, x.2.2.2 + y.2.2.2)

def octSub (x y : Octava) : Octava :=
  (x.1 - y.1, x.2.1 - y.2.1, x.2.2.1 - y.2.2.1, x.2.2.2 - y.2.2.2)

def octMulZeta1 (x : Octava) : Octava :=
  (-x.2.2.2, x.1, x.2.1, x.2.2.1)

/-- Multiplication by `ζ = e^{iπ/4}` leaves BOTH components `(u, v)` of `|x|² = u + v√2` invariant. -/
theorem oct_mul_zeta1_norm_invariant (x : Octava) :
    octNormU (octMulZeta1 x) = octNormU x ∧ octNormV (octMulZeta1 x) = octNormV x := by
  rcases x with ⟨a, b, c, d⟩
  simp only [octMulZeta1, octNormU, octNormV]
  constructor
  · rw [Int.neg_mul_neg]; ac_rfl
  · simp only [Int.neg_mul, Int.mul_neg, Int.sub_eq_add_neg, Int.neg_neg]
    rw [Int.mul_comm d a, Int.mul_comm d c]
    ac_rfl

/-- Exact squared-norm preservation `(a+b, a-b)` for the waveguide Hadamard coin over `ℤ[ζ₈]`:
    `|a + b|² + |a - b|² = 2(|a|² + |b|²)` in BOTH components `u` and `v` (`√2` part)! -/
theorem oct_coin_norm_conservation (a b : Octava) :
    octNormU (octAdd a b) + octNormU (octSub a b) = 2 * (octNormU a + octNormU b) ∧
    octNormV (octAdd a b) + octNormV (octSub a b) = 2 * (octNormV a + octNormV b) := by
  rcases a with ⟨a0, a1, a2, a3⟩
  rcases b with ⟨b0, b1, b2, b3⟩
  simp only [octAdd, octSub, octNormU, octNormV]
  constructor
  · simp only [Int.add_mul, Int.mul_add, Int.sub_mul, Int.mul_sub]
    omega
  · simp only [Int.add_mul, Int.mul_add, Int.sub_mul, Int.mul_sub]
    omega

end WaveguideNorm

/-! ## 6. CaMKII Readout Dominance (`any` vs `vote`) & Exact `gain = 2%` Phase Transition -/

section CaMKIIReadout

def saysSet3 (p : Int) (any : Bool) : Int :=
  let q := 100 - p
  p * p * p + 3 * p * p * q + (if any then 3 * p * q * q else 0)

def bitError3 (loss gain : Int) (any : Bool) : Int :=
  1000000 - saysSet3 (100 - loss) any + saysSet3 gain any

/-- Exact closed form at `gain = 0` (`p_gain = 0`): `any` error is `loss^3`,
    whereas 2-of-3 `vote` error is `loss^2 * (300 - 2 * loss)`. -/
theorem camkii_pure_loss_closed_form (loss : Int) :
    bitError3 loss 0 true = loss * loss * loss ∧
    bitError3 loss 0 false = loss * loss * (300 - 2 * loss) := by
  simp only [bitError3, saysSet3, ↓reduceIte]
  have hz1 : (100 - (0 : Int)) = 100 := by omega
  have hz2 : (0 : Int) * 0 * 0 + 3 * 0 * 0 * 100 + 3 * 0 * 100 * 100 = 0 := by omega
  have hz3 : (0 : Int) * 0 * 0 + 3 * 0 * 0 * 100 + 0 = 0 := by omega
  rw [hz1, hz2, hz3, Int.add_zero, Int.add_zero]
  set p := 100 - loss
  have hq : 100 - p = loss := by omega
  rw [hq]
  have hp1 : p * p = 10000 - 200 * loss + loss * loss := by
    have : p = 100 - loss := rfl
    rw [this]
    simp only [Int.sub_mul, Int.mul_sub]
    rw [show loss * 100 = 100 * loss by exact Int.mul_comm loss 100]
    omega
  have hp3 : p * p * p = 1000000 - 30000 * loss + 300 * (loss * loss) - loss * loss * loss := by
    rw [hp1]
    have hpdef : p = 100 - loss := rfl
    conv_lhs => rhs; rw [hpdef]
    simp only [Int.add_mul, Int.sub_mul, Int.mul_sub, Int.mul_add]
    rw [show (200 * loss) * 100 = 20000 * loss by rw [Int.mul_comm _ 100, ← Int.mul_assoc]; rfl]
    rw [show (200 * loss) * loss = 200 * (loss * loss) by exact Int.mul_assoc 200 loss loss]
    rw [show (loss * loss) * 100 = 100 * (loss * loss) by exact Int.mul_comm _ 100]
    omega
  have hp2q : 3 * p * p * loss = 30000 * loss - 600 * (loss * loss) + 3 * (loss * loss * loss) := by
    rw [Int.mul_assoc 3 p p, hp1]
    simp only [Int.add_mul, Int.sub_mul, Int.mul_add, Int.mul_sub]
    rw [show 3 * (200 * loss) * loss = 600 * (loss * loss) by
      rw [← Int.mul_assoc 3 200 loss, Int.mul_assoc 600 loss loss]]
    rw [show 3 * (loss * loss) * loss = 3 * (loss * loss * loss) by exact Int.mul_assoc 3 (loss * loss) loss]
    rw [show (3 * 10000 : Int) * loss = 30000 * loss by rfl]
    omega
  have hpq2 : 3 * p * loss * loss = 300 * (loss * loss) - 3 * (loss * loss * loss) := by
    rw [Int.mul_assoc (3 * p) loss loss]
    have hpdef : p = 100 - loss := rfl
    rw [hpdef]
    simp only [Int.sub_mul, Int.mul_sub]
    rw [show (3 * 100 : Int) * (loss * loss) = 300 * (loss * loss) by rfl]
    rw [show 3 * loss * (loss * loss) = 3 * (loss * loss * loss) by exact Int.mul_assoc 3 loss (loss * loss)]
    omega
  have hloss_rhs : loss * loss * (300 - 2 * loss) = 300 * (loss * loss) - 2 * (loss * loss * loss) := by
    simp only [Int.mul_sub]
    rw [Int.mul_comm (loss * loss) 300]
    rw [show (loss * loss) * (2 * loss) = 2 * (loss * loss * loss) by
      rw [Int.mul_comm (loss * loss) (2 * loss), Int.mul_assoc 2 loss (loss * loss),
          Int.mul_comm loss (loss * loss), ← Int.mul_assoc loss loss loss]]
    rfl
  rw [hp3, hp2q, hpq2, hloss_rhs]
  constructor <;> omega

theorem camkii_any_strictly_beats_vote_pure_loss (loss : Int) (h0 : 0 < loss) (h100 : loss < 100) :
    bitError3 loss 0 true < bitError3 loss 0 false := by
  have hcf := camkii_pure_loss_closed_form loss
  rw [hcf.1, hcf.2]
  have hpos : 0 < loss * loss := Int.mul_pos h0 h0
  have hgap : loss < 300 - 2 * loss := by omega
  exact Int.mul_lt_mul_of_pos_left hgap hpos

theorem camkii_gain_two_crossover :
    bitError3 15 0 true = 3375 ∧ bitError3 15 0 false = 60750 ∧
    bitError3 15 1 true = 33076 ∧ bitError3 15 1 false = 61048 ∧
    bitError3 15 2 true = 62183 ∧ bitError3 15 2 false = 61934 ∧
    bitError3 15 1 true < bitError3 15 1 false ∧
    bitError3 15 2 false < bitError3 15 2 true := by
  decide

end CaMKIIReadout

/-! ## 7. V1 vs V2 Seam-Switch Phase Disambiguation (`tb2.ports_after_lap`) -/

section SeamSwitch

def portsAfterLap (seamR turn : Nat) (recorded : Bool) : Int × Int :=
  if recorded then (2, 2)
  else match (2 * seamR + turn) % 8 with
    | 0 => (4, 0)
    | 4 => (0, 4)
    | _ => (2, 2)

theorem seam_switch_v1_degenerate :
    portsAfterLap 1 0 false = (2, 2) ∧
    portsAfterLap 3 0 false = (2, 2) ∧
    portsAfterLap 0 0 true = (2, 2) := by
  decide

theorem seam_switch_v2_separates_all :
    let readout (r : Nat) (rec : Bool) := (portsAfterLap r 0 rec, portsAfterLap r 2 rec)
    readout 0 false = ((4, 0), (2, 2)) ∧
    readout 1 false = ((2, 2), (0, 4)) ∧
    readout 2 false = ((0, 4), (2, 2)) ∧
    readout 3 false = ((2, 2), (4, 0)) ∧
    readout 0 true  = ((2, 2), (2, 2)) := by
  decide

end SeamSwitch

/-! ## 8. TRP Superradiance Shared-Excitation Overlap (`tb.shared_survival`) -/

section TRPSuperradiance

def trpDoubleSum (k h : Nat) : Nat :=
  (List.range k).foldl (fun acc i =>
    acc + (List.range k).foldl (fun a2 j =>
      a2 + (if i == j || (i >= h && j >= h) then 1 else 0)) 0) 0

theorem trp16_survival_all_hits :
    ∀ h : Fin 17, trpDoubleSum 16 h.val = (16 - h.val) * (16 - h.val) + h.val := by
  decide

end TRPSuperradiance

end TubulinaStudy
