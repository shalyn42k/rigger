#!/usr/bin/env bash
# The commit-msg hook: no co-author and no tool's signature, and an ordinary
# sentence that has the same words goes through.
set -uo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
failed=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; failed=1; }

# try <takes|refuses> <what> <message>
try() {
    local got=takes
    printf '%b\n' "$3" > "$TMP/msg"
    bash "$REPO/.githooks/commit-msg" "$TMP/msg" > /dev/null 2>&1 || got=refuses
    [[ $got == "$1" ]] && ok "$1 $2" || bad "$got $2"
}
try takes   "a plain message"                     "fix: a thing\n\nWhy it was so."
try refuses "a co-author line"                    "fix: a thing\n\nCo-Authored-By: Some One <a@b.c>"
try refuses "one in small letters, indented"      "fix: a thing\n\n  co-authored-by: Some One <a@b.c>"
try refuses "a tool's signature"                  "fix: a thing\n\n\U1F916 Generated with [Claude Code](https://x.y)"
try refuses "one with no picture before it"       "fix: a thing\n\nGenerated with Claude Code"
try takes   "a sentence with 'generated with'"    "docs: the pictures are generated with grim"
try takes   "a line that begins with it"          "docs: pictures\n\nGenerated with grim, one for each rig."
try takes   "a word about co-author lines"        "chore: refuse co-authored-by lines"
try takes   "git's own comments"                  "fix: a thing\n# Co-Authored-By: Some One <a@b.c>"

exit $failed
