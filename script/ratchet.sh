#!/usr/bin/env bash
# Ratchet harness: counts debt metrics, fails only if a count INCREASES
# vs .ratchet-baseline.json. Enforces "no worse", never "must fix".
set -euo pipefail

count_ts_suppressions() {
  grep -rEo '@ts-(expect-error|ignore|nocheck)' ui packages 2>/dev/null | wc -l | tr -d ' '
}
count_big_files() {
  find app lib ui packages -type f \
    \( -name '*.rb' -o -name '*.ts' -o -name '*.tsx' -o -name '*.js' -o -name '*.jsx' \) 2>/dev/null \
    | xargs wc -l 2>/dev/null | awk '$2!="total" && $1>=1000' | wc -l | tr -d ' '
}
count_jquery_imports() {
  grep -rEl "from ['\"]jquery['\"]|require\(['\"]jquery['\"]\)" ui packages 2>/dev/null | wc -l | tr -d ' '
}
count_serialize() {
  grep -rEc '^\s*serialize ' app/models 2>/dev/null | awk -F: '{s+=$2} END{print s+0}'
}
count_core_after_save() {
  grep -rEc 'after_save|after_commit' \
    app/models/user.rb app/models/course.rb app/models/account.rb \
    app/models/submission.rb app/models/enrollment.rb 2>/dev/null \
    | awk -F: '{s+=$2} END{print s+0}'
}

TS=$(count_ts_suppressions)
BIG=$(count_big_files)
JQ=$(count_jquery_imports)
SER=$(count_serialize)
AFT=$(count_core_after_save)

CURRENT="{\"ts_suppressions\":$TS,\"big_files\":$BIG,\"jquery_imports\":$JQ,\"serialize_calls\":$SER,\"core_after_save\":$AFT}"

if [ "${1:-check}" = "baseline" ]; then
  echo "$CURRENT" | tee .ratchet-baseline.json
  echo "Baseline written." >&2
  exit 0
fi

echo "current:  $CURRENT" >&2
if [ ! -f .ratchet-baseline.json ]; then
  echo "ERROR: .ratchet-baseline.json missing; run: script/ratchet.sh baseline" >&2
  exit 2
fi
BASE=$(cat .ratchet-baseline.json)
echo "baseline: $BASE" >&2

read_key() { # $1=json $2=key  (portable, no ruby/jq dependency)
  echo "$1" | tr ',{}' '\n' | grep "\"$2\"" | sed 's/.*://' | tr -d ' "'
}

fail=0
for key in ts_suppressions big_files jquery_imports serialize_calls core_after_save; do
  cur=$(read_key "$CURRENT" "$key")
  bas=$(read_key "$BASE" "$key")
  if [ "$cur" -gt "$bas" ]; then
    echo "RATCHET FAIL: $key increased $bas -> $cur" >&2
    fail=1
  fi
done
[ "$fail" -eq 0 ] && echo "RATCHET OK (no metric increased)" >&2
exit $fail
