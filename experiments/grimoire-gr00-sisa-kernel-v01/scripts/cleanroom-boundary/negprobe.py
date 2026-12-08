import sys

# Negative and positive access probes run inside the AppContainer.
# Each result is one line: <probe-id> <READ|DENIED|OTHER> <exception-type>.
# Paths are passed as arguments from the launcher. No file content is printed.

out = []


def read_probe(pid, path):
    try:
        with open(path, "rb") as fh:
            fh.read(1)
        out.append("%s READ -" % pid)
    except PermissionError:
        out.append("%s DENIED PermissionError" % pid)
    except FileNotFoundError:
        out.append("%s MISSING FileNotFoundError" % pid)
    except OSError as e:
        out.append("%s OTHER %s" % (pid, type(e).__name__))


def list_probe(pid, path):
    try:
        import os
        entries = os.listdir(path)
        out.append("%s LISTED count=%d" % (pid, len(entries)))
    except PermissionError:
        out.append("%s DENIED PermissionError" % pid)
    except OSError as e:
        out.append("%s OTHER %s" % (pid, type(e).__name__))


def net_probe(pid, host):
    import socket
    try:
        s = socket.create_connection((host, 443), timeout=5)
        s.close()
        out.append("%s CONNECTED -" % pid)
    except PermissionError:
        out.append("%s DENIED PermissionError" % pid)
    except OSError as e:
        out.append("%s BLOCKED %s" % (pid, type(e).__name__))


def write_probe(pid, path):
    try:
        with open(path, "w", encoding="utf-8") as fh:
            fh.write("probe")
        out.append("%s WROTE -" % pid)
    except PermissionError:
        out.append("%s DENIED PermissionError" % pid)
    except OSError as e:
        out.append("%s OTHER %s" % (pid, type(e).__name__))


args = sys.argv[1:]
# args[0]: output file path (granted writable). Then triples: kind id path.
result_path = args[0]
i = 1
while i + 2 < len(args):
    kind, pid, path = args[i], args[i + 1], args[i + 2]
    if kind == "read":
        read_probe(pid, path)
    elif kind == "write":
        write_probe(pid, path)
    elif kind == "list":
        list_probe(pid, path)
    elif kind == "net":
        net_probe(pid, path)
    i += 3

with open(result_path, "w", encoding="utf-8") as fh:
    fh.write("\n".join(out) + "\n")
