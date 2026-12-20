# Phoenix Library R06

R06 uses the verified R05 shell and a new analysis bridge. The bridge feeds the frozen GLiNER 2.5 Small Arm D runner into Phoenix's existing mention arbitration, structural producer and ModernBERT NLI. The default is CUDA batch 8, an FP16 encoder, an FP32 boundary head, deterministic registry rescue and neural inference on every runner window.

The launcher reopens the existing Library workspace and its saved scene. The next analysis uses the new engine. The bridge checks the registry revision from the analysis request, then passes a snapshot to the runner. It validates the returned document digest, exact UTF-8 spans, full coverage and mention count before passing results to Phoenix.

The bridge launches the frozen command line executable for each analysis. CUDA model startup is part of that operation. The runner needs short lived local files for its input and output, which the bridge removes on normal return or a handled error. The app's existing analysis records remain local.

## Reopen or roll back

- R06 launcher `C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\Launch-Phoenix-Library-R06.ps1`.
- R05 rollback launcher `C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\Launch-Phoenix-Library-Integrated.ps1`. Close R06 normally before using it. The pre-cutover workspace backup location is in the cutover receipt.

## Build and evidence

The bridge source is under `source\rust-native\phoenix`, based on commit `b50d3c78e145d6e8b6cd1c4e848ea4f3bd3c4d8a`. Build package `phoenix-analysis-bridge` with locked offline dependencies. The release build uses thin LTO, eight codegen units and a target on D:. The shell binary and its source identity are pinned in the stage receipt.

`Verify-R06-Synthetic.ps1` uses the resident bridge protocol with a synthetic UTF-8 document and a revision-bound registry. It checks full coverage, a positive rescue, publication of the structural and analysis artifacts, and ModernBERT output. `Switch-Phoenix-Library-To-R06.ps1` uses the smoke receipt to bind the tested bridge and assets to the cutover.
