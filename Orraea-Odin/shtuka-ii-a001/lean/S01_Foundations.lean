-- Absolute Shtuka II · Stage S01: Formal Foundations
-- Zero external imports (pure Lean 4 core).
-- Proves:
--   1. Arbitrary-width acyclic triangular nonlinear bijection (y_i = x_i xor (x_{i-1} && x_{i-2}), i >= 2)
--   2. The Normalizer Theorem (P^{-1} D P = D <-> H_{DP} = H_{PD}), finite-order one-sided corollary,
--      and non-normal overlap witness
--   3. Observational Quotient & Identifiability (no transcript-only rule separates observationally
--      equivalent hypotheses; normalizer implies order unidentifiability; restricted channel witness)
--   4. Viable-Domain Expansion & Order-Dependent Computational Enablement (definitions + strict
--      non-vacuity & non-universality proof obligations)

namespace ShtukaII.S01

-- ============================================================================
-- 1. Arbitrary-Width Acyclic Triangular Nonlinear Bijection
-- ============================================================================

private theorem xor_cancel_right (a b : Bool) : xor (xor a b) b = a := by
  cases a <;> cases b <;> rfl

/-- Forward triangular nonlinear cascade of arbitrary finite width `w`:
    preserves bits 0 and 1, and for i >= 2 sets y_i = x_i XOR (x_{i-1} AND x_{i-2}). -/
def triFwd {w : Nat} (x : Fin w → Bool) (i : Fin w) : Bool :=
  if h : 2 ≤ i.val then
    xor (x i) (x ⟨i.val - 1, Nat.lt_trans (Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)) i.isLt⟩ &&
               x ⟨i.val - 2, Nat.lt_trans (Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)) i.isLt⟩)
  else
    x i

/-- Sequential inverse recovered by strong recursion on index `k < w`. -/
def triInvAux {w : Nat} (y : Fin w → Bool) : (k : Nat) → k < w → Bool
  | k, hk =>
    if h : 2 ≤ k then
      let h1 : k - 1 < k := Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)
      let h2 : k - 2 < k := Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)
      xor (y ⟨k, hk⟩) (triInvAux y (k - 1) (Nat.lt_trans h1 hk) &&
                       triInvAux y (k - 2) (Nat.lt_trans h2 hk))
    else
      y ⟨k, hk⟩
termination_by k => k

def triInv {w : Nat} (y : Fin w → Bool) (i : Fin w) : Bool :=
  triInvAux y i.val i.isLt

private theorem triInvAux_triFwd {w : Nat} (x : Fin w → Bool) :
    ∀ (k : Nat) (hk : k < w), triInvAux (triFwd x) k hk = x ⟨k, hk⟩ := by
  intro k
  induction k using Nat.strongRecOn with
  | ind k ih =>
    intro hk
    unfold triInvAux
    by_cases h : 2 ≤ k
    · simp only [h, ↓reduceDIte]
      have h1 : k - 1 < k := Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)
      have h2 : k - 2 < k := Nat.sub_lt (Nat.lt_of_lt_of_le (by decide) h) (by decide)
      rw [ih (k - 1) h1 (Nat.lt_trans h1 hk)]
      rw [ih (k - 2) h2 (Nat.lt_trans h2 hk)]
      unfold triFwd
      simp only [h, ↓reduceDIte]
      exact xor_cancel_right _ _
    · simp only [h, ↓reduceDIte]
      unfold triFwd
      simp only [h, ↓reduceDIte]

/-- Left inverse: `triInv (triFwd x) = x` for every finite width `w`. -/
theorem triInv_triFwd {w : Nat} (x : Fin w → Bool) : triInv (triFwd x) = x := by
  funext i
  exact triInvAux_triFwd x i.val i.isLt

/-- Right inverse: `triFwd (triInv y) = y` for every finite width `w`. -/
theorem triFwd_triInv {w : Nat} (y : Fin w → Bool) : triFwd (triInv y) = y := by
  funext i
  unfold triFwd triInv
  by_cases h : 2 ≤ i.val
  · simp only [h, ↓reduceDIte]
    conv => lhs; arg 1; unfold triInvAux
    simp only [h, ↓reduceDIte]
    exact xor_cancel_right _ _
  · simp only [h, ↓reduceDIte]
    conv => lhs; unfold triInvAux
    simp only [h, ↓reduceDIte]

/-- Exact bijectivity of `triFwd` for arbitrary finite width `w : Nat`. -/
theorem triFwd_bijective (w : Nat) : Function.Bijective (@triFwd w) := by
  constructor
  · intro x1 x2 h
    have hx := congrArg triInv h
    rw [triInv_triFwd, triInv_triFwd] at hx
    exact hx
  · intro y
    exact ⟨triInv y, triFwd_triInv y⟩

-- ============================================================================
-- 2. The Normalizer Theorem (P^{-1} D P = D <-> H_{DP} = H_{PD})
-- ============================================================================

def IsBijection {α : Type} (P Pinv : α → α) : Prop :=
  (∀ x, Pinv (P x) = x) ∧ (∀ x, P (Pinv x) = x)

/-- Hypothesis family H_{DP} = { D ∘ P : D ∈ 𝒟 }. -/
def H_DP {α : Type} (P : α → α) (𝒟 : (α → α) → Prop) (f : α → α) : Prop :=
  ∃ d, 𝒟 d ∧ f = fun x => d (P x)

/-- Hypothesis family H_{PD} = { P ∘ D : D ∈ 𝒟 }. -/
def H_PD {α : Type} (P : α → α) (𝒟 : (α → α) → Prop) (f : α → α) : Prop :=
  ∃ d, 𝒟 d ∧ f = fun x => P (d x)

/-- Conjugate membership: `d ∈ P^{-1} 𝒟 P` iff `P ∘ d ∘ P^{-1} ∈ 𝒟`. -/
def ConjMem {α : Type} (P Pinv : α → α) (𝒟 : (α → α) → Prop) (d : α → α) : Prop :=
  𝒟 (fun x => P (d (Pinv x)))

/-- Exact Normalizer Theorem:
    For any bijection `P` with inverse `Pinv`, `P^{-1} 𝒟 P = 𝒟` iff `H_{DP} = H_{PD}`. -/
theorem normalizer_iff_families_eq {α : Type} (P Pinv : α → α) (hP : IsBijection P Pinv)
    (𝒟 : (α → α) → Prop) :
    (∀ d, ConjMem P Pinv 𝒟 d ↔ 𝒟 d) ↔ (∀ f, H_DP P 𝒟 f ↔ H_PD P 𝒟 f) := by
  rcases hP with ⟨hLP, hRP⟩
  constructor
  · intro hNorm f
    constructor
    · rintro ⟨d, hd, rfl⟩
      refine ⟨fun x => Pinv (d (P x)), ?_, ?_⟩
      · apply (hNorm _).mp
        unfold ConjMem
        have heq : (fun x => P (Pinv (d (P (Pinv x))))) = d := by
          funext x; rw [hRP, hRP]
        rw [heq]; exact hd
      · funext x; rw [hRP]
    · rintro ⟨d, hd, rfl⟩
      refine ⟨fun x => P (d (Pinv x)), (hNorm d).mpr hd, ?_⟩
      funext x; rw [hLP]
  · intro hFam d
    constructor
    · intro hConj
      -- P ∘ d ∘ P^{-1} ∈ 𝒟, so (P ∘ d ∘ P^{-1}) ∘ P = P ∘ d ∈ H_DP = H_PD
      have hInDP : H_DP P 𝒟 (fun x => P (d x)) := by
        refine ⟨fun x => P (d (Pinv x)), hConj, ?_⟩
        funext x; rw [hLP]
      rcases (hFam _).mp hInDP with ⟨d', hd', hEq⟩
      have hdEq : d = d' := by
        funext x
        have hx := congrFun hEq x
        have hx' := congrArg Pinv hx
        simp only [hLP] at hx'
        exact hx'
      rw [hdEq]; exact hd'
    · intro hd
      -- d ∈ 𝒟, so P ∘ d ∈ H_PD = H_DP, giving d' ∈ 𝒟 with d' ∘ P = P ∘ d
      have hInPD : H_PD P 𝒟 (fun x => P (d x)) := ⟨d, hd, rfl⟩
      rcases (hFam _).mpr hInPD with ⟨d', hd', hEq⟩
      unfold ConjMem
      have hConjEq : (fun x => P (d (Pinv x))) = d' := by
        funext x
        have hx := congrFun hEq (Pinv x)
        simp only [hRP] at hx
        exact hx
      rw [hConjEq]; exact hd'

/-- Function iteration `iter f n x = f^[n](x)`. -/
def iter {α : Type} (f : α → α) : Nat → α → α
  | 0, x => x
  | n + 1, x => f (iter f n x)

private theorem iter_comm {α : Type} (f : α → α) : ∀ n x, iter f n (f x) = f (iter f n x)
  | 0, _ => rfl
  | n + 1, x => by simp only [iter, iter_comm f n x]

private theorem iter_add {α : Type} (f : α → α) : ∀ m n x, iter f (m + n) x = iter f m (iter f n x)
  | 0, _, _ => by simp [iter]
  | m + 1, n, x => by
    rw [Nat.succ_add]
    simp only [iter, iter_add f m n x]

/-- Finite-Order Normalizer Corollary:
    If `P` has finite order `m + 1` (`P^[m+1] = id`), then ONE-SIDED inclusion
    `P^{-1} 𝒟 P ⊆ 𝒟` already implies exact equality `P^{-1} 𝒟 P = 𝒟`. -/
theorem finite_order_normalizer_subset_eq {α : Type} (P : α → α) (m : Nat)
    (hOrd : ∀ x, iter P (m + 1) x = x) (𝒟 : (α → α) → Prop)
    (hSub : ∀ d, ConjMem P (iter P m) 𝒟 d → 𝒟 d) :
    ∀ d, ConjMem P (iter P m) 𝒟 d ↔ 𝒟 d := by
  have hPinv : IsBijection P (iter P m) := by
    constructor
    · intro x; rw [iter_comm]; exact hOrd x
    · intro x; exact hOrd x
  -- Pushing `d ↦ P d P^{-1}` forward preserves membership in reverse:
  -- Actually `hSub` says: `𝒟 (P ∘ d ∘ P^{-1}) → 𝒟 d`, i.e. `𝒟 g → 𝒟 (P^{-1} ∘ g ∘ P)`.
  have hStep : ∀ g, 𝒟 g → 𝒟 (fun x => iter P m (g (P x))) := by
    intro g hg
    apply hSub
    unfold ConjMem
    have heq : (fun x => P (iter P m (g (P (iter P m x))))) = g := by
      funext x; rw [hPinv.2, hPinv.2]
    rw [heq]; exact hg
  have hPow : ∀ k g, 𝒟 g → 𝒟 (fun x => iter (iter P m) k (g (iter P k x))) := by
    intro k
    induction k with
    | zero => intro g hg; exact hg
    | succ k ih =>
      intro g hg
      have h1 := hStep _ (ih g hg)
      have heq : (fun x => iter P m (iter (iter P m) k (g (iter P k (P x))))) =
                 (fun x => iter (iter P m) (k + 1) (g (iter P (k + 1) x))) := by
        funext x
        simp only [iter]
        rw [iter_comm P k x]
      rw [heq] at h1
      exact h1
  intro d
  constructor
  · exact hSub d
  · intro hd
    -- Apply `hPow m` to `d`: `iter (iter P m) m` = `P`, and `iter P m` = `P^{-1}`!
    have hm := hPow m d hd
    have hIterInv : ∀ k x, iter (iter P m) k (iter P k x) = x := by
      intro k
      induction k with
      | zero => intro x; rfl
      | succ k ihk =>
        intro x
        simp only [iter]
        rw [iter_comm (iter P m) k]
        rw [hPinv.1]
        exact ihk x
    -- Notice: iter (iter P m) m x = P x, since iter (iter P m) m (iter P m x) = x = iter P (m+1) x = P (iter P m x)
    have hMIsP : ∀ x, iter (iter P m) m x = P x := by
      intro x
      have h1 := hIterInv m (P x)
      rw [iter_comm P m x, hOrd x] at h1
      -- h1 : iter (iter P m) m x = P x
      exact h1
    unfold ConjMem
    have heq : (fun x => P (d (iter P m x))) = (fun x => iter (iter P m) m (d (iter P m x))) := by
      funext x; rw [hMIsP]
    rw [heq]; exact hm

/-- Non-normality does NOT guarantee disjointness: there exist bijection `P` and family `𝒟`
    where `P^{-1} 𝒟 P ≠ 𝒟` yet `H_DP` and `H_PD` overlap. -/
theorem nonnormal_overlap_witness :
    ∃ (P Pinv : Fin 3 → Fin 3) (𝒟 : (Fin 3 → Fin 3) → Prop),
      IsBijection P Pinv ∧
      (¬ ∀ d, ConjMem P Pinv 𝒟 d ↔ 𝒟 d) ∧
      (∃ f, H_DP P 𝒟 f ∧ H_PD P 𝒟 f) := by
  -- P = swap(0, 1), leaving 2 fixed
  let P : Fin 3 → Fin 3 := fun i =>
    match i with
    | ⟨0, _⟩ => ⟨1, by decide⟩
    | ⟨1, _⟩ => ⟨0, by decide⟩
    | ⟨2, _⟩ => ⟨2, by decide⟩
  -- 𝒟 = { id, c0 } where c0 is constant 0
  let c0 : Fin 3 → Fin 3 := fun _ => ⟨0, by decide⟩
  let 𝒟 : (Fin 3 → Fin 3) → Prop := fun d => d = id ∨ d = c0
  refine ⟨P, P, 𝒟, ?_, ?_, ?_⟩
  · constructor <;> (intro x; fin_cases x <;> rfl)
  · intro hNorm
    -- ConjMem P P 𝒟 c0 ↔ 𝒟 c0, wait: P (c0 (P x)) = P 0 = 1 ≠ 0, so P ∘ c0 ∘ P = const 1 ∉ 𝒟!
    have hc0 : 𝒟 c0 := Or.inr rfl
    have hBad := (hNorm c0).mpr hc0
    unfold ConjMem at hBad
    rcases hBad with hId | hC0
    · have h0 := congrFun hId ⟨0, by decide⟩
      exact absurd h0 (by decide)
    · have h0 := congrFun hC0 ⟨0, by decide⟩
      exact absurd h0 (by decide)
  · -- Overlap at f = P: id ∘ P = P = P ∘ id!
    refine ⟨P, ⟨id, Or.inl rfl, rfl⟩, ⟨id, Or.inl rfl, rfl⟩⟩

-- ============================================================================
-- 3. Observational Quotient & Identifiability
-- ============================================================================

def ObsEquiv {H Q A : Type} (O : H → Q → A) (h1 h2 : H) : Prop :=
  ∀ q, O h1 q = O h2 q

theorem obs_equiv_refl {H Q A : Type} (O : H → Q → A) (h : H) : ObsEquiv O h h :=
  fun _ => rfl

theorem obs_equiv_symm {H Q A : Type} (O : H → Q → A) {h1 h2 : H}
    (h : ObsEquiv O h1 h2) : ObsEquiv O h2 h1 :=
  fun q => (h q).symm

theorem obs_equiv_trans {H Q A : Type} (O : H → Q → A) {h1 h2 h3 : H}
    (h12 : ObsEquiv O h1 h2) (h23 : ObsEquiv O h2 h3) : ObsEquiv O h1 h3 :=
  fun q => Eq.trans (h12 q) (h23 q)

/-- Fundamental Observational Identifiability Limit:
    No transcript-only decision rule can distinguish observationally equivalent hypotheses. -/
theorem no_decision_separates_obs_equiv {H Q A R : Type} (O : H → Q → A)
    (decideFn : (Q → A) → R) {h1 h2 : H} (heq : ObsEquiv O h1 h2) :
    decideFn (O h1) = decideFn (O h2) := by
  have hfun : O h1 = O h2 := funext heq
  rw [hfun]

/-- Observable family induced by a hypothesis family `ℋ` through channel `O`. -/
def ObsFamily {H Q A : Type} (O : H → Q → A) (ℋ : H → Prop) (t : Q → A) : Prop :=
  ∃ h, ℋ h ∧ O h = t

/-- If `P` normalizes `𝒟`, then for EVERY observation channel `O` over maps,
    the observable families of `H_DP` and `H_PD` are identical (order is unidentifiable). -/
theorem order_unidentifiable_under_normalizer {α Q A : Type} (P Pinv : α → α)
    (hP : IsBijection P Pinv) (𝒟 : (α → α) → Prop) (O : (α → α) → Q → A)
    (hNorm : ∀ d, ConjMem P Pinv 𝒟 d ↔ 𝒟 d) :
    ∀ t, ObsFamily O (H_DP P 𝒟) t ↔ ObsFamily O (H_PD P 𝒟) t := by
  have hFam := (normalizer_iff_families_eq P Pinv hP 𝒟).mp hNorm
  intro t
  constructor
  · rintro ⟨f, hf, rfl⟩; exact ⟨f, (hFam f).mp hf, rfl⟩
  · rintro ⟨f, hf, rfl⟩; exact ⟨f, (hFam f).mpr hf, rfl⟩

/-- Restricted observation channels can erase real distinctions between distinct maps. -/
theorem restricted_channel_erases_distinction :
    ∃ (f1 f2 : Bool → Bool) (O : (Bool → Bool) → Unit → Bool),
      f1 ≠ f2 ∧ ObsEquiv O f1 f2 := by
  let f1 : Bool → Bool := fun _ => false
  let f2 : Bool → Bool := fun b => b
  let O : (Bool → Bool) → Unit → Bool := fun f _ => f false
  refine ⟨f1, f2, O, ?_, ?_⟩
  · intro h
    have ht := congrFun h true
    exact absurd ht (by decide)
  · intro _; rfl

-- ============================================================================
-- 4. Viable-Domain Expansion & Order-Dependent Computational Enablement
-- ============================================================================

def ViableDomain {F W : Type} (Q : F → W → Nat) (tau : Nat) (f : F) (w : W) : Prop :=
  Q f w ≥ tau

/-- Strict viable-domain expansion: `fg` covers every world viable for `f` or `g`,
    AND conquers at least one world where NEITHER `f` nor `g` is viable alone. -/
def StrictViableExpansion {F W : Type} (Q : F → W → Nat) (tau : Nat) (f g fg : F) : Prop :=
  (∀ w, ViableDomain Q tau f w ∨ ViableDomain Q tau g w → ViableDomain Q tau fg w) ∧
  (∃ w, ViableDomain Q tau fg w ∧ ¬ ViableDomain Q tau f w ∧ ¬ ViableDomain Q tau g w)

/-- Strict viable-domain expansion is non-vacuously achievable (witness). -/
theorem strict_viable_expansion_witness :
    ∃ (Q : Fin 3 → Fin 3 → Nat),
      StrictViableExpansion Q 70 ⟨0, by decide⟩ ⟨1, by decide⟩ ⟨2, by decide⟩ := by
  -- 0 = Vein (80, 6, 3), 1 = Chiralia (80, 80, 3), 2 = Hybrid (80, 80, 72)
  let Q : Fin 3 → Fin 3 → Nat := fun f w =>
    match f.val, w.val with
    | 0, 0 => 80 | 0, 1 => 6  | 0, 2 => 3
    | 1, 0 => 80 | 1, 1 => 80 | 1, 2 => 3
    | 2, 0 => 80 | 2, 1 => 80 | 2, 2 => 72
    | _, _ => 0
  refine ⟨Q, ?_, ?_⟩
  · intro w _
    fin_cases w <;> decide
  · refine ⟨⟨2, by decide⟩, by decide, by decide, by decide⟩

/-- Viable-domain expansion is NOT universal (proof obligation, not a free theorem). -/
theorem viable_expansion_not_universal :
    ∃ (Q : Fin 3 → Fin 2 → Nat),
      ¬ StrictViableExpansion Q 70 ⟨0, by decide⟩ ⟨1, by decide⟩ ⟨2, by decide⟩ := by
  let Q : Fin 3 → Fin 2 → Nat := fun f w =>
    match f.val, w.val with
    | 0, 0 => 80 | 0, 1 => 10
    | 1, 0 => 10 | 1, 1 => 80
    | 2, 0 => 50 | 2, 1 => 50
    | _, _ => 0
  refine ⟨Q, ?_⟩
  rintro ⟨hCov, _⟩
  have h0 := hCov ⟨0, by decide⟩ (Or.inl (by decide))
  exact absurd h0 (by decide)

/-- Order-dependent computational enablement:
    neither `id`, `P`, `F`, nor `P ∘ F` reaches threshold `tau`, yet `F ∘ P` does. -/
def OrderDependentEnablement {α : Type} (Q : (α → α) → Nat) (P F : α → α) (tau : Nat) : Prop :=
  Q id < tau ∧ Q P < tau ∧ Q F < tau ∧
  Q (fun x => P (F x)) < tau ∧ Q (fun x => F (P x)) ≥ tau

/-- Concrete witness of order-dependent computational enablement on `Fin 3`. -/
theorem order_dependent_enablement_witness :
    ∃ (Q : (Fin 3 → Fin 3) → Nat) (P F : Fin 3 → Fin 3),
      OrderDependentEnablement Q P F 10 := by
  -- P = cycle (0->1->2->0), F = swap (0<->1)
  -- (F ∘ P)(0) = F(1) = 0, (F ∘ P)(1) = F(2) = 2, (F ∘ P)(2) = F(0) = 1
  -- (P ∘ F)(0) = P(1) = 2, (P ∘ F)(1) = P(0) = 1, (P ∘ F)(2) = P(2) = 0
  -- Target map is exactly `F ∘ P`!
  let P : Fin 3 → Fin 3 := fun i =>
    match i with
    | ⟨0, _⟩ => ⟨1, by decide⟩
    | ⟨1, _⟩ => ⟨2, by decide⟩
    | ⟨2, _⟩ => ⟨0, by decide⟩
  let F : Fin 3 → Fin 3 := fun i =>
    match i with
    | ⟨0, _⟩ => ⟨1, by decide⟩
    | ⟨1, _⟩ => ⟨0, by decide⟩
    | ⟨2, _⟩ => ⟨2, by decide⟩
  let target : Fin 3 → Fin 3 := fun x => F (P x)
  let Q : (Fin 3 → Fin 3) → Nat := fun g =>
    (if g ⟨0, by decide⟩ == target ⟨0, by decide⟩ then 4 else 0) +
    (if g ⟨1, by decide⟩ == target ⟨1, by decide⟩ then 4 else 0) +
    (if g ⟨2, by decide⟩ == target ⟨2, by decide⟩ then 4 else 0)
  refine ⟨Q, P, F, ?_, ?_, ?_, ?_, ?_⟩ <;> decide

end ShtukaII.S01
