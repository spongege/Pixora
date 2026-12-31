#!/usr/bin/env bash
# Retain the compiler's first useful diagnostics in the workflow annotations.
set -eu
log="$(mktemp)"
trap 'rm -f "$log"' EXIT
if "$@" >"$log" 2>&1; then
  tail -25 "$log"
else
  code=$?
  awk '/^==> Building / {phase=$0} tolower($0) ~ /error:|failed:|fatal:|assertion|undefined reference|no rule to make|not found|cannot find|no such file|expanded from macro|make.*\*\*\*/ && !seen[$0]++ {if (++count<=30) print "::error::" phase " " substr($0,1,1000)}' "$log"
  tail -50 "$log"
  exit "$code"
fi
