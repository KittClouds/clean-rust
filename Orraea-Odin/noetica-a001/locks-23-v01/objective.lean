import Std

theorem two_world_cutoff (penalty : Int) :
    256 * 4 - 2 * 2^2 * penalty > 0 ↔ penalty < 128 := by
  omega

theorem warm_pair :
    let z := (2 : Nat) - 1
    z + 2 ≥ 3 ∧ z + 1 < 3 ∧ z + 1 ≥ 2 ∧ z + 1 - 1 - 1 = 0 := by
  decide
