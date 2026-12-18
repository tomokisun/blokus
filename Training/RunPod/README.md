# One-generation CUDA job

X1 prepares the image and runs the small MPS test only. No Pod, upload, registry push or production generation is part of this preparation.

## Local build and dry run

From the repository root, run the [engine build](../Engine/README.md). The original checkpoint is `Training/runs/trees/kado.pt`. The bundled level-28 graph is also sufficient to reconstruct the inference function if the original file is missing. Reconstruction sets BatchNorm to a unit transform plus the fused bias. Continuation from that representation freezes the running statistics, and still trains the affine parameters. No optimizer history is recovered.

```sh
P=Training/.venv/bin/python
E=Training/Engine/target/release/kado-engine
X="$PWD/Training/runs/x1"
"$P" Training/recover.py "$X/checkpoints" --engine "$E"
C=$("$P" Training/RunPod/pack.py --checkpoint restored)
export CARGO_TARGET_DIR="$PWD/Training/Engine/target"
"$P" "$C/Training/RunPod/job.py" --dry-run --output "$X/smoke"
"$P" "$C/Training/RunPod/job.py" --dry-run --output "$X/smoke"
```

For an available original checkpoint, omit recovery and use `--checkpoint original`. If using a custom Cargo target directory, keep its absolute path in the environment. The second invocation checks the stored generation and exits without retraining. The smoke recipe uses twelve games, three one-visit stages, a single MPS training epoch and four arena games. It never selects a winner or sends an HTTP request.

## Context boundary

`pack.py` has no upload operation. It creates an empty, private directory below `Training/runs`, copies only the regular files named in [upload.txt](upload.txt), then verifies each fused parameter of level 28 against the digest-checked model. It writes a fresh `Training/input/level28.pt` containing the architecture, cloned weight tensors and a normalization flag. Arbitrary checkpoint metadata and optimizer state do not cross this boundary. The SHA-256 inventory is a sibling of the context directory.

Only the contents of the printed context directory are eligible for the later image build. The only top-level entry is `Training/`. No general repository archive, run directory, app, signing asset, App Store Connect material, SSH keys, Git configuration, cloud credentials or outside file is needed. Do not use the working tree itself as a container context.

## After approval

The pinned [Dockerfile](Dockerfile) builds the Rust library and executable with [Rust 1.91.1](https://hub.docker.com/v2/repositories/library/rust/tags/1.91.1-bullseye) for amd64. The final base is the [official PyTorch 2.8.0 runtime](https://hub.docker.com/v2/repositories/pytorch/pytorch/tags/2.8.0-cuda12.8-cudnn9-runtime), with CUDA 12.8, cuDNN 9 and NumPy 2.2.6. For an approved build, use `docker buildx build --platform linux/amd64 -f "$C/Training/RunPod/Dockerfile" -t kado-engine:x1 --load "$C"`. The build tests the Rust workspace and checks the Python runtime and library loader. The local MPS test cannot verify CUDA or the Linux dynamic loader.

The packaged entry point is the entire job. Launch the approved image once with one BF16-capable GPU, a persistent network volume mounted at `/workspace`, and the provider's [Pod-scoped environment](https://docs.runpod.io/pods/templates/environment-variables). Keep the entry point, pass no login material and do not enable an SSH service. Confirm that the Pod-scoped key permits deletion of that same Pod. Record the current hourly quote in the [ledger](../Results/Engine/runpod-ledger.md).

The price comparison uses six search workers, the lowest advertised vCPU count of the three [listed GPU configurations](https://www.runpod.io/pricing). Check the actual host allocation in the selected offer. [plan.json](plan.json) requests one generation of 2,048 self-play games at four times the level-28 tree visits, six epochs, then 512 arena games at the phone schedule. Inference uses Float32, training uses CUDA BF16 autocast with Float32 losses. The challenger plays all four seats in each block of four games against the previous checkpoint. The selection score gives half credit to a tied pair. Only a score above half replaces the incumbent. The bootstrap resamples complete rotations. This is an internal checkpoint decision. Future phone adoption requires the separate fixed-anchor Core AI tests in [ENGINE.md](../Results/ENGINE.md).

Each finished directory `/workspace/kado/gNNNN/` retains the exact teacher checkpoint, records, targets, metrics, the trained candidate, the surviving checkpoint, the arena assignments and a generation manifest with hashes. Interrupted directories keep a `.partial-` suffix and are ignored on restart. A restart verifies the training recipe, parent, checkpoints, records, visit labels and arena assignments before skipping completed work. The generation count and timeout can change without invalidating a completed generation. Use a fresh result location for a different experiment.

On completion, error, timeout, SIGINT or SIGTERM the supervisor sends the documented [Pod DELETE request](https://docs.runpod.io/pods/manage-pods) for its own ID and retries transient failures. The API key is removed from the training child environment. A stopped Pod can still incur storage charges. A hard host failure, missing credentials, a forced kill or a persistent API outage can prevent in-container cleanup. Check `runpodctl pod list --all -o json` after the run and reconcile the bill, including the independent network volume. No in-process timer is a provider-side spending limit.
