# ROB-02A Source and Menu Manifest v01

## Controlled instrument

- Generator: `analysis/rob02a_generate.py` (sha256 `1d981a0a8cd379ea578d8d08e295d997864746c5bc925b9635d0d9d9e62e6c5f`).
- Instrument: `inputs/rob02a_instrument.json` (sha256 `4cabf4490e5c28c4c52d044d9b0261eec518b908f56dd14e9c112066b1452773`).
- Splits: development (name prefix `d`, seed 101) and fresh audit (prefix `a`, seed 202), disjoint names.

| Split | Roots | Basic menus (min-max) | Crowded menus (min-max) | Witnesses |
|---|---:|---|---|---:|
| dev | 24 | 10-14 | 32-40 | 1209 |
| audit | 24 | 12-14 | 32-40 | 1233 |

## Natural-source panel

- Source: ROB-01B-N pinned candidate list `gen-v4-rob-01bn/sources/kep_candidate_lines.json` (52 lines, commit 7f857a9c, kubernetes/enhancements).
- Source sha256: `a41fe37cc8c1579cf71db3ab1a5e6562778f39759407427520c7360169834260`.
- Annotations: `inputs/rob02a_natural_annotations.json` (sha256 `f23402384708d2b0c968333028db4271392ef9d926bf047a9adb98779c953633`), written by `analysis/rob02a_natural_annotations.py`.
- Roots: 12; witness annotations: 33. Menus are the lines naming a query identifier (2 to 6). Not crowded; no selection probe on this panel.

| Root | Query | Menu size |
|---|---|---:|
| nat-N01 | depends_on(KEP-6122, KEP-1287) | 6 |
| nat-N02 | depends_on(KEP-6072, KEP-5491) | 3 |
| nat-N03 | supersedes(KEP-5882, KEP-3973) | 2 |
| nat-N04 | merged_into(KEP-5832, KEP-4671) | 2 |
| nat-N05 | depends_on(KEP-5981, KEP-5690) | 5 |
| nat-N06 | depends_on(KEP-6406, KEP-5004) | 3 |
| nat-N07 | implements(KEP-3257, KEP-2451) | 2 |
| nat-N08 | derived_from(KEP-5474, KEP-3857) | 2 |
| nat-N09 | merged_into(KEP-6090, KEP-6035) | 2 |
| nat-N10 | depends_on(KEP-5073, KEP-4153) | 2 |
| nat-N11 | depends_on(KEP-2232, KEP-5440) | 2 |
| nat-N12 | supersedes(KEP-6090, KEP-6035) | 2 |
