/-
The rule of the wave, for all finite mazes and doors of any width, over any field. Plain Lean, no library.
A cell has five doors: up, right, down, left, and the mouth. A shut door has the width 0 and leads to itself.
-/
namespace Current
open Lean.Grind

variable {K V : Type} [Field K]

def sum {A : Type} (f : A → K) : List A → K
  | [] => 0
  | a :: l => f a + sum f l

abbrev Door (V : Type) := V × Fin 5

/-- all five doors of a cell -/
def five (f : Fin 5 → K) : K := f 0 + f 1 + f 2 + f 3 + f 4

/-- In a cell: twice the middle minus the old number. The cell with the hidden door only turns its signs. -/
def mix (hidden : V → Bool) (w x : Door V → K) (q : Door V) : K :=
  if hidden q.1 then -x q
  else 2 * five (fun d => w (q.1, d) * x (q.1, d)) / five (fun d => w (q.1, d) * w (q.1, d)) * w q - x q

/-- One tick: every cell mixes, then every number goes through its door. `sign` is -1 at the mouth. -/
def tick (hidden : V → Bool) (w : Door V → K) (wire : Door V → Door V) (sign : Door V → K) (x : Door V → K) (q : Door V) : K :=
  sign q * mix hidden w x (wire q)

def ticks (hidden : V → Bool) (w : Door V → K) (wire : Door V → Door V) (sign : Door V → K) : Nat → (Door V → K) → Door V → K
  | 0, x => x
  | n + 1, x => ticks hidden w wire sign n (tick hidden w wire sign x)

def doors (cells : List V) : List (Door V) := cells.flatMap fun v => [(v, 0), (v, 1), (v, 2), (v, 3), (v, 4)]

/-- the product of two waves; of a wave with itself: all chances together -/
def product (cells : List V) (x y : Door V → K) : K := sum (fun q => x q * y q) (doors cells)

theorem sum_perm {A : Type} (f : A → K) {l m : List A} (h : l.Perm m) : sum f l = sum f m := by
  induction h with
  | nil => rfl
  | cons a _ ih => simp only [sum, ih]
  | swap a b l => simp only [sum]; grind
  | trans _ _ h1 h2 => exact h1.trans h2

theorem sum_map {A : Type} (f : A → K) (g : A → A) (l : List A) : sum f (l.map g) = sum (fun a => f (g a)) l := by
  induction l with
  | nil => rfl
  | cons a l ih => simp only [List.map, sum, ih]

theorem sum_doors (f : Door V → K) (cells : List V) : sum f (doors cells) = sum (fun v => five fun d => f (v, d)) cells := by
  induction cells with
  | nil => rfl
  | cons v l ih =>
    have : doors (v :: l) = [(v, 0), (v, 1), (v, 2), (v, 3), (v, 4)] ++ doors l := by simp [doors]
    rw [this]
    simp only [List.cons_append, List.nil_append, sum, ih, five]
    grind

theorem spread (a b w0 w1 w2 w3 w4 x0 x1 x2 x3 x4 y0 y1 y2 y3 y4 : K) :
    (a * w0 - x0) * (b * w0 - y0) + (a * w1 - x1) * (b * w1 - y1) + (a * w2 - x2) * (b * w2 - y2) + (a * w3 - x3) * (b * w3 - y3)
      + (a * w4 - x4) * (b * w4 - y4)
    = a * b * (w0 * w0 + w1 * w1 + w2 * w2 + w3 * w3 + w4 * w4) - a * (w0 * y0 + w1 * y1 + w2 * y2 + w3 * y3 + w4 * y4)
      - b * (w0 * x0 + w1 * x1 + w2 * x2 + w3 * x3 + w4 * x4) + (x0 * y0 + x1 * y1 + x2 * y2 + x3 * y3 + x4 * y4) := by grind

theorem cancel (A B W R : K) (h : W ≠ 0) : 2 * A / W * (2 * B / W) * W - 2 * A / W * B - 2 * B / W * A + R = R := by grind

/-- Mixing keeps the product of any two waves in a cell. -/
theorem mix_keeps (hidden : V → Bool) (w x y : Door V → K) (v : V) (h : five (fun d => w (v, d) * w (v, d)) ≠ 0) :
    five (fun d => mix hidden w x (v, d) * mix hidden w y (v, d)) = five (fun d => x (v, d) * y (v, d)) := by
  by_cases m : hidden v = true
  · simp only [mix, m, ite_true, five]; grind
  · simp only [mix, m, five] at h ⊢
    simp only [Bool.false_eq_true, ite_false]
    rw [spread, cancel _ _ _ _ h]

/-- Nothing is lost: a tick keeps the product of any two waves, so also all chances together. -/
theorem tick_keeps (cells : List V) (hidden : V → Bool) (w : Door V → K) (wire : Door V → Door V) (sign : Door V → K)
    (hs : ∀ q, sign q * sign q = 1) (hw : ∀ v, five (fun d => w (v, d) * w (v, d)) ≠ 0)
    (all : ((doors cells).map wire).Perm (doors cells)) (x y : Door V → K) :
    product cells (tick hidden w wire sign x) (tick hidden w wire sign y) = product cells x y := by
  have e : (fun q => tick hidden w wire sign x q * tick hidden w wire sign y q)
      = fun q => (fun p => mix hidden w x p * mix hidden w y p) (wire q) := by
    funext q
    have := hs q
    simp only [tick]
    grind
  unfold product
  rw [e, ← sum_map (fun p => mix hidden w x p * mix hidden w y p) wire, sum_perm _ all, sum_doors, sum_doors]
  congr 1
  funext v
  exact mix_keeps hidden w x y v (hw v)

/-- A current stands still. `f` is a current: as much flows into a cell as out of it, except where the hidden door is; and what goes out by
one door comes in behind it with the other sign (at the mouth, where the sign turns, with the same). -/
theorem current_stands_still (hidden : V → Bool) (w : Door V → K) (wire : Door V → Door V) (sign f : Door V → K)
    (kirchhoff : ∀ v, hidden v = false → five (fun d => w (v, d) * f (v, d)) = 0)
    (through : ∀ q, f q = -(sign q * f (wire q))) : tick hidden w wire sign f = f := by
  funext q
  have t := through q
  by_cases m : hidden (wire q).1 = true
  · simp only [tick, mix, m, ite_true]; grind
  · have k := kirchhoff (wire q).1 (by simpa using m)
    simp only [tick, mix, m, k]
    simp only [Bool.false_eq_true, ite_false]
    grind

/-- So the share of the wave that is the current never changes, however long it runs. -/
theorem share_of_the_current (cells : List V) (hidden : V → Bool) (w : Door V → K) (wire : Door V → Door V) (sign f : Door V → K)
    (hs : ∀ q, sign q * sign q = 1) (hw : ∀ v, five (fun d => w (v, d) * w (v, d)) ≠ 0)
    (all : ((doors cells).map wire).Perm (doors cells))
    (kirchhoff : ∀ v, hidden v = false → five (fun d => w (v, d) * f (v, d)) = 0)
    (through : ∀ q, f q = -(sign q * f (wire q))) (n : Nat) (x : Door V → K) :
    product cells f (ticks hidden w wire sign n x) = product cells f x := by
  induction n generalizing x with
  | zero => rfl
  | succ n ih =>
    have s := current_stands_still hidden w wire sign f kirchhoff through
    have k := tick_keeps cells hidden w wire sign hs hw all f x
    rw [s] at k
    simp only [ticks]
    rw [ih, k]

/-- There are at most n different numbers below n. -/
theorem few_below (n : Nat) : ∀ l : List Nat, l.Nodup → (∀ a, a ∈ l → a < n) → l.length ≤ n := by
  induction n with
  | zero =>
    intro l _ h
    cases l with
    | nil => exact Nat.le_refl 0
    | cons a l => exact absurd (h a (by simp)) (Nat.not_lt_zero a)
  | succ n ih =>
    intro l d h
    have r := ih (l.erase n) (d.erase n) fun a m => by
      have k := (List.Nodup.mem_erase_iff d).mp m
      have := h a k.2
      omega
    have e := List.length_erase (a := n) (l := l)
    split at e <;> omega

/-- Different whole numbers from 0 on, n of them, add up to at least 0 + 1 + ... + (n - 1). -/
theorem different_numbers (n : Nat) : ∀ l : List Nat, l.Nodup → l.length = n → n * (n - 1) ≤ 2 * l.sum := by
  induction n with
  | zero => intro l _ _; simp
  | succ n ih =>
    intro l d len
    -- one of them is at least n: otherwise n + 1 different numbers would lie below n
    have big : ∃ a, a ∈ l ∧ n ≤ a := by
      apply Classical.byContradiction
      intro no
      have := few_below n l d fun a m => Nat.lt_of_not_le fun h => no ⟨a, m, h⟩
      omega
    obtain ⟨a, m, h⟩ := big
    have p := List.perm_cons_erase m
    have s := p.sum_nat
    have c := p.length_eq
    simp only [List.sum_cons, List.length_cons] at s c
    have r := ih (l.erase a) (d.erase a) (by omega)
    have e : (n + 1) * (n + 1 - 1) = n * (n - 1) + 2 * n := by
      cases n with
      | zero => rfl
      | succ k => simp only [Nat.add_sub_cancel]; grind
    omega

/-- No walker beats half the maze. `walk t` is the cell after t moves, however it was chosen, and `found v` a time at which the walk is in v.
Added up over n different cells the times are at least 0 + 1 + ... + (n - 1). -/
theorem no_walker_is_faster (walk : Nat → V) (found : V → Nat) (h : ∀ v, walk (found v) = v) (cells : List V) (d : cells.Nodup) :
    cells.length * (cells.length - 1) ≤ 2 * (cells.map found).sum := by
  refine different_numbers _ _ ?_ (by simp)
  refine List.Pairwise.map found (fun a b ne e => ne ?_) d
  rw [← h a, ← h b, e]

end Current
