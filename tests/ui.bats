#!/usr/bin/env bats

setup() {
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  unset TMUX TMUX_PANE
  CCMON=$BATS_TEST_DIRNAME/../bin/ccmon
  SOCK=$BATS_TEST_TMPDIR/sock
  OUTER=$BATS_TEST_TMPDIR/outer
  SESSIONS=$AGENT_MONITOR_STATE_DIR/sessions
  mkdir -p "$SESSIONS" "$AGENT_MONITOR_STATE_DIR/locks"

  t new-session -d -s work -x 120 -y 30 'sleep 120'
  TARGET=$(t list-panes -t work -F '#{pane_id}')
  session a 100
  t new-session -d -s mon -x 120 -y 30 -e AGENT_MONITOR_STATE_DIR="$AGENT_MONITOR_STATE_DIR" "$CCMON ui; sleep 120"
  UI=$(t list-panes -t mon -F '#{pane_id}')
  tmux -S "$OUTER" -f /dev/null new-session -d -x 120 -y 30 "tmux -S $SOCK attach -t mon"
  wait_screen 'repo-a'
}

teardown() {
  tmux -S "$OUTER" kill-server 2>/dev/null || true
  tmux -S "$SOCK" kill-server 2>/dev/null || true
}

t() { tmux -S "$SOCK" -f /dev/null "$@"; }

# session ID STARTED_AT
session() {
  jq -nc --arg id "$1" --argjson at "$2" --arg s "$SOCK" --arg p "$TARGET" \
    '{session_id: $id, base_status: "waiting", status: "waiting", pending: [], started_at: $at,
      last_event_at: $at, repository: "repo-\($id)", tmux_socket: $s, tmux_pane: $p}' >"$SESSIONS/$1.json"
}

screen() { t capture-pane -p -t "$UI"; }

wait_screen() {
  for _ in $(seq 100); do
    screen | grep -q -- "$1" && return
    sleep 0.1
  done
  screen >&2
  return 1
}

selected() { screen | grep '^>'; }

key() { t send-keys -t "$UI" "$1"; }

@test "shows the header and hides session ids" {
  screen | grep -q 'REPOSITORY *TASK *STATUS *STARTED *TARGET *SUMMARY'
  [[ "$(selected)" =~ ^\>\ repo-a\ +Unknown\ +Waiting ]]
}

@test "a session waiting on the user is starred and colored" {
  jq -c '.status = "needs_input" | .base_status = "waiting" | .pending = [{agent: "", tool: "Bash"}]' \
    "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key r
  wait_screen '\*Needs Input'
  t capture-pane -e -p -t "$UI" | grep 'Needs Input' | grep -q '33[;m]'
}

@test "j, k and the arrows move the selection" {
  session b 200
  key r
  wait_screen repo-b
  key j; wait_screen '^> repo-b'
  key k; wait_screen '^> repo-a'
  key Down; wait_screen '^> repo-b'
  key Up; wait_screen '^> repo-a'
}

@test "refreshes by itself and keeps the same session selected" {
  session c 300
  wait_screen repo-c
  key j; wait_screen '^> repo-c'
  session b 200
  wait_screen repo-b
  [[ "$(selected)" == *repo-c* ]]
}

@test "enter jumps to the session's pane and leaves the monitor running" {
  key Enter
  for _ in $(seq 100); do
    [ "$(t display -p -c "$(t list-clients -F '#{client_name}')" '#{pane_id}')" = "$TARGET" ] && break
    sleep 0.1
  done
  [ "$(t display -p -c "$(t list-clients -F '#{client_name}')" '#{pane_id}')" = "$TARGET" ]
  screen | grep -q repo-a
  screen | grep -q 'j/k: select'
}

@test "the cursor still moves after the selected session disappears" {
  session b 200
  session c 300
  key r
  wait_screen repo-c
  key j; wait_screen '^> repo-b'
  rm "$SESSIONS/b.json"
  for _ in $(seq 100); do screen | grep -q repo-b || break; sleep 0.1; done
  ! screen | grep -q repo-b
  key k; wait_screen '^> repo-a'
  key j; wait_screen '^> repo-c'
}

@test "enter on an empty list keeps the monitor running" {
  rm "$SESSIONS/a.json"
  for _ in $(seq 100); do screen | grep -q repo-a || break; sleep 0.1; done
  key Enter
  wait_screen 'usage: ccmon jump\|no session'
  screen | grep -q REPOSITORY
}

@test "a failed jump shows why" {
  jq -c '.tmux_pane = ""' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key Enter
  wait_screen 'was not started in tmux'
  screen | grep -q 'j/k: select'
}

@test "q quits" {
  key q
  for _ in $(seq 100); do
    screen | grep -q repo-a || return 0
    sleep 0.1
  done
  false
}
