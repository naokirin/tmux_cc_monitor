#!/usr/bin/env bats

# A stand-in claude records how it was called.
setup() {
  unset TMUX TMUX_PANE TMUX_CCMON_VM TMUX_CCMON_USAGE_INTERVAL
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  export CLAUDE_CONFIG_DIR=$BATS_TEST_TMPDIR/claude
  CCMON=$BATS_TEST_DIRNAME/../bin/tmux-ccmon
  CALLS=$BATS_TEST_TMPDIR/calls
  mkdir -p "$CLAUDE_CONFIG_DIR" "$BATS_TEST_TMPDIR/bin"
  printf '#!/bin/sh\necho "$*" >>"%s"\n' "$CALLS" >"$BATS_TEST_TMPDIR/bin/claude"
  chmod +x "$BATS_TEST_TMPDIR/bin/claude"
  PATH=$BATS_TEST_TMPDIR/bin:$PATH
}

# cache AGE: a usage cache fetched AGE seconds ago.
cache() {
  jq -nc --argjson at "$(($(date +%s) - $1))" '{cachedUsageUtilization: {fetchedAtMs: ($at * 1000),
    utilization: {five_hour: {utilization: 1, resets_at: null}}}}' >"$CLAUDE_CONFIG_DIR/.claude.json"
}

# The call runs in the background, so its absence shows only after a while.
calls() {
  sleep 0.5
  cat "$CALLS" 2>/dev/null | wc -l
}

@test "an old cache is fetched again, without hooks, once per interval" {
  cache 600
  "$CCMON" rows >/dev/null
  "$CCMON" rows >/dev/null
  [ "$(calls)" -eq 1 ]
  grep -qF -- '-p /usage' "$CALLS"
  grep -qF -- '{"disableAllHooks":true}' "$CALLS"
}

@test "a fresh cache is left alone" {
  cache 10
  "$CCMON" rows >/dev/null
  [ "$(calls)" -eq 0 ]
}

@test "nothing is fetched where there is no usage cache" {
  "$CCMON" rows >/dev/null
  [ "$(calls)" -eq 0 ]
}

@test "an interval of 0 turns the fetching off" {
  cache 600
  TMUX_CCMON_USAGE_INTERVAL=0 "$CCMON" rows >/dev/null
  [ "$(calls)" -eq 0 ]
}

@test "a slow claude does not hold up the rows" {
  cache 600
  printf '#!/bin/sh\nsleep 5\n' >"$BATS_TEST_TMPDIR/bin/claude"
  local start=$SECONDS
  "$CCMON" rows >/dev/null
  ((SECONDS - start < 4))
}
