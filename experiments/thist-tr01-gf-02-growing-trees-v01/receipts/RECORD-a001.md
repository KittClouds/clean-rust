# research-run-thist-tr01-gf-02-growing-trees-v01-r00-r01-a001

campaign: thist-tr01-gf-02-growing-trees-v01
run: R00 archaeology + R01 growing trees
attempt: a001
status: succeeded
disposition: R00_REPRODUCED__R01_COMPLETE_WITHIN_SCOPE__HOLD__NO_PROMOTION
authority: proposed
qualification: HOLD
retention: metadata only (paths, sizes, hashes, status, provenance, short summary)
review: AI-only, single agent; not human-adjudicated, not independently verified
produced by: Claude Code (model claude-sonnet-5-5), 2026-12-13
pinned source commit: aeb190211a56f5e214672e559cd3f679ba56d631
workspace: experiments/thist-tr01-gf-02-growing-trees-v01 (not committed to git at registration)
related: research-run-thist-living-atlas-gf-01-v01-closeout-a005

## Summary (dev measurements, 20 and 24 queries)
- Historical hybrid: 1220 recorded metric cells reproduced by a transcribed harness, 0 mismatched. Its hierarchy coordinate is a per-document radius on the semantic direction; 444 of 5040 spans sit on the origin; query and document radial maps differ.
- Independent local-frame coordinates express the heading trees given enough dimension and edge scale (8488-node joined tree, 8-d, tau 2: distortion 1.72).
- Negative: planar placement fails at high degree; separation certificate does not bound distortion; global coordinates fail on deep trees; no retrieval benefit claimed; no information gain over exact tree distance shown; product_manifold.rs depends on node ids.
- Not attempted: degree-adaptive or learned placement, relocation, cones, multiple hierarchies, warps.
- No production change, no protected evaluation, no deployment, no promotion.

## Artifacts: deliverables, manifests, ledger, receipts (path | bytes | SHA-256, client-computed)
- deliverables/TR01-GF02-SCIENTIFIC-HANDOFF-V01.md | 5155 | 298183d1ae78b77ebaa1f442d126288424a99463a1a24045216ff189bd169875
- deliverables/TR01-R00-FAILURE-MECHANISM-ATLAS-V01.md | 7013 | ce76aa876ad8d8a699a18a7cbe864cf03a8a3f68e9649bbd7dcbfa15e3260441
- deliverables/TR01-R00-HISTORICAL-CONTRACT-V01.md | 2015 | b9a14e50c2ed28b3e4b6f1fef1536a2da182eb9c96957a984b1a42607b403383
- deliverables/TR01-R00-REPRODUCTION-RECEIPT-V01.md | 2493 | 236290b07371e47a460a5fa1777f4ac77d312653ce4f3a1cf3368205c942fbe9
- deliverables/TR01-R00-SOURCE-EXCAVATION-V01.md | 6116 | f99c16b9dde9f6163a7baef47ed373d5b79b915707d5d3016d6d9b1323c71067
- deliverables/TR01-R01-CONSTRUCTION-ATLAS-V01.md | 11116 | ba323600dc9ced869dfe6d1c0c9b4b6b881ab447897a0c20ce0a3fa08d8bc380
- deliverables/TR01-R01-DISTORTION-FRONTIER-V01.md | 3247 | 40ed125bcaa23e11c4db9e9db802f848439739fdb30e999b1f5ae136f4f3c170
- deliverables/TR01-R01-NEGATIVE-RESULTS-LEDGER-V01.md | 2052 | 12a5297f1cf80b9231651890dc110e714e03aaf382aca99da99fd4b9c745df66
- deliverables/TR01-R01-PRECISION-ATLAS-V01.md | 4307 | 768bc86889f932d3db84b280f61f7a24d6309532141d62092dcd7f0c9007f3d7
- deliverables/TR01-R01-REAL-HIERARCHY-EVALUATION-V01.md | 3379 | 254c422089a27899398ad1985f8f7f8d6ce495ef9fb21bb35c0aff98385718a7
- deliverables/TR01-R01-RESCUED-HYBRID-V01.md | 5377 | a442907b44f4ccf6697e06b3b987f7fc268f96ebd14a93774620bb700c0d029f
- deliverables/TR01-R01-STRUCTURAL-ANATOMY-V01.md | 6228 | c8543112ad17996ba1f1d62f55e3f05ebc84887ecce20eedfecc993e26b062c0
- manifests/SOURCE-AND-RESULTS-MANIFEST.json | 10046 | 48657a54c5fc5261a1d984887c65fa3b232ffc2a2cdc068838dd274bb866c5df
- manifests/INHERITANCE-PINS.json | 2581 | 8c6e69d7cd6232a3cc14137e0595ee5ac47419f8980c4c52bffc66d94ad2b366
- ledger/ATTEMPT-LEDGER.md | 1721 | 9c2791b95514c2708dc3177551123b6add622454f6c26e877db2bdd0e5ed3f9e
- receipts/CONTROL-TESTS.md | 792 | 0bdd39fc2f1c56b555607d5170736b6f103bae92f1256a2cc0c66dee9d7122ba
- receipts/DETERMINISM-CHECK.json | 637 | 9eed995efbdd9824f972379f2c20d3cb84e1b7eaf1a0733754c7085c6fdcd4a2
- receipts/RESOURCE-RECEIPTS.json | 2101 | d9c11c9a8ab25bc3ee5b56d168b13690256561eee71b8672f7218a4c25219030

## Source, scripts and results (from the manifest, re-verified before writing)
- .gitattributes | 8 | 705fd4d6451a31d36b3df7de96f83f30ac976c9b4a6d1e51671d8e2f33e2d0da
- native/Cargo.lock | 12519 | a1729494f3141304c3ad4571c78f2330950250d4850062b65d4de8ad8daa100d
- native/Cargo.toml | 683 | 2421dce89eceb2007f43c07b81c31d9ef5ce887d3202f7915b1ae3b16ace819b
- native/src/bin/r00_historical.rs | 17702 | 2c5905b03f8e02985fcf431ecd28d10223fff98a40d1670bb38fcffe7a1866b0
- native/src/bin/r01_frontier.rs | 2572 | d7b3b395cff7d2f2e2f79955131d3f4ef20dc3bebd482644cd927b44cab5ca74
- native/src/bin/r01_precision.rs | 7134 | 3638e247e1aad650c30c5498c99c2899af1e3c9091cc192dd1f73efa9e6c1232
- native/src/bin/r01_real.rs | 16089 | a338992e08c5feed9cbc14b158c51536299da38e8bba30e04da2300a1a931911
- native/src/bin/r01_sweep.rs | 9536 | ec6ad7b1c67040690100be9d4126e2a80313d1870f13ef78a59e9c6188df8999
- native/src/builders.rs | 10850 | c3d43e8f362d2c47153cdc122463a278f82143f654666c3f53fcc324dee069a0
- native/src/diag.rs | 7174 | e04ae02c8ef202c29bb68eac340541de630052be69643e06f023a178cc3fa1ef
- native/src/geom.rs | 5057 | 47540ad284b0567b784e6909f8039feb1f8993b7dee6fb4748d17942dc63cafa
- native/src/hybrid.rs | 3062 | f3320776fdc4ad859e99ca2094fb807ae0d4e105b6641ac408bdf90f9cbac266
- native/src/lib.rs | 148 | 9ab8114f59dd97a991cfb0f5d27b9e9802fb48b66e11a4c20235d948451c7608
- native/src/tree.rs | 9471 | cfedcfc836cc5a605df606c6b51484cc7e5369993b527729ec7a4e7da0ee1886
- native/tests/controls.rs | 6247 | 61c8f3820996042d4e6a886b4ecfe5eb234d5bee8cc819fb9b6e87562a1f569e
- native-r00d/Cargo.lock | 9347 | 56f2cdb428d313b7e883b060339e0e4f1488b23044f49aee479e39571f3ba5d9
- native-r00d/Cargo.toml | 374 | 03f19e055eb7f4eb4705410452188d0c2058c9e6ac65150478744a533efa9aa2
- native-r00d/src/main.rs | 4738 | 10d15825c0d55aaa76a07692b7cd4990b34b078e41dfd0e3d8e5c80445431cde
- README.md | 1530 | 0604778e1a752e78dae6ef8dc8033c0c32db1c761602ee3c346d6e04133e64ee
- results/first-run/R00-REFERENCE.json | 19758 | 538293685706d9555a028688cd100281409043a7ff93199d882a95c3e80bfc09
- results/first-run/R00D-PRODUCT-MANIFOLD.json | 969 | cc86939a28726cfaf56a02a4f7316dd122ac75c3a4e1182b5c329685530321b3
- results/first-run/R01-FRONTIER.json | 21328 | 832148c8762a335bc1c2ff668b6282f0f03ce9ecaa65d0026ab1052a8975cc09
- results/first-run/R01-MATH-REFERENCE.json | 1198 | 72277e8b48818c66101738c9fb38f45bcd20702eb99ec29153c27bd1b06e5096
- results/first-run/R01-PRECISION.json | 75181 | b6826d94ec6503131250a767e8b9dff3e833cf3613362e3ab03c7f994666af24
- results/first-run/real.jsonl | 32767 | b341bafa4f6a9724d55b17999166ce3691c6329f10daa1cb294b8d6b6d9fd889
- results/first-run/sweep.jsonl | 279534 | aa88f3ca1a81b0233c8f60f062aa0b81f0e8b0f1e23e740d85b859ace28e2300
- results/R00-MUTATION-FIXTURES.json | 4390 | 546b10925fe74ae13d2706a06a3fa78f13da8d85d9d38caa4835c1c34bf63394
- results/R00-REFERENCE.json | 19758 | 538293685706d9555a028688cd100281409043a7ff93199d882a95c3e80bfc09
- results/R00D-PRODUCT-MANIFOLD.json | 969 | cc86939a28726cfaf56a02a4f7316dd122ac75c3a4e1182b5c329685530321b3
- results/R01-FRONTIER.json | 21328 | 832148c8762a335bc1c2ff668b6282f0f03ce9ecaa65d0026ab1052a8975cc09
- results/R01-MATH-REFERENCE.json | 1198 | 72277e8b48818c66101738c9fb38f45bcd20702eb99ec29153c27bd1b06e5096
- results/R01-PRECISION.json | 75228 | 88ac5aa1a707f7477bb19c31cd70c99f1d6a9737ee15141bd13be6aeb71e194a
- results/real.jsonl | 32774 | 90fa7d8cf8b7c20a59873a34a565d31d6d011fe3dffe5fa9c725e2a9fec2e29e
- results/RESOURCE-RECEIPTS.json | 2101 | d9c11c9a8ab25bc3ee5b56d168b13690256561eee71b8672f7218a4c25219030
- results/sweep.jsonl | 279507 | 0a16b5f149b4536c7822fdccf4c83b4338b1e5c35b444f80ca035bd8349a74b6
- scripts/compare_runs.py | 1306 | 1fb06be52f64b48f9c675351bd8c56aaa1e6ce3db6bf84aa6b52f27b9df86ed5
- scripts/r00_reference.py | 15528 | b5a9c3a09a211854dd0efd2f2614328ca7af1cff635da32a6ff66e4e906de665
- scripts/r01_export_real.py | 4745 | d38238ec6e659da90f076f4510447a818d11fc5df732033093060916e26da20e
- scripts/r01_math_reference.py | 2376 | 03a4f9bf3b2cca045087ace8a9ce7248861c91ec4856eb65b6362f6044cd3833
- scripts/r01_precision_reference.py | 3739 | bf81ea53f453076f8712c63cba6255a68c8b77182210fce05df42bcaf118ed94
- scripts/reproduce.py | 3189 | 06f30e0803e2181eb5e18e7865ca7bf6d4395cf3806d6c92c3e46d1b00e1a125
- scripts/wb.py | 3553 | 825ec97f4c026598aa2efb9174f4a9b69868d46f1ef4c749eded0658e6c406c1
- scripts/write_deliverables.py | 43210 | b47eeb9d551e2e83eca5a742f1eff1d9dddfa519a96feca742ef3215452b3199
