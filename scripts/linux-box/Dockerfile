# A Linux machine to try Hermit's bridge and setup on: Ubuntu with systemd running, as a VPS would have,
# and one ordinary user whose services keep running without a login. Built and run by scripts/linux-box.sh.
FROM ubuntu:24.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y --no-install-recommends \
        systemd systemd-sysv dbus dbus-user-session sudo ca-certificates curl git xz-utils \
        python3 python3-venv build-essential ffmpeg librsvg2-bin nodejs npm iproute2 less procps caddy \
    && rm -rf /var/lib/apt/lists/* \
    # Units a container has no use for, which only slow its start or fail in it.
    && systemctl mask systemd-resolved.service systemd-networkd.service getty.target console-getty.service \
        systemd-udevd.service systemd-logind.service >/dev/null \
    && systemctl unmask systemd-logind.service >/dev/null
# Ubuntu's image ships a user with id 1000 already. It becomes ours.
RUN usermod -l hermes -d /home/hermes -m ubuntu && groupmod -n hermes ubuntu \
    && echo 'hermes ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/hermes \
    # Lingering: the user's services start with the machine, as they must on a server nobody logs in to.
    && mkdir -p /var/lib/systemd/linger && touch /var/lib/systemd/linger/hermes
COPY Caddyfile /etc/caddy/Caddyfile
STOPSIGNAL SIGRTMIN+3
CMD ["/sbin/init"]
