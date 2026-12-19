#!/usr/bin/env bats

setup() {
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  HOOK=$BATS_TEST_DIRNAME/../hooks/tmux-ccmon-hook
  STATE=$AGENT_MONITOR_STATE_DIR/sessions/s1.json
}

# send EVENT [JSON fields to merge]
send() {
  local extra=${2-}
  [[ -n $extra ]] || extra='{}'
  jq -nc --arg e "$1" --arg cwd "$BATS_TEST_TMPDIR" --argjson x "$extra" \
    '{session_id: "s1", hook_event_name: $e, cwd: $cwd} + $x' | "$HOOK"
}

field() { jq -r "$1" "$STATE"; }

sub() { printf '{"agent_id":"%s","tool_name":"%s"}' "$1" "$2"; }

@test "a turn goes idle, working, waiting, ended" {
  send SessionStart '{"source":"startup"}'; [ "$(field .status)" = idle ]
  send UserPromptSubmit '{"prompt":"fix it"}'; [ "$(field .status)" = working ]
  send Stop; [ "$(field .status)" = waiting ]
  send SessionEnd; [ "$(field .status)" = ended ]
}

@test "a turn that leaves background tasks running is not waiting until they end" {
  send Stop '{"background_tasks":[{"type":"shell","description":"run the tests","command":"make test"},
    {"type":"shell","description":"curl -H secret","command":"curl -H secret"}]}'
  [ "$(field .status)" = background ]
  [ "$(field '.background | join(", ")')" = 'shell: run the tests, shell' ]
  ! grep -q 'make test\|secret' "$STATE"
  send Notification '{"notification_type":"idle_prompt"}'; [ "$(field .status)" = background ]
  send UserPromptSubmit '{"prompt":"<task-notification>"}'; [ "$(field .status)" = working ]
  send Stop '{"background_tasks":[]}'; [ "$(field .status)" = waiting ]
}

@test "a turn interrupted after background tasks ended does not bring them back" {
  send Stop '{"background_tasks":[{"type":"shell"}]}'
  send UserPromptSubmit
  send Notification '{"notification_type":"idle_prompt"}'; [ "$(field .status)" = waiting ]
}

@test "events from Cursor, which runs the same hooks, are not recorded" {
  send SessionStart '{"cursor_version":"2026.10.16"}'
  send Stop '{"cursor_version":"2026.10.16"}'
  [ ! -e "$STATE" ]
}

@test "records the session when no ancestor process is claude" {
  local sock=$BATS_TEST_TMPDIR/sock input=$BATS_TEST_TMPDIR/input
  echo '{"session_id":"s1","hook_event_name":"SessionStart"}' >"$input"
  # A tmux server is a daemon, so nothing above the hook is the claude that runs these tests.
  tmux -S "$sock" -f /dev/null new-session -d "'$HOOK' <'$input'; tmux -S '$sock' wait-for -S done; sleep 10"
  timeout 5 tmux -S "$sock" wait-for done
  tmux -S "$sock" kill-server
  [ "$(field .claude_pid)" = null ]
}

@test "approval clears needs_input" {
  send UserPromptSubmit
  send PermissionRequest '{"tool_name":"Bash"}'; [ "$(field .status)" = needs_input ]
  send PostToolUse '{"tool_name":"Bash"}'; [ "$(field .status)" = working ]
}

@test "AskUserQuestion needs input from PreToolUse" {
  send PreToolUse '{"tool_name":"AskUserQuestion"}'; [ "$(field .status)" = needs_input ]
  send PermissionRequest '{"tool_name":"AskUserQuestion"}'
  send PostToolUse '{"tool_name":"AskUserQuestion"}'; [ "$(field .status)" = working ]
}

@test "a subagent permission survives the main Stop and other agents' tools" {
  send UserPromptSubmit
  send PermissionRequest "$(sub a Bash)"
  send Stop
  send PreToolUse "$(sub b Bash)"
  send PostToolUse "$(sub b Bash)"
  send UserPromptSubmit
  send Stop
  [ "$(field .status)" = needs_input ]
  [ "$(field .base_status)" = waiting ]
  send PostToolUse "$(sub a Bash)"; [ "$(field .status)" = waiting ]
}

@test "SubagentStop drops only that agent's permissions" {
  send UserPromptSubmit
  send PermissionRequest "$(sub a Bash)"
  send SubagentStop '{"agent_id":"b"}'; [ "$(field .status)" = needs_input ]
  send SubagentStop '{"agent_id":"a"}'; [ "$(field .status)" = working ]
}

@test "subagent events do not move last_event_at" {
  send UserPromptSubmit
  jq -c '.last_event_at = 1' "$STATE" >"$STATE.t" && mv "$STATE.t" "$STATE"
  send PermissionRequest "$(sub a Bash)"
  [ "$(field .last_event_at)" = 1 ]
}

@test "notifications: permission_prompt is ignored, idle_prompt means waiting" {
  send UserPromptSubmit
  send Notification '{"notification_type":"permission_prompt"}'; [ "$(field .status)" = working ]
  send Notification '{"notification_type":"idle_prompt"}'; [ "$(field .status)" = waiting ]
}

@test "compact keeps the status" {
  send UserPromptSubmit
  send SessionStart '{"source":"compact"}'; [ "$(field .status)" = working ]
}

@test "late events do not revive an ended session, resume does" {
  send UserPromptSubmit
  send SessionEnd
  send Stop; [ "$(field .status)" = ended ]
  send SessionStart '{"source":"resume"}'; [ "$(field .status)" = idle ]
}

@test "summary is one line, 60 characters, and skips tagged notifications" {
  local long
  long=$(printf 'あ%.0s' {1..80})
  send UserPromptSubmit "$(jq -nc --arg p "  line1
	$long" '{prompt: $p}')"
  [ "$(field '.summary | length')" = 60 ]
  [[ "$(field .summary)" == "line1 あ"* ]]
  send UserPromptSubmit '{"prompt":"<task-notification>x</task-notification>"}'
  [[ "$(field .summary)" == line1* ]]
}

@test "records pane, socket, repository and title, and keeps task_name" {
  git init -q "$BATS_TEST_TMPDIR/myrepo"
  TMUX=/tmp/sock,1,0 TMUX_PANE=%7 send SessionStart \
    "$(jq -nc --arg c "$BATS_TEST_TMPDIR/myrepo" '{cwd: $c, session_title: "probe"}')"
  [ "$(field '[.tmux_pane, .tmux_socket, .repository, .session_title] | join(" ")')" = "%7 /tmp/sock myrepo probe" ]
  jq -c '.task_name = "mine"' "$STATE" >"$STATE.t" && mv "$STATE.t" "$STATE"
  send Stop
  [ "$(field .task_name)" = mine ]
}

@test "a session a probe ended comes back on its next event" {
  send UserPromptSubmit
  jq -c '.base_status = "ended" | .ended_by = "probe"' "$STATE" >"$STATE.t" && mv "$STATE.t" "$STATE"
  send PermissionRequest '{"tool_name":"Bash"}'
  [ "$(field '[.status, .ended_by // "none"] | join(" ")')" = "needs_input none" ]
}

@test "ExitPlanMode needs input from PreToolUse" {
  send PreToolUse '{"tool_name":"ExitPlanMode"}'; [ "$(field .status)" = needs_input ]
}

@test "resuming outside tmux forgets the pane" {
  TMUX=/tmp/sock,1,0 TMUX_PANE=%7 send SessionStart
  TMUX= TMUX_PANE= send SessionStart '{"source":"resume"}'
  [ "$(field '.tmux_pane // "none"')" = none ]
}

@test "state files are private" {
  send SessionStart
  [ "$(stat -c %a "$STATE")" = 600 ]
}

@test "prints nothing and exits 0 on bad input" {
  run "$HOOK" <<<'not json'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  run "$HOOK" <<<'{"session_id":"../x","hook_event_name":"Stop"}'
  [ "$status" -eq 0 ] && [ -z "$output" ]
  [ ! -e "$AGENT_MONITOR_STATE_DIR/x.json" ]
  run "$HOOK" <<<'{"hook_event_name":"Stop"}'
  [ "$status" -eq 0 ] && [ -z "$(ls -A "$AGENT_MONITOR_STATE_DIR/sessions" 2>/dev/null)" ]
}

@test "a corrupt state file is rebuilt" {
  send SessionStart
  echo '{' >"$STATE"
  send UserPromptSubmit
  [ "$(field .status)" = working ]
}

@test "concurrent events lose no updates" {
  send UserPromptSubmit
  for i in $(seq 20); do send PermissionRequest "$(sub "a$i" Bash)" & done
  wait
  [ "$(field '.pending | length')" = 20 ]
}

@test "records the host pane only when it looks like a pane id" {
  TMUX_CCMON_HOST_PANE=%12 send SessionStart
  [ "$(field .host_pane)" = %12 ]
  TMUX_CCMON_HOST_PANE='x;y' send SessionStart '{"source":"resume"}'
  [ "$(field '.host_pane // "none"')" = none ]
}

@test "records what a permission waits for, but not the command" {
  send PermissionRequest '{"tool_name":"Bash","tool_input":{"command":"curl -H secret","description":"fetch the list"}}'
  [ "$(field '.pending[0].what')" = 'fetch the list' ]
  ! grep -q secret "$STATE"
  send PostToolUse '{"tool_name":"Bash"}'
  send PermissionRequest '{"tool_name":"Bash","tool_input":{"command":"curl -H secret"}}'
  [ "$(field '.pending[0] | has("what")')" = false ]
  ! grep -q secret "$STATE"
}

@test "records the file relative to cwd, and the URL without its query" {
  send PermissionRequest "$(jq -nc --arg f "$BATS_TEST_TMPDIR/src/a.sh" '{tool_name: "Edit", tool_input: {file_path: $f}}')"
  [ "$(field '.pending[0].what')" = src/a.sh ]
  send PostToolUse '{"tool_name":"Edit"}'
  send PermissionRequest '{"tool_name":"WebFetch","tool_input":{"url":"https://u:pw@example.com/p?token=x"}}'
  [ "$(field '.pending[0].what')" = https://example.com/p ]
}

@test "records the question, the plan's title and the MCP message" {
  local q='{"tool_name":"AskUserQuestion","tool_input":{"questions":[{"question":"which one?"}]}}'
  send PreToolUse "$q"
  send PermissionRequest "$q"
  [ "$(field '[.pending[].what] | join(",")')" = 'which one?' ]
  send PostToolUse '{"tool_name":"AskUserQuestion"}'
  send PreToolUse '{"tool_name":"ExitPlanMode","tool_input":{"plan":"\n## Add the column\n\nsteps"}}'
  [ "$(field '.pending[0].what')" = 'Add the column' ]
  send PostToolUse '{"tool_name":"ExitPlanMode"}'
  send Notification '{"notification_type":"elicitation_dialog","message":"server wants a name"}'
  [ "$(field '.pending[0].what')" = 'server wants a name' ]
}
