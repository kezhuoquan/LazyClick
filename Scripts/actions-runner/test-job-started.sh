#!/bin/bash
# Local checks for the runner guard. Does not start a runner or signal any process.
set -euo pipefail

root="$(cd "$(dirname "$0")" && pwd)"
hook="$root/job-started.sh"
fail=0

run_case() {
  local name="$1" expected="$2"
  shift 2
  set +e
  env -i \
    PATH="/usr/bin:/bin" \
    HOME="${HOME:-/tmp}" \
    LAZYCLICK_RUNNER_GUARD_DRY_RUN=1 \
    "$@" \
    /bin/bash "$hook" >/tmp/lazyclick-runner-guard-test.out 2>&1
  local status=$?
  set -e
  if [[ "$expected" == allow && "$status" -eq 0 ]]; then
    echo "ok  $name"
  elif [[ "$expected" == refuse && "$status" -ne 0 ]]; then
    echo "ok  $name"
  else
    echo "FAIL $name expected $expected, got exit $status"
    sed 's/^/    /' /tmp/lazyclick-runner-guard-test.out
    fail=1
  fi
}

run_case push allow \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=push
run_case dispatch allow \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=workflow_dispatch
run_case fork-pr refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=pull_request
run_case same-repo-pr refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=pull_request
run_case pr-target refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=pull_request_target
run_case pr-review refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=pull_request_review
run_case issue-comment refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=issue_comment
run_case schedule refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick \
  GITHUB_EVENT_NAME=schedule
run_case other-repo refuse \
  GITHUB_REPOSITORY=someone/LazyClick \
  GITHUB_EVENT_NAME=push
run_case missing-event refuse \
  GITHUB_REPOSITORY=kezhuoquan/LazyClick
run_case missing-repo refuse \
  GITHUB_EVENT_NAME=push

rm -f /tmp/lazyclick-runner-guard-test.out
if [[ "$fail" -ne 0 ]]; then
  exit 1
fi
echo "runner guard checks passed"
