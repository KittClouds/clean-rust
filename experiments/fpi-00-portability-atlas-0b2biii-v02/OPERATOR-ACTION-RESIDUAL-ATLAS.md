# Operator Action Residual Atlas

**Run ID:** `FPI-00-0B2BIII-GAUGE-V02`

## 1. Gate 08 Six-Regime Action Error `||P_R z_R - G_out P_D z_D|| / ||G_out P_D z_D||`

Evaluated across `1_Align_Fit_Z`, `2_Align_Check_Z`, `3_Dev_Support_Z` (actual paired seed traces) and synthetic algebraic probe spans `4_Basis_I16`, `5_In_Obs_Span`, `6_Out_Obs_Span`:

| Arm | Dir | `1_Align_Fit` RMS | `2_Align_Check` RMS | `3_Dev_Support` RMS | `4_Basis_I16` RMS | `5_In_Obs` RMS | `6_Out_Obs` RMS |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `G01 Raw` | `04->05` | `0.887279` | `0.871851` | `0.908500` | `0.0*` | `0.0*` | `0.0*` |
| `G02 SignedPerm` | `04->05` | `0.542046` | `0.531375` | `0.533677` | `0.0*` | `0.0*` | `0.0*` |
| `G05 OrthGauge` | `04->05` | `0.480795` | `0.496051` | `0.489304` | `0.0*` | `0.0*` | `0.0*` |
| `G06 MatrixALS` | `04->05` | `0.496903` | `0.510331` | `0.504470` | `0.0*` | `0.0*` | `0.0*` |
| `G08 VecRidge` | `04->05` | `0.675566` | `0.637948` | `0.640973` | `0.434899` | `0.447856` | `1.108246` |
| `G09 ReaderBridge` | `04->05` | `1.043383` | `1.036280` | `1.049138` | `1.216669` | `1.182340` | `5.085991` |
| `G05 OrthGauge` | `05->04` | `0.498352` | `0.515714` | `0.494676` | `0.0*` | `0.0*` | `0.0*` |
| `G08 VecRidge` | `05->04` | `0.691103` | `0.640291` | `0.628339` | `0.462701` | `0.479491` | `0.969043` |
| `G09 ReaderBridge` | `05->04` | `1.052845` | `1.049931` | `1.066169` | `1.274182` | `1.233449` | `4.953131` |

*\*Methodological Disclosure:* In regimes `4–6`, synthetic probes set $z_R = G_{\text{in}} z_D$ algebraically, so any bilinear factorization $(G_{\text{out}} P_D G_{\text{in}}^T)(G_{\text{in}} z_D) = G_{\text{out}} P_D z_D$ gives `0.0` tautologically for orthogonal $G_{\text{in}}$. The decisive empirical measurements are **regimes `1–3`** on actual paired traces $(z_D, z_R)$ where $z_R \neq G_{\text{in}} z_D$. Here **every arm fails Screen S4 (`<= 0.10`)**: `G05` leaves `48.1%–51.6%` action RMS error, `G08` leaves `62.8%–69.1%`, and `G09` Reader Bridge (which does not preserve operator action) has `103.6%–106.6%` action RMS error.
