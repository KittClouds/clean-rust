# Slipstream inheritance for GENESIS Foundry V01

Slipstream changes query-time working geometry only. It leaves GNRF v1, compiled representation bytes, generation identity, activation, source binding, parent configuration identity, and persistent state unchanged. The compiled-reopen W1-H / IDX-P1 goldens passed with window widths 256, 2,048, and 16,384, so the tested window profile remains compatible with the inherited representation on that contract.

Foundry may treat the selected window width and query workspace as runtime execution configuration, not as a new persistent artifact format. A future host that stores the choice must pin it to an explicit execution configuration identity and must continue to preserve source and generation bindings. No evidence here qualifies a new representation version, mapped serving, artifact lifecycle, activation economics, or concurrent generation replacement.

The million-document results establish a useful reduction in retained allocator bytes for the measured workspace, while leaving a population-sized scratch floor. Any future format or activation claim must measure that serving-state floor separately from the per-reader Slipstream workspace.
