# Library registration erratum

During metadata-only registration of the final twelve-control result, the Worker route rejected the unsupported artifact class `source` (`INVALID_ARGUMENT`; supported values are `receipt`, `log`, `design`, `summary`, and `artifact`). The route had already created the proposed run record

`research:run:genesis-camp-iv-ig01m-remediation:ig01m-bounded-storage-12-controls-pass-20261204:a001`

and linked four supported receipt/log artifacts. Its readback remains `planned` with no completion timestamp. That partial write is intentionally preserved; it is not represented as a completed registration. No experiment was re-executed and no evidence file was altered.

The final synthetic run is being registered under a new, unique run slug with the supported `artifact` class. This is a registration correction, not a new scientific result. The original five-run resource ledger and all prior failure records remain unchanged.
