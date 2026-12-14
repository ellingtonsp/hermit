#!/bin/bash
# Adds a GitHub Actions runner for this repo under the Mac's hidden `ci` user, next to any other project's runner.
# A personal repo can't share another owner's runner, so this is a second copy. Run it without sudo:
# it gets a one-hour registration token as you, then asks for your password to install.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
name=mini-hermit
version=2.338.2
checksum=25a065af409ffa317ab4d5a3b614dd15fc9c40f2172bc1b35a1b1258e919a388
label=com.github.actions-runner.hermit
runner=/Users/ci/actions-runner-hermit
plist=/Library/LaunchDaemons/$label.plist

# Refresh the installed policy without re-registering or restarting the runner. The next job reads it.
if [ "${1:-}" = --update-job-check ]; then
    if [ "$(id -u)" != 0 ]; then
        exec sudo "$0" --update-job-check
    fi
    [ -f "$runner/job-check.sh" ] || { echo "Install the runner first." >&2; exit 1; }
    install -o root -g wheel -m 755 "$here/ci-runner-job-check.sh" "$runner/job-check.sh"
    echo "Owner-only job check installed. No runner restart needed."
    exit
fi

if [ "$(id -u)" != 0 ]; then
    id ci >/dev/null 2>&1 || { echo "The ci user doesn't exist. Set up ~/ci-runner-setup first." >&2; exit 1; }
    archive=$HOME/ci-runner-setup/actions-runner-$version.tar.gz
    if [ ! -f "$archive" ]; then
        curl -fL --retry 3 -o "$archive" \
            "https://github.com/actions/runner/releases/download/v$version/actions-runner-osx-arm64-$version.tar.gz"
    fi
    echo "$checksum  $archive" | shasum -a 256 -c -
    # A token saved here is used first, for shells where gh can't reach its keychain, such as SSH.
    token=$HOME/ci-runner-setup/hermit-token
    if [ ! -s "$token" ]; then
        echo "Getting a registration token from GitHub"
        (umask 077; gh api -X POST repos/ellingtonsp/hermit/actions/runners/registration-token --jq .token > "$token")
    fi
    trap 'rm -f "$token"' EXIT
    sudo "$0" "$token" "$archive"
    exit
fi

token=$(cat "$1")
mkdir -p "$runner/_diag"
tar -xzf "$2" -C "$runner"
chown -R ci:staff "$runner"
cd "$runner"
# A runner set up before, such as for this repo before it moved, is stopped and set up again from scratch.
# Newer runners keep their settings in the *_migrated files, so those go too. rm -f skips any that aren't there.
launchctl bootout system "$plist" 2>/dev/null || true
rm -f .runner .runner_migrated .credentials .credentials_migrated .credentials_rsaparams
echo "Registering the runner with GitHub"
sudo -u ci -H ./config.sh --unattended --replace --url https://github.com/ellingtonsp/hermit \
    --token "$token" --name "$name" --labels self-hosted,macOS,ARM64,xcode-27,hermit --work _work

# Before every job, the runner runs this Mac's copy of the job check, which permits only an explicit owner dispatch. A pull
# request can't change this copy.
install -o root -g wheel -m 755 "$here/ci-runner-job-check.sh" "$runner/job-check.sh"
touch .env
grep -v '^ACTIONS_RUNNER_HOOK_JOB_STARTED=' .env > .env.new || true
echo "ACTIONS_RUNNER_HOOK_JOB_STARTED=$runner/job-check.sh" >> .env.new
mv .env.new .env
chown ci:staff .env

cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>UserName</key><string>ci</string>
  <key>GroupName</key><string>staff</string>
  <key>ProgramArguments</key><array><string>$runner/run.sh</string></array>
  <key>WorkingDirectory</key><string>$runner</string>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>SessionCreate</key><true/>
  <key>ProcessType</key><string>Interactive</string>
  <key>EnvironmentVariables</key><dict>
    <key>HOME</key><string>/Users/ci</string>
    <key>USER</key><string>ci</string>
    <key>PATH</key><string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    <key>DEVELOPER_DIR</key><string>/Applications/Xcode.app/Contents/Developer</string>
    <key>LANG</key><string>en_US.UTF-8</string>
  </dict>
  <key>StandardOutPath</key><string>$runner/_diag/launchd.out.log</string>
  <key>StandardErrorPath</key><string>$runner/_diag/launchd.err.log</string>
</dict></plist>
PLIST
chown root:wheel "$plist"
chmod 644 "$plist"
launchctl bootout system "$plist" 2>/dev/null || true
launchctl bootstrap system "$plist"
echo "Runner $name installed and started."
