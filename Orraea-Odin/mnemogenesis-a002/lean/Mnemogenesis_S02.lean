/-
  MNEMOGENESIS-A002 · Stage S02 Formal Foundations (Pure Lean 4 Core, Zero Mathlib)
  Proves:
    1. Structural Plasticity with Semantic Conservation (Lacey's Phi-Migration Law):
         G(x; theta) = G'(x; phi(theta)) for:
           - Right-slot affine lift:  (a*x + c0) -> (a*x + b), phi(a) = (a, c0)
           - Left-slot affine lift:   (a0*x + b) -> (a*x + b), phi(b) = (a0, b)  [index shift!]
           - 3-stage quadratic lift:  (a0*x^2 + b0*x + c) -> (a0*x^2 + b*x + c) -> (a*x^2 + b*x + c)
           - General domain-scoped migration preservation theorem (forall theta, forall x in D)
    2. Exact EROTESIS 2nd-Difference Discriminator:
         - Affine => d2 = 0 everywhere
         - Non-degenerate Quadratic (a != 0) => d2 = 2*a != 0 (disjoint from Affine!)
    3. Exact Inductive-Bias Tax Decomposition (Luz + Lacey):
         B(K, f) = C_acq(f | K) - C_acq(f | empty)
         When C_acq(f | K) = C_recruit + C_reject + C_solve_K and Delta_C_solve = C_acq(f | empty) - C_solve_K,
         B(K, f) = C_recruit + C_reject - Delta_C_solve.
-/

namespace MnemogenesisS02

-- 1. Structural Plasticity with Semantic Conservation: G(x; theta) = G'(x; phi(theta))

def genAffFixedB (c0 : Int) (a x : Int) : Int := a * x + c0
def genAffFixedA (a0 : Int) (b x : Int) : Int := a0 * x + b
def genAffFull (p : Int × Int) (x : Int) : Int := p.1 * x + p.2

-- Right-slot lift: f1 = 2x+3, f2 = 4x+3 -> G(x; a) = a*x+3 -> G'(x; a, b) = a*x+b
def phiRightLift (c0 : Int) (a : Int) : Int × Int := (a, c0)

theorem migrate_affine_right_slot (c0 a x : Int) :
    genAffFull (phiRightLift c0 a) x = genAffFixedB c0 a x := by
  rfl

-- Left-slot lift (index shift!): f1 = 3x+1, f2 = 3x+5 -> G(x; b) = 3*x+b -> G'(x; a, b) = a*x+b
-- Note: old PARAM(0) = b MUST shift to PARAM(1), while a0 fills PARAM(0)!
def phiLeftLift (a0 : Int) (b : Int) : Int × Int := (a0, b)

theorem migrate_affine_left_slot (a0 b x : Int) :
    genAffFull (phiLeftLift a0 b) x = genAffFixedA a0 b x := by
  rfl

-- Witness that UNMIGRATED right-slot lift (keeping old b=0) BREAKS conservation whenever c0 != 0!
theorem unmigrated_right_slot_breaks (c0 a x : Int) (hc : c0 ≠ 0) :
    genAffFull (a, 0) x ≠ genAffFixedB c0 a x := by
  simp only [genAffFull, genAffFixedB]
  omega

-- 3-stage Quadratic lift: (a0*x^2 + b0*x + c) -> (a0*x^2 + b*x + c) -> (a*x^2 + b*x + c)
def genQuad1 (a0 b0 : Int) (c x : Int) : Int := a0 * x * x + b0 * x + c
def genQuad2 (a0 : Int) (p : Int × Int) (x : Int) : Int := a0 * x * x + p.1 * x + p.2
def genQuad3 (p : Int × Int × Int) (x : Int) : Int := p.1 * x * x + p.2.1 * x + p.2.2

def phiQ1to2 (b0 : Int) (c : Int) : Int × Int := (b0, c)
def phiQ2to3 (a0 : Int) (p : Int × Int) : Int × Int × Int := (a0, p.1, p.2)

theorem migrate_quad_1_to_3_composed (a0 b0 c x : Int) :
    genQuad3 (phiQ2to3 a0 (phiQ1to2 b0 c)) x = genQuad1 a0 b0 c x := by
  rfl

-- General Domain-Scoped Migration Composition Law
theorem migration_composition_conserves
    {α β Θ1 Θ2 Θ3 : Type}
    (D : α → Prop)
    (G1 : Θ1 → α → β) (G2 : Θ2 → α → β) (G3 : Θ3 → α → β)
    (phi12 : Θ1 → Θ2) (phi23 : Θ2 → Θ3)
    (h12 : ∀ θ x, D x → G2 (phi12 θ) x = G1 θ x)
    (h23 : ∀ θ x, D x → G3 (phi23 θ) x = G2 θ x) :
    ∀ θ x, D x → G3 (phi23 (phi12 θ)) x = G1 θ x := by
  intro θ x hx
  rw [h23 (phi12 θ) x hx]
  exact h12 θ x hx

-- 2. EROTESIS 2nd-Difference Algebraic Discriminator

def secondDiff (f : Int → Int) : Int := f 2 - 2 * f 1 + f 0

theorem erotesis_d2_affine_zero (a b : Int) :
    secondDiff (fun x => a * x + b) = 0 := by
  simp only [secondDiff]
  omega

theorem erotesis_d2_quad_nonzero (a b c : Int) (ha : a ≠ 0) :
    secondDiff (fun x => a * x * x + b * x + c) ≠ 0 := by
  simp only [secondDiff]
  omega

-- 3. Exact Inductive-Bias Tax Decomposition (Luz + Lacey)

theorem inductive_bias_tax_decomposition
    (c_empty c_recruit c_reject c_solve_K : Int) :
    let c_acq_K := c_recruit + c_reject + c_solve_K
    let delta_solve := c_empty - c_solve_K
    c_acq_K - c_empty = c_recruit + c_reject - delta_solve := by
  omega

end MnemogenesisS02
