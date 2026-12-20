# DE-01 Boundary Ownership Receipts

The frozen exact one-dimensional controls retain each rational crossing as a separate point cell and each adjacent open interval as a separate cell. Native ownership uses the canonical score-descending / ID-ascending total order; the independent Python reference recomputes exact rational equality and verifies each point and interval.

| Control | Boundary result |
|---|---|
| `atlas-crossing-tie-v1` | One interior tie; lower ID owns the exact point; either side has its own open-cell winner. |
| `atlas-duplicate-vector-v1` | Coincident scores retain both ranked IDs; no duplicate is collapsed. |
| `atlas-order-only-v1` | Membership can persist while order changes; the boundary contract is ordered output. |

All 3 controls pass independent parity. The boundary family is intentionally small: broad degenerate-cell families, 2-D lower-dimensional regions and a complete boundary-ledger persistence layer are unavailable. No silent boundary dropping occurred in these controls.
