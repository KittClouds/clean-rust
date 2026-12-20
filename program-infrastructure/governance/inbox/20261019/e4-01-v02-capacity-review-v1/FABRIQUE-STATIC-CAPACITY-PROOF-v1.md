# E4-01 v02: Independent Static R03 Capacity Review

**Disposition:** FAIL_SEMANTIC_CAPACITY under the pinned E1 constructor and the split-derived lexical-stratum interpretation. No population construction, generator execution, tuple enumeration, history lookup, model contact, or evaluation was performed.

## Identity and scope

- Candidate root: e48b327a23c6d799692cc6f1246a7e29d9268ff18ea6422ebd7e30c4a1e84a37
- Read authorization SHA-256: 987010461dc9fd4320ccd80edd482a1722eb88a930986099b72921e87b761603
- Capacity-bound input SHA-256: bbf796ee40440d90935df548ec11a46edada3e47e9654c92a44ecd4d84f764a0
- The five authorized source files matched their authorized byte lengths and SHA-256 identities before review.

## Source-located derivation

1. The E1 generator forms 64 terms from 8 prefixes and 8 suffixes, assigns 32 to context and 32 to entity, and defines two term splits of 16 IDs each (source/panel-generator-v04/src/generate.rs:21-61,106-126; D:/codex-runs/fas-frozen-observer-bundle-engineering-v01/e1-panel-v04/corpus/term-inventory-v01.json:4-71).

2. For each design, the baseline context/entity IDs are selected from those 32-ID inventories. Their C/E partners are start + (pair + 7) % 16, so the partner remains in the same 16-ID split and is fixed by the baseline ID (generate.rs:263-268). Split names are derived from the two split indices (generate.rs:287-288,642-648).

3. The quartet rows are A=(context, entity), C=(partner context, entity), E=(context, partner entity), and P=(context, entity) with only its observation template changed (generate.rs:341-377). The same relation, state, target identity, exact-target position, and split names are passed to each row (generate.rs:379-390,449-478,543-575). Thus the four-row multiset adds no independent semantic coordinate beyond its baseline IDs and shared labels.

4. Relation has two values and observed state has three (generate.rs:21-25,269-271). The target identity equals the state ID. Although six candidate permutations are constructed, exact_target records only the target's position in a three-option list, so it has at most three values (generate.rs:272-286). Permutations that yield the same target position collapse under the frozen row tuple.

5. The frozen row tuple contains lexical_stratum, context ID, entity ID, relation ID, observed-state ID, and exact-target ID. The family is the sorted multiset of four tuple byte strings. Namespace, partition, seed, generated IDs, surface, template, rendered text/input hash, and source are excluded (contracts/e4-01-semantic-freshness-v02.json:6-49). World-family/template/seed differences therefore cannot increase this fingerprint capacity. The additional E1 binding-context and binding-entity tracks change no fields in this tuple (generate.rs:188-244).

Under the contract's split-derived lexical strata, the number of possible family signatures is therefore bounded by:

32 context IDs × 32 entity IDs × 2 relations × 3 observed states × 3 target positions = 18,432.

This is an upper bound before historical exclusions, not an enumerated exact count. Historical or schedule restrictions can only reduce it.

## Result and limitation

The frozen contract requires 45,301 unique families (FIT 21,301; DEV 5,333; TERMINAL 18,667), so the necessary-capacity shortfall is at least 26,869 (semantic-freshness-v02.json:53-68). The requested support target is not established. Per the frozen stop rule, preserve FAIL_SEMANTIC_CAPACITY; do not generate, downsize, relabel, or add namespace/seed/template/world-family identifiers to manufacture freshness.

The contract includes lexical_stratum in the row tuple but does not itself enumerate its values or state its derivation (semantic-freshness-v02.json:8-16). This review treats it as the context/entity split-derived lexical novelty label, as required by the capacity argument and supported by E1's split construction. If the program owner intends an additional semantically independent lexical-stratum coordinate, its domain and semantic construction are not specified in the authorized R03 source; it cannot be counted as a capacity rescue under this review. That would require a new, Chief-reviewed semantic contract.

Required owner decision: change the required unique-family count/claim to a feasible, history-checked target, or approve a prospectively defined semantic construction with genuinely new independent task coordinates and a new contract. No execution authority follows from this review.

## Limitations

- No exact feasible-family count or per-class support was computed.
- No historical collision service, rows, labels, templates outside the granted generator, features, model weights, tokenizer, CUDA, or Ledger execution interface was accessed.
- The R02 joint-resampling note was not reviewed; this review stops at the R03 feasibility decision.