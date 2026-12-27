import Mathlib.Algebra.Order.BigOperators.Group.Finset
import Mathlib.Algebra.BigOperators.Ring.Finset
import Mathlib.Data.Int.Order.Lemmas
import Mathlib.Tactic.Linarith
import Mathlib.Tactic.SplitIfs

/-- A home at `x` steps to the side where more than half of its hands are.
All roads it holds, taken together, then get shorter. (One axis; the other does not change.) -/
theorem a_step_to_the_majority_shortens {ι : Type*} (s : Finset ι) (u : ι → ℤ) (x : ℤ)
    (more : s.card < 2 * (s.filter (fun i => x < u i)).card) :
    ∑ i ∈ s, |u i - (x + 1)| < ∑ i ∈ s, |u i - x| := by
  have each : ∀ i ∈ s, |u i - (x + 1)| ≤ |u i - x| + (1 - 2 * (if x < u i then 1 else 0)) := by
    intro i _
    split_ifs with h
    · rw [abs_of_nonneg (by omega), abs_of_nonneg (by omega)]; omega
    · rw [abs_of_nonpos (by omega), abs_of_nonpos (by omega)]; omega
  have all := Finset.sum_le_sum each
  rw [Finset.sum_add_distrib, Finset.sum_sub_distrib, ← Finset.mul_sum, Finset.sum_boole] at all
  simp only [Finset.sum_const, nsmul_eq_mul, mul_one] at all
  have : (s.card : ℤ) < 2 * ((s.filter (fun i => x < u i)).card : ℤ) := by exact_mod_cast more
  linarith

/-- Two roads leave `x` on the same side. A home born one place further on that side,
which holds both, saves exactly one place of road. -/
theorem a_home_on_the_doorstep_saves_one (x a b : ℤ) (ha : x < a) (hb : x < b) :
    1 + |a - (x + 1)| + |b - (x + 1)| = |a - x| + |b - x| - 1 := by
  rw [abs_of_nonneg (by omega), abs_of_nonneg (by omega), abs_of_nonneg (by omega),
    abs_of_nonneg (by omega)]; omega
