#!/usr/bin/env bash
# Executes release.yml's "Assert the canary resolved the workflow graph" script
# verbatim against a table of canary outcomes. The script is extracted from the
# workflow rather than copied, so the test cannot drift from what a release runs.
#
# This gate is the one thing standing between a bad release and every consumer's
# trunk going red, so its own failure modes matter as much as the case it catches:
# a gate that passes an unresolvable tag strands the fleet, and a gate that fails
# on a healthy one blocks every release until someone edits the workflow. Both
# directions are in the table below.
set -euo pipefail
cd "$(dirname "$0")/../.."

SCRIPT=$(python3 - <<'PY'
import yaml
wf = yaml.safe_load(open('.github/workflows/release.yml'))
steps = wf['jobs']['canary']['steps']
step = next(s for s in steps if s.get('name') == 'Assert the canary resolved the workflow graph')
body = step['run']
assert '${{' not in body, 'run body must read env vars only'
print(body)
PY
)

fails=0
# case <name> <expected: pass|fail> KEY=VALUE...
case_() {
  local name=$1 expect=$2; shift 2
  local rc=0
  # Match the flags GitHub runs a `run:` body with, not bare `bash -c`.
  env -i PATH="$PATH" GITHUB_STEP_SUMMARY=/dev/null \
      VERSION_TAG=v2.9.1 \
      CANARY_STATE= CANARY_JOBS= CANARY_CONCLUSION= CANARY_RUN_URL= \
      "$@" bash -eo pipefail -c "$SCRIPT" >/dev/null 2>&1 || rc=$?
  local got=pass; [ "$rc" -eq 0 ] || got=fail
  if [ "$got" = "$expect" ]; then echo "ok   $name"; else echo "FAIL $name (expected $expect, got $got)"; fails=$((fails+1)); fi
}

# The case this gate exists for: v2.9.0's shape, a completed run with zero jobs.
case_ 'completed with zero jobs fails'            fail CANARY_STATE=completed CANARY_JOBS=0 CANARY_CONCLUSION=startup_failure CANARY_RUN_URL=https://x
case_ 'zero jobs fails even without a conclusion' fail CANARY_STATE=completed CANARY_JOBS=0 CANARY_CONCLUSION= CANARY_RUN_URL=https://x

# A graph that resolved. Every job skips, so success is the healthy outcome.
case_ 'resolved and successful passes'            pass CANARY_STATE=completed CANARY_JOBS=14 CANARY_CONCLUSION=success CANARY_RUN_URL=https://x
case_ 'one job is enough'                         pass CANARY_STATE=completed CANARY_JOBS=1 CANARY_CONCLUSION=success CANARY_RUN_URL=https://x

# Resolution is what is being gated, not the pipeline's own verdict. A canary whose
# jobs ran and failed still proves a consumer can start, which is the alias's risk.
case_ 'resolved but failed still passes'          pass CANARY_STATE=completed CANARY_JOBS=14 CANARY_CONCLUSION=failure CANARY_RUN_URL=https://x
case_ 'resolved but cancelled still passes'       pass CANARY_STATE=completed CANARY_JOBS=14 CANARY_CONCLUSION=cancelled CANARY_RUN_URL=https://x

# startup_failure with jobs reported should not happen; if it ever does, trust the
# conclusion and hold the alias rather than reason about which signal is right.
case_ 'startup_failure wins over a job count'     fail CANARY_STATE=completed CANARY_JOBS=14 CANARY_CONCLUSION=startup_failure CANARY_RUN_URL=https://x

# Inconclusive outcomes hold the alias. The release still cut its version tag, so
# nothing is lost but the alias move, and that is the reversible half.
case_ 'no run ever registered fails'              fail CANARY_STATE=absent CANARY_JOBS=0 CANARY_CONCLUSION= CANARY_RUN_URL=
case_ 'run that never finished fails'             fail CANARY_STATE=running CANARY_JOBS=3 CANARY_CONCLUSION= CANARY_RUN_URL=https://x
case_ 'empty state fails'                         fail CANARY_STATE= CANARY_JOBS=14 CANARY_CONCLUSION=success CANARY_RUN_URL=https://x

# The summary line is written on every path, and an absent URL must not turn the
# verdict into a shell error -- that is what makes a passing release fail.
case_ 'missing run url does not break a pass'     pass CANARY_STATE=completed CANARY_JOBS=14 CANARY_CONCLUSION=success CANARY_RUN_URL=

# A non-numeric job count is a broken probe, not a resolved graph.
case_ 'garbage job count fails'                   fail CANARY_STATE=completed CANARY_JOBS=N/A CANARY_CONCLUSION=success CANARY_RUN_URL=https://x

echo "$fails failing case(s)"
exit $((fails > 0))
