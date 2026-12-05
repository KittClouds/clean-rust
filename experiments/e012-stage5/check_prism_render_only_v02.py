"""Independently reviewable public render-only flight for the corrected Prism build."""

from contextlib import closing
import http.client
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import sys
import time

from check_public_evaluator_render_v05 import (
    PINNED, TASKS, TRANSPORT_SHA, file_sha, json_call, public_requests, sha, wait_for_listener,
)


ROLE = "large"
BUILD_ROOT = Path(r"D:\kammi-preservation\e012-prism-render-only-v01")
BUILD_MANIFEST = BUILD_ROOT / "build-identity.json"
READY_BUDGET_SECONDS = 180
LARGE_TEMPLATE_SHA256 = "c3cf9e34abf4f9e36c2d72165aa9c132d3e2a725b6c2586aaa3a8af9d7a81041"


def ensure_inference_absent(connection, key):
    paths = ("/v1/chat/completions", "/v1/completions", "/v1/embeddings", "/infill", "/v1/responses")
    outcome = {}
    for path in paths:
        connection.request("POST", path, body=b"{}", headers={"Content-Type": "application/json",
                                                               "Authorization": f"Bearer {key}"})
        with connection.getresponse() as response:
            response.read(8192)
            if response.status != 404:
                raise ValueError("INFERENCE_ENDPOINT_NOT_ABSENT")
            outcome[path] = response.status
    return outcome


def render_request(connection, key, body, messages, e011, artifact):
    rendered = json_call(connection, key, "/apply-template", body)
    if set(rendered) != {"prompt"} or not isinstance(rendered["prompt"], str):
        raise ValueError("RENDER_SCHEMA_MISMATCH")
    prompt = rendered["prompt"]
    prompt_bytes = prompt.encode("utf-8")
    with artifact.open("xb") as file:
        file.write(prompt_bytes)
    if [message["role"] for message in messages] != ["system", "user"]:
        raise ValueError("FROZEN_MESSAGE_ROLES_MISMATCH")
    # This exact GGUF template trims both message bodies and emits the empty thinking block
    # when reasoning is off. Compare the whole rendered byte sequence, including wrappers.
    expected_prompt = "".join(
        f'<|im_start|>{m["role"]}\n' + m["content"].strip(" \t\r\n\f\v") + "<|im_end|>\n"
        for m in messages
    ) + "<|im_start|>assistant\n<think>\n\n</think>\n\n"
    if prompt != expected_prompt:
        raise ValueError("PINNED_TEMPLATE_OUTPUT_MISMATCH")
    tokens = json_call(connection, key, "/tokenize", json.dumps({
        "content": prompt, "add_special": True, "parse_special": True,
    }).encode("utf-8"))["tokens"]
    if not tokens or len(tokens) >= 4096 or not all(type(t) is int and t >= 0 for t in tokens):
        raise ValueError("TOKEN_SHAPE_OR_CONTEXT_MISMATCH")
    token_bytes = json.dumps(tokens, separators=(",", ":")).encode("ascii")
    token_path = artifact.with_suffix(".tokens.json")
    with token_path.open("xb") as file:
        file.write(token_bytes)
    return {"request_sha256": sha(body), "prompt_sha256": sha(prompt_bytes), "token_sha256": sha(token_bytes),
            "token_count": len(tokens), "prompt_file": artifact.name, "token_file": token_path.name, "e011": e011}


def run_process(image, model, inputs, sequence, label, out):
    with socket.socket() as free_port:
        free_port.bind(("127.0.0.1", 0))
        port = free_port.getsockname()[1]
    key = secrets.token_hex(32)
    env = {name: os.environ[name] for name in ("SystemRoot", "WINDIR", "SYSTEMDRIVE") if name in os.environ}
    env.update(PATH=str(image.parent) + ";" + os.environ["SystemRoot"] + "\\System32", TEMP=str(out), TMP=str(out),
               LLAMA_CACHE=str(out), CUDA_VISIBLE_DEVICES="-1", LLAMA_E012_RENDER_ONLY="1")
    args = [str(image), "--model", str(model), "--alias", "e009-large-v5", "--host", "127.0.0.1",
            "--port", str(port), "--ctx-size", "4096", "--reasoning", "off", "--no-warmup",
            "--device", "none", "--n-gpu-layers", "0", "--offline", "--no-webui"]
    started = time.monotonic()
    results, client_ports = [], []
    log_file = out / f"large-{label}.log"
    with log_file.open("xb") as log:
        process = subprocess.Popen([*args, "--api-key", key], cwd=out, env=env, stdin=subprocess.DEVNULL,
                                   stdout=log, stderr=subprocess.STDOUT, creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            wait_for_listener(process, port)
            with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=20)) as conn:
                while True:
                    try:
                        json_call(conn, key, "/health")
                        break
                    except RuntimeError as error:
                        if str(error) != "HTTP_503" or time.monotonic() - started > READY_BUDGET_SECONDS:
                            raise
                        conn.close()
                        time.sleep(0.25)
                ready_seconds = round(time.monotonic() - started, 3)
                props = json_call(conn, key, "/props")
                template = props.get("chat_template")
                if not isinstance(template, str) or not template:
                    raise ValueError("EFFECTIVE_TEMPLATE_MISSING")
                template_bytes = template.encode("utf-8")
                if sha(template_bytes) != LARGE_TEMPLATE_SHA256:
                    raise ValueError("FROZEN_EFFECTIVE_TEMPLATE_DRIFT")
                template_file = out / f"large-{label}.jinja"
                with template_file.open("xb") as file:
                    file.write(template_bytes)
                blocked = ensure_inference_absent(conn, key)
                for index, task in enumerate(sequence):
                    result = render_request(conn, key, *inputs[ROLE, task],
                                            out / f"large-{label}-{index:02d}.prompt")
                    result["task_id"] = task
                    results.append(result)
                    client_ports.append(conn.sock.getsockname()[1] if conn.sock else None)
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=25)
    trace = log_file.read_bytes()
    if (trace.count(b"E012_RENDER_ONLY_SEQUENCE_PROBE_SKIPPED") != 1 or
            b"E012_RENDER_ONLY_INFERENCE_REFUSED" in trace):
        raise ValueError("RENDER_ONLY_TRACE_MISMATCH")
    return {"label": label, "pid": process.pid, "ready_seconds": ready_seconds,
            "arguments": args[1:], "inference_endpoints": blocked,
            "effective_template_file": template_file.name, "effective_template_sha256": sha(template_bytes),
            "effective_chat_template_caps": props.get("chat_template_caps"), "local_client_ports": client_ports,
            "calls": results, "log_sha256": sha(trace)}


def main(out):
    out.mkdir()
    report = {"schema": "kammi.e012.family0.corrected-prism-public-render.v1", "status": "INCOMPLETE",
              "protected_inputs_opened": False, "generation_requested": False, "fresh": [], "interleaved": None,
              "ready_budget_seconds": READY_BUDGET_SECONDS, "operator_source_sha256": file_sha(Path(__file__)),
              "transport_sha256": TRANSPORT_SHA, "render_only_mode": "LLAMA_E012_RENDER_ONLY=1"}
    try:
        inputs = public_requests()
        manifest_data = BUILD_MANIFEST.read_bytes()
        manifest = json.loads(manifest_data)
        image = Path(manifest["binary"])
        model, model_hash = PINNED[ROLE][2:]
        if not image.resolve(strict=True).is_relative_to(BUILD_ROOT / "build") or file_sha(image) != manifest["binary_sha256"]:
            raise ValueError("CORRECTED_BINARY_IDENTITY_MISMATCH")
        print("Checking the frozen large model hash", flush=True)
        if file_sha(model) != model_hash:
            raise ValueError("FROZEN_MODEL_IDENTITY_MISMATCH")
        report.update(image_sha256=manifest["binary_sha256"], build_manifest_sha256=sha(manifest_data), model_sha256=model_hash)
        for index, task in enumerate(TASKS):
            print(f"Corrected large renderer: fresh task {index + 1}/4", flush=True)
            report["fresh"].append(run_process(image, model, inputs, [task], f"fresh-{index}", out))
        print("Corrected large renderer: interleaved sequence", flush=True)
        order = [TASKS[i] for i in (0, 1, 0, 2, 3, 1, 2, 3)]
        report["interleaved"] = run_process(image, model, inputs, order, "interleaved", out)
        fresh = {r["calls"][0]["task_id"]: r["calls"][0] for r in report["fresh"]}
        if any(r["effective_template_sha256"] != report["interleaved"]["effective_template_sha256"] for r in report["fresh"]):
            raise ValueError("EFFECTIVE_TEMPLATE_DRIFT")
        for call in report["interleaved"]["calls"]:
            if any(call[key] != fresh[call["task_id"]][key]
                   for key in ("request_sha256", "prompt_sha256", "token_sha256", "token_count")):
                raise ValueError("INTERLEAVED_RENDER_MISMATCH")
        report["status"] = "CORRECTED_RENDER_AND_INTERLEAVED_PARITY_OBSERVED"
    except (ValueError, OSError, RuntimeError, http.client.HTTPException, subprocess.SubprocessError) as error:
        code = str(error)
        report["failure_code"] = code if code.isascii() and code.replace("_", "").isalnum() and len(code) <= 80 else type(error).__name__
    finally:
        with (out / "receipt.json").open("x", encoding="utf-8") as file:
            json.dump(report, file, indent=2)
            file.write("\n")
    print(report["status"], report.get("failure_code", ""), flush=True)
    return report["status"] == "CORRECTED_RENDER_AND_INTERLEAVED_PARITY_OBSERVED"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pass one new public render evidence directory.")
    raise SystemExit(0 if main(Path(sys.argv[1]).resolve()) else 1)
