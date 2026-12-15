# GF-05 Branch and Dependency Atlas v01

The canonical computation key binds operation, configuration, resolved dependency identities and values, negative lookup dependencies, and arithmetic semantics. Evidence and permission are authority/disclosure bindings, not interchangeable payload bytes.

Six synthetic cases were checked:

1. Dependency resolution changed.
2. Dependency value changed.
3. Evidence changed while output stayed equal.
4. Same source with different configuration.
5. Permission revoked.
6. Witness replaced with an equal-distance witness.

Both dependency changes refused reuse. Configuration changes refused reuse. Equivalent output kept distinct computation keys. Evidence could be rebound without recomputation. Revoked permission and a formerly absent lookup becoming present refused delivery/reuse.

Limits: branch-root publication and explicit merge are unsupported. Permission revocation is not linearized against concurrent disclosure (TOCTOU). Evidence/synthetic dependency controls do not establish authorization for real source data. Unsupported branch, identity-map or dependency transitions fail closed.
