#!/usr/bin/env bats

setup() {
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  unset TMUX TMUX_PANE
  CCMON=$BATS_TEST_DIRNAME/../bin/tmux-ccmon
  SOCK=$BATS_TEST_TMPDIR/sock
  SESSIONS=$AGENT_MONITOR_STATE_DIR/sessions
  mkdir -p "$SESSIONS" "$AGENT_MONITOR_STATE_DIR/locks"
  NOW=$(date +%s)
}

teardown() {
  tmux -S "$SOCK" kill-server 2>/dev/null || true
}

# pane SCREEN_TEXT: starts a tmux pane showing the text and sets $PANE
pane() {
  tmux -S "$SOCK" -f /dev/null new-session -d -x 120 -y 20 "printf '%s\n' '$1'; exec sleep 60"
  PANE=$(tmux -S "$SOCK" list-panes -a -F '#{pane_id}' | tail -1)
  until tmux -S "$SOCK" capture-pane -p -t "$PANE" | grep -qF "$1"; do sleep 0.05; done
}

# busy_pane: like pane, but the screen keeps changing, as a working Claude's does
busy_pane() {
  tmux -S "$SOCK" -f /dev/null new-session -d -x 120 -y 20 'while :; do date +%N; sleep 0.1; done'
  PANE=$(tmux -S "$SOCK" list-panes -a -F '#{pane_id}' | tail -1)
}

# session ID [JSON fields to merge]
session() {
  local extra=${2-}
  [[ -n $extra ]] || extra='{}'
  jq -nc --arg id "$1" --argjson now "$NOW" --argjson x "$extra" '{
    session_id: $id, base_status: "working", status: "working", pending: [],
    started_at: $now, last_event_at: ($now - 60), repository: "repo-\($id)"} + $x' >"$SESSIONS/$1.json"
}

in_pane() { jq -nc --arg s "$SOCK" --arg p "$PANE" '{tmux_socket: $s, tmux_pane: $p}'; }

row() { "$CCMON" list | grep "repo-$1"; }

field() { jq -r "$2" "$SESSIONS/$1.json"; }

transcript() {
  local at
  at=$(date -u -d "@$1" +%Y-%m-%dT%H:%M:%S.500Z)
  jq -nc --arg t "$at" '{type: "user", timestamp: $t,
    message: {content: [{type: "text", text: "[Request interrupted by user]"}]}},
    {type: "data-flow-records"}' >"$BATS_TEST_TMPDIR/t.jsonl"
  echo "$BATS_TEST_TMPDIR/t.jsonl"
}

@test "lists repository, branch, task, status, times, target and summary" {
  pane 'esc to interrupt'
  session a "$(in_pane | jq -c '. + {task_name: "画面の調整", summary: "直して"}')"
  [[ "$(row a)" =~ ^repo-a\ +-\ +画面の調整\ +Working\ +([0-9/]+\ )?[0-9:]+\ +([0-9/]+\ )?[0-9:]+\ +0:0\.0\ +直して ]]
}

@test "sessions are sorted by repository, then by start time" {
  session a "{\"repository\": \"zeta\", \"started_at\": $((NOW - 30))}"
  session b "{\"repository\": \"alpha\", \"started_at\": $((NOW - 10)), \"task_name\": \"newer\"}"
  session c "{\"repository\": \"alpha\", \"started_at\": $((NOW - 20)), \"task_name\": \"older\"}"
  [ "$("$CCMON" list | awk 'NR > 1 {print $1, $3}' | tr '\n' ,)" = 'alpha older,alpha newer,zeta Unknown,' ]
}

@test "today's times omit the date, and older ones keep it" {
  local old=$((NOW - 172800))
  # Run across midnight, NOW would no longer be today.
  NOW=$(date +%s)
  session a "{\"started_at\": $old.5, \"last_event_at\": $NOW.5}"
  [[ "$(row a)" == *" $(date -d "@$old" '+%m/%d %H:%M')  $(date -d "@$NOW" +%H:%M) "* ]]
}

@test "shows the branch of the session's directory, cut when long" {
  local long=feature/a-branch-name-that-goes-on-and-on
  git init -q -b topic "$BATS_TEST_TMPDIR/a"
  git init -q -b "$long" "$BATS_TEST_TMPDIR/b"
  session a "{\"cwd\": \"$BATS_TEST_TMPDIR/a\"}"
  session b "{\"cwd\": \"$BATS_TEST_TMPDIR/b\"}"
  [[ "$(row a)" =~ ^repo-a\ +topic\  ]]
  [[ "$(row b)" =~ ^repo-b\ +${long:0:27}\.\.\.\  ]]
  mkdir "$BATS_TEST_TMPDIR/c"
  session c "{\"cwd\": \"$BATS_TEST_TMPDIR/c\"}"
  [[ "$(row c)" =~ ^repo-c\ +-\  ]]
}

@test "the header lines up with the columns" {
  local header line
  session a
  header=$("$CCMON" list | head -1)
  line=$(row a)
  header=${header%%STATUS*}
  line=${line%%Working*}
  [ "${#header}" -eq "${#line}" ]
}

@test "a missing title shows Unknown and session_title fills it" {
  session a
  session b '{"session_title": "titled"}'
  [[ "$(row a)" == *Unknown* ]]
  [[ "$(row b)" == *titled* ]]
}

@test "a session whose pane is gone is ended and hidden" {
  pane x
  session a "$(PANE=%99 in_pane)"
  run row a
  [ "$status" -ne 0 ]
  [ "$(field a .status)" = ended ]
}

@test "a session whose claude process is gone, or whose PID was reused, is ended" {
  local start
  start=$(awk '{sub(/.*\) /, ""); print $20}' "/proc/$$/stat")
  session live "{\"claude_pid\": $$, \"claude_start\": $start}"
  session reused "{\"claude_pid\": $$, \"claude_start\": 1}"
  true &
  wait $!
  session gone "{\"claude_pid\": $!, \"claude_start\": 1}"
  row live
  run row reused
  [ "$status" -ne 0 ]
  run row gone
  [ "$status" -ne 0 ]
}

@test "a session without a recorded PID is ended once its pane runs no claude" {
  local bin=$BATS_TEST_TMPDIR/bin
  mkdir -p "$bin"
  cp "$(command -v bash)" "$bin/claude"
  tmux -S "$SOCK" -f /dev/null new-session -d "exec $bin/claude -c 'read -t 60'"
  PANE=$(tmux -S "$SOCK" list-panes -a -F '#{pane_id}' | tail -1)
  until [[ $(tmux -S "$SOCK" display -p -t "$PANE" '#{pane_current_command}') == claude ]]; do sleep 0.05; done
  session running "$(in_pane | jq -c --argjson n "$NOW" '. + {started_at: ($n - 120)}')"
  session fresh "$(in_pane | jq -c --argjson n "$NOW" '. + {started_at: $n}')"
  pane x
  session idle "$(in_pane | jq -c --argjson n "$NOW" '. + {started_at: ($n - 120)}')"
  row running
  row fresh
  run row idle
  [ "$status" -ne 0 ]
  [ "$(field idle .base_status)" = ended ]
}

@test "without /proc, as on macOS, ps finds claude and tells when it is gone" {
  export TMUX_CCMON_PROCFS=$BATS_TEST_TMPDIR/no-proc
  local hook=$BATS_TEST_DIRNAME/../hooks/tmux-ccmon-hook claude=$BATS_TEST_TMPDIR/claude pid
  cp "$(command -v bash)" "$claude"
  echo '{"session_id":"a","hook_event_name":"SessionStart"}' >"$BATS_TEST_TMPDIR/input"
  "$claude" -c '"$1" <"$2"; sleep 5; :' _ "$hook" "$BATS_TEST_TMPDIR/input" 3>&- &
  pid=$!
  until [[ -s $SESSIONS/a.json ]]; do sleep 0.05; done
  [ "$(field a .claude_pid)" = "$pid" ]
  [[ "$("$CCMON" list)" == *Idle* ]]
  pkill -P "$pid"
  kill "$pid"
  wait "$pid" || true
  "$CCMON" list
  [ "$(field a .base_status)" = ended ]
}

@test "without /proc, a pane running claude keeps a session with no recorded PID" {
  export TMUX_CCMON_PROCFS=$BATS_TEST_TMPDIR/no-proc
  local claude=$BATS_TEST_TMPDIR/claude
  cp "$(command -v bash)" "$claude"
  tmux -S "$SOCK" -f /dev/null new-session -d "exec $claude -c 'read -t 60'"
  PANE=$(tmux -S "$SOCK" list-panes -a -F '#{pane_id}')
  until [[ $(tmux -S "$SOCK" display -p -t "$PANE" '#{pane_current_command}') == claude ]]; do sleep 0.05; done
  session a "$(in_pane | jq -c --argjson at $((NOW - 100)) '. + {started_at: $at, base_status: "waiting", status: "waiting"}')"
  [[ "$("$CCMON" list)" == *repo-a* ]]
  tmux -S "$SOCK" respawn-pane -k -t "$PANE" 'sleep 60'
  "$CCMON" list
  [ "$(field a .base_status)" = ended ]
}

@test "ended sessions are deleted after a day" {
  session old "{\"base_status\": \"ended\", \"ended_at\": $((NOW - 90000))}"
  session new "{\"base_status\": \"ended\", \"ended_at\": $NOW}"
  "$CCMON" list
  [ ! -e "$SESSIONS/old.json" ]
  [ -e "$SESSIONS/new.json" ]
}

@test "an interrupt marker newer than the last event means waiting, keeping subagent permissions" {
  session a "$(jq -nc --arg t "$(transcript "$NOW")" '{transcript_path: $t}')"
  session b "$(jq -nc --arg t "$(transcript "$NOW")" '{transcript_path: $t, status: "needs_input",
    pending: [{agent: "", tool: "Bash"}, {agent: "x", tool: "Bash"}]}')"
  [[ "$(row a)" == *Waiting* ]]
  [[ "$(row b)" == *"*Needs Input"* ]]
  [[ "$(row b)" != *$'\e'* ]]
  [ "$(field b '[.base_status, .pending[].agent] | join(" ")')" = "waiting x" ]
}

@test "an interrupt marker older than the last event is ignored" {
  session a "$(jq -nc --arg t "$(transcript $((NOW - 3600)))" '{transcript_path: $t}')"
  [[ "$(row a)" == *Working* ]]
}

@test "a still screen without the footer turns Working into Idle, after a grace period" {
  pane 'prompt'
  session a "$(in_pane)"
  session b "$(in_pane | jq -c --argjson n "$NOW" '. + {last_event_at: $n}')"
  [[ "$(row a)" == *Idle* ]]
  [[ "$(row b)" == *Working* ]]
  [ "$(field a .status)" = idle ]
  [ "$(field b .status)" = working ]
}

@test "a changing screen or the footer keeps Working" {
  busy_pane
  session a "$(in_pane)"
  pane 'esc to interrupt'
  session b "$(in_pane)"
  [[ "$(row a)" == *Working* ]]
  [[ "$(row b)" == *Working* ]]
}

@test "a notice changing above the input box does not count as activity" {
  tmux -S "$SOCK" -f /dev/null new-session -d -x 120 -y 20 \
    'while :; do printf "\033[H  notice %s\n──────────────\n> " "$(date +%N)"; sleep 0.1; done'
  PANE=$(tmux -S "$SOCK" list-panes -a -F '#{pane_id}')
  until tmux -S "$SOCK" capture-pane -p -t "$PANE" | grep -q notice; do sleep 0.05; done
  session a "$(in_pane)"
  [[ "$(row a)" == *Idle* ]]
}

@test "a pane id names the session whose claude is still running" {
  pane x
  true &
  wait $!
  session a "$(in_pane | jq -c --argjson p $! '. + {claude_pid: $p, claude_start: 1}')"
  session b "$(in_pane)"
  "$CCMON" name -t "$PANE" 'the live one'
  [ "$(field b .task_name)" = 'the live one' ]
  [ "$(field a .task_name)" = null ]
}

@test "name sets the task by pane or session id" {
  pane x
  session a "$(in_pane)"
  TMUX="$SOCK,1,0" TMUX_PANE=$PANE "$CCMON" name 'by pane'
  [ "$(field a .task_name)" = 'by pane' ]
  "$CCMON" name -t a 'by id'
  [ "$(field a .task_name)" = 'by id' ]
  run "$CCMON" name -t nope x
  [ "$status" -eq 1 ]
}

@test "a session with only a host pane shows it as the target" {
  session a '{"host_pane": "%12"}'
  [[ "$(row a)" == *%12* ]]
}

@test "name inside a claude session finds it without tmux" {
  cp "$(command -v bash)" "$BATS_TEST_TMPDIR/claude"
  "$BATS_TEST_TMPDIR/claude" -c '
    start=$(awk "{sub(/.*\) /, \"\"); print \$20}" /proc/$$/stat)
    jq -c --argjson p $$ --argjson s "$start" ". + {claude_pid: \$p, claude_start: \$s}" "$1" >"$1.t" && mv "$1.t" "$1"
    "$2" name "from inside"
  ' _ "$(session a; echo "$SESSIONS/a.json")" "$CCMON"
  [ "$(field a .task_name)" = 'from inside' ]
}

@test "a session waiting on the user shows what it waits for instead of the prompt" {
  session a '{"status": "needs_input", "summary": "the prompt",
    "pending": [{"agent": "", "tool": "Bash", "what": "remove the logs"}]}'
  [[ "$(row a)" == *"permission for Bash: remove the logs"* ]]
  [[ "$(row a)" != *"the prompt"* ]]
}

waiting='{"status": "needs_input", "summary": "the prompt",
  "pending": [{"agent": "", "tool": "Bash", "what": "run the tests"}]}'

@test "a permission approved on screen shows as working while the tool runs" {
  pane $'running\n  manual mode on · esc to interrupt'
  session a "$(in_pane | jq -c ". + $waiting")"
  [[ "$(row a)" =~ \ Working\ .*the\ prompt ]]
  [ "$(field a .status)" = needs_input ]
}

@test "the words quoted above an open dialog do not count as working" {
  pane $'grep "esc to interrupt"\nDo you want to proceed?\n 1. Yes\n 2. No\n esc to cancel'
  session a "$(in_pane | jq -c ". + $waiting")"
  [[ "$(row a)" == *"*Needs Input"*"permission for Bash: run the tests"* ]]
}

@test "a session with background tasks shows Background and keeps the prompt" {
  session a '{"status": "background", "base_status": "background", "summary": "the prompt",
    "background": ["shell: run the tests"]}'
  [[ "$(row a)" =~ \ Background\ .*the\ prompt$ ]]
}

@test "a waiting session keeps the prompt as its summary" {
  jq -nc '{type: "assistant", message: {content: [{type: "text",
    text: "done.\n\nI changed a lot of things in many files. Should I commit this?\n```\n"}]}},
    {type: "assistant", isSidechain: true, message: {content: [{type: "text", text: "subagent"}]}}' \
    >"$BATS_TEST_TMPDIR/t.jsonl"
  session a "$(jq -nc --arg t "$BATS_TEST_TMPDIR/t.jsonl" \
    '{base_status: "waiting", status: "waiting", summary: "the prompt", transcript_path: $t}')"
  [[ "$(row a)" == *"the prompt" ]]
}
