#!/bin/zsh
# Refuses a release whose bridge or plugin isn't the published one: people's computers would be missing what the
# app expects. The release scripts run it. Compares this folder with the public hermit-bridge repo.
set -e
cd "$(dirname "$0")/.."
public=https://raw.githubusercontent.com/ellingtonsp/hermit-bridge/main
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stale=()
for pair in plugin/hermes-cards/__init__.py:__init__.py bridge/hermes_app_bridge.py:bridge/hermes_app_bridge.py \
    bridge/hermit_{setup,checkup,decisions,android,screen,vault}.py; do
    here=${pair%%:*} there=${pair##*:}
    curl -fsS --max-time 30 "$public/$there" -o "$work/file" || { print "Couldn't read the published $there."; exit 1; }
    cmp -s "$here" "$work/file" || stale+=$there
done
version() { sed -n 's/^version: *"\{0,1\}\([0-9.]*\).*/\1/p' "$1"; }
curl -fsS --max-time 30 "$public/plugin.yaml" -o "$work/plugin.yaml" || { print "Couldn't read the published plugin.yaml."; exit 1; }
[[ "$(version plugin/hermes-cards/plugin.yaml)" == "$(version "$work/plugin.yaml")" ]] || stale+=plugin.yaml
(( ${#stale} == 0 )) || { print "Publish the bridge first (scripts/publish-bridge.sh). Not what's published: ${stale[*]}"; exit 1; }
print "The published bridge matches."
