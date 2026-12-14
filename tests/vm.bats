#!/usr/bin/env bats

# A stand-in limactl runs the "VM" command locally, with its own HOME and state directory.
# The tmux server under test plays the host.
setup() {
  unset TMUX TMUX_PANE TMUX_CCMON_VM CLAUDE_CONFIG_DIR
  export TMUX_CCMON_USAGE_INTERVAL=0
  CCMON=$(readlink -f "$BATS_TEST_DIRNAME/../bin/tmux-ccmon")
  SOCK=$BATS_TEST_TMPDIR/sock
  OUTER=$BATS_TEST_TMPDIR/outer
  VM=$BATS_TEST_TMPDIR/vm
  SESSIONS=$VM/state/sessions
  mkdir -p "$SESSIONS" "$VM/state/locks" "$VM/home/.local/bin" "$BATS_TEST_TMPDIR/bin"
  ln -s "$CCMON" "$VM/home/.local/bin/tmux-ccmon"
  cat >"$BATS_TEST_TMPDIR/bin/limactl" <<SH
#!/bin/sh
[ -e "$VM/down" ] && exit 1
[ -e "$VM/hang" ] && sleep 60
[ "\$4" = testvm ] || exit 1
shift 4
HOME="$VM/home" AGENT_MONITOR_STATE_DIR="$VM/state" exec "\$@"
SH
  chmod +x "$BATS_TEST_TMPDIR/bin/limactl"
}

teardown() {
  tmux -S "$OUTER" kill-server 2>/dev/null || true
  tmux -S "$SOCK" kill-server 2>/dev/null || true
}

t() { tmux -S "$SOCK" -f /dev/null "$@"; }

# session ID HOST_PANE [SUMMARY]
session() {
  jq -nc --arg id "$1" --arg h "$2" --arg m "${3-}" --argjson now "$(date +%s)" \
    '{session_id: $id, base_status: "waiting", status: "waiting", pending: [], started_at: $now,
      last_event_at: $now, repository: "repo-\($id)", host_pane: $h, summary: $m}' >"$SESSIONS/$1.json"
}

start_ui() {
  t new-session -d -s work -x 120 -y 30 'sleep 120'
  TARGET=$(t list-panes -t work -F '#{pane_id}')
  session a "$TARGET"
  t new-session -d -s mon -x 120 -y 30 "PATH='$BATS_TEST_TMPDIR/bin':\$PATH $CCMON ui --vm testvm; sleep 120"
  UI=$(t list-panes -t mon -F '#{pane_id}')
  tmux -S "$OUTER" -f /dev/null new-session -d -x 120 -y 30 "tmux -S $SOCK attach -t mon"
  wait_screen repo-a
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

viewing() { t display -p -c "$(t list-clients -F '#{client_name}')" '#{pane_id}'; }

@test "lists the VM's sessions and enter jumps to the host pane" {
  start_ui
  t send-keys -t "$UI" Enter
  for _ in $(seq 100); do [ "$(viewing)" = "$TARGET" ] && break; sleep 0.1; done
  [ "$(viewing)" = "$TARGET" ]
}

@test "shows the detail sent along with the VM's rows" {
  start_ui
  wait_screen 'Session *a'
  [[ "$(screen | tail -1)" == *'j/k: select'* ]]
}

@test "shows the usage of the VM's plan" {
  jq -nc '{cachedUsageUtilization: {fetchedAtMs: 0, utilization: {five_hour: {utilization: 42, resets_at: null}}}}' \
    >"$VM/home/.claude.json"
  start_ui
  wait_screen 'Usage *5h .* 42% *as of'
}

@test "p sends keys to the host pane" {
  start_ui
  t respawn-pane -k -t "$TARGET" "stty raw -echo; printf DIALOG; exec cat >'$BATS_TEST_TMPDIR/keys'"
  t send-keys -t "$UI" p
  wait_screen DIALOG
  t send-keys -t "$UI" 1
  for _ in $(seq 100); do [ -s "$BATS_TEST_TMPDIR/keys" ] && break; sleep 0.1; done
  [ "$(<"$BATS_TEST_TMPDIR/keys")" = 1 ]
}

@test "a session without a host pane says why enter does nothing" {
  start_ui
  session a ''
  wait_screen 'repo-a.*Waiting.* -'
  t send-keys -t "$UI" Enter
  wait_screen 'no host pane recorded'
}

@test "says when the VM cannot be reached, and recovers" {
  start_ui
  touch "$VM/down"
  wait_screen 'cannot reach VM testvm'
  screen | grep -q repo-a
  rm "$VM/down"
  wait_screen 'j/k: select'
}

@test "gives up on a VM that does not answer, and recovers" {
  start_ui
  touch "$VM/hang"
  wait_screen 'cannot reach VM testvm'
  rm "$VM/hang"
  wait_screen 'j/k: select'
}

@test "control characters from the VM are stripped from its rows" {
  session a %1 x
  # Bypasses the VM's own cleanup, as a VM that is not to be trusted would.
  printf '#!/bin/sh\nprintf "a\\t%%%%1\\tevil\\033]0;title\\007done\\n"\n' >"$VM/home/evil"
  chmod +x "$VM/home/evil"
  ln -sfn "$VM/home/evil" "$VM/home/.local/bin/tmux-ccmon"
  output=$(PATH="$BATS_TEST_TMPDIR/bin:$PATH" TMUX_CCMON_VM=testvm "$CCMON" refresh "$BATS_TEST_TMPDIR/rows")
  [[ "$output" == reload-sync:* ]]
  grep -q 'evil]0;titledone' "$BATS_TEST_TMPDIR/rows"
  ! grep -q $'[\033\007]' "$BATS_TEST_TMPDIR/rows"
}

@test "a permission approved on the host's screen shows as working" {
  t new-session -d -s work -x 120 -y 30 "printf '  auto mode on - esc to interrupt\n'; sleep 120"
  TARGET=$(t list-panes -t work -F '#{pane_id}')
  session a "$TARGET"
  jq -c '.status = "needs_input" | .summary = "the prompt" | .pending = [{agent: "", tool: "Bash"}]' \
    "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  t new-session -d -s mon -x 120 -y 30 "PATH='$BATS_TEST_TMPDIR/bin':\$PATH $CCMON ui --vm testvm; sleep 120"
  UI=$(t list-panes -t mon -F '#{pane_id}')
  wait_screen 'repo-a.*Working.*the prompt'
  [ "$(jq -r .status "$SESSIONS/a.json")" = needs_input ]
}
