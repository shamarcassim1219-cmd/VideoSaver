#!/data/data/com.termux/files/usr/bin/bash
# Zanebot (Flutter): push the newest zanebot*.zip from Downloads to the "flutter" branch of the VideoSaver repo.
# The old Kotlin app on "main" (~/videosaver) is not touched.
#
# First time:  unzip -o ~/storage/downloads/zanebot-X.zip -d /tmp/zb && bash /tmp/zb/tools/termux-push.sh "first push"
#              (also copies this script to ~/zanebot-push.sh)
# Then:        ~/zanebot-push.sh "what changed"
# Everything runs inside main: bash reads the whole file first, so the script can safely replace its own copy.
main() {
set -e

OLD="$HOME/videosaver"        # existing clone of the VideoSaver repo (has the GitHub login set up)
DIR="$HOME/zanebot-repo"        # git folder for the flutter branch
DL="$HOME/storage/downloads"
MSG="${1:-update}"

ZIP=$(ls -t "$DL"/zanebot*.zip 2>/dev/null | head -1)
[ -n "$ZIP" ] || { echo "No zanebot*.zip in Downloads"; exit 1; }
echo "Using $ZIP"

if [ ! -d "$DIR/.git" ]; then
  [ -d "$OLD/.git" ] || { echo "No $OLD clone found"; exit 1; }
  echo "==> Making $DIR (a copy of $OLD) with an empty 'flutter' branch"
  cp -r "$OLD" "$DIR"
  cd "$DIR"
  git fetch origin
  if git ls-remote --exit-code --heads origin flutter >/dev/null 2>&1; then
    git checkout -B flutter origin/flutter
  else
    git checkout --orphan flutter
    git rm -rf -q . || true
  fi
  git clean -fdxq
fi

cd "$DIR"
# be on the flutter branch (a new, still-empty branch has no commit to check out, so only switch when needed)
if [ "$(git symbolic-ref --short HEAD 2>/dev/null)" != flutter ]; then
  if git rev-parse --verify -q flutter >/dev/null; then git checkout -q flutter
  else git checkout -q --orphan flutter && git rm -rf -q . 2>/dev/null || true; fi
fi
if git ls-remote --exit-code --heads origin flutter >/dev/null 2>&1; then
  git pull -q --rebase origin flutter || true
fi

TMP=$(mktemp -d)
unzip -q -o "$ZIP" -d "$TMP"
SRC="$TMP"; [ -d "$TMP/msbot" ] && SRC="$TMP/msbot"
# replace everything except .git with the zip's files
find "$DIR" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
cp -r "$SRC"/. "$DIR"/
# Phone file managers often leave hidden folders out of a zip. Without .github there is no APK build, so the last one in git is kept.
if [ ! -d "$DIR/.github" ]; then
  C=$(git log -1 --format=%H --diff-filter=AM -- .github 2>/dev/null || true)
  if [ -n "$C" ] && git checkout -q "$C" -- .github; then echo "==> .github is not in the zip: kept the one from git"
  else echo "!! No .github folder in the zip or in git: GitHub will not build an APK"; fi
fi
rm -rf "$TMP"

cp "$DIR/tools/termux-push.sh" "$HOME/zanebot-push.sh" && chmod +x "$HOME/zanebot-push.sh"
chmod +x "$DIR"/tools/*.sh 2>/dev/null || true

git add -A
git commit -q -m "$MSG" || echo "Nothing new to commit"
git push -u origin flutter
echo "Pushed to the flutter branch. Build: Actions tab -> 'Build Zanebot (Flutter)' -> zanebot-apk"
}
main "$@"
exit
