# DE01 Authority and Transcript Contract · V01

## Synthetic authority model

Each observer `i` has a finite permitted-view function `P_i`, an operation-specific source permission, a consumer scope, an output contract, and an evidence-delivery contract. `P_i` is not a production ACL. Source permission is checked before operation dispatch and is separate from whether an outcome is informationally safe.

A public probe is informationally admitted at current feasible set `H_tau` only if its outcome is constant on each recipient's permitted-view fiber: for all `h,h'` in `H_tau`, `P_i(h)=P_i(h')` implies `a(h)=a(h')`. Its source operation must also be independently authorized. Public selection uses only public history.

## Transcript

The finite transcript contains selected operation ID, public outcome, observable stop/refusal, and any cost/resource event declared visible in that fixture. Deterministic strong noninterference requires equal permitted views to imply equal transcript. The tests include equal constant payloads with a secret-dependent operation ID, which must be detected as leakage.

Private observer outputs remain separate. A private result may be returned only to its authorized consumer. The simulator's hidden world, exact task output, oracle winner, and ex-post optimizer output are never passed to an executable selector.

## Typed relation scope

The integrated ranking task admits only the declared directed relation kind(s), root, consumer scope, and witness rule. Reachability uses only the authorized typed composition contract. Unrestricted graph connectivity, a different relation type, or an unauthorized node is not an equivalent substitute. Cycles are either explicitly supported by the exact traversal contract or refused; DAG-specific predecessor claims are never generalized to cyclic inputs.

## Limits

These finite controls establish neither real access control nor timing-side-channel, trusted-execution, multiparty, transport, or production privacy guarantees. Modeled visible timing is not a physical timing-security proof.
