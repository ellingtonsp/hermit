# Durable decisions

Implemented locally on 2026-12-16. Requires the updated Hermit app and plugin/bridge 0.75.20;
no plugin publish or app release has been performed.

## Identity and storage

Each bot profile owns `hermit/decisions.sqlite3`. The plugin and bridge share this store through
SQLite transactions. A decision belongs to a session and has a stable ID, immutable revisions,
a current state, a reason, and an optional replacement reference. Transcript message rows are
aliases for revisions, not the owners of state.

Tokens include a persistent database namespace, session namespace, card ID and revision. Reusing
an ID in a different profile or session does not grant access to the first decision. Back up the
registry with the bot profile; its namespace remains stable when the profile folder moves.

`hermes_card` persists cards before returning their transcript representation. With an explicit
`id`, changed content creates a revision; identical content returns the existing version. Without
an ID, identical full payloads receive the same generated ID. This is exact deduplication, not a
semantic guess: similar requests or requests in separate sessions are not silently combined.
Bots should reuse a meaningful ID for the same request and use a new ID for a new occurrence.

A closed decision cannot be reopened by republishing it. A copy of an older revision cannot roll
back the current one. An information-only update replaces the previous request and stops waiting.
New durable decisions do not expire merely because their transcript aged out or was compacted.

## Lifecycle and action handling

- `open`: waiting for a choice.
- `information`: a card that is not asking for an answer.
- `working`: an action was claimed before execution.
- `answered`, `dismissed`, `superseded`, `expired`: settled states. Older revisions remain superseded.
- `uncertain`: an action failed without enough evidence to safely repeat its side effects.

The store retains claims across processes and restarts. Only one caller can claim a revision.
Connector calls, helper runs, and updated mail/invitation/browser-entry requests use that claim
before execution. An uncertain result does not automatically become retryable. A process crash
can leave a claim working; investigate its actual result before creating another request. Clearing
a waiting card is not a cancellation mechanism for an already running action.

Plain message choices carry a hidden identity marker. The plugin validates it, restores the full
saved card and selected action to the bot's context, and rejects duplicate acceptance. “Answered”
means the choice was delivered to the bot, not proof that the requested external work succeeded.
The original visible message and any user-edited draft remain in the turn.

Mail and invitation delivery also retain their existing provider receipt/idempotency handling.
Browser entry text is never stored in the decision registry. Native device-only actions (such as
Apple's message composer and local calendar/reminder writes) retain their existing app handling;
this change does not add a distributed transaction around those operating-system interfaces.

## Why a card changed or closed

The `notes` table keeps short reasons beside the cards, one of each kind for a revision, and the first one said stays:

- `revised`: the bot's `change` on `hermes_card`, for the revision it made. It isn't part of the card's content, so it
  never makes a revision. The tool asks for one when an open question changes without it, but still shows the card.
- `dismissed`: the owner's reason. The decision's own `reason` stays "Not needed", which every device compares against.

A bot's reason for `clear` or `supersede` is the decision's `reason`, as before. `history` puts these together for the app
(`GET /inbox/answers`), naming the version showing now and, for a replaced card, the current version of its replacement.
The owner's reasons from the last 14 days, at most five and only from that chat, are added to the bot's turns there.

## Agent tools and compaction

`hermit_decision` is scoped to the executing bot and session:

- `list`: outstanding open decisions; `state: all` includes settled and in-flight records.
- `get`: full saved card, token, revision, state, reason and replacement.
- `clear`: dismiss by exact token with a reason, without performing the proposed action.
- `supersede`: atomically close the old token with a reason and reference a different open replacement.

Update content through `hermes_card` with the same ID. A compact inventory of open, working and
uncertain decisions is supplied to model turns, even when their cards are absent from context.
It is bounded to twelve summaries; the tool retrieves the rest and full payloads on demand.

Compaction does not create a decision, reset its age, reopen it or change its revision. The app
uses the token as the card-line identity, so copied transcript rows render once. Old connector
cards can also resolve their saved definitions by source row without depending on model history.

## Compatibility

The bridge incrementally imports legacy tool rows, including archived rows, into revision aliases.
It carries app closures and inferred legacy answers into the registry. Legacy cards retain their
numeric references and seven-day waiting policy; duplicate copies do not reset that lifetime.
The new app sends source references for their actions and keeps the newest source row when a
legacy card is updated. No Hermes transcript rows are modified.

The old `inbox.json` closure/answer data is still written for compatibility. Its bounded retention
is no longer the only record of a closure. Durable-token closures and revision state are retained
in SQLite. Deploy app and plugin together for full action validation; older clients do not send
all of the new identity fields.

## Rendering and dismissal

Waiting on You groups cards by bot; the chat tray shows compact choices; project and area decks
show the full card. Cards omitted from the visible transcript can still be rendered from the
registry's saved payload. Updating or clearing a decision propagates through inbox/answer refresh.

X opens confirmation directly: two taps by default. Settings → Cards → Confirm before dismissing
can be turned off for one-tap dismissal on that device. All three surfaces share this control.

## Verification

Regression tests cover repeated compaction after dismissal, information-only supersession,
empty/removed transcripts, restart persistence, duplicate publication, simultaneous publication
and action claims, stale revisions, profile/session isolation, legacy connector execution without
history, and mail retries. Swift tests cover stable line identity, monotonic revisions, source-row
updates, generic-answer isolation and hidden markers. All test cards and action providers are
synthetic; no real external action or live compaction was exercised.
