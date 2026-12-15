# Drive D: Storage Contract (`DRIVE-D-STORAGE-CONTRACT`)

## Canonical Root

`D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\`

Inspection of Drive D: (`Elements`, `NTFS`, `2,000,363,188,224` bytes total, `333,135,122,432` bytes free at D0 baseline) confirmed no pre-existing `Kinetic-Kammi\Research-Banks\` directory hierarchy (`D:\kammi-preservation` and `D:\kammi-v3-evidence-allowlist` serve snapshot preservation and V3 allowlist roles respectively). Therefore `D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\` is established as the canonical Atlas root.

## Mandatory Environment Isolation

All Python/Hugging Face/temporary tool invocations touching the Atlas must set:

```powershell
$env:HF_HOME = "D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\scratch\hf-home"
$env:HF_HUB_CACHE = "D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\scratch\hf-hub"
$env:HF_DATASETS_CACHE = "D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\scratch\hf-datasets"
$env:TMP = "D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\scratch\tmp"
$env:TEMP = "D:\Kinetic-Kammi\Research-Banks\Linguistic-Atlas\scratch\tmp"
```

## Resource Ceilings & Failure Rule

- **Storage budget ceiling:** `2.0 GiB` (`2,147,483,648` bytes) total across raw, normalized, populations, views, partitions, logs, and scratch.
- **RAM ceiling:** `2.0 GiB` per batch job (host total `31.89 GiB`, `6.80 GiB` free at baseline).
- **Thread ceiling:** `4` worker threads max.
- **Zero C: fallback:** If Drive D: is unavailable or budget is exceeded, execution halts immediately rather than falling back to Drive C:.
- **Selective Library Registration:** Only lightweight scientific reports, charters, schemas, manifests, and receipts (`< 2 MiB` each) are mirrored/registered for Kammi V3 & Library indexing; bulk raw and normalized datasets remain strictly on Drive D:.
