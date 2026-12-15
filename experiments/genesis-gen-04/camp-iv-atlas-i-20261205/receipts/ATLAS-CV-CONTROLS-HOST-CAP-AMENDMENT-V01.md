# ATLAS CV-control manifest cap amendment V01

The two V01 CV-control manifests were prepared and dry-run preflighted, but no child process was launched and the shared output root and ledger remained untouched. Their 4 GiB per-process-group cap was judged too close to the 4 GiB physical-memory reserve when compared with the then-observed available RAM.

They are preserved as **superseded before execution**, not failed measurements. V02 manifests retain the exact source, command, dependency, environment, and inherited resource bindings, but reduce this diagnostic-control cap to 1.5 GiB. The Owner-authorized ceiling remains 4 GiB; this is a host-admission restriction, not a changed scientific variable.

The V02 attempt uses the same still-empty output root and not-yet-created ledger because V01 never launched. A fresh physical-memory and commit check is required immediately before each V02 invocation. If the 1.5 GiB cap cannot be supported while retaining the 4 GiB physical reserve, the corresponding control remains unlaunched.
