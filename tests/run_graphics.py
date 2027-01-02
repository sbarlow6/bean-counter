"""Run rendered benchmarks sequentially from the project root."""
import argparse
import hashlib
import json
from pathlib import Path
import subprocess
import sys
from datetime import datetime

sys.dont_write_bytecode = True
from compare_graphics import aggregate, compare, load


def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()


def run_once(godot, index):
    stamp = datetime.now().strftime("%Y%m%d-%H%M%S")
    log = Path(f".godot/render-{stamp}-{index}.log")
    metadata = dict(revision=git("rev-parse", "HEAD"), branch=git("branch", "--show-current"),
                    dirty=bool(git("status", "--porcelain")),
                    benchmark_hash=hashlib.sha256(Path("tests/graphics_bench.gd").read_bytes()).hexdigest())
    subprocess.run([godot, "--windowed", "--resolution", "1920x1080", "--audio-driver",
                    "Dummy", "--log-file", str(log), "-s", "tests/graphics_bench.gd"], check=True)
    lines = log.read_text(encoding="utf-8").splitlines()
    if any("ERROR:" in line for line in lines):
        raise SystemExit(f"Engine errors in {log}")
    folder, = [Path(line.removeprefix("Benchmark directory: ")) for line in lines
               if line.startswith("Benchmark directory: ")]
    for name in ("actions.json", "summary.json"):
        path = folder / name
        report = json.loads(path.read_text(encoding="utf-8"))
        report.update(metadata)
        save(path, report)
        load(path)
    return folder / "summary.json"


def save(path, data):
    path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("godot")
    parser.add_argument("--runs", type=int, default=3)
    parser.add_argument("--baseline", type=Path, default=Path("tests/graphics_baseline.json"))
    parser.add_argument("--record", action="store_true", help="Create a new reference file")
    args = parser.parse_args()
    if args.runs < 1:
        parser.error("Expected at least one run")
    if args.record and args.baseline.exists():
        parser.error("Choose a new --baseline path to preserve the existing reference")
    base = None if args.record else load(args.baseline)
    paths = []
    for i in range(args.runs):
        path = run_once(args.godot, i + 1)
        paths.append(path)
        run = load(path)
        if base:
            comparison = "\n".join(compare(base, run))
            path.with_name("comparison.txt").write_text(comparison, encoding="utf-8")
    result = aggregate([load(path) for path in paths])
    result.pop("action_report", None)
    folder = paths[-1].parent
    save(folder / "median.json", result)
    if args.record:
        save(args.baseline, result)
    else:
        report = folder / "median-comparison.txt"
        report.write_text("\n".join(compare(base, result)), encoding="utf-8")
        print("Comparison", report)
    print("Median report", folder / "median.json")


if __name__ == "__main__":
    main()
