#!/bin/sh
# Connects Hermit to the Hermes on this computer, from a clone of the repo. Add --check to see what's ready
# without changing anything. With the plugin installed, `hermes hermit setup` does the same and is the way
# on a newer Hermes, whose Python only its own launcher can start.
#
# Undo on a Mac:  launchctl bootout gui/$(id -u)/ai.hermes.app-bridge
#                 rm ~/Library/LaunchAgents/ai.hermes.app-bridge.plist
# Undo on Linux:  systemctl --user disable --now hermit-bridge.service
#                 rm ~/.config/systemd/user/hermit-bridge.service
# Either:         tailscale serve --https=8444 off
set -e
python="$HOME/.hermes/hermes-agent/venv/bin/python3"
if [ ! -d "$HOME/.hermes/hermes-agent" ]; then
    echo "Hermit needs Hermes Agent installed in ~/.hermes first."
    exit 1
fi
if [ ! -x "$python" ]; then
    echo "This Hermes starts its own Python, so set Hermit up through it:"
    echo "  hermes plugins install ellingtonsp/hermit-bridge --enable"
    echo "  hermes hermit setup"
    exit 1
fi
exec "$python" "$(dirname "$0")/hermit_setup.py" "$@"
