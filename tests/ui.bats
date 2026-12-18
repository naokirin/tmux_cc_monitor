#!/usr/bin/env bats

setup() {
  export AGENT_MONITOR_STATE_DIR=$BATS_TEST_TMPDIR/state
  unset TMUX TMUX_PANE
  CCMON=$BATS_TEST_DIRNAME/../bin/tmux-ccmon
  SOCK=$BATS_TEST_TMPDIR/sock
  OUTER=$BATS_TEST_TMPDIR/outer
  SESSIONS=$AGENT_MONITOR_STATE_DIR/sessions
  export TMUX_CCMON_USAGE_INTERVAL=0
  export CLAUDE_CONFIG_DIR=$BATS_TEST_TMPDIR/claude
  mkdir -p "$CLAUDE_CONFIG_DIR"
  mkdir -p "$SESSIONS" "$AGENT_MONITOR_STATE_DIR/locks"

  # Sessions here record no PID, so their pane must run a claude to stay listed.
  cp "$(command -v bash)" "$BATS_TEST_TMPDIR/claude"
  t new-session -d -s work -x 120 -y 30 "exec $BATS_TEST_TMPDIR/claude -c 'read -t 120'"
  TARGET=$(t list-panes -t work -F '#{pane_id}')
  until [[ $(t display -p -t "$TARGET" '#{pane_current_command}') == claude ]]; do sleep 0.05; done
  session a 100
  t new-session -d -s mon -x 120 -y 30 -e AGENT_MONITOR_STATE_DIR="$AGENT_MONITOR_STATE_DIR" \
    -e CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR" "$CCMON ui; sleep 120"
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
  screen | grep -q 'REPOSITORY *BRANCH *TASK *STATUS *STARTED *UPDATED *TARGET *SUMMARY'
  [[ "$(selected)" =~ ^\>\ repo-a\ +-\ +Unknown\ +Waiting ]]
}

@test "a line separates the title from the list" {
  [[ "$(screen | sed -n 2p)" == *───* ]]
  [[ "$(screen | sed -n 3p)" == *REPOSITORY* ]]
}

@test "the title line counts the sessions in each status, and follows changes" {
  wait_screen 'tmux_cc_monitor.* Waiting 1$'
  session b 200
  jq -c '.status = "needs_input" | .pending = [{agent: "", tool: "Bash"}]' \
    "$SESSIONS/b.json" >"$SESSIONS/b.t" && mv "$SESSIONS/b.t" "$SESSIONS/b.json"
  wait_screen 'tmux_cc_monitor.* \*Needs Input 1   Waiting 1$'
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
  [[ "$(screen)" != *repo-b* ]]
  key k; wait_screen '^> repo-a'
  key j; wait_screen '^> repo-c'
}

@test "enter on an empty list keeps the monitor running" {
  rm "$SESSIONS/a.json"
  for _ in $(seq 100); do screen | grep -q repo-a || break; sleep 0.1; done
  key Enter
  wait_screen 'usage: tmux-ccmon jump\|no session'
  screen | grep -q REPOSITORY
}

@test "with --popup the ui closes after a jump, but not after a failed one" {
  t new-window -d -t mon -n popup -e AGENT_MONITOR_STATE_DIR="$AGENT_MONITOR_STATE_DIR" \
    -e CLAUDE_CONFIG_DIR="$CLAUDE_CONFIG_DIR" "$CCMON ui --popup; echo CLOSED; sleep 120"
  t select-window -t mon:popup
  UI=$(t list-panes -t mon:popup -F '#{pane_id}')
  wait_screen 'repo-a'
  jq -c '.tmux_pane = ""' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key Enter
  wait_screen 'was not started in tmux'
  [[ "$(screen)" != *CLOSED* ]]
  jq -c --arg p "$TARGET" '.tmux_pane = $p' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key Enter
  wait_screen CLOSED
}

# dialog_pane COMMAND: replaces the session's pane with one that records its input.
dialog_pane() {
  t respawn-pane -k -t "$TARGET" "stty raw -echo; printf DIALOG; $1 exec cat >'$BATS_TEST_TMPDIR/keys'"
  until t capture-pane -p -t "$TARGET" | grep -q DIALOG; do sleep 0.05; done
}

sent() { od -An -c "$BATS_TEST_TMPDIR/keys" | tr -d ' \n'; }

wait_sent() {
  for _ in $(seq 100); do
    [[ $(sent) == "$1" ]] && return
    sleep 0.1
  done
  echo "sent: $(sent)" >&2
  return 1
}

@test "p shows the session's pane and sends it keys until q" {
  dialog_pane ''
  key 1
  key p
  wait_screen DIALOG
  wait_screen 'q: back'
  key 2; wait_sent 2
  # Past the moment in which a second choice is dropped.
  sleep 1
  key Enter; wait_sent '2\r'
  sleep 1
  key Down; wait_sent '2\r033[B'
  key Escape; wait_sent '2\r033[B033'
  key x
  wait_screen 'i: type a line'
  key q
  wait_screen 'j/k: select'
  [ "$(sent)" = '2\r033[B033' ]
}

@test "i types a line into the pane without sending Enter" {
  dialog_pane ''
  key p
  wait_screen 'q: back'
  key i
  wait_screen 'line to type'
  t send-keys -t "$UI" -l '3 はい -x'
  key Enter
  wait_screen 'Enter sends it'
  [ "$(<"$BATS_TEST_TMPDIR/keys")" = '3 はい -x' ]
  key Enter
  for _ in $(seq 100); do [[ $(sent) == *'\r' ]] && break; sleep 0.1; done
  [[ $(sent) == *x'\r' ]]
}

@test "an empty line types nothing" {
  dialog_pane ''
  key p
  wait_screen 'q: back'
  key i
  wait_screen 'line to type'
  key Enter
  key 2; wait_sent 2
}

@test "choices that arrive together are not sent" {
  dialog_pane ''
  key p
  wait_screen 'q: back'
  t send-keys -t "$UI" -l 123
  wait_screen 'too many keys at once'
  [ -z "$(sent)" ]
}

@test "a choice is not sent to a screen that changed, but Esc is" {
  dialog_pane 'while :; do date +%N; sleep 0.05; done &'
  key p
  wait_screen 'q: back'
  key 1
  wait_screen 'the screen changed'
  [ -z "$(sent)" ]
  key Escape; wait_sent 033
}

# A permission dialog stays up under the blinking mark of the tool that asks.
@test "a choice is sent while only a tool's mark blinks" {
  dialog_pane "while :; do printf '\\033[3;1H● Fetch'; sleep 0.1; printf '\\033[3;1H  Fetch'; sleep 0.1; done &"
  key p
  wait_screen 'q: back'
  # Several tries, as one can fall on the same phase of the blink by chance.
  for n in 1 2 3; do
    key "$n"
    sleep 1
  done
  wait_sent 123
}

@test "nothing is sent once the session's claude is gone" {
  dialog_pane ''
  key p
  wait_screen 'q: back'
  jq -c '.claude_pid = 999999999 | .claude_start = 1' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key 1
  wait_screen 'the session is gone'
  [ -z "$(sent)" ]
}

@test "a failed jump shows why" {
  jq -c '.tmux_pane = ""' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key Enter
  wait_screen 'was not started in tmux'
  screen | grep -q 'j/k: select'
}

@test "the lower pane follows the selection and the help stays on the last line" {
  local transcript=$BATS_TEST_TMPDIR/t.jsonl
  jq -nc '{type: "last-prompt", lastPrompt: "fix the\nlayout"},
    {type: "assistant", message: {model: "claude-x",
      usage: {input_tokens: 1000, cache_read_input_tokens: 2000, cache_creation_input_tokens: 0},
      content: [{type: "text", text: "on it"}, {type: "tool_use", name: "Bash", input: {command: "make (all)"}}]}}' \
    >"$transcript"
  session b 200
  git init -q -b topic "$BATS_TEST_TMPDIR/b"
  jq -c --arg t "$transcript" --arg d "$BATS_TEST_TMPDIR/b" '.transcript_path = $t | .cwd = $d | .status = "needs_input"
    | .pending = [{agent: "x", tool: "Bash"}]' "$SESSIONS/b.json" >"$SESSIONS/b.t" && mv "$SESSIONS/b.t" "$SESSIONS/b.json"
  key r
  wait_screen repo-b
  wait_screen 'Session *a'
  # Tall enough for every group of the detail.
  tmux -S "$OUTER" resize-window -x 120 -y 40
  key j
  wait_screen 'Session *b'
  wait_screen '^  Time '
  for line in 'Status *\*Needs Input - permission for Bash (subagent)' 'Tool *Bash make (all)' \
    'Prompt *❯ fix the layout' 'Reply *on it' 'Model *claude-x, context 3k tokens' 'Branch *topic' 'Dir */.*/b'; do
    screen | grep -q "$line"
  done
  [ "$(screen | grep -oE '┄+|^  (Title|Status|Prompt|Tool|Reply|Model|Session|Branch|Dir|Time) ' |
    sed 's/┄.*/|/' | tr -d ' ' | tr '\n' ' ')" = 'Status Branch Dir | Prompt | Tool Reply | Model Session | Time ' ]
  [[ "$(screen | tail -1)" == *'j/k: select'* ]]
}

@test "the lower pane names the background tasks, and the title counts the session" {
  jq -c '.status = "background" | .base_status = "background" | .background = ["shell: run the tests"]' \
    "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  key r
  wait_screen 'Status *Background - shell: run the tests'
  wait_screen 'tmux_cc_monitor.* Background 1$'
}

@test "the lower pane follows changes to the selected session" {
  wait_screen 'Status *Waiting'
  jq -c '.cwd = "/moved"' "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  wait_screen 'Dir */moved'
}

@test "a long reply keeps its end in the lower pane" {
  jq -nc --arg text "HEAD-MARK $(printf 'word %.0s' {1..300}) END?" \
    '{type: "assistant", message: {content: [{type: "text", text: $text}]}}' >"$BATS_TEST_TMPDIR/t.jsonl"
  jq -c --arg t "$BATS_TEST_TMPDIR/t.jsonl" '.transcript_path = $t' \
    "$SESSIONS/a.json" >"$SESSIONS/a.t" && mv "$SESSIONS/a.t" "$SESSIONS/a.json"
  tmux -S "$OUTER" resize-window -x 120 -y 40
  wait_screen 'Reply *\.\.\.'
  wait_screen 'END?'
  [[ "$(screen)" != *HEAD-MARK* ]]
}

# usage FIVE_HOUR_RESET: writes Claude Code's usage cache.
usage() {
  jq -nc --arg reset "$1" --argjson at "$(date +%s)" '{cachedUsageUtilization: {fetchedAtMs: ($at * 1000),
    utilization: {five_hour: {utilization: 23.4, resets_at: $reset},
      seven_day: {utilization: 80, resets_at: "2999-01-02T03:04:05.123456+00:00"}}}}' \
    >"$CLAUDE_CONFIG_DIR/.claude.json"
}

@test "shows the title and version at the top" {
  local version
  version=$(jq -r .version "$BATS_TEST_DIRNAME/../.claude-plugin/plugin.json")
  screen | head -1 | grep -qF "tmux_cc_monitor v$version"
}

@test "shows the plan's usage above the help, and follows changes" {
  wait_screen 'Session *a'
  [[ "$(screen)" != *Usage* ]]
  usage 2999-01-01T00:00:00.5+00:00
  wait_screen 'Usage *5h ██░░░░░░░░ 23% (reset .*)  Week ████████░░ 80% (reset .*)  as of'
  [[ "$(screen | tail -2 | head -1)" == *Usage* ]]
  [[ "$(screen | tail -1)" == *'j/k: select'* ]]
  # Too narrow for the bars.
  tmux -S "$OUTER" resize-window -x 90 -y 30
  wait_screen '5h 23% (reset .*)  Week 80%'
}

@test "a usage window that has reset since it was cached shows no percentage" {
  usage 2000-01-01T00:00:00+00:00
  wait_screen '5h --  Week .* 80%'
}

@test "q quits" {
  key q
  for _ in $(seq 100); do
    screen | grep -q repo-a || return 0
    sleep 0.1
  done
  false
}
