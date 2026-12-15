# A004 Controller Compile Failure

The A004 attempt stopped while compiling its in-process Windows Job Object helper. PowerShell reported a C# duplicate member name: ReplayJob.Accounting conflicted with its nested Accounting struct. The runner failed before preflight directory creation, archive extraction, admission receipt creation, or Python process creation.

No historical replay instrument ran, no Python result was written, and no campaign replay CPU or wall budget was consumed. The failed runner is retained unchanged. The corrected retry uses a fresh A005 identity.