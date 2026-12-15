# LA-02 · Natural Witness Distance & Temporal Availability Atlas

## `IDENTITY` Witness Distance Distribution (Sentences, Paragraphs, Tokens)
| Slice | `IDENTITY` Links | Sent Dist (med / p90 / max) | Par Dist (med / p90) | Tok Dist (med / p90 / max) | Earlier Witness % | Later Witness % | Both % |
|---|---:|---|---|---|---:|---:|---:|
| `DA-REG::GUM` (`226`) | `81602` | `2.0 / 27.0 / 214` | `0.0 / 9.0` | `32.0 / 516.0 / 1,850` | `77.34%` | `77.34%` | `54.68%` |
| `DA-REG::LitBank` (`100`) | `40188` | `3.0 / 56.0 / 178` | `3.0 / 56.0` | `74.0 / 1,397.0 / 3,376` | `90.73%` | `90.73%` | `81.46%` |
| `DA-FRESH::Re-DocRED` (`134`) | `1619` | `2.0 / 7.0 / 17` | `0.0 / 0.0` (seq) | `55.0 / 173.0 / 404` | `67.32%` | `67.32%` | `34.63%` |
| **`DA-FRESH::CRAFT` (`16`)** | **`20889`** | **`23.0 / 231.0 / 490`** | **`6.0 / 58.0`** | **`489.0 / 4,982.0 / 10,951`** | **`78.40%`** | **`78.40%`** | **`56.80%`** |
| **`DA-FRESH` Combined (`150`)** | `22508` | `17.0 / 223.0 / 490` | `4.0 / 56.0` | `360.0 / 4,843.0 / 10,951` | `77.37%` | `77.37%` | `54.74%` |

## Scientific Implications for `WM-01`
- **Forward vs Bidirectional asymmetry:** Across all multi-mention cluster occurrences, `67.3%–90.7%` possess an *earlier* witness (`causal` regime) and symmetrically `67.3%–90.7%` possess a *later* witness (`offline` backward-only), while in `Re-DocRED` `65.4%` of multi-cluster mentions have **one-sided** context only (first or last in chain — proving why bidirectional `W6` materially expands witness reach!).
- **`CRAFT` stresses extreme-gap memory:** Median `IDENTITY` witness span is **`489` tokens** (`p90 = 4,982` tokens, max `10,951`), directly discriminating selective vs scalar forgetting (`WM-H05`) across 100+ intervening paragraphs.
