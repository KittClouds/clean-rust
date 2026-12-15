# SELECTIVE MIGRATION & CONTINUITY ATLAS (`Stage B`)

Real Python `bytearray` record serialization (`HEADER=24B` + binary slots + `zlib.crc32`) with every source, staging, canonical metadata, controller, queue, scratch, and validation buffer billed in `B_peak`.

- **Matched `1/8` Closure Comparison:** `selective_regional` (`60 B` copied, `1` ticks, `1.0000` unaffected continuity) cuts copied bytes by **`87.5%`** vs `dup_and_migrate` (`480 B`) AND by **`87.5%`** vs strong `bounded_streaming_global` (`480 B`, `8` ticks).
- Notice why **streaming global** is a critical strong comparator: it matches `selective_regional`'s low `B_peak`, yet still touches all `K=8` groups (`8x` bytes moved and `8x` latency at `1/8` closure).

| Peak Cap | Closure | Method | Blocked | `B_peak` (B) | Bytes Copied | Bytes Reencoded | Latency (ticks) | Unaffected Cont. | Mig Cost | Intact |
|---:|---|---|---|---:|---:|---:|---:|---:|---:|---|
| `4096` | `1/8` | `dup_and_migrate` | `False` | `1612` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `1/8` | `bounded_streaming_global` | `False` | `1112` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `1/8` | `selective_regional` | `False` | `916` | `60` | `88` | `1` | `1.0000` | `0.00762` | `True` |
| `4096` | `1/8` | `in_place` | `False` | `780` | `32` | `88` | `1` | `1.0000` | `0.00640` | `True` |
| `4096` | `1/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `4096` | `1/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `4096` | `4/8` | `dup_and_migrate` | `False` | `1612` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `4/8` | `bounded_streaming_global` | `False` | `1112` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `4/8` | `selective_regional` | `False` | `1000` | `240` | `352` | `4` | `1.0000` | `0.01550` | `True` |
| `4096` | `4/8` | `in_place` | `False` | `864` | `128` | `352` | `4` | `1.0000` | `0.01060` | `True` |
| `4096` | `4/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `4096` | `4/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `4096` | `8/8` | `dup_and_migrate` | `False` | `1612` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `8/8` | `bounded_streaming_global` | `False` | `1112` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `8/8` | `selective_regional` | `False` | `1112` | `480` | `704` | `8` | `0.0000` | `0.02600` | `True` |
| `4096` | `8/8` | `in_place` | `False` | `976` | `256` | `704` | `8` | `0.0000` | `0.01620` | `True` |
| `4096` | `8/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `0.0000` | `0.00000` | `True` |
| `4096` | `8/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `0.0000` | `0.00000` | `True` |
| `1024` | `1/8` | `dup_and_migrate` | `True` | `1056` | `120` | `176` | `1` | `0.0000` | `0.01025` | `True` |
| `1024` | `1/8` | `bounded_streaming_global` | `True` | `1028` | `300` | `440` | `5` | `0.0000` | `0.01813` | `True` |
| `1024` | `1/8` | `selective_regional` | `False` | `916` | `60` | `88` | `1` | `1.0000` | `0.00762` | `True` |
| `1024` | `1/8` | `in_place` | `False` | `780` | `32` | `88` | `1` | `1.0000` | `0.00640` | `True` |
| `1024` | `1/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `1024` | `1/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `1024` | `4/8` | `dup_and_migrate` | `True` | `1056` | `120` | `176` | `1` | `0.0000` | `0.01025` | `True` |
| `1024` | `4/8` | `bounded_streaming_global` | `True` | `1028` | `300` | `440` | `5` | `0.0000` | `0.01813` | `True` |
| `1024` | `4/8` | `selective_regional` | `False` | `1000` | `240` | `352` | `4` | `1.0000` | `0.01550` | `True` |
| `1024` | `4/8` | `in_place` | `False` | `864` | `128` | `352` | `4` | `1.0000` | `0.01060` | `True` |
| `1024` | `4/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `1024` | `4/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `1.0000` | `0.00000` | `True` |
| `1024` | `8/8` | `dup_and_migrate` | `True` | `1056` | `120` | `176` | `1` | `0.0000` | `0.01025` | `True` |
| `1024` | `8/8` | `bounded_streaming_global` | `True` | `1028` | `300` | `440` | `5` | `0.0000` | `0.01813` | `True` |
| `1024` | `8/8` | `selective_regional` | `True` | `1028` | `300` | `440` | `5` | `0.0000` | `0.01813` | `True` |
| `1024` | `8/8` | `in_place` | `False` | `976` | `256` | `704` | `8` | `0.0000` | `0.01620` | `True` |
| `1024` | `8/8` | `fixed_cow` | `False` | `688` | `0` | `0` | `0` | `0.0000` | `0.00000` | `True` |
| `1024` | `8/8` | `no_migration` | `False` | `688` | `0` | `0` | `0` | `0.0000` | `0.00000` | `True` |
