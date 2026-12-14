#!/usr/bin/env bats

# An outer tmux server hosts a client attached to the server under test,
# so switch-client has a real client to move.
setup() {
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  unset TMUX TMUX_PANE
  CCMON=$BATS_TEST_DIRNAME/../bin/tmux-ccmon
  SOCK=$BATS_TEST_TMPDIR/sock
  OUTER=$BATS_TEST_TMPDIR/outer
  mkdir -p "$AGENT_MONITOR_STATE_DIR/sessions" "$AGENT_MONITOR_STATE_DIR/locks"

  t new-session -d -s mon -x 100 -y 30 'sleep 60'
  MONITOR=$(t list-panes -t mon -F '#{pane_id}')
  tmux -S "$OUTER" -f /dev/null new-session -d -x 100 -y 30 "tmux -S $SOCK attach -t mon"
  for _ in $(seq 100); do
    [[ -n $(t list-clients) ]] && return
    sleep 0.05
  done
  echo 'no client attached to the server under test' >&2
  return 1
}

teardown() {
  tmux -S "$OUTER" kill-server 2>/dev/null || true
  tmux -S "$SOCK" kill-server 2>/dev/null || true
}

t() { tmux -S "$SOCK" -f /dev/null "$@"; }

session() {
  jq -nc --arg id "$1" --arg s "${3-$SOCK}" --arg p "$2" \
    '{session_id: $id, base_status: "idle", status: "idle", pending: [], tmux_socket: $s, tmux_pane: $p}' \
    >"$AGENT_MONITOR_STATE_DIR/sessions/$1.json"
}

jump() { TMUX="$SOCK,1,0" TMUX_PANE=$MONITOR "$CCMON" jump "$@"; }

# What the attached client is looking at.
viewing() { t display -p -c "$(t list-clients -F '#{client_name}')" '#{session_name} #{window_id} #{pane_id}'; }

where() { t display -p -t "$1" '#{session_name} #{window_id} #{pane_id}'; }

@test "selects another pane in the monitor's own window" {
  local pane
  pane=$(t split-window -d -t "$MONITOR" -P -F '#{pane_id}' 'sleep 60')
  session a "$pane"
  jump a
  [ "$(viewing)" = "$(where "$pane")" ]
}

@test "jumps to a pane in another window of the same session" {
  local pane
  pane=$(t new-window -d -t mon: -P -F '#{pane_id}' 'sleep 60')
  session a "$pane"
  jump a
  [ "$(viewing)" = "$(where "$pane")" ]
}

@test "jumps to an inactive pane of a window in another session" {
  local pane
  t new-session -d -s work 'sleep 60'
  pane=$(t split-window -d -t work -P -F '#{pane_id}' 'sleep 60')
  session a "$pane"
  jump "$pane"
  [ "$(viewing)" = "$(where "$pane")" ]
}

@test "a zoomed window stays zoomed" {
  local pane
  t new-session -d -s work 'sleep 60'
  pane=$(t split-window -d -t work -P -F '#{pane_id}' 'sleep 60')
  t resize-pane -Z -t work
  session a "$pane"
  jump a
  [ "$(viewing)" = "$(where "$pane")" ]
  [ "$(t display -p -t "$pane" '#{window_zoomed_flag}')" = 1 ]
}

@test "reports unknown, vanished, foreign-server and non-tmux sessions without moving" {
  local before
  before=$(viewing)
  session gone %99
  session foreign "$MONITOR" /elsewhere
  session none ''
  for ref in nope gone foreign none; do
    run jump "$ref"
    [ "$status" -eq 1 ]
    [[ "$output" == tmux-ccmon:* ]]
  done
  [ "$(viewing)" = "$before" ]
}

@test "refuses to run outside tmux" {
  session a "$MONITOR"
  run "$CCMON" jump a
  [ "$status" -eq 1 ]
}
