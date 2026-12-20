[record=research_run | campaign=orraenix-library | run=offline-queue | attempt=a001 | status=succeeded | authority=proposed | retention=metadata_only | review=ai_only, no reviewers | produced_by=codex (outbox implementation, fixture tests, activation; self-declared) and claude_code (tunnel reload, live verification, registration)]

Registered 2026-12-13. Repository HEAD 2f843f44; program-infrastructure/orraenix-library-v01 is untracked. Root: C:/code land/clean-rust.

Summary: offline outbox for governed Library registration. On the enrolled website and Gemini profiles the native worker commits a SQLite intent (registration metadata only) before publication, returns a queued receipt (verified false) when delivery fails, and redelivers under the original operation ID. Every delivery rechecks authority, profile pin and source revisions. The user task ORRAENIX-Library-Outbox-v01 drains due jobs each minute while signed in.

Tested on isolated fixtures only: offline queueing, two concurrent drainers, crash after Library commit before queue update (replay recovers the same commit), conflicting body under the same operation ID rejected, invalid pin and changed profile rejected, and a real Windows scheduled task delivering after the fixture database was restored, with a second submission returning the original commit. Not tested: an outage of the live Library.

Activation: installed worker, workbench.py and serve-workbench-tunnel.py equal the release hashes below; both profile pins installed. The hosted tunnel child had kept the pre-activation script (old worker pin, treated queued receipts as failures); it was stopped by PID 2026-12-13 07:12:48Z, respawned by tunnel-client, all 20 startup pins passed, readyz ready. This record's own registration is the first live use of the new route.

Artifacts:
- source: program-infrastructure/orraenix-library-v01/src/outbox.rs | 8317 bytes | sha256 825615fa97785ab8b231694a1a6798bfc649c4098d326da371f2c9739cdde21a (client-computed)
- source: program-infrastructure/orraenix-library-v01/src/registration.rs | 8002 bytes | sha256 6d2ca469378f2dbf167d56c7780ef775c7c5c8a24c5c2454cc1bdd2d553c6e62 (client-computed)
- source: program-infrastructure/orraenix-library-v01/src/lib.rs | 26407 bytes | sha256 1d3cb47e2a4c94421612b193233cb650b90d885202cdcb33ebc8ae05acf1b8ce (client-computed)
- source: program-infrastructure/orraenix-library-v01/src/main.rs | 1083 bytes | sha256 c06cb66690ffc9149221c16ae0c0aab14df25bca3258c53fd5c6d3428339a9f2 (client-computed)
- source: program-infrastructure/orraenix-library-v01/src/protocol.rs | 14096 bytes | sha256 6b4f82fa3b9ddfe12b85c8f85cc9a0764b490a88f33e2a321cac7d462b429823 (client-computed)
- build: program-infrastructure/orraenix-library-v01/Cargo.toml | 934 bytes | sha256 dbce379550e2af41f52f52aa8f99cf042f7141710505e85bf422e2757b28a23f (client-computed)
- build: program-infrastructure/orraenix-library-v01/Cargo.lock | 16896 bytes | sha256 530093611c96d74e00f72976d6043795be9b65e600931bf20aa70035b184e51c (client-computed)
- script: program-infrastructure/orraenix-library-v01/drain.py | 1161 bytes | sha256 90e205331114d0cc7d4e26580b65df61b5d5e7c8a84f4f274464a4e721cb0b39 (client-computed)
- script: program-infrastructure/orraenix-library-v01/schedule.ps1 | 918 bytes | sha256 cb8d49d3d43dbdb55fe6129961c8718d498331a521ed4cb303d400cbe7541b70 (client-computed)
- script: program-infrastructure/orraenix-library-v01/activate_outbox.ps1 | 1351 bytes | sha256 6ee14871a3e1e12baba65722357667ace113dffc502e3d112ea1bda92def902c (client-computed)
- script: program-infrastructure/orraenix-library-v01/stage_outbox.py | 1340 bytes | sha256 ee3dfa293b088c8b5c99a0b2ce6c45217b21c9317a9082aabb2d7b0f26080faf (client-computed)
- test: program-infrastructure/orraenix-library-v01/check_outbox.py | 3112 bytes | sha256 893b39d57fd619156e5d44bfa9832cb86455ba8308b018caae967bd0f1766965 (client-computed)
- test: program-infrastructure/orraenix-library-v01/check_scheduled.py | 2714 bytes | sha256 638bb0d1541737c63f9c0c1d96e7e43cc4bea9810aa48457cdaaf636b62c9c39 (client-computed)
- doc: program-infrastructure/orraenix-library-v01/README.md | 4607 bytes | sha256 b91907af02c2e24474e8427b8c75c15ceae17cd92d162ff6aa9ff1e40fdbaf7b (client-computed)
- release: D:/orraenix-outbox-v01/release/orraenix-workspace.exe | 8199680 bytes | sha256 afd78326055ee2d9f63e408a176ad8de0baf139fea6c9bb6a14e9778e8eed300 (client-computed)
- release: D:/orraenix-outbox-v01/release/workbench.py | 14326 bytes | sha256 13af3c86aec8f7fa29aabc37c84963c554aa70b0aa1ea592ae45f1b8633295e3 (client-computed)
- release: D:/orraenix-outbox-v01/release/serve-workbench-tunnel.py | 10678 bytes | sha256 0db9926802ffbff62c8b4bfa57e4b8694a3a741c738172164e85ffe1c88f485a (client-computed)
- receipt: D:/orraenix-outbox-v01/test-ed2d72204b0e4bd7a0a4d4e3e635c5a6/receipt.json | 280 bytes | sha256 6ddf1f1b5776ff1c3d1ad285984e074ded4f2dcc1224e5bfc5d45ad2fa939ee0 (client-computed; first fixture run)
- receipt: D:/orraenix-outbox-v01/test-b15b01c7526242daa91a90c4af5e5bc7/receipt.json | 318 bytes | sha256 872c6b084391054a5b8848f0159bb4189a36f09980159e959bf779b0dbea541c (client-computed; adds profile-mismatch rejection)
- receipt: D:/orraenix-outbox-v01/scheduled-0e681ece4e264a92905db413a0a44d4a/receipt.json | 319 bytes | sha256 4b113444c8db2652f0eca7c438b3545eea9874a828f50da9360540917ef17fbd (client-computed; Windows task delivery)

Rollback: activate_outbox.ps1 -Rollback after disabling the task and inspecting pending rows; previous files under D:/orraenix-outbox-v01/previous.
