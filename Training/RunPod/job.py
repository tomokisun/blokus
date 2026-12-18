import argparse
from datetime import datetime, timezone
from http.client import HTTPSConnection, HTTPException
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time


directory = Path(__file__).resolve().parent


def terminate(pod_id, key, *, connect=HTTPSConnection, pause=time.sleep):
    if not key or not re.fullmatch(r"[A-Za-z0-9_-]+", pod_id):
        raise ValueError("Missing Pod-scoped credentials")
    status = None
    for attempt in range(6):
        connection = connect("api.runpod.io", timeout=15)
        try:
            connection.request("DELETE", f"/v2/pods/{pod_id}", headers={"Authorization": f"Bearer {key}"})
            status = connection.getresponse().status
            if 200 <= status < 300 or status == 404:
                return
        except (HTTPException, OSError):
            status = "network error"
        finally:
            connection.close()
        if attempt < 5:
            pause(2 ** attempt)
    raise RuntimeError(f"Pod termination unconfirmed ({status}), check the console immediately")


def execute(command, timeout):
    environment = os.environ.copy()
    environment.pop("RUNPOD_API_KEY", None)
    process = subprocess.Popen(command, start_new_session=True, env=environment)
    try:
        code = process.wait(timeout=timeout)
        if code:
            raise RuntimeError(f"Training process failed with exit code {code}")
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=5)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()


def interrupted(signum, frame):
    raise SystemExit(128 + signum)


def job(pod, output, initial):
    if pod:
        pod_id = os.environ["RUNPOD_POD_ID"]
        token = os.environ["RUNPOD_API_KEY"]
        if not token or not re.fullmatch(r"[A-Za-z0-9_-]+", pod_id):
            raise ValueError("Invalid Pod-scoped credentials")
    try:
        signal.signal(signal.SIGINT, interrupted)
        signal.signal(signal.SIGTERM, interrupted)
        plan = "plan.json" if pod else "smoke.json"
        timeout = json.loads((directory / plan).read_text())["timeout_seconds"]
        if not 0 < timeout <= 86400:
            raise ValueError("Invalid job time limit")
        if pod and not output.resolve().is_relative_to("/workspace"):
            raise ValueError("A persistent output path under /workspace is required")
        command = [sys.executable, "-u", directory / "iteration.py", output, initial]
        if not pod:
            command.append("--smoke")
        execute(command, timeout)
    finally:
        if pod:
            signal.signal(signal.SIGINT, signal.SIG_IGN)
            signal.signal(signal.SIGTERM, signal.SIG_IGN)
            print("terminating", pod_id, datetime.now(timezone.utc).isoformat(), flush=True)
            terminate(pod_id, token)


def main(arguments):
    parser = argparse.ArgumentParser()
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument("--pod", action="store_true")
    modes.add_argument("--dry-run", action="store_true")
    parser.add_argument("--output", type=Path)
    parser.add_argument("--initial", type=Path, default=directory.parent / "input/level28.pt")
    args = parser.parse_args(arguments)
    if args.dry_run and args.output is None:
        parser.error("Provide a local output directory for the smoke test")
    job(args.pod, args.output or Path("/workspace/kado"), args.initial)


if __name__ == "__main__":
    main(sys.argv[1:])
