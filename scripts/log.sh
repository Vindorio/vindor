# Sourced by the other scripts. Prints a line in the app's log shape, on
# stderr: time, level, component, message.
#
#   log info refresh "download finished" bytes=73400321
#   log warn fetch-subawards "2024-03: attempt 2 failed"
log() {
  local level="$1" component="$2"
  shift 2
  printf '%s %-5s %s  %s\n' "$(date -u +%Y-%m-%dT%H:%M:%S.%3NZ)" "${level^^}" "$component" "$*" >&2
}
