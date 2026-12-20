#!/usr/bin/env python3
"""Benchmark of opening, scrolling, searching, editing and saving big text files in the real app.

    ARCHS=native Scripts/build-app.sh
    Scripts/bench-large.py /scratch/dir 10 100 1000          # sizes in MB

Files are generated into the given folder (reused when already there; never commit them), then opened in a copy of
build/Notepad4Mac.app with its own bundle id, so an installed Notepad4Mac and its settings are never touched. Each run gets a fresh
process and works on a copy of the file, because it edits and saves it. Runs that pass --timeout seconds or --max-memory MB are killed
and shown as far as they got. `--env NAME=VALUE` is passed to the app; `--kinds` picks other file shapes; `--json` saves the numbers.
"""
import argparse, json, os, random, shutil, signal, subprocess, sys, time

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
TEST_ID = "com.local.Notepad4MacTest"
MB = 1_000_000
LEVELS = ["INFO ", "DEBUG", "WARN ", "ERROR"]
WORDS = "request completed cache miss user session token update index shard replica commit flush queue worker latency".split()


def log_block(rng, size):
    """About `size` bytes of log lines, 60-160 characters each, with some non-ASCII text."""
    out, total = [], 0
    while total < size:
        line = "2026-12-%02d %02d:%02d:%02d.%03d %s [worker-%02d] %s id=%08x — %d ms%s\n" % (
            rng.randint(1, 28), rng.randint(0, 23), rng.randint(0, 59), rng.randint(0, 59), rng.randint(0, 999), rng.choice(LEVELS),
            rng.randint(0, 31), " ".join(rng.choices(WORDS, k=rng.randint(3, 12))), rng.getrandbits(32), rng.randint(1, 5000),
            rng.choice(["", "", "", " naïve café", " 日本語", "\tretry"]))
        out.append(line)
        total += len(line.encode())
    return "".join(out)


def generate(path, size, kind):
    """Writes the file and returns its line count. Kinds: log (UTF-8, LF), crlf, win1252, oneline (no line break at all)."""
    rng = random.Random(size)
    blocks = [log_block(rng, 1 * MB) for _ in range(16)]
    enc = "cp1252" if kind == "win1252" else "utf-8"
    if kind == "win1252":
        blocks = [b.replace("日本語", "déjà vu") for b in blocks]
    if kind == "crlf":
        blocks = [b.replace("\n", "\r\n") for b in blocks]
    if kind == "oneline":
        blocks = [b.replace("\n", " ") for b in blocks]
    raw = [b.encode(enc) for b in blocks]
    eol = {"crlf": b"\r\n", "oneline": b" "}.get(kind, b"\n")
    lines = 1
    with open(path, "wb") as f:
        written, i = 0, 0
        while written < size * MB - 2 * MB:
            b = raw[rng.randrange(16)]
            f.write(b)
            lines += b.count(b"\n")
            written += len(b)
            if i % 10 == 0:
                f.write(b"a RARE-TOKEN here" + eol)
                lines += eol.count(b"\n")
                written += 17 + len(eol)
            i += 1
        f.write(raw[0] + b"the NEEDLE-AT-THE-END is here" + eol + raw[1])
        lines += raw[0].count(b"\n") + raw[1].count(b"\n") + eol.count(b"\n")
    return lines


def test_app(folder):
    """A copy of the built app with another bundle id, so the installed one (same id) is left alone."""
    app = os.path.join(folder, "N4MBench.app")
    shutil.rmtree(app, ignore_errors=True)
    subprocess.run(["ditto", os.path.join(ROOT, "build/Notepad4Mac.app"), app], check=True)
    subprocess.run(["plutil", "-replace", "CFBundleIdentifier", "-string", TEST_ID, app + "/Contents/Info.plist"], check=True)
    subprocess.run(["codesign", "--force", "--deep", "--sign", "-", app], check=True, stderr=subprocess.DEVNULL)
    return app


def footprint_mb(pid):
    """The process's memory as Activity Monitor counts it (RSS would leave out what was compressed or swapped)."""
    try:
        out = subprocess.run(["/usr/bin/footprint", "-p", str(pid), "-f", "bytes"], capture_output=True, text=True, timeout=20).stdout
        for line in out.splitlines():
            if "Footprint:" in line:
                return float(line.split("Footprint:")[1].split()[0]) / 1_048_576
    except (subprocess.TimeoutExpired, ValueError, IndexError):
        pass
    return 0


def run(app, folder, source, lines, args):
    work = os.path.join(folder, "bench-work.txt")
    out = os.path.join(folder, "bench-out.txt")
    for p in (work, out):
        if os.path.exists(p):
            os.remove(p)
    shutil.rmtree(os.path.join(folder, "bench-recovery"), ignore_errors=True)   # what a killed run left would be restored into this one
    subprocess.run(["cp", "-c", source, work], check=True)   # an APFS clone: no extra disk space until it is saved
    env = dict(os.environ, NOTEPAD_BENCH=out, NOTEPAD_OPEN=work, NOTEPAD_NOSESSION="1", NOTEPAD_BENCH_LINE=str(max(1, lines * 3 // 4)),
               NOTEPAD_RECOVERYDIR=os.path.join(folder, "bench-recovery"), NOTEPAD_STATUSBAR="1")
    for pair in args.env:
        k, v = pair.split("=", 1)
        env[k] = v
    p = subprocess.Popen([app + "/Contents/MacOS/Notepad4Mac"], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    start, why, seen = time.time(), None, 0
    while p.poll() is None:
        time.sleep(0.5)
        used = footprint_mb(p.pid)
        seen = max(seen, used)
        if used > args.max_memory:
            why = "killed at %d MB" % used
        elif time.time() - start > args.timeout:
            why = "killed after %d s" % args.timeout
        if why:
            p.send_signal(signal.SIGKILL)
            p.wait()
    result = {}
    if os.path.exists(out):
        for line in open(out):
            k, v = line.split()
            result[k] = float(v)
    if "done" not in result:
        result["stopped"] = why or "exit code %s" % p.returncode
        result["memory_seen_mb"] = round(seen)
    for path in (work, out):
        if os.path.exists(path):
            os.remove(path)
    return result


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("folder")
    ap.add_argument("sizes", nargs="+", type=int, help="file sizes in MB")
    ap.add_argument("--kinds", default="log")
    ap.add_argument("--runs", type=int, default=1, help="runs per file; the median is reported")
    ap.add_argument("--timeout", type=int, default=90)
    ap.add_argument("--max-memory", type=int, default=8000)
    ap.add_argument("--env", action="append", default=[])
    ap.add_argument("--json")
    args = ap.parse_args()
    folder = os.path.abspath(args.folder)
    os.makedirs(folder, exist_ok=True)
    app = test_app(folder)
    results = {}
    try:
        for kind in args.kinds.split(","):
            for size in args.sizes:
                source = os.path.join(folder, "%s-%d.txt" % (kind, size))
                meta = source + ".lines"
                if not (os.path.exists(source) and os.path.exists(meta)):
                    lines = generate(source, size, kind)
                    open(meta, "w").write(str(lines))
                lines = int(open(meta).read())
                runs = [run(app, folder, source, lines, args) for _ in range(args.runs)]
                keys = list(dict.fromkeys(k for r in runs for k in r))
                merged = {}
                for k in keys:
                    values = sorted((r[k] for r in runs if k in r), key=lambda v: (isinstance(v, str), v))
                    merged[k] = values[len(values) // 2]
                results["%s %d MB" % (kind, size)] = merged
                print("\n%s %d MB (%d lines)" % (kind, size, lines))
                for k, v in merged.items():
                    print("  %-22s %s" % (k, v if isinstance(v, str) else "%.1f" % v))
                sys.stdout.flush()
    finally:
        shutil.rmtree(app, ignore_errors=True)
    if args.json:
        json.dump(results, open(args.json, "w"), indent=1)


if __name__ == "__main__":
    main()
