# MORPHOGENESIS (`alkahest-morphogenesis-a018`) — Corrective Addendum (`a018-R2`)

Original `alkahest-morphogenesis-a018` is preserved immutably. Independent Foundry inspection identified the following seven implementation limitations in `a018/src/main.odin`:

1. Lines 42–65 implemented first-producer backward chaining without alternative-producer backtracking (fails whenever the first producer for a `post_bit` leads to a dead end or cycle).
2. Candidate examination loop repeated a bounded mask/target population.
3. Composition certification compared equivalent inline expressions rather than invoking a genuinely independent semantic oracle.
4. Native discovery tasks instantiated five linear chain lengths with distractors rather than diverse graph topologies with competing producers and shared intermediates.
5. The order-32 fixture placed its correct producers at indices `0..31` before distractors.
6. Developmental histories contained no persistent evolving state across tasks.
7. Resource-governor events assigned an integer `active_organs` counter instead of performing real allocation, retirement, recipe retention, invalidation, or reconstruction.

`a018-R2` preserves `a018` as an immutable baseline and replaces each limitation with an actual operational implementation verified independently in Python and native Odin.
