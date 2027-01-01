#!/bin/zsh
# Copies the plugin and bridge into the public hermit-bridge repo, then pushes. Run from a clean main.
set -e
cd "$(dirname "$0")/.."
# What's published is copied from the files here, so they have to be exactly what main has. An edit left
# uncommitted in this folder once went out in a published version that no commit matched.
[[ "$(git branch --show-current)" == main && -z "$(git status --porcelain)" ]] ||
    { print "Run this from a clean main: commit or set aside what's changed here first."; git status --short; exit 1; }
target=${1:-~/Developer/hermit-bridge}
cp plugin/hermes-cards/__init__.py "$target/"
rm -rf "$target/skills" && cp -R plugin/hermes-cards/skills "$target/skills"
cp bridge/hermes_app_bridge.py bridge/hermit_setup.py bridge/hermit_checkup.py bridge/hermit_decisions.py bridge/hermit_android.py bridge/hermit_screen.py bridge/hermit_vault.py bridge/render_faces.mjs bridge/connectors.json "$target/bridge/"
rm -rf "$target/bridge/third_party" && cp -R bridge/third_party "$target/bridge/third_party"
# Keep the public package identity while copying every tool and hook declaration.
sed -e 's/^name:.*/name: hermit/' \
    -e 's/^description:.*/description: Connect the Hermit iPhone, iPad and Mac app to your Hermes agents/' \
    plugin/hermes-cards/plugin.yaml > "$target/plugin.yaml"
scripts/check-secrets.sh >/dev/null
scripts/check-plugin-scan.sh
cd "$target"
git add -A
git diff --cached --quiet && { print "Nothing to publish."; exit 0; }
git commit -q -m "Sync with Hermit $(git -C "$OLDPWD" rev-parse --short HEAD)"
git push -q
print "Published."
