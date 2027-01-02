"""Print or compare rendered benchmark reports (summary.json or actions.json)."""
from argparse import ArgumentParser
import json
from pathlib import Path
from statistics import median


def load(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if data.get("display") == "headless":
        raise SystemExit("Headless action checks have no rendered timings")
    if not data.get("valid", data.get("passed")):
        raise SystemExit(f"Invalid benchmark in {path}")
    # The five-tick setup can finish before the first rendered frame.
    if "checks" in data:
        data["results"].pop("start", None)
    return data


CONFIG = ("schema", "godot", "gpu", "cpu", "size", "seed", "warmup_s", "leg_s",
          "fleet", "display", "driver", "renderer", "debug", "scale", "vsync",
          "fps_limit", "physics_hz", "beans", "sun_shadows")


def compatible(base, run):
    if base["results"].keys() != run["results"].keys():
        raise SystemExit("Different benchmark stages in these reports")
    for key in CONFIG:
        if run.get(key) != base.get(key):
            raise SystemExit(f"Different {key} in these runs")


def aggregate(runs):
    first = runs[0]
    for run in runs:
        compatible(first, run)
        for key in ("occlusion", "revision", "branch", "dirty", "benchmark_hash"):
            if first.get(key) != run.get(key):
                raise SystemExit(f"Mixed {key} within a set")
    results = {}
    for view, metrics in first["results"].items():
        results[view] = {}
        for key in metrics:
            values = [run["results"][view][key] for run in runs]
            results[view][key] = None if None in values else median(values)
    return dict(first, results=results, runs=len(runs))


def compare(base, run=None):
    current = run or base
    compatible(base, current)
    if "checks" in current:
        yield f"Passed {len(current['checks'])} checks"
    for key in (*CONFIG, "occlusion", "revision", "branch", "dirty", "runs"):
        if key in current:
            yield f"{key} {current[key]}" + (f" (was {base.get(key)})" if run else "")
    for view, values in current["results"].items():
        yield f"\n{view} ({values['frames']} frames)"
        for key, value in values.items():
            if key == "frames":
                continue
            old = base["results"][view].get(key)
            line = f"{key:28} " + ("       n/a" if value is None else f"{value:10.3f}")
            if run:
                line += "  was " + ("       n/a" if old is None else f"{old:10.3f}")
                if old and value is not None:
                    line += f"  {(value/old-1):+7.1%}"
            yield line


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path)
    parser.add_argument("candidate", type=Path, nargs="?")
    args = parser.parse_args()
    for line in compare(load(args.baseline), load(args.candidate) if args.candidate else None):
        print(line)
