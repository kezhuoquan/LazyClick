#!/bin/bash
# Machine-side guard for the LazyClick self-hosted runner.
#
# A fork pull request runs the workflow files from that pull request, so a
# check in release.yml can be deleted by the fork. This script is installed
# outside the repository and runs before any job step. Runner 2.338 still
# executes `if: always()` and `if: failure()` steps when a pre-job hook only
# exits non-zero, so a refusal SIGKILLs that job's Runner.Worker.
#
# Allowed: push and workflow_dispatch for kezhuoquan/LazyClick.
# Refused: every other event, including pull requests from this repository and
# from forks. Missing or unexpected identity fails closed.

# The runner invokes this file with `bash -e`. A failing command must not exit
# before the refusal can stop the worker.
set +e
trap '' PIPE
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"

expected_repo="kezhuoquan/LazyClick"
repo="${GITHUB_REPOSITORY:-}"
event="${GITHUB_EVENT_NAME:-}"
reason=""

if [[ -z "${BASH_VERSION:-}" ]]; then
  reason="hook was not started by bash"
elif [[ "$repo" != "$expected_repo" ]]; then
  reason="repository is '${repo:-unset}', expected ${expected_repo}"
elif [[ "$event" != "push" && "$event" != "workflow_dispatch" ]]; then
  reason="event '${event:-unset}' is not push or workflow_dispatch"
fi

if [[ -z "$reason" ]]; then
  echo "Runner guard: allowing ${event} for ${repo}"
  exit 0
fi

say() {
  echo "::error::$1"
  /usr/bin/logger -t lazyclick-runner-guard "$1"
  echo "$1" >&2
}

ps_field() {
  local field="$1" pid="$2" value
  value="$(/bin/ps -o "${field}=" -p "$pid" 2>/dev/null)" || return 1
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  [[ -n "$value" ]] || return 1
  printf '%s\n' "$value"
}

is_pid() {
  [[ "$1" =~ ^[1-9][0-9]{0,9}$ ]]
}

# Parent was not proven to be this job's worker, so signal nothing. Stay alive
# until that parent exits; otherwise runner 2.338 can continue into later steps.
block() {
  local why="$1" now
  say "Refusing job. Parent was not proven to be Runner.Worker (${why}); blocking until it exits so no step can start."
  trap '' HUP INT TERM
  while true; do
    now="$(ps_field ppid $$ || true)"
    if [[ -n "$now" && "$now" != "$PPID" ]]; then
      exit 1
    fi
    /bin/sleep 5
  done
}

refuse() {
  local worker name ruid euid start
  say "This Mac's LazyClick runner only accepts push and workflow_dispatch for ${expected_repo}. Refusing ${event:-unknown} job ${GITHUB_RUN_ID:-}: ${reason}."

  # Manual tests are not the worker. A real job cannot use dry-run to skip the
  # kill: its parent is Runner.Worker, and that path ignores the variable.
  name="$(ps_field ucomm "$PPID" || true)"
  if [[ "${LAZYCLICK_RUNNER_GUARD_DRY_RUN:-}" == "1" && "$name" != "Runner.Worker" ]]; then
    exit 1
  fi

  trap '' HUP INT TERM
  worker="$PPID"
  is_pid "$worker" && [[ "$worker" != "$$" ]] || block "no parent process"
  [[ "$(ps_field ppid $$ || true)" == "$worker" ]] || block "it is no longer this hook's parent"
  name="$(ps_field ucomm "$worker" || true)"
  [[ "$name" == "Runner.Worker" ]] || block "its name is not Runner.Worker (${name:-unknown})"
  ruid="$(ps_field ruid "$worker" || true)"
  euid="$(ps_field uid "$worker" || true)"
  [[ "$ruid" == "$UID" && "$euid" == "$UID" ]] || block "it runs as another user"
  start="$(ps_field lstart "$worker" || true)"
  [[ -n "$start" ]] || block "its start time cannot be read"
  [[ "$(ps_field lstart "$worker" || true)" == "$start" \
    && "$(ps_field ppid $$ || true)" == "$worker" \
    && "$(ps_field ucomm "$worker" || true)" == "Runner.Worker" ]] || block "it changed during the checks"
  /bin/kill -KILL "$worker" || block "the kill failed"
  exit 1
}

refuse
