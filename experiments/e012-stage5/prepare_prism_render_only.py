"""Derive a render-only candidate from the exact frozen Prism source revision."""

from pathlib import Path
import subprocess
import sys


BASE = "7dffb158de30ebb8ef9d64f33c6b0b2d7c1e6313"
HEADER = b'''#pragma once
#include <cstdlib>
#include <cstring>

inline bool e012_render_only() {
    const auto * value = std::getenv("LLAMA_E012_RENDER_ONLY");
    return value != nullptr && std::strcmp(value, "1") == 0;
}
'''


def replace_once(source, before, after):
    if source.count(before) != 1:
        raise ValueError("EXACT_UPSTREAM_PATCH_ANCHOR_MISMATCH")
    return source.replace(before, after)


def patch_server(source):
    source = b'#include "llama-e012-render-only.h"\n' + source
    source = replace_once(source, b"    common_models_handler models_handler;", b'''    const bool render_only = e012_render_only();
    if (render_only && (is_run_by_cli || params.model.path.empty() || !params.offline ||
            params.hostname != "127.0.0.1" || params.warmup || params.n_gpu_layers != 0 ||
            params.ui || params.ui_mcp_proxy || params.api_keys.empty() ||
            params.speculative.has_dft() ||
            params.speculative.types != std::vector<common_speculative_type>{COMMON_SPECULATIVE_TYPE_NONE})) {
        SRV_ERR("%s\\n", "E012_RENDER_ONLY_CONFIGURATION_REFUSED");
        return 1;
    }
    common_models_handler models_handler;''')
    first = b'    ctx_http.get ("/health",                   ex_wrapper(routes.get_health));'
    source = replace_once(source, first, b'''    if (render_only) {
        ctx_http.get ("/health",         ex_wrapper(routes.get_health));
        ctx_http.get ("/props",          ex_wrapper(routes.get_props));
        ctx_http.post("/apply-template", ex_wrapper(routes.post_apply_template));
        ctx_http.post("/tokenize",       ex_wrapper(routes.post_tokenize));
    } else {
''' + first)
    anchor = b"    //\n    // Handle downloading model\n"
    return replace_once(source, anchor, b"    }\n\n" + anchor)


def patch_context(source):
    source = b'#include "llama-e012-render-only.h"\n' + source
    old = b"        ctx_tgt_seq_rm_type = common_context_can_seq_rm(ctx_tgt);"
    new = b'''        if (e012_render_only()) {
            ctx_tgt_seq_rm_type = COMMON_CONTEXT_SEQ_RM_TYPE_NO;
            SRV_INF("%s\\n", "E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED");
        } else {
            ctx_tgt_seq_rm_type = common_context_can_seq_rm(ctx_tgt);
        }'''
    return replace_once(source, old, new)


def patch_decode_guard(source):
    source = b'#include "llama-e012-render-only.h"\n' + source
    for operation in (b"encode", b"decode"):
        line = b"    const int ret = ctx->" + operation + b"(batch);"
        blocked = b'''    if (e012_render_only()) {
        LLAMA_LOG_ERROR("%s\\n", "E012_RENDER_ONLY_INFERENCE_REFUSED");
        return -3;
    }
'''
        source = replace_once(source, line, blocked + line)
    return source


def main(root):
    def git(*args):
        return subprocess.check_output(["git", "-C", str(root), *args])

    if git("rev-parse", "HEAD").decode("ascii").strip() != BASE or git("status", "--porcelain"):
        raise ValueError("EXACT_CLEAN_PRISM_REVISION_REQUIRED")
    edits = {
        "tools/server/server.cpp": patch_server,
        "tools/server/server-context.cpp": patch_context,
        "src/llama-context.cpp": patch_decode_guard,
    }
    derived = {path: edit(git("show", f"HEAD:{path}")) for path, edit in edits.items()}
    with (root / "include/llama-e012-render-only.h").open("xb") as file:
        file.write(HEADER)
    for path, contents in derived.items():
        (root / path).write_bytes(contents)
    print(f"Derived render-only source from {BASE}")


if __name__ == "__main__":
    main(Path(sys.argv[1]).resolve(strict=True))
