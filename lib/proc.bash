# shellcheck shell=bash
# shellcheck disable=SC2034
# Process lookups through /proc, or through ps where there is none (macOS).

PROCFS=${TMUX_CCMON_PROCFS:-/proc}

# proc_info PID: sets $proc_ppid, $proc_comm and $proc_start, or fails if there is no such
# process. $proc_start is opaque: only good for telling a reused PID apart.
proc_info() {
  local stat fields out
  if [[ -d $PROCFS/self ]]; then
    { stat=$(<"$PROCFS/$1/stat"); } 2>/dev/null || return
    { proc_comm=$(<"$PROCFS/$1/comm"); } 2>/dev/null || return
    read -ra fields <<<"${stat##*) }"
    proc_ppid=${fields[1]} proc_start=${fields[19]}
  else
    out=$(ps -o ppid=,ucomm= -p "$1" 2>/dev/null) || return
    read -r proc_ppid proc_comm <<<"$out"
    # lstart follows the locale and the time zone, which may differ between a hook and the ui.
    out=$(LC_ALL=C TZ=UTC0 ps -o lstart= -p "$1" 2>/dev/null) || return
    read -r proc_start <<<"$out"
  fi
}

claude_pids() {
  local comm pid name
  if [[ -d $PROCFS/self ]]; then
    for comm in "$PROCFS"/[0-9]*/comm; do
      { [[ $(<"$comm") == claude ]]; } 2>/dev/null || continue
      pid=${comm%/comm}
      echo "${pid##*/}"
    done
  else
    while read -r pid name; do
      [[ $name != claude ]] || echo "$pid"
    done < <(ps -A -o pid=,ucomm=)
  fi
}
