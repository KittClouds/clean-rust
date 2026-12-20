# Interface Sufficiency Atlas (`SBP-07 Stage A`)

## A1. Two-Bit FIFO Interface (`3` Static Classes vs `4` Dynamic Classes — Both `ceil(log2)=2` Bits)
| Protocol | Payload Bits | Decoder (B) | Imm Sum Acc | Future (`SHIFT_APP_0`) Acc |
|---|---|---|---|---|
| `Full_State_2b` | `2` | `0` | `1.00` | `1.00` |
| `Sum_Only_2b` | `2` | `3` | `1.00` | `0.75` |
| `Sum_Plus_Newest_2b` | `2` | `4` | `1.00` | `1.00` |
| `Packed_2Bit_Direct` | `2` | `0` | `1.00` | `1.00` |
| `Sum_Plus_Receiver_Local_b1` | `2` | `2` | `1.00` | `1.00` |
| `No_Message_0b` | `0` | `0` | `0.50` | `0.50` |

## A5. Multi-Hop Survival (`3`-Hop Pipeline)
| Relay | Bits/Hop | First Irreversible Loss Interface | Imm Acc | Future Acc |
|---|---|---|---|---|
| `Lossless_Relay_4b` | `4` | `NONE` | `1.00` | `1.00` |
| `OutputOnly_Hop1` | `2` | `Hop_1 (S -> H1)` | `1.00` | `0.75` |
| `Truncated_Hop2` | `2` | `Hop_2 (H1 -> H2)` | `1.00` | `0.75` |
| `Task_Conditioned_2b` | `2` | `NONE` | `1.00` | `1.00` |
| `Receiver_SideInfo_SumPlusLocalB1` | `2` | `NONE` | `1.00` | `1.00` |
