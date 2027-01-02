"""Print one rendered benchmark or compare two summary.json files."""
from argparse import ArgumentParser
import json
from pathlib import Path


def load(path):
    data = json.loads(path.read_text(encoding="utf-8"))
    if not data["valid"]:
        raise SystemExit(f"Invalid benchmark in {path}")
    return data


parser = ArgumentParser(description=__doc__)
parser.add_argument("baseline", type=Path)
parser.add_argument("candidate", type=Path, nargs="?")
args = parser.parse_args()
base = load(args.baseline)
run = load(args.candidate) if args.candidate else base
for key in ("godot", "gpu", "size", "seed", "warmup_s", "leg_s", "fleet"):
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
