theorem twins (a b : Bool) :
    ((b = (b ^^ a)) ∧ ((!b) = (!(b ^^ a)))) ∨
    ((b = (!(b ^^ a))) ∧ ((!b) = (b ^^ a))) := by
  cases a <;> cases b <;> decide

theorem separator (b c flip : Bool) :
    ((b ^^ flip) ^^ b) ≠ (((c ^^ true) ^^ flip) ^^ c) := by
  cases b <;> cases c <;> cases flip <;> decide
