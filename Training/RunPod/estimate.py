import argparse
import json
import math
from pathlib import Path


def floating_point_work(width=48, blocks=4):
    convolution = 400 * (9 * (24 * width + 2 * blocks * width * width) + 48 * width + 24 * 8)
    linear = 208 * 128 + 128 * width + (128 + width) * 128 + 128 * 25
    return 2 * (convolution + linear)


def project(measurement, smoke, plan, gpu, efficiency, cpu_factor, launch_ms):
    evaluations = measurement["evaluated"]
    games = measurement["games"]
    positions = measurement["decisions"]
    host = (measurement["wall_ns"] - measurement["inference_ns"]) / 1e9
    replay = measurement["export_ns"] / 1e9
    operations = floating_point_work()
    evaluation = operations / (efficiency * gpu["fp32_tflops"] * 1e12)
    batches = measurement["batches"]
    dispatch = launch_ms * 1e-3
    single = (host * cpu_factor + evaluations * evaluation + batches * dispatch) / games
    teacher = single * plan["teacher_multiplier"] + replay / games * cpu_factor
    arena = single + batches * dispatch / games
    rows = positions / games * plan["games"]
    training = 0.875 * rows * plan["epochs"]
    validation = 0.0625 * rows * plan["epochs"]
    train_compute = (3 * training + validation) * evaluation
    train_dispatch = (training + validation) / plan["train_batch"] * 6 * dispatch
    sample = smoke["durations"]
    start_and_verify = sample["verify"] + sample["replay"] + sample["arena-replay"] + sample["score"]
    overhead = 300 + start_and_verify + sample["train"]
    times = dict(teacher_seconds=teacher * plan["games"], arena_seconds=arena * plan["arena_games"],
                 training_seconds=train_compute + train_dispatch, overhead_seconds=overhead)
    seconds = sum(times.values())
    price = gpu["price_usd_hour"]
    dollars = price * seconds / 3600
    return dict(**times, hours=seconds / 3600, cost_usd=dollars, generations_for_100=math.floor(100 / dollars),
                selfplay_games_per_usd=3600 / (teacher * price), within_timeout=seconds < plan["timeout_seconds"])


def estimates(measurement, smoke, plan, prices):
    if plan["workers"] > min(item["advertised_vcpus"] for item in prices["hardware"]):
        raise ValueError("Quote only configurations with enough advertised host threads")
    if any(plan[key] != measurement["config"][key] for key in ("workers", "inflight", "batch")):
        raise ValueError("Use the same host and batch sizes for measurement and projection")
    if (measurement["config"]["mode"] != "selfplay" or measurement["config"]["tiny"]
            or measurement["config"]["overlap"] or measurement["config"]["multiplier"] != 1 or measurement["precision"] != "float32"
            or not measurement["config"]["encode"] or not smoke["smoke"]):
        raise ValueError("Use a full phone-budget benchmark and a tiny smoke record")
    assumptions = {"base": (0.12, 1., 0.5), "fast": (0.25, 0.7, 0.25), "slow": (0.06, 2., 1.)}
    return {gpu["name"]: {key: project(measurement, smoke, plan, gpu, *args) for key, args in assumptions.items()}
            for gpu in prices["hardware"]}


if __name__ == "__main__":
    folder = Path(__file__).resolve().parent
    parser = argparse.ArgumentParser()
    parser.add_argument("measurement", type=Path)
    parser.add_argument("smoke", type=Path)
    parser.add_argument("--plan", type=Path, default=folder / "plan.json")
    parser.add_argument("--prices", type=Path, default=folder.parent / "Results/Engine/prices.json")
    inputs = {key: json.loads(path.read_text()) for key, path in vars(parser.parse_args()).items()}
    print(json.dumps(estimates(**inputs), indent=2))
