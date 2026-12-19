#!/usr/bin/env bash
# Refuses a push to BChevallier/mull from a working copy that has .publicignore (the
# repository with everything in it), whatever the remote is called and however its URL is
# written (https, ssh, host aliases, ports). Only scripts/publish.sh reaches BChevallier/mull,
# from its own clone. Called by pre-push: push-guard.sh <repo root> <url>.
# Elsewhere (a clone of BChevallier/mull itself) it does nothing.
[ -f "$1/.publicignore" ] || exit 0
path=$(printf '%s' "$2" | tr '[:upper:]' '[:lower:]' | sed -E 's#/+$##; s#\.git$##; s#/+$##')
case "$path" in
  *[:/]bchevallier/mull)
    echo "pre-push: refused. $2 is BChevallier/mull, the public repository."
    echo "Only scripts/publish.sh publishes there. Point origin elsewhere: scripts/repoint-origin.sh"
    exit 1 ;;
esac
exit 0
