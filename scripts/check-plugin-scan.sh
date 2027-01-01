#!/bin/bash
# Runs Hermes's own install scanner over the plugin as it will be published. Hermes refuses to install or
# update a community plugin the scanner marks "caution", so a finding here would lock every user out of updates.
set -e
cd "$(dirname "$0")/.."
python=${HERMES_PYTHON:-$HOME/.hermes/hermes-agent/venv/bin/python3}
[ -x "$python" ] || { echo "No Hermes here, so the plugin scan was skipped."; exit 0; }
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
mkdir -p "$stage/hermit/bridge"
cp plugin/hermes-cards/__init__.py plugin/hermes-cards/plugin.yaml "$stage/hermit/"
cp -R plugin/hermes-cards/skills "$stage/hermit/skills"
cp bridge/hermes_app_bridge.py bridge/hermit_setup.py bridge/hermit_checkup.py bridge/hermit_decisions.py bridge/hermit_android.py bridge/hermit_screen.py bridge/hermit_vault.py bridge/render_faces.mjs bridge/connectors.json "$stage/hermit/bridge/"
cp -R bridge/third_party "$stage/hermit/bridge/third_party"
"$python" - "$stage/hermit" <<'PY'
import pathlib, sys
sys.path.insert(0, str(pathlib.Path.home() / ".hermes" / "hermes-agent"))
try:
    from hermes_cli.plugins_install_scan import scan_plugin, should_allow_plugin_install
except ModuleNotFoundError:  # before Hermes 0.23.6
    from tools.plugin_guard import scan_plugin, should_allow_plugin_install
result = scan_plugin(pathlib.Path(sys.argv[1]), source="ellingtonsp/hermit-bridge")
allowed, reason = should_allow_plugin_install(result, force=False)
worst = [f for f in result.findings if f.severity in ("high", "critical")]
for finding in worst:
    print(f"  {finding.severity.upper():8} {finding.category:13} {finding.file}:{finding.line}  {finding.description}")
print(f"Plugin scan: {result.verdict}, {len(result.findings)} findings. {'Installs.' if allowed is True else 'BLOCKED: ' + str(reason)}")
sys.exit(0 if allowed is True else 1)
PY
