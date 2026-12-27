import Init
theorem shift_three_fixed (v r : Nat) (h : v = r + (v - v / 8)) :
    8 * r ≤ v ∧ v ≤ 8 * r + 7 := by
  omega
