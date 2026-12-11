# GLiNER Runtime Source Snapshot

This directory is stored as ordinary source files in this publication because the runner uses it through a relative Cargo path.

The source starts from the local gitlink revision a639bad1ee744a7884deea2bd01512fddd886b8d. The working source also contained an uncommitted runtime.rs change. That change is retained here: GLINER2_STRICT_DEVICE=1 makes CUDA provider failure explicit, and GLINER2_PROFILE_DIR enables ONNX profiling output. No model weights or runtime binaries are included.

The upstream/local nested repository had no publishable Git remote. This snapshot avoids creating a branch that points at a machine-local repository.
