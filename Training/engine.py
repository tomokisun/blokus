import argparse
import ctypes as c
import json
import os
from pathlib import Path
import platform
import time

import numpy as np

from dataset import context_size, planes, policy_size
from network import load_model
import torch
from torch import nn
from torch.nn.utils.fusion import fuse_conv_bn_eval


callback = c.CFUNCTYPE(c.c_int, c.c_size_t, c.c_size_t, c.POINTER(c.c_int32), c.POINTER(c.c_float))
width = policy_size + 4


def library_path():
    target = Path(os.environ.get("CARGO_TARGET_DIR", Path(__file__).resolve().parent / "Engine/target"))
    suffix = "dylib" if platform.system() == "Darwin" else "so"
    return target / "release" / f"libkado_pipeline.{suffix}"


def configure(device):
    torch.set_num_threads(2)
    if device == "auto":
        device = "cuda" if torch.cuda.is_available() else "mps" if torch.backends.mps.is_available() else "cpu"
    if device == "cuda":
        os.environ.setdefault("CUBLAS_WORKSPACE_CONFIG", ":4096:8")
        torch.backends.cuda.matmul.allow_tf32 = False
        torch.backends.cudnn.allow_tf32 = False
        torch.backends.cudnn.benchmark = False
        torch.use_deterministic_algorithms(True)
    return torch.device(device)


def inference_model(path, device):
    model = load_model(path)
    if model.owners is None:
        raise ValueError("Ownership head required")
    for module in list(model.modules()):
        if isinstance(module, nn.Sequential) and isinstance(module[0], nn.Conv2d):
            if isinstance(module[1], nn.BatchNorm2d):
                module[0] = fuse_conv_bn_eval(module[0], module[1])
                module[1] = nn.Identity()
    return model.to(device, memory_format=torch.channels_last)


class Models:
    def __init__(self, paths, device, batch, dtype):
        self.device = device
        self.dtype = dtype
        self.models = [inference_model(path, device).to(dtype) for path in paths]
        self.shifts = torch.arange(planes, dtype=torch.int32, device=device).view(1, 1, planes)
        self.batch = batch
        self.staging = torch.zeros(batch, 400 + context_size, dtype=torch.int32,
                                   pin_memory=device.type == "cuda")
        self.words = self.staging.numpy()
        self.failure = None

    def batch_size(self, count):
        if count <= 8:
            return min(self.batch, 1 << (count - 1).bit_length())
        return min(self.batch, (count + 7) // 8 * 8)

    @torch.inference_mode()
    def evaluate(self, slot, words):
        count = len(words)
        size = self.batch_size(count)
        self.words[:count] = words
        self.words[count:size].fill(0)
        packed = self.staging[:size].to(self.device, non_blocking=True)
        cells = packed[:, :400]
        context = packed.view(torch.float32)[:, 400:]
        channels = ((cells.unsqueeze(2) >> self.shifts) & 1).float().view(size, 20, 20, planes)
        scores, _, _ = self.models[slot].predictions(
            channels.permute(0, 3, 1, 2).to(self.dtype), context.to(self.dtype), project=False
        )
        return scores[:count].float().cpu().numpy()

    def predict(self, slot, count, data, output):
        try:
            words = np.ctypeslib.as_array(data, (count, 400 + context_size))
            target = np.ctypeslib.as_array(output, (count, width))
            target[:] = self.evaluate(slot, words)
            return 0
        except BaseException as error:
            self.failure = error
            return 1

    def prewarm(self):
        sizes = {self.batch_size(n) for n in range(1, min(self.batch, 256) + 1)}
        sizes.update(1 << i for i in range(self.batch.bit_length()))
        for slot in range(len(self.models)):
            for count in sorted(sizes | {self.batch}):
                self.evaluate(slot, np.zeros((count, 400 + context_size), np.int32))


def execute(args, *, probe=None, dtype=torch.float32):
    if dtype != torch.float32 and probe is None:
        raise ValueError("Only fixed-position diagnostics can use reduced precision")
    expected = {"selfplay": 1, "arena": 2, "mixed": 2, "search": 0}[args.mode]
    if len(args.models) != expected:
        raise ValueError(f"{args.mode} requires {expected} checkpoints")
    if not 1 <= args.batch <= 4096:
        raise ValueError("Invalid batch size")
    lib = c.CDLL(str(args.library.resolve()))
    run = lib.kado_run
    run.argtypes = [c.c_char_p, callback, c.c_char_p, c.c_size_t]
    run.restype = c.c_int
    device = configure(args.device if expected else "cpu")
    models = Models(args.models, device, args.batch, dtype)
    models.prewarm()
    config = dict(output=str(args.output), games=args.games, seed=args.seed, workers=args.workers,
                  inflight=args.inflight, batch=args.batch, mode=args.mode, multiplier=args.multiplier,
                  challenger_multiplier=args.challenger_multiplier, tiny=args.tiny, encode=args.encode,
                  overlap=args.overlap, stages=args.stages, challenger_stages=args.challenger_stages)
    if probe is not None:
        config["probe"] = str(probe)
    status = c.create_string_buffer(4096)
    cpu = time.process_time_ns()
    start = time.perf_counter_ns()
    wall_start = time.time_ns()
    code = run(json.dumps(config).encode(), callback(models.predict), status, len(status))
    elapsed = time.perf_counter_ns() - start
    cpu = time.process_time_ns() - cpu
    if models.failure is not None:
        raise models.failure
    if code:
        raise RuntimeError(f"Rust returned {code}: {status.value.decode()}")
    stats = json.loads(status.value)
    del config["output"]
    stats.update(cpu_ns=cpu, total_ns=elapsed, start_epoch_ns=wall_start, device=str(device), precision=str(dtype).split(".")[-1],
                 torch=str(torch.__version__), config=config)
    stats["positions_second"] = stats["decisions"] * 1e9 / stats["wall_ns"]
    stats["games_hour"] = stats["games"] * 3.6e12 / stats["wall_ns"]
    stats["end_to_end_positions_second"] = stats["decisions"] * 1e9 / elapsed
    (args.output / "metrics.json").write_text(json.dumps(stats, indent=2) + "\n")
    return stats


def parser():
    cli = argparse.ArgumentParser()
    cli.add_argument("mode", choices=["mixed", "search", "selfplay", "arena"])
    cli.add_argument("output", type=Path)
    cli.add_argument("models", type=Path, nargs="*")
    cli.add_argument("--library", type=Path, default=library_path())
    cli.add_argument("--device", choices=["auto", "mps", "cuda", "cpu"], default="auto")
    cli.add_argument("--games", type=int, required=True)
    cli.add_argument("--seed", type=int, required=True)
    cli.add_argument("--workers", type=int, default=4)
    cli.add_argument("--batch", type=int, default=256)
    cli.add_argument("--inflight", type=int, default=32)
    cli.add_argument("--multiplier", type=int, default=1)
    cli.add_argument("--challenger-multiplier", type=int, default=1)
    cli.add_argument("--stages", type=int, nargs=3)
    cli.add_argument("--challenger-stages", type=int, nargs=3)
    cli.add_argument("--tiny", action="store_true")
    cli.add_argument("--encode", action="store_true")
    cli.add_argument("--overlap", action="store_true")
    return cli


if __name__ == "__main__":
    print(json.dumps(execute(parser().parse_args())))
