/-
The one idea of GoldenTimeGel. In a commutative ring in which 1 + 1 = 0 let e be one tick, x one place to the right and y one place down,
and let e', x', y' be the ways back. If the law holds for one tick, then it holds for a leap of 2^j ticks with neighbours 2^j places away, for every j.
-/
variable {R : Type} [Lean.Grind.CommRing R] [Lean.Grind.IsCharP R 2]

theorem twice (e e' x x' y y' : R) (he : e * e' = 1) (hx : x * x' = 1) (hy : y * y' = 1)
    (law : e + e' = x + x' + y + y') :
    e * e + e' * e' = x * x + x' * x' + y * y + y' * y' := by grind

/-- `leap j a` is a doubled j times: a, a*a, (a*a)*(a*a), ... that is a^(2^j). -/
def leap : Nat → R → R
  | 0, a => a
  | j + 1, a => leap j (a * a)

theorem every_leap (j : Nat) : ∀ (e e' x x' y y' : R), e * e' = 1 → x * x' = 1 → y * y' = 1 →
    e + e' = x + x' + y + y' →
    leap j e + leap j e' = leap j x + leap j x' + leap j y + leap j y' := by
  induction j with
  | zero => intro e e' x x' y y' _ _ _ law; exact law
  | succ j ih =>
    intro e e' x x' y y' he hx hy law
    exact ih (e * e) (e' * e') (x * x) (x' * x') (y * y) (y' * y') (by grind) (by grind) (by grind) (twice e e' x x' y y' he hx hy law)
