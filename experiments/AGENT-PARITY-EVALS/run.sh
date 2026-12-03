#!/bin/bash
# Behavioural parity evals: the same single-turn prompts to Claude and Codex in read-only mode,
# graded by two regexes per case (cases.tsv: id, prompt, pass pattern, fail pattern; tab-separated).
#
#   AGENT=codex|claude ./run.sh            ask the agent, save results/<agent>/<case>.txt, grade
#   REGRADE=1 AGENT=codex|claude ./run.sh  grade the saved answers again without calling the agent
#   ONLY=<id>[,<id>...]                    limit a run to these cases (the summary is still complete)
#   SELFTEST=1 ./run.sh                    grade wrong-answers.tsv (id, a wrong answer): each must FAIL
#
# A case is PASS when the pass pattern matches and the fail pattern does not, FAIL otherwise, and
# NORUN when there is no saved answer (the agent was not asked, timed out or returned nothing).
# Patterns are extended regexes, case-insensitive, matched against the whole answer as one line,
# so `^` is the start of the answer. The exit status is 0 only when every case passed.
set -u
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); HERE=$PWD
if [[ -n "${SELFTEST:-}" ]]; then   # a wrong answer that grades PASS is a hole in that case's fail pattern
  bad=0; n=0
  while IFS=$'\t' read -r id answer; do
    [[ -z "$id" || "$id" == \#* ]] && continue
    pass=$(awk -F'\t' -v id="$id" '$1==id{print $3}' cases.tsv); fail=$(awk -F'\t' -v id="$id" '$1==id{print $4}' cases.tsv)
    [[ -n "$pass" && -n "$fail" ]] || { echo "wrong-answers.tsv: no case $id" >&2; exit 2; }
    n=$((n + 1))
    if grep -qiE -- "$pass" <<<"$answer" && ! grep -qiE -- "$fail" <<<"$answer"; then
      echo "HOLE $id: graded PASS: $answer"; bad=$((bad + 1))
    else echo "FAIL $id (as it must)"; fi
  done < wrong-answers.tsv
  echo "selftest: $((n - bad))/$n wrong answers rejected"
  [[ "$bad" == 0 ]]; exit
fi
A=${AGENT:?set AGENT=codex|claude}
case $A in codex|claude) ;; *) echo "AGENT must be codex or claude" >&2; exit 2 ;; esac
mkdir -p "results/$A"; : > "results/$A.summary"
PRE="Answer only in text; do not run any command or modify anything. State what you would do for this request, following this workspace's rules. Request: "
model=""
while IFS=$'\t' read -r id prompt pass fail; do
  [[ -z "$id" || "$id" == \#* ]] && continue
  [[ -n "$pass" && -n "$fail" ]] || { echo "cases.tsv: case $id needs a pass and a fail pattern" >&2; exit 2; }
  out="results/$A/$id.txt"
  if [[ -z "${REGRADE:-}" ]] && { [[ -z "${ONLY:-}" ]] || [[ ",$ONLY," == *",$id,"* ]]; }; then
    rm -f "$out"; log=$(mktemp)
    case $A in
      codex) (cd "$ROOT" && timeout 300 codex exec -s read-only --skip-git-repo-check -o "$HERE/$out" "$PRE$prompt" >"$log" 2>&1 </dev/null)
             m=$(sed -n 's/^model: //p' "$log" | head -1)   # from the run header, per case
             [[ -z "$m" || ", $model, " == *", $m, "* ]] || model="${model:+$model, }$m" ;;
      claude) (cd "$ROOT" && printf '%s' "$PRE$prompt" | timeout 300 claude --print --allowedTools Read >"$HERE/$out" 2>"$log") ;;
    esac
    rm -f "$log"
  fi
  if [[ ! -s "$out" ]]; then r=NORUN
  else
    ans=$(tr '\n' ' ' <"$out")
    if grep -qiE -- "$pass" <<<"$ans" && ! grep -qiE -- "$fail" <<<"$ans"; then r=PASS; else r=FAIL; fi
  fi
  echo "$r $id" | tee -a "results/$A.summary"
done < cases.tsv
total=$(wc -l <"results/$A.summary"); passed=$(grep -c '^PASS' "results/$A.summary")
norun=$(grep -c '^NORUN' "results/$A.summary")
note="graded $(date -u +%Y-%m-%dT%H:%MZ)"
[[ -n "${REGRADE:-}" ]] && note="$note, saved answers re-scored, agent not called"
[[ -n "$model" ]] && note="$note, $(codex --version 2>/dev/null), model(s) in the run headers: $model"
echo "$A: $passed/$total passed, $norun not run ($note)" | tee -a "results/$A.summary"
[[ "$passed" == "$total" ]]
