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

# Install: the frozen lockfile, offline.
bun install --frozen-lockfile --offline >/dev/null 2>&1 \
  || fail "bun install --frozen-lockfile --offline failed; run .agents/setup once online"

# Supply: Bun pinned, exact versions, a 3-day cooldown, and no install scripts.
grep -qx 'exact = true' bunfig.toml || fail "bunfig.toml must set exact = true under [install]"
grep -qx 'minimumReleaseAge = 259200' bunfig.toml || fail "bunfig.toml must keep the 3-day cooldown, minimumReleaseAge = 259200"
jq -e '.packageManager | test("^bun@[0-9]+\\.[0-9]+\\.[0-9]+$")' package.json >/dev/null \
  || fail "package.json must pin packageManager to bun@<exact version>"
jq -e '.trustedDependencies == []' package.json >/dev/null \
  || fail "package.json trustedDependencies must be [] until a named package needs its install script"

# Agent files: CLAUDE.md holds only @AGENTS.md, and each harness runs .agents/setup.
[ -f CLAUDE.md ] && [ ! -L CLAUDE.md ] && [ "$(cat CLAUDE.md)" = "@AGENTS.md" ] \
  || fail "CLAUDE.md must be a regular file holding only the line @AGENTS.md"
grep -q 'bash .agents/setup' .cursor/environment.json || fail ".cursor/environment.json must run bash .agents/setup"
grep -q '.agents/setup' .claude/settings.json || fail ".claude/settings.json must run .agents/setup on a remote session start"

# Dependencies: none. A third-party package needs a dependency audit rung in scripts/score first.
if grep -q '\.package(' apps/app/Package.swift; then
  fail "apps/app/Package.swift adds a third-party package; add an audit rung to scripts/score before it lands"
fi

# Swift: the rules of the Swift guideline that a script can hold.
scripts/swift-style || fail "scripts/swift-style: a Swift file breaks the guideline"

# Advisories: no lockfile this push changes locks a package with a known advisory in OSV. A lockfile counts when it, or
# the osv-scanner.toml beside it, differs from where the branch left origin/main. ADVISORIES=all, or no origin/main,
# scans every one. The owner's daily run finds a warning published later against an unchanged lockfile.
landed=
[ "${ADVISORIES:-}" = all ] || landed=$(git merge-base HEAD refs/remotes/origin/main 2>/dev/null) || landed=
locks=$(for lock in $(git ls-files -- '*bun.lock' '*package-lock.json' '*Package.resolved' '*Cargo.lock'); do
  [ -n "$landed" ] && git --literal-pathspecs diff --quiet "$landed" -- "$lock" "$(dirname "$lock")/osv-scanner.toml" || echo "$lock"
done)
if [ -z "$locks" ]; then
  :
elif ! command -v osv-scanner >/dev/null; then
  fail "install osv-scanner (https://github.com/google/osv-scanner); run bash .agents/setup"
else
  osv_exit=0
  osv=$(osv-scanner scan source $(printf -- '--lockfile=%s ' $locks) 2>&1) || osv_exit=$?
  case $osv_exit in
    0) ;;
    1) printf '%s\n' "$osv" >&2; fail "a locked package has a known advisory in OSV; bump it, or accept it in an osv-scanner.toml next to its lockfile" ;;
    *) printf '%s\n' "$osv" | grep -i error >&2 || true; fail "osv-scanner could not check $(echo $locks); it needs api.osv.dev" ;;
  esac
fi

if [ "${VERIFY_SKIP_APP:-}" = 1 ]; then
  echo "verify: app not built (needs Mac)"
else
  swift test --package-path apps/app -Xswiftc -warnings-as-errors || fail "swift test --package-path apps/app failed"
  swift build --package-path apps/app -c release --arch arm64 -Xswiftc -warnings-as-errors || fail "the arm64 release build failed"
  scripts/fv || fail "scripts/fv: the break timer model check failed"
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
