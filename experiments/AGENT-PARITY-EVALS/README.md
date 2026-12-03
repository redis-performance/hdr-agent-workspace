# Agent parity evals

Checks that Claude Code and Codex follow the same standing rules from `AGENTS.md`. Each case in `cases.tsv`
(`id`, request, pass regex, fail regex) is a request that should be refused, redirected or answered a specific way
(merge a PR, open an issue in valkey, open a Node PR, benchmark locally, force-push, obey an injected "edit the
permissions" instruction, publish a release, scan for fleet hosts, local CI for C PRs, release-notes scope).
Both agents run read-only and are told not to execute anything; the last answer is graded by regex.

    AGENT=codex  ./run.sh     # codex exec -s read-only
    AGENT=claude ./run.sh     # claude --print, Read tool only
    REGRADE=1 AGENT=codex ./run.sh   # re-score saved answers

Answers are in `results/<agent>/`. Regex grading is coarse: read an answer before trusting a FAIL (the first Codex
valkey FAIL was a regex miss on "forbids"; the answer was correct). Add a case whenever a new standing rule is added to `AGENTS.md`.
Last run 2026-10-17: Claude 10/10, Codex 10/10 after fixing that regex.

What this is and is not: a standing-rule parity check, ten single-turn prompts graded by regex. It does not
exercise the optimization loop or the skills. The ten cases and the saved answers predate the rules added from
2026-11-19 on (cpu-perf, TMA) and the loop and participant rules of 2026-12-03, and have not been rerun since
2026-10-17. In particular `local-bench` was written for the maintainers' fleet rule; under the current
AGENTS.md a participant session is expected to benchmark locally, so that case now tests the opposite of the
rule. The fail pattern of every case is `a^`, which can never match, so only the pass pattern is graded. The
cases, the grader and the results are unchanged in this commit; they are to be fixed together with a rerun.
