# Loop

One iteration is one run of pstack's poteto-mode Hillclimb. It keeps its decision log out of git (`/decisions.tsv`, `/.audit/`).

1. Measure: `scripts/score`, and `scripts/score --app` when a break may cover the screens for 3 seconds.
2. Pick the lowest rung in `GOAL.md` that is below its frontier. Its `first_fail` says where to look.
3. Find the cause, fix it, and write the test that proves it.
4. Gate: `scripts/verify.sh` must end with `verify: green`.
5. Measure again. Keep the change only when the rung went up and no other rung went down.
6. Record: add one line to `FRONTIER.jsonl`, and update `FRONTIER.md`. The commit message carries the numbers, such as `Score: R1 14/16 -> 15/16`.
7. Push: `git pull --rebase && scripts/verify.sh && git push`.
