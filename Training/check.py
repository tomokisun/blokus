from pathlib import Path
import argparse
import hashlib

import numpy as np

from dataset import candidates, partition, policy_size, records


def verify_rows(rows, labels):
    cells = rows["cells"]
    occupied = cells & 15
    if np.any(cells >> 24) or np.any(occupied & (occupied - 1)) or np.any(labels > 4):
        raise ValueError("Invalid board or ownership label")
    for seat in range(4):
        owned = occupied == (1 << seat)
        if np.any(owned & (labels != seat)):
            raise ValueError("A placed piece changed owner")
        squares = np.rint(rows["context"][:, 52 * seat + 43] * 89)
        if not np.all(owned.sum(axis=1) + squares == 89):
            raise ValueError("Inventory and occupied cells disagree")
        score = rows["scores"][:, seat]
        placed = (labels == seat).sum(axis=1)
        if not np.all(placed == 89 + np.minimum(score, 0)):
            raise ValueError("Owner labels disagree with final scores")
    if np.any(rows["moves"] > policy_size) or np.any(rows["legal"] > candidates):
        raise ValueError("Policy index out of range")
    if np.any((rows["choice"] >= rows["legal"]) & (rows["choice"] != 255)):
        raise ValueError("Policy target outside legal shortlist")
    if np.any(rows["priors"][:, 0] != 0) or np.any(rows["priors"] > 0):
        raise ValueError("Policy prior is not relative to its maximum")
    if not np.all(np.rint(rows["context"][:, 50] * 84) == rows["ply"]):
        raise ValueError("Progress feature disagrees with replay")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("data", type=Path)
    parser.add_argument("owners", type=Path)
    args = parser.parse_args()
    rows = records(args.data)
    with args.owners.open("rb") as source:
        if source.read(8) != b"KADOEND1" or args.owners.stat().st_size != 8 + 400 * len(rows):
            raise ValueError("Incompatible ownership labels")
    owners = np.memmap(args.owners, dtype=np.uint8, mode="r", offset=8, shape=(len(rows), 400))
    for start in range(0, len(rows), 2048):
        end = start + 2048
        verify_rows(rows[start:end], owners[start:end])
    for group, mask in partition(rows["game"]).items():
        eligible = mask & (rows["legal"] > 1) & (rows["teacher"] >= 23)
        policy = eligible & (rows["choice"] < candidates)
        print(group, "games", len(np.unique(rows["game"][mask])), "positions", int(mask.sum()),
              "teacher labels", int(policy.sum()), "eligible", int(eligible.sum()))
    for path in [args.data, args.owners]:
        with path.open("rb") as source:
            print(path.name, hashlib.file_digest(source, "sha256").hexdigest())


if __name__ == "__main__":
    main()
