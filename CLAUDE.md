# Hermit working notes

Hermit is a SwiftUI client for Hermes Agent on iPhone, iPad and Mac (Mac Catalyst), open source under
Apache 2.0. Read `README.md` for features and setup, `docs/ENGINEERING.md` before changing chat, cards, voice
or the bridge, `docs/STATUS.md` for what's confirmed and what's next, and `CONTRIBUTING.md` before opening a
pull request. If a `CLAUDE.local.md` sits beside this file, read it too: it holds notes for one machine and
its owner, and is never committed.

**Naming:** the app is Hermit everywhere: the repo, the Xcode project, scheme, targets and folders. The agent
is Hermes, so text about the agent keeps that name, such as "Connect to Hermes", along with types that talk to
it (`HermesAPI`) and the bridge (`hermes_app_bridge.py`, `ai.hermes.app-bridge`). The bundle ID, app group and
keychain group use `com.ellington.hermit`, or `com.ellington.hermit.dev` in Hermit Dev. Both come from the
`HERMIT_ID` build setting, read in code through `AppIdentity`, so never write either ID as a literal. The
bridge's push topic in `~/.hermes/app-bridge/apns.json` is the real app's bundle ID. Each device also
registers its own ID, which the bridge uses for that device, so Hermit Dev gets its pushes too.

## How we work

- Work on a branch and open a pull request. `main` is protected, so nothing lands without passing CI and a
  maintainer's merge.
- Stage files by name. `git add -A` once added agent worktrees under `.claude/worktrees/`, which is now in
  `.git/info/exclude`.
- Never put anything specific to a person, a company, a client or a machine in a tracked file: no names,
  hostnames, device IDs, chat IDs or real deal names. Use made-up examples such as "Acme deal" or "Sales".
  Settings for one machine go in `local.env` (see `CONTRIBUTING.md`), and notes for one machine in
  `CLAUDE.local.md`. Hermit is meant to work for anyone. Tests and docs that describe a check on real data
  say "a deal", not its name.
- Update the docs with the work: `README.md` for what the app does and how to set it up,
  `docs/ENGINEERING.md` for why and the traps, `docs/STATUS.md` for what was really tested and where.
- A build that ships says what it adds in `Hermit/Core/WhatsNew.swift`: a glyph, a short title and one plain
  sentence each, in the app's voice. People see it once after updating, and the release script refuses a
  build without one. `HERMES_WHATSNEW=1` shows the newest in a debug build.
- Leave the machine as you found it. Name any simulator you create `hermit-<something>` and delete it when
  the check is done, and run `scripts/clean.sh` before ending a piece of work. It removes stale build
  folders, leftover `hermit-*` simulators and idle `idb` helpers. Don't add new folders under `build/`:
  use `build/dev`, `build/tests` and `build/release`.
- The chat should be delightful and quiet: rich cards, app icons, bot faces, and small plain phrases
  rather than tool or system language.
- Measure before claiming a fix. Screenshot or log the behavior, especially for scrolling and layout.
- Every integration gets a Settings control, even if most people want it on. Access to apps and the Mac goes
  under Integrations; card, feature and voice switches go in Settings' Cards, Features and Voice sections.
  Enforce the setting where the work happens, not only in the UI.
- Say plainly what was tested on a real phone, what was only tested in the simulator, and what wasn't.
- Settings wording is plain and names the thing: "Card types", "Primary button", "Keep run data". Headings
  like "What it does" read as filler, and "Stands out" is unclear.
- Land stacked PRs one at a time on main. Squash-merging the bottom one and deleting its branch closes the
  PR above it.

## Hard rules

- Never print or commit API keys, `.env` files, `.p8` keys, pairing codes or keyring passwords.
- Credentials stay on the Mac running Hermes. The phone only holds per-profile API keys.
- `POST /mail/send` and Send on a mail card send real email. Test with `dry_run: true` or an invalid
  recipient. Check the fields before any scripted tap on Send.
- `POST /calendar/invite` and Send invites on a Calendar card create a real Google Calendar event and email
  its guests. Test with `dry_run: true`, or against a test bridge whose `run_gog` is replaced.
- Test messages to a real bot tell it to contact no one.
- A gateway restart can refuse while turns run. Use the draining restart (without `--yes`) unless told to
  interrupt.

## Commands

```bash
# Before opening a PR. --quick skips iOS and also runs on every push once hooks are set.
scripts/preflight.sh
git config core.hooksPath .githooks

# iOS tests. --optimized builds them the way a release is, as CI does: a debug build can hide a compiler fault
scripts/run-ios-tests.sh --optimized

# Simulator build. Ad-hoc signing is required, or Keychain writes fail silently.
xcodebuild -project Hermit.xcodeproj -scheme Hermit -destination 'generic/platform=iOS Simulator' \
  -derivedDataPath build/tests CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build

# Hermit Dev on an iPhone: build, install and open, in about half a minute. Needs HERMIT_DEVICE in local.env.
scripts/dev.sh             # optimized, like a release. Add --debug for a debug build.
scripts/dev.sh stats       # scrolling stats Hermit Dev logged: open time, refresh rate, late frames
scripts/dev.sh logs        # relaunch it and follow its output
scripts/dev.sh voice       # what dictation and local calls logged: levels, pauses, timings, errors, no words

# TestFlight: archive main and upload. Needs ~/.appstoreconnect/hermit.env (see the script). Maintainers only.
scripts/release-ios.sh

# Feedback: read a crash file from a report, and copy in what testers sent through TestFlight. Maintainers only.
scripts/read-crash.py crash-123.json
~/.hermes/hermes-agent/venv/bin/python3 scripts/testflight-feedback.py --look    # leave off --look to copy

# Tidy up: stale build folders, leftover hermit-* simulators, idle idb helpers. --all also clears caches.
scripts/clean.sh

# Mac app (Mac Catalyst). The first build registers the Mac with the developer account.
xcodebuild -project Hermit.xcodeproj -scheme Hermit -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath build/tests -allowProvisioningUpdates -allowProvisioningDeviceRegistration build

# A release: TestFlight for iPhone and iPad, then the Mac app, from the same main and build number.
# Raise CURRENT_PROJECT_VERSION in a PR first. Either half also runs alone. Maintainers only.
scripts/release.sh "What changed"
scripts/release-mac.sh "What changed"   # notarizes, publishes to hermit-bridge releases, updates mac.json

# Do bots reach for a card? Sonnet answers made-up questions with and without the information-card guide.
~/.hermes/hermes-agent/venv/bin/python3 scripts/card-reach-check.py        # add --routines, --replay <bot>, --against main, --tries 3

# Do bots keep a promise to check back? Made-up chats with and without the promise guide. Schedules nothing
~/.hermes/hermes-agent/venv/bin/python3 scripts/promise-check.py           # add --show for the replies that got it wrong

# Tidings: how each prompt version scored, and a replay of saved runs against the current prompt
~/.hermes/hermes-agent/venv/bin/python3 scripts/tidings-eval.py            # add --replay, then --replay --holdout

# Do briefs raise the right things? Made-up projects, against the model Hermit uses for briefs
~/.hermes/hermes-agent/venv/bin/python3 scripts/brief-eval.py --against origin/main    # add --show, --only lost
~/.hermes/hermes-agent/venv/bin/python3 scripts/brief-eval.py --repeats --tries 5      # is a bot asked twice for one thing?

# Suggested messages: made-up chats, half of which should get none. Name models as provider/model to compare them
~/.hermes/hermes-agent/venv/bin/python3 scripts/next-message-eval.py

# Bot browser (the bridge runs it while Integrations → Bot browser is on): check card entries reach the right
# fields on a fake sign-in site
HERMES_HOME=~/.hermes/profiles/<bot> ~/.hermes/hermes-agent/venv/bin/python3 scripts/browser-fill-check.py
python3 scripts/connect-bot-browser.py --list     # which bots use it; name bots to connect, --undo to put back

# Morning brief: routine output to notification, offline. --from <bot> uses its latest real brief,
# --sim shows it on a simulator, --live <bot> runs the real routine (posts and notifies; needs HERMES_BASE)
~/.hermes/hermes-agent/venv/bin/python3 scripts/brief-check.py

# A Linux machine in Docker for the bridge and setup: up, hermes (installs Hermes inside), sh, down
scripts/linux-box.sh up

# Plugin and bridge tests
python3 -I plugin/hermes-cards/test_cards.py
~/.hermes/hermes-agent/venv/bin/python3 bridge/test_bridge.py

# Publish the plugin and bridge to the public hermit-bridge repo, from a clean main with the plugin version
# raised. Maintainers only.
scripts/publish-bridge.sh

# Bridge: launchd runs the installed plugin's copy, so this restarts it without picking up edits here
launchctl kickstart -k gui/$(id -u)/ai.hermes.app-bridge
tail -f ~/.hermes/logs/app-bridge.log
```

The bridge is published as a Hermes plugin from the public `hermit-bridge` repo, which `scripts/publish-bridge.sh`
generates from `plugin/` and `bridge/` here. Change those folders in this repo, never in `hermit-bridge`, since
the next publish overwrites it. launchd runs the bridge from the installed plugin, so bridge edits here aren't
live until a publish and a bridge update. To try a bridge change first, run this tree's bridge on a spare port
(import `hermes_app_bridge` and serve `Handler` on 8660) and launch a debug build with
`HERMES_BRIDGE=http://127.0.0.1:8660`. It shares the live bridge's state folder, so point its `TIDINGS_*` paths
at scratch files before testing Tidings. For invitations, replace its `run_gog` and `calendar_accounts` too.
`HERMES_SCREEN=tidings` opens the feed and `tidings-settings` its settings (others: `projects`, `watching`,
`places`, `watch-guide`, `morning-brief`, `report`, `card-designs`, `settings`, `hub`, `waiting`, `profile`,
`routines`, `create`, `models`, `voices`, `terminal`, `hermes`). `HERMES_SCREEN=browser-pip` floats the bot
browser's first tab as its small picture and `HERMES_BROWSER_PIP=1` lets a bot's browsing bring it up, both without
Bot browser on; `HERMES_BROWSER_PIP=out` also sends it to the system's picture in picture.
`HERMES_SCREEN=mac-screen` opens the live view of the Mac's own screen and `mac-pip` its small picture (see
`docs/MAC-SCREEN.md`); a test bridge needs `integration_on("macScreen")` swapped on.
`HERMES_SCREEN=android-setup` opens the Android phone's setup, `android-phone` its live view and `android-pip` its small
picture, and `HERMES_ANDROID=new|getting|failed|ready` shows the setup in that state (see `docs/ANDROID-PHONE.md`).
On a watch simulator `HERMES_WATCH=needs` shows that screen of the watch app with no iPhone (others: `old`, `partly`, `then`,
`checking`, `phone`, `noapp`, `locked`, `unpaired`, `signedout`, `question`, `caught`, `bots`, `chat`, `chatworking`, `chatcard`, `chatphone`, `chatask`, `chatcut`, `chatprivate`,
`chatold`, `chatunchecked`), and `HERMES_WATCH_UNLOCKED=1`
passes its wrist check.
`HERMES_SIDEWAYS=1` turns an iPhone simulator on its side as any live view opens.
`HERMES_TERMINAL=1` shows the terminal button without a
device key; the bridge still needs one, so a test bridge has to swap `terminal_allowed` and point
`INTEGRATIONS` and `TERMINAL_HOSTS` at scratch files. `HERMES_DEVICE_KEY=hd_test` makes a debug build act as if
paired with its own key, for a test bridge whose `device_for` knows it (Watching, Health and Places need one).
`HERMES_SHORTCUT_CALL=<profile>` does what the Call Bot shortcut does. `HERMES_RECAP=30` treats the opened chat
as last seen thirty hours ago, for "Where we left off" (point `RECAPS`, `OVERVIEW` and `INTEGRATIONS` at scratch
files too). `HERMES_CARD={"card": {...}}` shows that card at the end of the opened chat, `HERMES_REPLY=<text>`
shows that text as a bot's reply there (`\n` for a new line, so `![a](https://…)` lines make pictures),
`HERMES_DICTATION_LIVE=1` has any dictation engine write words as you speak, `HERMES_LIVE=needs` starts a Live Activity waiting on an approval (`steps` for one a few steps in, `apps` for one calling connectors), `HERMES_STEP=mcp__notion__search` holds a demo reply's step on that tool (`HERMES_STEP_DETAIL` for what it was given, such as an address), `HERMES_PHOTOS=3` shows that many photos as if you had sent them, and `HERMES_FILE=<full path>` opens that file
over whatever screen is up.

Hermes scans a plugin when it's installed or updated and blocks a "caution" verdict, which locks users out of
updates. `scripts/check-plugin-scan.sh` runs the same scan and is part of preflight and publishing. In skill
text and examples, read environment variables with `os.getenv("NAME")`: the scanner treats `os.environ` as a
possible dump of every secret.

Card designs (kinds) live in each bot's `hermit/cards/` and in `~/.hermes/hermit/shared-cards/`. Bots make them with
`hermit_card_kind` (the `card-designs` skill teaches them), people manage them in Settings → Card designs, and
a card button's `call` runs inside the bot's own turn through the plugin's `pre_llm_call`. A bot deep in a long
session can hold a stale description of `hermes_card`; the phone guidance tells it to look the tool up again.

Bump `version` in `plugin/hermes-cards/plugin.yaml` when the plugin or the bridge changes, since the bridge update is offered by this number (now 0.75.76). Run `scripts/fetch-webrtc.sh`
once on a fresh clone, since `Vendor/` is gitignored and Xcode's package resolver hung on WebRTC.

## Connection facts

- A Hermes install serves each profile at `/p/<profile>/`, with the bridge at `/app`. Each profile has
  `API_SERVER_KEY` in `~/.hermes/profiles/<profile>/.env`. Standalone profiles run on their own loopback ports.
- Bridge: HTTP 8650, UDP 8651, state in `~/.hermes/app-bridge/`.
- The project file is hand-written and uses synchronized groups, so new files in a target folder are
  picked up without editing it. Targets: Hermit, HermitNotifications, HermitShare, HermitLive (iOS only),
  HermitWatch and its HermitWatchWidget (iOS only), HermitTests. `Shared/` is one group in both the app and HermitLive, and `WatchShared/` in
  the app, HermitWatch and its widget.
- Gateway features the bridge uses go through `gateway_rpc`, which takes a home for standalone profiles:
  groups, profiles, models, and connectors (`mcp.servers.*` and `mcp.catalog`).

## Simulator testing

Drive a simulator with `idb`. Find yours with `xcrun simctl list devices`.

1. Install, then launch with `SIMCTL_CHILD_HERMES_URL`, `SIMCTL_CHILD_HERMES_KEY` and
   `SIMCTL_CHILD_HERMES_PROFILE`. Read the key into a variable, and never echo it.
2. On first launch tap Allow at (275, 518), then relaunch with `SIMCTL_CHILD_HERMES_OPEN=<Bot>`.
   Opening a chat takes a few seconds, longer the first time. `SIMCTL_CHILD_HERMES_AUTOSEND` sends a message on open.
3. Composer is at (200, 808), voice at (352, 808), and send with the keyboard up at (352, 512).
   Run `idb connect <simulator>` first, and give taps `--duration 0.1`, or some don't register.
4. Find controls with `idb ui describe-all`, since coordinates move. The Dictate button can sit over a
   card's Send button while the keyboard is up.

Pair the simulator with a bot that has cards and helpers to see real cards. For the Mac app, launch the built
app with `open -n --env HERMES_URL=... --env HERMES_KEY=... --env HERMES_PROFILE=... <app>`, and capture its
window with `screencapture -l <window id>`.

Debug builds of the Mac app also read `HERMES_WINDOW=900x700` (holds the window at that size, in app points,
which are about 1.3 screen points), `HERMES_CALL=1` (starts a call on opening a chat, or `nomic` on a Mac with
no microphone, or `fake` anywhere for a call held open with no voice, to check the call bar and strip) and `HERMES_UPDATE_FROM=15` (pretends to be that build and installs the published update, so
run it on a copy of the app, never the one in `build/`). Claude can't press keys or click in the Mac app
here, so keyboard shortcuts need a person to try them.

`scripts/fake-oidc-proxy.py` stands up an OIDC provider and sign-in proxy in front of a Hermes address for proxy sign-in tests. `HERMES_QUICKSTART=1` opens setup for someone new to Hermes. `HERMES_WELCOME=1` starts the first few minutes after pairing (`look`, `rhythm` or `watch` from there), and `HERMES_SCREEN=get-more` opens Get more from Hermit. `HERMES_DEMO=1` runs with fictional data and no server, and `HERMES_MARKETING=1` with it leaves off the demo banner
for screenshots. `simctl ui appearance` doesn't change Home Screen
icon style. State carries over between launches: the debug card keeps one id, so its answered or sent
state sticks, and so does a changed text size. Clear the app's preferences when a check depends on them,
and shut the simulator down when done.

To judge streaming or any motion, record with `xcrun simctl io <simulator> recordVideo` and compare frames
with ffmpeg's `tblend=difference,signalstats`. Gestures that compete with scrolling need a real phone.

## Shell traps

In zsh, `GID` is reserved and a glob with no match aborts the command. `echo` mangles JSON, so use `printf`.
