#!/usr/bin/env bash
# Build the current files for insiders and publish them on the server.
#
#   scripts/insider/insider.sh "What changed" [version]
#
# One line per change. The version is the coming release, such as 27.1; later builds
# keep it until the app itself reaches it.
#
# Sends a snapshot of this folder (uncommitted changes included, nothing is
# committed here) to a private repository, where GitHub Actions builds it. The
# server then downloads the result from GitHub through a link that expires in
# minutes, so it holds no GitHub password.
#
# Settings are in ~/.config/yourlyrics/insider.env, outside the repository:
#   INSIDER_REPO=owner/private-repo
#   INSIDER_SSH="ssh -i key user@server"
#   INSIDER_DIR=/folder/on/the/server
#   INSIDER_URL=https://address/insider/<code>
set -euo pipefail

CONFIG="${INSIDER_CONFIG:-$HOME/.config/yourlyrics/insider.env}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
[ -f "$CONFIG" ] || { echo "Missing $CONFIG (see the top of this script)." >&2; exit 1; }
# shellcheck disable=SC1090
source "$CONFIG"
NOTES="${1:-}"
NEXT="${2:-}"
[ -n "$NOTES" ] || { echo "Say what changed: $0 \"What changed\"" >&2; exit 1; }
cd "$ROOT"

if [ "$(gh repo view "$INSIDER_REPO" --json visibility -q .visibility)" != PRIVATE ]; then
  echo "$INSIDER_REPO is not private; stopping." >&2
  exit 1
fi

# Insiders are ahead of the release they came from and behind the one that follows:
# the version asked for, else the last build's if still ahead, else the next patch.
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
CODE="$(curl -sS -m 20 -o "$TMP/latest.json" -w '%{http_code}' "$INSIDER_URL/latest.json")"
case "$CODE" in 200) ;; 404) echo '{}' > "$TMP/latest.json" ;; *) echo "The server answered $CODE." >&2; exit 1 ;; esac
VERSION="$(python3 -I - "$TMP/latest.json" "$NEXT" <<'PY'
import json, re, sys
def key(text):
    return [*map(int, text.split('.')), 0][:3]
app = re.search(r'project\(yourLyrics VERSION (\d+\.\d+(?:\.\d+)?)', open('CMakeLists.txt').read()).group(1)
last = re.fullmatch(r'v(\d+\.\d+(?:\.\d+)?)-insider\.(\d+)', json.load(open(sys.argv[1])).get('tag_name', ''))
asked = sys.argv[2]
if asked and not re.fullmatch(r'\d+\.\d+(\.\d+)?', asked):
    sys.exit(f"Not a version: {asked}")
a, b, c = key(app)
base = asked or (last.group(1) if last and key(last.group(1)) > key(app) else f"{a}.{b}.{c + 1}")
if key(base) <= key(app) or last and key(base) < key(last.group(1)):
    sys.exit(f"{base} is not ahead of what insiders have.")
print(f"{base}-insider.{int(last.group(2)) + 1 if last else 1}")
PY
)"
echo "==> Building $VERSION"

# A snapshot through a separate index: the real one, and the branch, stay as they are.
export GIT_INDEX_FILE="$TMP/index"
git read-tree HEAD
git add -A
git rm -rq --cached --ignore-unmatch website images .github/workflows
printf '{"version":"%s","feed":"%s/latest.json"}\n' "$VERSION" "$INSIDER_URL" > "$TMP/insider.json"
git update-index --add --cacheinfo "100644,$(git hash-object -w "$TMP/insider.json"),insider.json"
git update-index --add --cacheinfo "100644,$(git hash-object -w "$HERE/workflow.yml"),.github/workflows/insider.yml"
TREE="$(git write-tree)"
unset GIT_INDEX_FILE
export GIT_AUTHOR_NAME=yourLyrics GIT_AUTHOR_EMAIL=insider@localhost
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
COMMIT="$(git commit-tree "$TREE" -m "Insider $VERSION")"
git push -qf "https://github.com/$INSIDER_REPO.git" "$COMMIT:refs/heads/insider"

RUN=""
for _ in $(seq 30); do
  RUN="$(gh run list -R "$INSIDER_REPO" --commit "$COMMIT" --json databaseId -q '.[0].databaseId // empty')"
  [ -n "$RUN" ] && break
  sleep 3
done
[ -n "$RUN" ] || { echo "GitHub didn't start the build." >&2; exit 1; }
echo "==> https://github.com/$INSIDER_REPO/actions/runs/$RUN"
gh run watch "$RUN" -R "$INSIDER_REPO" --exit-status --interval 15 > /dev/null || {
  gh run view "$RUN" -R "$INSIDER_REPO" --log-failed | tail -40 >&2
  exit 1
}

# GitHub answers with a temporary address for the file; only that goes to the server.
ARTIFACT="$(gh api "repos/$INSIDER_REPO/actions/runs/$RUN/artifacts" -q '.artifacts[] | select(.name == "insider") | .id')"
LINK="$(printf 'header = "Authorization: Bearer %s"\n' "$(gh auth token)" | curl -sS -K - -o /dev/null -w '%{redirect_url}' \
  "https://api.github.com/repos/$INSIDER_REPO/actions/artifacts/$ARTIFACT/zip")"
[ -n "$LINK" ] || { echo "GitHub gave no download link." >&2; exit 1; }

echo "==> Publishing"
python3 -I - "$HERE/publish.py" "$LINK" "$VERSION" "$NOTES" "$INSIDER_DIR" "$INSIDER_URL" <<'PY' | $INSIDER_SSH 'python3 -'
import json, sys
script, link, version, notes, folder, url = sys.argv[1:]
print("JOB =", repr(dict(link=link, version=version, notes=notes, folder=folder, url=url)))
print(open(script).read())
PY
echo "==> $INSIDER_URL/"
