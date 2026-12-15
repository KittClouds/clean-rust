# Contract · Learned Capability ABI (`.wm01dgen`)

- **Magic & Version:** `WM1D` (`4` bytes) + `format_version=1` (`u32 LE`) + `payload_len` (`u32 LE`)
- **Format:** Deterministic little-endian header + parent `DVRVGEN2` identity/hash + feature schema lock + `fp32` linear & low-rank parameters + SHA-256 payload digest.
- **Parent generation bound:** `DVRVGEN2` (`sha256=91723528479ca78a3586fc4469040ba76a8e37992d7f40d82a34833a368462bb`)
- **Serialized artifact:** `D:\Kinetic-Kammi\Research-Banks\DV-WM-01D\generations\wm01d_cand.wm01dgen` (`5479 bytes`, `sha256=97a28ff03dde5eab661f5503360ff095025bb851d183fb748e58c99034c09f33`)
- **Lifecycle verified:** `locate -> validate -> decode -> bind -> activate(research) -> disable -> enable -> reset -> retire -> restore -> release`
- **Boundary:** Production consumers (`RF0`, `R`, `C`) cannot activate `Qualification: HOLD` research generations without an explicit custody grant (`verify_authority_fence`).
