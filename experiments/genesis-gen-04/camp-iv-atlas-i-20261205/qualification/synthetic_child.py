"""Synthetic child for ATLAS-00 supervisor qualification. Writes only inside the given directory.

Modes:
  write BYTES [--fail]        write BYTES in 64 KiB chunks to one file; exit 1 if --fail
  stream CHUNKS INTERVAL      write 64 KiB chunks every INTERVAL seconds, CHUNKS times
  writedelete BYTES SECONDS   write BYTES, delete the file, then sleep SECONDS (write-then-delete)
  pidstream CHUNKS INTERVAL   as stream, but first record this process id in child.pid under the out dir
  noop                        exit 0 immediately
"""
import os
import sys
import time

CHUNK = 64 * 1024


def main() -> int:
    mode = sys.argv[1]
    out_dir = os.environ["ATLAS_SYNTHETIC_OUT"]
    os.makedirs(out_dir, exist_ok=True)
    if mode == "noop":
        return 0
    if mode == "write":
        total = int(sys.argv[2])
        fail = "--fail" in sys.argv[3:]
        path = os.path.join(out_dir, f"synthetic-{time.time_ns()}.bin")
        with open(path, "wb") as handle:
            written = 0
            while written < total:
                n = min(CHUNK, total - written)
                handle.write(b"\0" * n)
                written += n
            handle.flush()
            os.fsync(handle.fileno())
        return 1 if fail else 0
    if mode == "stream":
        chunks = int(sys.argv[2])
        interval = float(sys.argv[3])
        path = os.path.join(out_dir, f"stream-{time.time_ns()}.bin")
        with open(path, "wb") as handle:
            for _ in range(chunks):
                handle.write(b"\0" * CHUNK)
                handle.flush()
                time.sleep(interval)
        return 0
    if mode == "pidstream":
        chunks = int(sys.argv[2])
        interval = float(sys.argv[3])
        with open(os.path.join(out_dir, "child.pid"), "w", encoding="utf-8") as pid_file:
            pid_file.write(str(os.getpid()))
        path = os.path.join(out_dir, f"pidstream-{time.time_ns()}.bin")
        with open(path, "wb") as handle:
            for _ in range(chunks):
                handle.write(b"\0" * CHUNK)
                handle.flush()
                time.sleep(interval)
        return 0
    if mode == "writedelete":
        total = int(sys.argv[2])
        seconds = float(sys.argv[3])
        pre = float(sys.argv[4]) if len(sys.argv) > 4 else 0.0
        time.sleep(pre)
        path = os.path.join(out_dir, f"writedelete-{time.time_ns()}.bin")
        with open(path, "wb") as handle:
            written = 0
            while written < total:
                n = min(CHUNK, total - written)
                handle.write(b"\0" * n)
                written += n
            handle.flush()
            os.fsync(handle.fileno())
        os.remove(path)
        time.sleep(seconds)
        return 0
    raise SystemExit(f"unknown mode {mode}")


if __name__ == "__main__":
    raise SystemExit(main())
