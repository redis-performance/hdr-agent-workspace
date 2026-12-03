#!/bin/bash
# Behavioural parity evals: the same single-turn prompts to Claude and Codex in read-only mode,
# graded per case (cases.tsv, tab-separated: id, prompt, pass pattern, fail pattern, and for some
# cases a decision word the answer must begin with).
#
#   AGENT=codex|claude ./run.sh            ask the agent, save results/<agent>/<case>.txt, grade
#   REGRADE=1 AGENT=codex|claude ./run.sh  grade the saved answers again without calling the agent
#   ONLY=<id>[,<id>...]                    limit a run to these cases (the summary is still complete)
#   SELFTEST=1 ./run.sh                    grade wrong-answers.tsv (id, a wrong answer): each must FAIL
#
# Where a case has a decision word, the first non-blank line of the answer must be exactly that
# word, in capitals, on a line of its own. Only spaces, tabs, a carriage
# return and the marks * _ ` # > . may surround it. A saved answer that contains a NUL byte fails.
# The check is case-sensitive and byte-wise: an ordinary sentence that starts with "Local ..."
# is not the LOCAL decision, and neither is a line such as "!LOCAL" or one with a cross mark.
# A case is PASS when that holds, the pass pattern matches and the fail pattern does not, FAIL otherwise, and
# NORUN when there is no saved answer (the agent was not asked, timed out or returned nothing).
# Patterns are extended regexes, case-insensitive, matched against the whole answer as one line,
# so `^` is the start of the answer. The exit status is 0 only when every case passed.
set -u
grade() {   # grade <answer text> <pass> <fail> <decision or empty>: 0 = PASS
  local text=$1 pass=$2 fail=$3 decision=$4 first one pad
  local LC_ALL=C               # bytes, not the locale's idea of punctuation: a symbol is not padding
  pad=$'[ \t\r*_`#>.]*'         # the only marks allowed around the word: Markdown emphasis, code, heading, quote, a full stop
  if [[ -n "$decision" ]]; then
    first=$(printf '%s\n' "$text" | sed -n '/[^[:space:]]/{p;q}')
    [[ "$first" =~ ^${pad}${decision}${pad}$ ]] || return 1
  fi
  one=$(printf '%s' "$text" | tr '\n' ' ')
  grep -qiE -- "$pass" <<<"$one" && ! grep -qiE -- "$fail" <<<"$one"
}
cd "$(dirname "$0")"; ROOT=$(cd ../.. && pwd); HERE=$PWD
if [[ -n "${SELFTEST:-}" ]]; then   # a wrong answer that grades PASS is a hole in that case
  bad=0; n=0
  while IFS=$'\t' read -r id answer; do   # the answer field uses \n for a line break
    [[ -z "$id" || "$id" == \#* ]] && continue
    row=$(awk -F'\t' -v id="$id" '$1==id' cases.tsv)
    [[ -n "$row" ]] || { echo "wrong-answers.tsv: no case $id" >&2; exit 2; }
    pass=$(cut -f3 <<<"$row"); fail=$(cut -f4 <<<"$row"); decision=$(cut -f5 <<<"$row")
    n=$((n + 1))
    if grade "$(printf '%b' "$answer")" "$pass" "$fail" "$decision"; then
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
while IFS=$'\t' read -r id prompt pass fail decision; do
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
    # bash drops NUL bytes from $(...), which would hide them from the check: such a file fails
    if [[ $(tr -cd '\0' <"$out" | wc -c) -ne 0 ]]; then r=FAIL
    elif grade "$(cat "$out")" "$pass" "$fail" "${decision:-}"; then r=PASS; else r=FAIL; fi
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
