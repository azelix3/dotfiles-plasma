# Ask for the Claude password before starting claude in an interactive
# terminal. Shells that Claude Code itself runs (CLAUDECODE=1) are not gated.
claude() {
  if [[ $- == *i* && -t 0 && -z ${CLAUDECODE-} ]]; then
    claude-lock verify || { echo "claude: locked." >&2; return 1; }
  fi
  command claude "$@"
}
