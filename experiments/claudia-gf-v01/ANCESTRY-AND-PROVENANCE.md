# ANCESTRY-AND-PROVENANCE · CLAUDIA-GF

This ledger establishes the immutable SHA-256 provenance of all upstream historical Claudia artifacts, checkpoints, BANK releases/manifests, and Kammi Library references consumed read-only by `claudia-gf-v01`.

---

## 1. Kammi Library Reference IDs (Verified via `library_read_artifact`)

| Library ID | Campaign | Repo Relative Path | Verified SHA-256 | Role in Ancestry |
|---|---|---|---|---|
| `art_bc8a2a2474ef9f3d` | `Claudia` | `Claudia/world-state-architectures-20261003-v01/SPECIFICATION.md` | `dbe26ff46693d459a610e72635ba9d45bf15c7df4ae95f6f4326d4ed6398657d` | Frozen world-state architecture campaign spec |
| `art_513005e31a074166` | `Claudia` | `Claudia/world-state-architectures-20261003-v01/REPORT.md` | `7f5c4f412b1ffa90a2e558e29135349e10b32946075be1bedae91654ec161ff5` | World-state campaign headline findings & architecture map |
| `art_d461422c14f2dd54` | `Claudia` | `Claudia/world-state-architectures-20261003-v01/RESULTS-TABLES.md` | `d1ab334e066c3125f411ff3f0c143b6629dd9e8f405136d56fa973093a8a2d8d` | Generated T1–T10 tables from sealed `DEV-*.json` |
| `art_0854d859a12efab3` | `Claudia` | `Claudia/world-state-architectures-20261003-v01/LEDGER.md` | `3c6557314ef321a9f446e23098b6680e811d13b6dcaddbfd235068f3203d70db` | Protocol/architecture change log & DEV contact log |
| `art_882b26a88baa5694` | `ff-s15-bank-01` | `ff-s15-bank-01/BANK-V1-POSTMORTEM-2026-09-30/POSTMORTEM.md` | `f21d283b76429fdf4e6304f62d1cbe700ce779315ef4c4b6cc7f7b18ca179339` | BANK-v1 defect audit & baseline postmortem |
| `art_654350f45d5f4504` | `ff-s15-bank-02` | `ff-s15-bank-02/README.md` | `b9460cf0d70f6d2b3553b023faef3592ccd90519d139fd3a3960aa3c569eced2` | BANK-v2 constitutional design & information policy |
| `art_7cd98cc5b7357f46` | `ff-s15-bank-03` | `ff-s15-bank-03/core-v04/CONSTITUTION.md` | `face27f6dc932094a21b233f1345597c8084dbab485605ab19acc9bf60e2caf8` | BANK-v3 v0.4 constitution & core/human amendment |
| `art_3d4510c64c5ca842` | `ff-s15-bank-04` | `ff-s15-bank-04/REPORT.md` | `c582712616271be5874bb741f816ea82637f09ba559c8506e26031959b72f839` | BANK-v4 7-lane typed curriculum construction report |
| `art_b80858dcce807a7f` | `ff-s15-bank-05` | `ff-s15-bank-05/REPORT.md` | `0f9366a84742b7a1afcfa4d4b9dfb864d62ea361984956e59f0e31d2fd1b8dbc` | BANK-v5 10-lane bounded-inquiry curriculum qualification |

---

## 2. Historical Claudia World-State Campaign (`world-state-architectures-20261003-v01`)

**Root:** `C:\code land\clean-rust\experiments\Claudia\world-state-architectures-20261003-v01\`  
**Seal Integrity:** `336 / 336` artifacts verified bit-for-bit against `SEALED.json` (`0` mismatches, `0` extra files).

### 2.1 Specs, Seals, Ledgers, and Caches

| File | Bytes | Verified SHA-256 |
|---|---:|---|
| `SPECIFICATION.md` | 10,509 | `dbe26ff46693d459a610e72635ba9d45bf15c7df4ae95f6f4326d4ed6398657d` |
| `REPORT.md` | 16,405 | `7f5c4f412b1ffa90a2e558e29135349e10b32946075be1bedae91654ec161ff5` |
| `RESULTS-TABLES.md` | 18,365 | `d1ab334e066c3125f411ff3f0c143b6629dd9e8f405136d56fa973093a8a2d8d` |
| `LEDGER.md` | 4,057 | `3c6557314ef321a9f446e23098b6680e811d13b6dcaddbfd235068f3203d70db` |
| `FREEZE.json` | 1,616 | `82967cedafef029f222b047037b21114401134d1f721258b3dd4e679b60dc64c` |
| `FREEZE-2.json` | 1,616 | `1f7405893dc06546be1dc9669a10f279ae7bc61fa8e94212e27fef36a2a70ff5` |
| `SEALED.json` | 34,311 | `5af0e63e468029e9a2b36753606cb5cca2122f6c3a99bbe30b8adcb3d5f0b522` |
| `cache/tensors-DEV.pkl` | 44,036,571 | `b711d7a6b3d462832cb5927a545dad3efee38b286876db5dfa1b12a2804ae9d5` |
| `cache/synth-DEV.pkl` | 191,487,065 | `ba0a421d369d0a1953527b95c4addb2f0d76dbe21093b452c42913c42098aad8` |
| `cache/tensors-TRAIN.pkl` | 247,803,118 | `c5bdbc13aba14e4cc4c58d2d1a5c9fd8064af92cc7c8aa521868ce61c4ccee05` |

### 2.2 Source Files (`source/*.py`)

| File | Bytes | Verified SHA-256 |
|---|---:|---|
| `source/archs.py` | 3,119 | `adf00f47543ca651e45b30117e62fb47bc81ffd673521e4d5071a6eedadbf5d8` |
| `source/archs2.py` | 16,772 | `500b5b3bd6f24d4b4140c094f1f179d35723ee1f9ae2b897e120d0a186e1dae0` |
| `source/bench.py` | 4,953 | `dfbb20473fbebd09ed5ef7fd0db5791451545a2aaba6b5723a8b5b6a0d7b0831` |
| `source/campaign.py` | 3,934 | `07ccd917541d48635c6648758fceff1f87d7851a1b81909aaa4254a7841bb545` |
| `source/common.py` | 1,665 | `5cfa937a73279fefb7752ed94d7b5bee7e05e7fdcfe4d8bd616614e298320c50` |
| `source/core.py` | 6,816 | `17379fe62ee9e3edcffb6912e200daf51b225695666d8d4e8eec685a2ad392d1` |
| `source/data.py` | 10,036 | `476cf033ae517d970e7e6f7e01d843146a5cccd1735119210e55535631d0c1b8` |
| `source/dev_all.py` | 651 | `4ee12afafde975f8aa49066395f98c4aee7ca76c603fb13f8c50bf634800f58b` |
| `source/dev_eval.py` | 12,735 | `55bc73f355538c9701fd71cd5abdf96604cb189cfb6c67bd99da79975eabaa98` |
| `source/evaluate.py` | 10,219 | `24fd9cd3f95a66e8ecfb8a44a195f079888d265ecd2975800d0ca8f3f3822b15` |
| `source/freeze.py` | 887 | `c94c5b3f4d4f59c518ed2199d29691776822ce6b1ad1d403f44f4c61eadf3f6d` |
| `source/graph.py` | 12,409 | `225ab72527ee969d86477dd148a72ff2fbdf55424f6c9f1069ef8603792a2628` |
| `source/oracle.py` | 6,473 | `1f4efef0f1d067ec81e32056f26bb2032b0e8c267e306b3c477cd2fadace4b4e` |
| `source/prep.py` | 2,627 | `4ed3cd825cd9e62ab6015f9ed5d9bc5d95db399406a7b7f1dfdbd85bcd16c968` |
| `source/replay_all.py` | 614 | `c2e0dc188e07bb7dae209c2de0e876dab2347d41b799fdc26091e32e93c04c25` |
| `source/report.py` | 11,298 | `a50602235bf4a49dc355744e9af1100d587e1047975c66b7042cd89f0e8b9ef4` |
| `source/seal.py` | 1,158 | `35eda1979109541f3c5a7b29fab6bf89cbc919c8cc8cbbf0bfffcbd74f77d7c8` |
| `source/synth.py` | 7,325 | `2422a39e5e4b6576bee33fe8e0c8d6953643404fe283005398d5f17485288b8b` |
| `source/test_all.py` | 17,787 | `33e81a48bdd8c1ab8f7a86f75ffb36e221ceb50b087d1052d621b6d99ba888d5` |
| `source/tp.py` | 6,707 | `bfe477836d1ae78d2a77a3516f8cb7947068a7f41badba3fdb3502de4dc9fff7` |
| `source/train.py` | 7,415 | `7e0d89340bfda7911abdeeed5da3123fb0bd4c4b376b515e6b0727c0e5bbcb0b` |

### 2.3 Reproduced Historical Checkpoints (`runs/*/model.pt` & `config.json`)

| Run | Arch | Params | File | Bytes | Verified SHA-256 |
|---|---|---:|---|---:|---|
| `tp` | `tp` | 564,887 | `runs/tp/model.pt` | 2,270,233 | `beeff0f884100660a11b49349ae0936ce7a5a8bb8d81f0e5993c72683f1a3e3e` |
| `tp` | `tp` | 564,887 | `runs/tp/config.json` | 847 | `a20dc1f33cc1f9f6bef68064c6270c072e83867c09305fa3c11b39ce3541d37f` |
| `graph` | `graph` | 2,486,897 | `runs/graph/model.pt` | 9,966,969 | `706b5b4dcf9a0c674aac00cd546b29d7dbac13ee3f731512ddfe22a4ea7dd061` |
| `graph` | `graph` | 2,486,897 | `runs/graph/config.json` | 854 | `4b0177cc1dd6fb42810bd024a4cdf308217dd2195d2d7db7200aee15b35365af` |
| `recurrent` | `recurrent` | 1,305,969 | `runs/recurrent/model.pt` | 5,238,857 | `2e856d075d31fbf6f2b7f8d9a63cd81099a9371210e7efc868dfe542023305ed` |
| `recurrent` | `recurrent` | 1,305,969 | `runs/recurrent/config.json` | 862 | `e63acf1cba5ecc8f189453428ad89150eefff824199402819ce39a7704748f37` |
| `recurrent-cond` | `recurrent_cond` | 1,308,401 | `runs/recurrent-cond/model.pt` | 5,249,087 | `cc9780bf88cb08855413c3a04bc6b31330647596de7df8451068eed7cc78606f` |
| `recurrent-cond` | `recurrent_cond` | 1,308,401 | `runs/recurrent-cond/config.json` | 872 | `ac10989a5b8112cd15dfdb3aa171f15d832cffc678818bfaf552fd0e6d449c1f` |
| `ruler` | `ruler` | 286,321 | `runs/ruler/model.pt` | 1,155,240 | `8cc8e0e6b95b145ca1a3ee882fca139b301396d800bb8229ccc252ad1371dc73` |
| `ruler` | `ruler` | 286,321 | `runs/ruler/config.json` | 853 | `f0299a38157cc91f706120a3976dfd3146e9525454896885cd2fb53d54790b77` |

---

## 3. Upstream BANK Releases & Manifests

### 3.1 BANK-v3-expanded (`C:\phoenix-target-overgraph\bank-v3-expanded-20261003-v02`)
- **Release:** `BANK-v3-expanded-v2-20261003` (`SYNTHETIC_ONLY`, `SEALED_MODEL_READY`)
- **Release Identity:** `720b5f077c9f72d7eded5b1216c93fb39839c1665de77247972fc658e2644b29`
- **Corpus Identity:** `748cf49fcfac317eb3eafb1c96fea1ec636f9d62b8d51beda5f8b6bfd0e43652`
- **File Map SHA-256:** `646873983886def393047b860fd91ddbb34daca97249a821b89be45b4bcbc3a9`
- **Counts:** `TRAIN_roots = 42,000` (`84,000` renderings), `DEV_roots = 6,900` (`13,800` renderings)

| Manifest / Seal File | Bytes | Verified SHA-256 |
|---|---:|---|
| `RELEASE-SEAL-v03.json` | 64,153 | `083d6df89c69b51637d4e7c5182c1c64ed807b75ccaa06e69a2d37499ed8c519` |
| `SEAL-REPLAY-v03.json` | 777 | `8ec74c9dd89e360531beb7228373c296165b7cf3280bf4dc10aa107c3cb9c0fd` |
| `FRIZZ-HANDOFF-v03.json` | 51,655 | `1b754e737585c6d746a51e20fc36ecb51e23fcd642b111d7cd144907276bc282` |
| `FRIZZ-HANDOFF.md` | 4,178 | `8ee23c1e8ba9e1163e0a2a4a2904eee9a2e22094a06ec8dcee4eca230a72d628` |
| `TRAIN-MANIFEST.json` | 33,522 | `d88b999b4e8e52f867fab1a9e06dbe888fbb6981f04a2f5774dbd1524468e9fe` |
| `DEV-MANIFEST.json` | 8,997 | `84664886c377d2dc8f8483553f10076bef174df3a0a5a35c3e2a16a45cdfe1a4` |

### 3.2 BANK-v4 (`C:\phoenix-data\banks\BANK-v4-20261003-v01`)
- **Identity:** `BANK-v4-typed-seven-20261003-v01` (`QUALIFIED_CONSTRUCTION_CURRICULUM`, `model_contact: false`)
- **Release Merkle Root:** `698413fe9d85684dc7c8466e056416a75ae7da112160ff5d5fe082e64ebe9f05`
- **Source Root:** `4a27b08c83b20d51432da844cc070eb194884574f7599e03cf406966e02f3c74`
- **Qualified Corpus Seal:** `sha256:66ed32b0e232a4aaf2a724864495d726d29ef6a4bba5d51970c526100c59aa6f`
- **Closeout Seal:** `sha256:4e86fc50027ad3abb6c636d1b2b0915e26645452303e43cdf6764b55ba53900d`
- **Counts:** `8,960` families, `35,840` roots, `71,680` renderings across 7 lanes (`TRAIN` 1,024 fam/lane, `DEV` 128 fam/lane; `TRANSFER` 128 fam/lane **FORBIDDEN**)

| Manifest / Release File | Bytes | Verified SHA-256 |
|---|---:|---|
| `RELEASE.json` | 17,594 | `936f0c8b0fb2a0e4c7dddee278649be1f2599adb8caf79088f8912d39cc42d2c` |
| `CONTRACT-v02.json` | 3,488 | `ee920359e4ac8e687caecd65e8105afffea7350644cba8006095c15058eba61c` |
| `HANDOFF.json` | 4,706 | `216584d058faac2b763d6ab53fec1ac7669b299337e6fd85d251e0a79f092bd4` |
| `SOURCE-MANIFEST.json` | 1,683 | `8644f7fa1507d0738f2f28f69ac926ed35436a2fcfa2884192061df002134b09` |
| `REPLAY.json` | 11,551 | `02cc4e1280f3bff19a1904b6e8657972e398fd96a033b7dd8252c76155de15a8` |
| `PUBLICATION.json` | 2,049 | `bc86f9db4fbef9ea55a996a06f33e48f0d8e46b95ce6f07f74bc0b223d17724f` |

### 3.3 BANK-v5 (`C:\phoenix-data\banks\BANK-v5-20261118-v01`)
- **Identity:** `BANK-v5-bounded-inquiry-20261118-v01` (`QUALIFIED_CONSTRUCTION_CURRICULUM`, `model_contact: false`)
- **Corpus Manifest Root:** `35fb9fe86a643e6516b5696bd564180f865b77741a6bb4fc315922c0942b72f5`
- **Source Identity:** `f1951043cdf7d74141483bed44decc0e02f718479894b765b49d7ebac85c463c`
- **Counts:** `30,720` families, `122,880` roots, `245,760` primary renderings, `30,720` diagnostic renderings across 10 lanes (`TRAIN` 2,048 fam/lane, `DEV` 256 fam/lane, `IID_AUDIT` 256 fam/lane; `MECHANISM_TRANSFER` and `JOINT_TRANSFER` **FORBIDDEN**)

| Manifest / Release File | Bytes | Verified SHA-256 |
|---|---:|---|
| `BUILD.json` | 62,171 | `90f0dbaa2001a0c9a776899b943f15ce2466c354279b4e893452943a60def4b6` |
| `CONTRACT-v01.json` | 5,880 | `f6a97a8cf7613968e3ec9897610f13ccaab855ffbb9ad98f03207527bfb0eeef` |
| `DATA-LOCATIONS.json` | 1,285 | `2b4bf2efdba3931b3118ec5707f99bcf58d72e1b6533d28594196b78b8b60d96` |
| `QUALIFICATION.json` | 5,601 | `2fc97dcc080374ecb700c32f442cbbf3b95e356bef9ecc134f9003f05fdf38fb` |
| `REPLAY.json` | 320 | `e1855d5fff78ff749c11a5752813cb6b92f4894d82e3a9a57b6fb2a1cabc60d9` |
| `PARENT-INVENTORY.json` | 2,267 | `fafaf5db47d107660645b5f6de8c95e9c8d5bf15317a683c2e1d79dd3f80acb6` |
