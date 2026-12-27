"""Gives the hosted agents (ChatGPT and Gemini) the Lean room, on top of their Workbench connection.

Those connections answer one call at a time and their apps do not wait long, while Lean may need
minutes. So a proof that is not ready within WAIT seconds is answered with a ticket, and Lean goes on
beside the other tools. Everything else passes through to the Workbench unchanged.

Hosted agents send the source itself: they cannot name a file on this computer.
"""
import json
import secrets
import subprocess
import threading
import time
from collections import OrderedDict

ROOM = [r"C:\orraenix-lean\room\lean-room.exe", "serve", r"C:\orraenix-lean"]
LEAN, SEARCH = "orraenix_lean", "orraenix_lean_search"
WAIT = 4.0         # one call holds up the agent's other tools for at most this long
RUNNING_MAX = 3    # the room takes one visitor at a time anyway
KEPT_MAX = 30      # finished answers kept for their ticket
LONGEST = 1500     # a wait for a place, Lean, the judge and the second checker, with room to spare
CODE_MAX = 200_000  # the ChatGPT connection ends at a request over 256 KB
TICKET = ("\n\nThis connection cannot wait for long. If Lean is not ready at once you get `status: working` and a "
          "`ticket`. Call this tool again with only that `ticket` to collect the answer; use other tools in between.")


def text(value, bad=False):
    value = value if isinstance(value, str) else json.dumps(value, ensure_ascii=False)
    return {"result": {"content": [{"type": "text", "text": value}], "isError": bad}}


class Room:
    """One copy of the room's program, asked one thing."""

    def ask(self, method, params, seconds):
        asked = [dict(jsonrpc="2.0", id=1, method="initialize", params={"protocolVersion": "2025-06-18"}),
                 dict(jsonrpc="2.0", id=2, method=method, params=params)]
        ran = subprocess.run(ROOM, input="".join(json.dumps(a) + "\n" for a in asked).encode(), stdout=subprocess.PIPE,
                             stderr=subprocess.DEVNULL, timeout=seconds, creationflags=subprocess.CREATE_NO_WINDOW)
        answer = json.loads(ran.stdout.splitlines()[1])
        return {k: answer[k] for k in ("result", "error") if k in answer}


class LeanRoom:
    def __init__(self, base, room=None):
        self.base, self.room = base, room or Room()
        self.jobs, self.lock = OrderedDict(), threading.Lock()
        self.added = {}
        try:
            for tool in self.room.ask("tools/list", {}, 20)["result"]["tools"]:
                if tool["name"] == LEAN:
                    tool["description"] = tool["description"].replace(
                        "Give `code`, or `file` with the full path to a .lean file.", "Give `code`.") + TICKET
                    shape = tool["inputSchema"]["properties"]
                    del shape["file"]
                    shape["code"]["maxLength"] = CODE_MAX
                    shape["ticket"] = {"type": "string", "description": "From an earlier answer, instead of code."}
                if tool["name"] in (LEAN, SEARCH):
                    self.added[tool["name"]] = tool
        except (OSError, ValueError, KeyError, IndexError, subprocess.SubprocessError):
            self.added = {}  # the Workbench must start with or without the Lean room

    @property
    def tools(self):
        return {**self.base.tools, **self.added}

    def dispatch(self, method, params):
        if method == "tools/list":
            return {"result": {"tools": list(self.tools.values())}}
        name = params.get("name") if method == "tools/call" else None
        if not isinstance(name, str) or name not in self.added:
            return self.base.dispatch(method, params)
        args = params.get("arguments", {})
        if not isinstance(args, dict):
            return text("INVALID: arguments must be an object", True)
        if name == SEARCH:
            try:
                return self.room.ask("tools/call", {"name": SEARCH, "arguments": args}, 10)
            except (OSError, ValueError, IndexError, subprocess.SubprocessError):
                return text("The search is not available just now. Try again.", True)
        if "file" in args:
            return text("INVALID: send the source as code; files on the computer cannot be named here", True)
        if "ticket" in args:
            return self.collect(args)
        return self.start(args)

    def start(self, args):
        with self.lock:
            if sum(not job["done"].is_set() for job in self.jobs.values()) >= RUNNING_MAX:
                return text(f"BUSY: {RUNNING_MAX} proofs are still running here. Collect one by its ticket first.", True)
            ticket = secrets.token_hex(8)
            job = self.jobs[ticket] = {"done": threading.Event(), "began": time.monotonic(), "answer": None}
            for old in [t for t, j in self.jobs.items() if j["done"].is_set()][: max(0, len(self.jobs) - KEPT_MAX)]:
                del self.jobs[old]

        def work():
            try:
                job["answer"] = self.room.ask("tools/call", {"name": LEAN, "arguments": args}, LONGEST)
            except Exception:
                job["answer"] = text("The Lean room did not answer. Send the code again.", True)
            finally:
                job["done"].set()

        threading.Thread(target=work, daemon=True).start()
        return self.wait(ticket, job)

    def collect(self, args):
        ticket = args["ticket"]
        job = self.jobs.get(ticket) if isinstance(ticket, str) and set(args) == {"ticket"} else None
        if job is None:
            return text("INVALID: give only a ticket from an earlier answer. Old tickets are forgotten; send the code again.", True)
        return self.wait(ticket, job)

    @staticmethod
    def wait(ticket, job):
        if job["done"].wait(WAIT):
            return job["answer"]
        return text({"status": "working", "ticket": ticket, "seconds_so_far": round(time.monotonic() - job["began"]),
                     "advice": "Lean is still at work, or waiting for its turn. Call again with only this ticket."})
