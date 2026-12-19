#!/usr/bin/env bash
# Guards the permission contract between this repository's pipelines and every
# repository that calls them.
#
# v2.9.0 added `pull-requests: write` to `shared-release.yml` and propagated it
# into five `*-main-pipeline` workflows. A reusable workflow cannot request a
# scope its caller does not grant, the whole nested tree is validated before any
# job is created, and a job gated off by an input counts just the same -- so
# every consumer in the organization began aborting with `startup_failure` and
# zero jobs, for a release job none of them enable. There is no logs, no
# check-runs and no annotations in that failure: nothing observable but the
# absence of jobs. Only a static check can catch it before a release does.
#
# Three properties, in order of how badly each one bites:
#   1. no workflow in a pipeline's tree may declare a scope above the pipeline's
#      own -- the rule GitHub enforces at startup, stated as a test;
#   2. each pipeline's own set stays at its pinned baseline -- adding a scope is
#      a breaking change for the fleet, so it has to be a deliberate edit here
#      and in every caller, not a side effect of a feature;
#   3. the release pull request is opened with an App token, and the step that
#      requires that credential fails closed when it is absent.
set -euo pipefail
cd "$(dirname "$0")/../.."

fails=0

# --- 1 and 2: the permission contract ----------------------------------------
perm_checks=$(python3 - <<'PY'
import collections, os, re, sys, yaml

D = '.github/workflows'
RANK = {'none': 0, 'read': 1, 'write': 2}

# The set each pipeline demands of its callers. Changing a line here changes what
# every repository calling that pipeline must grant, and a caller that grants
# less gets no jobs at all. Update the callers in the same change.
BASELINE = {
    'contracts-main-pipeline.yml': {'contents': 'write', 'packages': 'read',
                                    'issues': 'write', 'id-token': 'write'},
    'firebase-main-pipeline.yml':  {'contents': 'read'},
    'java-main-pipeline.yml':      {'contents': 'write', 'packages': 'write',
                                    'issues': 'write', 'id-token': 'write'},
    'krakend-main-pipeline.yml':   {'contents': 'write', 'issues': 'write',
                                    'id-token': 'write'},
    'nginx-main-pipeline.yml':     {'contents': 'write', 'issues': 'write',
                                    'id-token': 'write'},
    'react-main-pipeline.yml':     {'contents': 'write', 'issues': 'write',
                                    'id-token': 'write'},
}

fails = 0


def check(name, ok):
    global fails
    print(('ok   ' if ok else 'FAIL ') + name)
    if not ok:
        fails += 1


def perms(f):
    p = os.path.join(D, f)
    if not os.path.exists(p):
        return None
    pr = yaml.safe_load(open(p)).get('permissions')
    return pr if isinstance(pr, dict) else {}


def calls(f):
    p = os.path.join(D, f)
    if not os.path.exists(p):
        return []
    return re.findall(r'uses:\s*\./\.github/workflows/([\w.-]+\.yml)', open(p).read())


found = sorted(x for x in os.listdir(D) if x.endswith('-main-pipeline.yml'))
check('every pipeline has a pinned baseline', set(found) == set(BASELINE))

for top in found:
    ceiling = perms(top) or {}
    check(f'{top} matches its pinned baseline', ceiling == BASELINE.get(top))

    seen, q = set(), collections.deque(calls(top))
    over = []
    while q:
        f = q.popleft()
        if f in seen:
            continue
        seen.add(f)
        q.extend(calls(f))
        for scope, lvl in (perms(f) or {}).items():
            if RANK.get(str(lvl), 0) > RANK.get(str(ceiling.get(scope, 'none')), 0):
                over.append(f'{f} wants {scope}: {lvl}')
    check(f'{top} tree ({len(seen)} workflows) requests nothing above the pipeline'
          + (' -- ' + '; '.join(over) if over else ''), not over)

# The release pull request must not be opened with the job token: that is what
# forced the scope onto every caller in the first place.
rel = open(os.path.join(D, 'shared-release.yml')).read()
wf = yaml.safe_load(rel)
steps = wf['jobs']['release']['steps']
pr_step = next((s for s in steps if s.get('name') == 'Open release PR'), None)
check('shared-release has an Open release PR step', pr_step is not None)
if pr_step:
    tok = (pr_step.get('env') or {}).get('GH_TOKEN', '')
    check('release PR is opened with the App token, not github.token',
          'app-token' in tok and 'github.token' not in tok)
check('shared-release mints an App token',
      any('create-github-app-token' in str(s.get('uses', '')) for s in steps))
check('the App token asks only for pull-requests',
      any((s.get('with') or {}).get('permission-pull-requests') == 'write'
          and 'permission-contents' not in (s.get('with') or {})
          for s in steps if 'create-github-app-token' in str(s.get('uses', ''))))

sys.exit(fails)
PY
) && perm_rc=0 || perm_rc=$?
echo "$perm_checks"
fails=$((fails + perm_rc))

# --- 3: the credential guard, run verbatim ------------------------------------
GUARD=$(python3 - <<'PY'
import yaml
wf = yaml.safe_load(open('.github/workflows/shared-release.yml'))
step = next(s for s in wf['jobs']['release']['steps']
            if s.get('name') == 'Require the release App credential')
body = step['run']
assert '${{' not in body, 'run body must read env vars only'
print(body)
PY
)

# case <name> <expected: pass|fail> KEY=VALUE...
case_() {
  local name=$1 expect=$2; shift 2
  local rc=0
  env -i PATH="$PATH" GITHUB_STEP_SUMMARY=/dev/null \
      RELEASE_BRANCH=release/v1.2.3 TARGET_BRANCH=main \
      APP_ID= APP_KEY= \
      "$@" bash -eo pipefail -c "$GUARD" >/dev/null 2>&1 || rc=$?
  local got=pass; [ "$rc" -eq 0 ] || got=fail
  if [ "$got" = "$expect" ]; then echo "ok   $name"; else echo "FAIL $name (expected $expect, got $got)"; fails=$((fails+1)); fi
}

case_ 'both secrets present passes'        pass APP_ID=123 APP_KEY=key
case_ 'missing app id fails'               fail APP_ID=    APP_KEY=key
case_ 'missing private key fails'          fail APP_ID=123 APP_KEY=
case_ 'neither secret fails'               fail APP_ID=    APP_KEY=
# A release with no credential must not look like a release with one.
case_ 'whitespace is not a credential'     fail APP_ID=123 APP_KEY=" "

echo "$fails failing case(s)"
exit $((fails > 0))
