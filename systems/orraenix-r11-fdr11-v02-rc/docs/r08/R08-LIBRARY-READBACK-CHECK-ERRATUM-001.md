# R08 Library readback check erratum

`R08-LIBRARY-READBACK-CHECK-V01.json` preserved the first local parsing attempt. It reported `status: null` because the check looked for `run.status`; the returned receipt stores it at `run.metadata.status`. The Library record itself was successfully registered and did not change.

Use `R08-LIBRARY-READBACK-CHECK-V02.json` as the verified check: run `research:run:phoenix-r08:hall-editor-20261211-a001:a001`, status `succeeded`, proposed authority, metadata-only retention, and 10/10 artifact hashes matched.
