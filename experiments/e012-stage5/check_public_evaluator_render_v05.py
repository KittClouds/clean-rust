"""Replay only the eight independently cleared public requests through the frozen renderer."""

from contextlib import closing
import ctypes
from ctypes import wintypes
import hashlib
import http.client
import json
import os
from pathlib import Path
import secrets
import socket
import struct
import subprocess
import sys
import time


TASKS = (
    "bea451c31f077e5d130a969af322d7cd", "945b957329a25fd9f17c88d0475f3ea1",
    "0853c564a8856a6a2aec1abf73c663a0", "e746771b06dcc6b36232b3bcafd215a6",
)
PINNED = {
    "small": (
        Path(r"D:\phoenix-runtimes\llama.cpp\b10982\runtime\llama-server.exe"),
        "ffaee576ad271ede87b92a7d8c3863dc8f331bbac666ee00099c250e8809e743",
        Path(r"D:\phoenix-models\candidates\minicpm5-2b\2079a22f3beaa4e306449978533478fe0522f4b3\MiniCPM5-2B-Q8_0.gguf"),
        "c5415f8989bf88a8288f1b55a3cc371af53c07b0faa220a63bd7a990cfaba078",
    ),
    "large": (
        Path(r"D:\phoenix-runtimes\prism-llama.cpp\prism-b10685-7dffb15\win-cuda-12.4\runtime\llama-server.exe"),
        "e0ea4fd53e6f0c741cbd28093b427f333ada0eb03b83073e1f99c483793ea976",
        Path(r"D:\phoenix-models\candidates\ternary-bonsai-2-27b\6ed5e12bf84b7a63069882c91dd9e9218647d17b\Ternary-Bonsai-2-27B-PTQ1_0.gguf"),
        "53107f530aa52eb00912263ab1ee29bd199261c87cd7b4ad4ca1318c1fe33ee3",
    ),
}
TRANSPORT_SHA = "602ddc1d9d20f9cc49af9d0bce9c95d11af0ff8231ae620683baf19ead6ec7e9"
PACKET_ROOT = Path(__file__).resolve().parent
TRANSPORT = PACKET_ROOT / "first-cell-public-captures-v01" / "FIRST-CELL-TRANSPORT-REPLAY-v01.json"
CREATE_NO_WINDOW = subprocess.CREATE_NO_WINDOW


def sha(data):
    return hashlib.sha256(data).hexdigest()


def file_sha(path):
    with path.open("rb") as file:
        return hashlib.file_digest(file, "sha256").hexdigest()


def public_requests():
    receipt = TRANSPORT.read_bytes()
    if sha(receipt) != TRANSPORT_SHA:
        raise ValueError("TRANSPORT_RECEIPT_DRIFT")
    expected = json.loads(receipt)["application_sha256"]
    requests = {}
    for role_index, role in enumerate(PINNED):
        for index, task in enumerate(TASKS):
            capture = PACKET_ROOT / "first-cell-public-captures-v01" / "capture-v01" / task
            if index == 2:
                capture = PACKET_ROOT.parent / "e012-pc-public-presentation-v01" / "capture-attempt8-v01"
            body = (capture / f"request-{role}.json").read_bytes()
            if sha(body) != expected[role_index * len(TASKS) + index]:
                raise ValueError("PUBLIC_REQUEST_DRIFT")
            request = json.loads(body)
            if request["model"] != f"e009-{role}-v5":
                raise ValueError("PUBLIC_REQUEST_ALIAS_DRIFT")
            e011 = json.loads((capture / "capture-receipt.json").read_bytes())
            requests[role, task] = body, request["messages"], {
                "request_id": e011.get("e011_request_id", e011.get("request_id")),
                "receipt_digest": e011.get("e011_receipt_digest"),
            }
    return requests


def json_call(conn, api_key, route, payload=None):
    if route not in ("/health", "/props", "/apply-template", "/tokenize"):
        raise ValueError("ROUTE_OUTSIDE_PUBLIC_RENDER_SCOPE")
    conn.request("GET" if payload is None else "POST", route, body=payload,
                 headers={"Content-Type": "application/json", "Authorization": f"Bearer {api_key}"})
    with conn.getresponse() as response:
        if response.status != 200:
            raise RuntimeError(f"HTTP_{response.status}")
        data = response.read(1024 * 1024 + 1)
    if len(data) > 1024 * 1024:
        raise ValueError("RESPONSE_LIMIT")
    return json.loads(data)


def wait_for_listener(process, port):
    tcp_table = ctypes.WinDLL("iphlpapi").GetExtendedTcpTable
    tcp_table.argtypes = [ctypes.c_void_p, ctypes.POINTER(wintypes.DWORD), wintypes.BOOL,
                          wintypes.ULONG, ctypes.c_int, wintypes.ULONG]
    tcp_table.restype = wintypes.DWORD
    address = int.from_bytes(socket.inet_aton("127.0.0.1"), "little")
    listen_rows = 3
    loopback_port = socket.htons(port)
    deadline = time.monotonic() + 75
    while time.monotonic() < deadline:
        if process.poll() is not None:
            raise RuntimeError(f"EVALUATOR_EXIT_{process.returncode}")
        size = wintypes.DWORD()
        if tcp_table(None, ctypes.byref(size), False, socket.AF_INET, listen_rows, 0) != 122:
            raise RuntimeError("TCP_LISTENER_TABLE_SIZE_FAILED")
        buf = ctypes.create_string_buffer(size.value)
        result = tcp_table(buf, ctypes.byref(size), False, socket.AF_INET, listen_rows, 0)
        if result == 0:
            count = struct.unpack_from("<I", buf)[0]
            for row in range(count):
                _, host, bound_port, _, _, pid = struct.unpack_from("<6I", buf, 4 + row * 24)
                if (host, bound_port & 0xffff, pid) == (address, loopback_port, process.pid):
                    return
        elif result != 122:
            raise RuntimeError("TCP_LISTENER_TABLE_READ_FAILED")
        time.sleep(0.2)
    raise RuntimeError("EVALUATOR_START_TIMEOUT")


def render_request(connection, api_key, body, messages, e011, unique_users, task, artifact):
    rendered = json_call(connection, api_key, "/apply-template", body)
    if set(rendered) != {"prompt"} or not isinstance(rendered["prompt"], str):
        raise ValueError("RENDER_SCHEMA_MISMATCH")
    prompt = rendered["prompt"]
    end = 0
    for message in messages:
        content = message["content"]
        index = prompt.find(content, end)
        if index < 0:
            raise ValueError("RENDERED_MESSAGE_OR_ORDER_MISMATCH")
        end = index + len(content)
    if any(content in prompt for other, content in unique_users.items() if other != task):
        raise ValueError("FOREIGN_TASK_MESSAGE_PRESENT")
    tokens = json_call(connection, api_key, "/tokenize", json.dumps({
        "content": prompt, "add_special": True, "parse_special": True,
    }).encode("utf-8"))["tokens"]
    if not tokens or not all(type(token) is int and token >= 0 for token in tokens):
        raise ValueError("TOKEN_SHAPE_MISMATCH")
    if len(tokens) >= 4096:
        raise ValueError("CONTEXT_LIMIT")
    token_bytes = json.dumps(tokens, separators=(",", ":")).encode("ascii")
    prompt_bytes = prompt.encode("utf-8")
    with artifact.open("xb") as file:
        file.write(prompt_bytes)
    token_artifact = artifact.with_suffix(".tokens.json")
    with token_artifact.open("xb") as file:
        file.write(token_bytes)
    return {"request_sha256": sha(body), "prompt_sha256": sha(prompt_bytes),
            "token_sha256": sha(token_bytes), "token_count": len(tokens), "prompt_file": artifact.name,
            "token_file": token_artifact.name, "e011": e011}


def run_process(role, inputs, sequence, label, out):
    image, _, model, _ = PINNED[role]
    users = {task: next(m["content"] for m in inputs[role, task][1] if m["role"] == "user") for task in TASKS}
    if len(set(users.values())) != len(TASKS):
        raise ValueError("PUBLIC_TASK_MESSAGES_NOT_DISTINCT")
    with socket.socket() as free_port:
        free_port.bind(("127.0.0.1", 0))
        port = free_port.getsockname()[1]
    env = {key: value for key, value in os.environ.items() if key.upper() in {"SYSTEMROOT", "WINDIR", "SYSTEMDRIVE"}}
    env["SystemRoot"] = os.environ["SystemRoot"]
    env.update(PATH=str(image.parent) + ";" + env["SystemRoot"] + "\\System32", TEMP=str(out), TMP=str(out),
               LLAMA_CACHE=str(out), CUDA_VISIBLE_DEVICES="-1")
    args = [str(image), "--model", str(model), "--alias", f"e009-{role}-v5", "--host", "127.0.0.1",
            "--port", str(port), "--ctx-size", "4096", "--reasoning", "off", "--no-warmup",
            "--device", "none", "--n-gpu-layers", "0", "--offline", "--no-webui"]
    api_key = secrets.token_hex(32)
    records = []
    with (out / f"{role}-{label}.log").open("xb") as log:
        process = subprocess.Popen([*args, "--api-key", api_key], cwd=out, env=env, stdin=subprocess.DEVNULL,
                                   stdout=log, stderr=subprocess.STDOUT, creationflags=CREATE_NO_WINDOW)
        try:
            wait_for_listener(process, port)
            with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=30)) as conn:
                deadline = time.monotonic() + 150
                while True:
                    try:
                        json_call(conn, api_key, "/health")
                        break
                    except RuntimeError as error:
                        if str(error) != "HTTP_503" or time.monotonic() >= deadline or process.poll() is not None:
                            raise
                        conn.close()
                        time.sleep(0.2)
                props = json_call(conn, api_key, "/props")
                template = props.get("chat_template")
                if not isinstance(template, str) or not template:
                    raise ValueError("EFFECTIVE_CHAT_TEMPLATE_UNVERIFIED")
                template_bytes = template.encode("utf-8")
                template_file = out / f"{role}-{label}.jinja"
                with template_file.open("xb") as file:
                    file.write(template_bytes)
                local_ports = []
                for index, task in enumerate(sequence):
                    data = render_request(conn, api_key, *inputs[role, task], users, task,
                                          out / f"{role}-{label}-{index:02d}.prompt")
                    data["task_id"] = task
                    local_ports.append(conn.sock.getsockname()[1] if conn.sock else None)
                    records.append(data)
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=25)
    return {"label": label, "pid": process.pid, "local_client_ports": local_ports, "calls": records,
            "effective_template_sha256": sha(template_bytes), "effective_template_file": template_file.name,
            "effective_chat_template_caps": props.get("chat_template_caps"),
            "arguments": [*args[1:], "--api-key", "<ephemeral>"]}


def main(out):
    inputs = public_requests()
    out.mkdir()
    receipt = {"schema": "kammi.e012.family0.public-evaluator-render.v1", "status": "INCOMPLETE",
               "role_scope": ["large"],
               "protected_input_opened": False, "generation_requested": False,
               "source_sha256": file_sha(Path(__file__)), "transport_sha256": TRANSPORT_SHA,
               "configuration": {"offline": True, "warmup": False, "gpu_layers": 0, "context": 4096,
                                 "reasoning": "off", "routes": ["/health", "/props", "/apply-template", "/tokenize"]},
               "results": {}}
    try:
        for role in receipt["role_scope"]:
            image, image_hash, model, model_hash = PINNED[role]
            print(f"Validating {role} runtime and model identities", flush=True)
            if file_sha(image) != image_hash or file_sha(model) != model_hash:
                raise ValueError("EVALUATOR_IDENTITY_MISMATCH")
            dependencies = {p.name: file_sha(p) for p in sorted(image.parent.glob("*.dll"))}
            result = {"image_sha256": image_hash, "model_sha256": model_hash, "runtime_dlls_sha256": dependencies,
                      "fresh": [], "interleaved": None}
            receipt["results"][role] = result
            for task_index, task in enumerate(TASKS):
                print(f"Rendering {role} fresh request {task_index + 1}/4", flush=True)
                result["fresh"].append(run_process(role, inputs, [task], f"fresh-{task_index}", out))
            order = [TASKS[i] for i in (0, 1, 0, 2, 3, 1, 2, 3)]
            print(f"Rendering {role} interleaved requests", flush=True)
            result["interleaved"] = run_process(role, inputs, order, "interleaved", out)
            if any(run["effective_template_sha256"] != result["interleaved"]["effective_template_sha256"]
                   for run in result["fresh"]):
                raise ValueError("EFFECTIVE_CHAT_TEMPLATE_DRIFT")
            fresh = {r["calls"][0]["task_id"]: r["calls"][0] for r in result["fresh"]}
            for record in result["interleaved"]["calls"]:
                if any(record[key] != fresh[record["task_id"]][key]
                       for key in ("request_sha256", "prompt_sha256", "token_sha256", "token_count")):
                    raise ValueError("INTERLEAVED_RENDER_MISMATCH")
        receipt["status"] = "RENDER_AND_INTERLEAVED_PROMPT_PARITY_OBSERVED"
    except (ValueError, OSError, RuntimeError, http.client.HTTPException, subprocess.SubprocessError) as error:
        code = str(error)
        receipt["failure_code"] = code if code.isascii() and code[:80].replace("_", "").isalnum() and len(code) <= 80 else type(error).__name__
    finally:
        with (out / "receipt.json").open("x", encoding="utf-8") as file:
            json.dump(receipt, file, indent=2)
            file.write("\n")
    print(receipt["status"], receipt.get("failure_code", ""), flush=True)
    return receipt["status"] == "RENDER_AND_INTERLEAVED_PROMPT_PARITY_OBSERVED"


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Pass one new public evidence directory.")
    raise SystemExit(0 if main(Path(sys.argv[1]).resolve()) else 1)
