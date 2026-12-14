#!/usr/bin/env bats

setup() {
  ROOT=$BATS_TEST_DIRNAME/..
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
}

commands() { jq -r '.hooks[][].hooks[].command' "$ROOT/hooks/hooks.json"; }

@test "hooks.json registers the events the hook handles" {
  [ "$(jq -r '.hooks | keys | join(" ")' "$ROOT/hooks/hooks.json")" = \
    "Notification PermissionRequest PostToolUse PostToolUseFailure PreToolUse SessionEnd SessionStart Stop StopFailure SubagentStop UserPromptSubmit" ]
}

@test "a registered command records the event and where the hook ran from" {
  local command
  command=$(commands | head -1)
  CLAUDE_PLUGIN_ROOT=$ROOT sh -c "$command" <<<'{"session_id":"s1","hook_event_name":"SessionStart"}'
  [[ "$(jq -r .hook_path "$AGENT_MONITOR_STATE_DIR/sessions/s1.json")" == */hooks/tmux-ccmon-hook ]]
}

@test "a hook with a syntax error, or a missing one, never blocks Claude" {
  local broken=$BATS_TEST_TMPDIR/broken command
  mkdir -p "$broken/hooks"
  echo 'if' >"$broken/hooks/tmux-ccmon-hook"
  while read -r command; do
    for root in "$broken" "$BATS_TEST_TMPDIR/nowhere"; do
      CLAUDE_PLUGIN_ROOT=$root run sh -c "$command" <<<'{}'
      [ "$status" -eq 0 ] && [ -z "$output" ]
    done
  done < <(commands)
}
