# Contributing to Hermit

Thanks for helping. Hermit is a SwiftUI client for Hermes Agent on iPhone, iPad and Mac, and a bridge that
runs beside Hermes as a plugin. Read `README.md` for what it does and `docs/ENGINEERING.md` before changing
chat, cards, voice or the bridge.

## Before you start

- For anything bigger than a small fix, open an issue first and say what you'd like to change. The maintainer
  decides what Hermit takes on, and reviews and merges every pull request, so it saves you work on something
  that won't land.
- Your first pull request asks you to sign the [Contributor License Agreement](CLA.md), by posting the
  comment the CLA check shows you. You keep the copyright to your work; the agreement lets the project use
  it, including under other licenses.

## Setting up

1. Clone the repo, then run `scripts/fetch-webrtc.sh` once, since `Vendor/` isn't in git.
2. Turn on the checks that run before every push: `git config core.hooksPath .githooks`.
3. Build for the simulator with ad-hoc signing (see `CLAUDE.md` for the command). A device build needs your own
   Apple developer team: set `DEVELOPMENT_TEAM`, and change `AppIdentity.team` and the `HERMIT_ID` build
   setting to an ID of your own.
4. Settings for your own machine go in `local.env` at the top of the repo, which git ignores:

   ```bash
   HERMIT_DEVICE=<your iPhone's identifier, from: xcrun devicectl list devices>
   HERMES_BASE=<the address of your Hermes install, such as https://my-mac.example.ts.net:8444>
   ```

## Pull requests

- One change per pull request, with a description of what it changes for someone using the app and how you
  checked it: on a real phone, in the simulator, or only by tests.
- Run `scripts/preflight.sh` before opening it. CI runs the same checks, and a pull request from a fork builds
  on GitHub's hosted Mac.
- Never commit anything specific to you or anyone else: API keys, `.env` files, pairing codes, hostnames,
  device IDs, chat IDs, or the names of real people, clients or companies. Use made-up examples such as
  "Acme deal". `scripts/check-secrets.sh` catches some of this, not all of it.
- Update the docs with the change: `README.md` for what the app does, `docs/ENGINEERING.md` for why and the
  traps.
- Change the bridge and plugin in `bridge/` and `plugin/` here. The `hermit-bridge` repo is generated from
  them when the bridge is published, so a change made there is lost.
- Mail and calendar features send real email and invitations. Test them with `dry_run: true`.

## Security

Please don't open a public issue for a security problem. See [SECURITY.md](SECURITY.md).

## License

Hermit is licensed under the [Apache License 2.0](LICENSE).
