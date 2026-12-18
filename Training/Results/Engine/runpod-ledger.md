# RunPod ledger

The X1 preparation run used no rented compute or storage. The read-only `runpodctl pod list --all -o json` check returned `[]` at 2026-12-18 16:02:19 UTC.

| Pod ID | GPU | USD/hour | Start UTC | End UTC | GPU USD | Storage and transfer USD | Total USD | Termination verified UTC |
| --- | --- | ---: | --- | --- | ---: | ---: | ---: | --- |
| **Total** | | | | | **0.00** | **0.00** | **0.00** | |

For an approved launch add one row per Pod. Use the accepted hourly quote and actual billable seconds. Record any persistent network volume costs separately, including time after termination. Reconcile totals against billing, confirm the Pod disappeared from the full list and record that timestamp. Never copy credentials into the ledger.
