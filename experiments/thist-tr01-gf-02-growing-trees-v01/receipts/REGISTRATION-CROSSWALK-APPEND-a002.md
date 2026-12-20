# Registration crosswalk · append · a002 closeout

Append-only. Does not modify REGISTRATION-CROSSWALK.md or any a001 record.

| item | identifier | revision / commit | payload digest |
|---|---|---|---|
| Notebook closeout record (metadata) | `research-run-thist-tr01-gf-02-growing-trees-v01-closeout-a002` | revision `r-orraenix-ea858450491061f292b7b98f23bd27999ef381b2aed145a6196769ddd434c0e9`, commit `c-orraenix-ea858450491061f292b7b98f23bd27999ef381b2aed145a6196769ddd434c0e9` | `06d766e0748230e62c96c3f28039a5f6b2025bf9114aa9c9b01a95c22884bddf` (4528 bytes) |
| Operation id, closeout record | `tr01gf02-closeout-doc-a002` | — | — |
| Library closeout run record | `research:run:thist-tr01-gf-02-growing-trees-v01:a002:f0b8b5d1faee9413edd4` | revision `r-lib-f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20-0` | `1e4a87435c953bd5ca6210689c61a6bc5376ca286ded31bc2c7539a7ca39383e` (status completed, lifecycle proposed) |
| Library artifact 1 (closeout record) | `research:artifact:f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20-1` | revision `r-lib-f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20-1` | `1c2a4cd5afe8a685c2d5def0d492237687c63ebaec787e8e4b21708582848a0b` |
| Library artifact 2 (link to a001 source; deduplicated with a001's artifact) | `research:artifact:f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20-2` | revision `r-lib-f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20-2` | `37287f0e333651688df2c03689e2781df2288f12f96efd314eaf061f899f591f` (points to a001 Notebook revision `r-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9`, digest `9d17443c…`) |
| Library commit | `c-lib-f0b8b5d1faee9413edd4f10b861275076b5d17664080bdaf416f7864a429ae20` | — | — |
| Library request record | `library-request-tr01gf02-closeout-lib-a002` (notebook) | revision `r-orraenix-90f75e7d78bae615f98f4421548e1ca741802e728f28ab874e5738ff5c8ece98` | — |
| Operation id, Library | `tr01gf02-closeout-lib-a002` | — | — |

Verification: Library receipt `verified: true`; all three Library records re-read with `orraenix_record_current` (revision and payload digest match); closeout Notebook readback equal to the text sent (4528 bytes). The a001 Notebook record is still at revision `r-orraenix-4eec03385e5dc9b6da1ebf92f0901c01406f89bcb31d8be6e674d3ab6f466ec9` (unchanged). Full receipt: `receipts/REGISTRATION-a002.json`.

Relation: a002 is a closeout supplementing a001. a001 is neither superseded nor modified. Both are at lifecycle proposed, qualification HOLD.
