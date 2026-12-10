#!/bin/zsh
# A Linux machine in Docker, to try Hermit's bridge and setup the way a Linux server or VPS would run them.
#
#   scripts/linux-box.sh up        build it if needed and start it, with this repo at /hermit (read-only)
#   scripts/linux-box.sh hermes    install Hermes Agent inside, from its own installer (needs the network)
#   scripts/linux-box.sh sh [cmd]  a shell inside as the hermes user, or one command
#   scripts/linux-box.sh url       where the app reaches it from this Mac or a simulator
#   scripts/linux-box.sh down      stop and remove it, with everything in it
#
# The box holds no keys of yours. Its own proxy puts Hermes and the bridge at one address, as a server's
# would, which `url` prints.
set -e
cd "$(dirname "$0")/.."
name=hermit-linux
inside() { docker exec -u hermes -w /home/hermes -e XDG_RUNTIME_DIR=/run/user/1000 \
               -e DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus -e USER=hermes ${TTY:+-it} $name \
               sh -c 'umask 022; exec "$@"' sh "$@" }
# The umask matters: docker exec starts with none, everything installed is then writable by anyone, and
# Hermes rightly refuses to trust its own control socket in a folder like that.
case ${1:-} in
    up)
        docker build -q -t $name scripts/linux-box >/dev/null
        docker rm -f $name >/dev/null 2>&1 || true
        docker run -d --name $name --hostname $name --privileged --cgroupns=host \
            -v /sys/fs/cgroup:/sys/fs/cgroup:rw --tmpfs /run --tmpfs /run/lock --tmpfs /tmp \
            -v "$PWD":/hermit:ro $name >/dev/null
        # Ready when the user's own systemd is, which is what the bridge will be installed under.
        for try in {1..60}; do
            inside systemctl --user is-system-running >/dev/null 2>&1 && break
            inside systemctl --user show-environment >/dev/null 2>&1 && break
            sleep 1
        done
        inside systemctl --user show-environment >/dev/null && print "Up: $(inside sh -c '. /etc/os-release; echo $PRETTY_NAME') on $(inside uname -m)."
        ;;
    hermes)
        inside sh -c 'curl -fsSL https://raw.githubusercontent.com/NousResearch/hermes-agent/main/scripts/install.sh -o /tmp/install-hermes.sh && bash /tmp/install-hermes.sh --non-interactive --skip-browser --skip-computer-use'
        ;;
    sh)
        shift
        if (( $# )); then inside bash -lc "$*"; else TTY=1 inside bash -l; fi
        ;;
    url)
        # By address, not name: iOS only allows plain HTTP to an address.
        print "http://$(docker inspect -f '{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' $name):8444"
        ;;
    down)
        docker rm -f $name >/dev/null 2>&1 && print "Removed." || print "It wasn't there."
        ;;
    *)
        sed -n '2,10p' "$0" | sed 's/^# \{0,1\}//'
        ;;
esac
