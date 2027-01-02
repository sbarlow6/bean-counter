"""Print or compare rendered benchmark reports (summary.json or actions.json)."""
from argparse import ArgumentParser
import json
from pathlib import Path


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


parser = ArgumentParser(description=__doc__)
parser.add_argument("baseline", type=Path)
parser.add_argument("candidate", type=Path, nargs="?")
args = parser.parse_args()
base = load(args.baseline)
run = load(args.candidate) if args.candidate else base
if base["results"].keys() != run["results"].keys():
    raise SystemExit("Different benchmark stages in these reports")
if "checks" in run:
    print(f"Passed {len(run['checks'])} checks", run["details"])
for key in ("godot", "gpu", "size", "seed", "warmup_s", "leg_s", "fleet", "display"):
    if key not in run and key not in base:
        continue
    if run.get(key) != base.get(key):
        raise SystemExit(f"Different {key} in these runs")
    print(key, run.get(key, "unspecified"))
metrics = ["fps", "median_ms", "p95_ms", "p99_ms", "over_16_67_pct",
           "mean_draw_calls", "mean_to_post_draw_ms", "machines_ms_per_tick",
           "arduino_ms_per_tick", "optical_ms_per_tick", "industrial_ms_per_tick"]
for view, values in run["results"].items():
    print(f"\n{view} ({values['frames']} frames)")
    for key in metrics:
        value = values[key]
        line = f"{key:24} {value:10.3f}"
        if args.candidate:
            old = base["results"][view][key]
            line += f"  was {old:10.3f}"
            if old:
                line += f"  {(value/old-1):+7.1%}"
        print(line)
