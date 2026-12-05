# Communication Lower Bounds (`SBP-07 Stage A2 & A4`)

## A2. Parity vs One-Way Indexed vs Interactive (`n in {2, 4, 8}`)
| Source Bits (`n`) | Parity Bits | One-Way Exact Bits | Interactive Payload+Ctrl (Rounds) | Interactive Saves Bits? |
|---|---|---|---|---|
| `2` | `1` | `2` | `1+1=2` (`2 rds`) | `False` |
| `4` | `1` | `4` | `1+2=3` (`2 rds`) | `True` |
| `8` | `1` | `8` | `1+3=4` (`2 rds`) | `True` |

## A4. Bottleneck Cut Bound `min(1, 2^b / N)`
| Outcomes (`N`) | Cut (`b` bits) | Transcripts (`2^b`) | Theoretical Bound | Exact Achieved |
|---|---|---|---|---|
| `4` | `1` | `2` | `0.5000` | `0.5000` |
| `4` | `2` | `4` | `1.0000` | `1.0000` |
| `4` | `4` | `16` | `1.0000` | `1.0000` |
| `4` | `8` | `256` | `1.0000` | `1.0000` |
| `16` | `1` | `2` | `0.1250` | `0.1250` |
| `16` | `2` | `4` | `0.2500` | `0.2500` |
| `16` | `4` | `16` | `1.0000` | `1.0000` |
| `16` | `8` | `256` | `1.0000` | `1.0000` |
| `256` | `1` | `2` | `0.0078` | `0.0078` |
| `256` | `2` | `4` | `0.0156` | `0.0156` |
| `256` | `4` | `16` | `0.0625` | `0.0625` |
| `256` | `8` | `256` | `1.0000` | `1.0000` |
