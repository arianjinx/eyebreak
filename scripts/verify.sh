#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
trap 'echo "verify: RED. The failing check is printed above. Fix the code, never the check." >&2' ERR

# The orb half runs on any machine. The app half needs a Mac: VERIFY_SKIP_APP=1 skips it on Linux.
failures=0
fail() { printf 'verify: %s\n' "$1" >&2; failures=$((failures + 1)); }

# Every shell script parses.
while IFS= read -r f; do
  case $(head -1 "$f") in '#!'*sh*) bash -n "$f" || fail "$f does not parse" ;; esac
done < <(git ls-files .agents .githooks scripts)

# Agent files: CLAUDE.md holds only @AGENTS.md, and each harness runs .agents/setup.
[ -f CLAUDE.md ] && [ ! -L CLAUDE.md ] && [ "$(cat CLAUDE.md)" = "@AGENTS.md" ] \
  || fail "CLAUDE.md must be a regular file holding only the line @AGENTS.md"
grep -q 'bash .agents/setup' .cursor/environment.json || fail ".cursor/environment.json must run bash .agents/setup"
grep -q '.agents/setup' .claude/settings.json || fail ".claude/settings.json must run .agents/setup on a remote session start"

# Dependencies: none. A third-party package needs a dependency audit rung in scripts/score first.
if grep -q '\.package(' Package.swift; then
  fail "Package.swift adds a third-party package; add an audit rung to scripts/score before it lands"
fi

if [ "${VERIFY_SKIP_APP:-}" = 1 ]; then
  echo "verify: app not built (needs Mac)"
else
  swift test || fail "swift test failed"
  swift build -c release --arch arm64 || fail "the arm64 release build failed"
fi

if [ "$failures" -gt 0 ]; then
  echo "verify: $failures check(s) failed" >&2
  false
fi

# Privacy: no tracked file names this computer or its home folder.
privacy=(-e "$HOME/")
if [ "$(uname)" = Darwin ]; then privacy+=(-e "$(scutil --get LocalHostName)"); fi
if git grep -nIF "${privacy[@]}" -- . >&2; then
  echo "verify: a tracked file names this computer or its home folder" >&2
  exit 1
fi

# Agents: no commit missing from the upstream names an agent as author, committer or Co-authored-by trailer.
# The list matches the goal guide's scripts/commit-as-owner.sh. An Amp-Thread-ID trailer is fine; it names no one.
agent='(^|[^a-z])(amp|claude|codex|copilot|cursor|devin|agent|bot)([^a-z]|$)|ampcode\.com|anthropic\.com|openai\.com|\[bot\]'
if upstream=$(git rev-parse -q --verify '@{u}' 2>/dev/null); then unpushed=("$upstream..HEAD"); else unpushed=(HEAD --not --remotes); fi
who=$(git log --format='%h %an <%ae> | %cn <%ce> | %(trailers:key=Co-authored-by,valueonly,separator=%x20)' "${unpushed[@]}")
if printf '%s\n' "$who" | grep -iE "$agent" >&2; then
  echo "verify: an unpushed commit names an agent; recommit it as the owner with the goal guide's scripts/commit-as-owner.sh" >&2
  exit 1
fi

# Secrets: none in any commit or in the changes not yet committed.
# A secret found in history stays a leak after the line is gone: rotate it,
# then add its fingerprint to .gitleaksignore.
if ! command -v gitleaks >/dev/null; then
  echo "verify: install gitleaks (https://github.com/gitleaks/gitleaks) to scan for secrets" >&2
  exit 1
fi
gitleaks git --no-banner --redact .
git diff HEAD | gitleaks stdin --no-banner --redact

echo "verify: green"
