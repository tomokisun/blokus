# RunPod ledger

The X1 preparation run used no rented compute or storage. The read-only `runpodctl pod list --all -o json` check returned `[]` at 2026-12-18 16:02:19, 18:58:53 and 19:46:17 UTC. All three hourly rates were unchanged at the last check.

| Pod ID | GPU | USD/hour | Start UTC | End UTC | GPU USD | Storage and transfer USD | Total USD | Termination verified UTC |
| --- | --- | ---: | --- | --- | ---: | ---: | ---: | --- |
| **Total** | | | | | **0.00** | **0.00** | **0.00** | |

For an approved launch add one row per Pod. Use the accepted hourly quote and actual billable seconds. Record any persistent network volume costs separately, including time after termination. Reconcile totals against billing, confirm the Pod disappeared from the full list and record that timestamp. Never copy credentials into the ledger.

The [saved Secure Cloud quotes](prices.json) come from the read-only price list. They are planning inputs only. Check the [live rates](https://www.runpod.io/pricing) again before an approved launch. FP32 arithmetic ceilings in the file come from the [RTX 4090 specifications](https://images.nvidia.com/aem-dam/Solutions/geforce/ada/nvidia-ada-gpu-architecture.pdf#page=30), [RTX 5090 specifications](https://www.nvidia.com/en-us/geforce/graphics-cards/50-series/rtx-5090/) and [H100 SXM specifications](https://www.nvidia.com/en-us/data-center/h100/). The 5090 entry assumes two floating-point operations per fused multiply-add on 21,760 cores at 2.41 GHz.
