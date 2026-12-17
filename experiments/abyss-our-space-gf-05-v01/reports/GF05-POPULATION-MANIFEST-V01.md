# GF-05 Population Manifest v01

## Terminal frozen population

Canonical manifest: ../POPULATION-MANIFEST-GF05-V03.json  
Revision: V03  
Run: gf05-native-fresh-v01-a005  
SHA-256: f6f5a2bafdd9be108a00bbb67d014cd6d2b756174f4efdce73f6ce3ea8997b62

The fresh freeze contains 25 hashed files and 6,144,332 bytes: eight DEV fixtures (182,564 bytes), eight SELECT fixtures (827,856 bytes), eight STRESS fixtures (5,133,145 bytes), and one shared dependency/evidence control (767 bytes). V03 was frozen before its evaluation and terminal candidate selection.

Graph roles span chain, star, sparse DAG, diamond chain, zero-weight SCC with disconnected vertices, and cyclic sparse fixtures. Graph scale is 32, 128, and 256 vertices across DEV, SELECT, and STRESS. Ranking includes ordinary DEV, localized-tie SELECT, and adversarial-drift STRESS. Storage includes paired clustered/hotset and dispersed random-page updates; V03 corrects the earlier falsely labeled locality contrast.

## Lineage

- V01 is retained under results/gf05-native-fresh-v01-a001, with its frozen archive and a refused run receipt.
- V02 is retained under data/gf05-frozen-v02 and its active copy. It passed a native parity run, but its storage mutations did not produce the intended hotset contrast.
- V03 is the terminal corrected freeze. The exact generator, seed rule, fixture hashes, contracts, and earlier manifests are preserved locally.

The V03 run admits fixed graph universes up to 256 vertices. Ranking has separate population scale; no claim extends beyond tested fixture sizes. These synthetic fixtures are not the real ORRÆNIX archive census.
