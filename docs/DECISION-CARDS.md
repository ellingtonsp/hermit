# Decision card review

Reviewed 2026-12-16. No open pull requests were returned for `ellingtonsp/hermit`.

## Rendering and dismissal

- `DecisionTray` shows a compact request above the composer: title, card count, collapse control,
  choices and dismissal. Drafts open with Review. Long choices open in a scrollable sheet.
- `WaitingView` groups requests by bot, with title, up to four lines of detail, and choices.
  Cards outside the loaded transcript have a fallback row and can still be dismissed.
- `DecisionDeck` renders the full card on project and area pages, with horizontal paging and a
  separate tray showing the progress of actions started there.
- The shared `RequestDismissButton` opens confirmation directly from X: two taps by default.
  Settings → Cards → Confirm before dismissing can be turned off for one-tap dismissal on this
  device. Its target remains 44 points; project and area decks share the same control.
- Dismissal records “Not needed” locally and posts `/inbox/close`; the bridge stores the result
  by profile, session and transcript message ID. There is no reopen operation.

## What agents can do today

Agents can send a complete replacement through `hermes_card` with the same stable `id` in the same
chat. The Swift transcript replaces the earlier card in place. For two actionable versions, the bridge
includes only the newest version in its waiting list. Sending unrelated prose does not settle a card.

There is no dedicated agent tool for listing, dismissing or explicitly superseding decisions.
The app's `/inbox/close` endpoint exists, but requires authentication and a numeric transcript row ID;
that is distinct from the stable `id` an agent assigns to a card.

### Confirmed gap

An information-only replacement does not reliably clear an old request. `session_counts` skips rows
that do not produce a `card_need` before recording their stable identity. Thus an old question survives
in the bridge's waiting list even though the chat has replaced it with an information card.

Reproduced with a scratch SQLite transcript: a question with `id: server-choice`, followed by an
`info: true` card with the same ID, still returns the old question as waiting. Existing targeted
tests cover actionable replacements but do not cover this transition. No live state was changed.

## Suggested follow-up

Track the newest version of every stable card ID before filtering for waiting requests, and test
question-to-information and question-to-no-actions transitions. Reconcile transcript row IDs with
stable card IDs across app and bridge updates so dismissal always targets the displayed version.

An explicit agent lifecycle tool should resolve cards within the agent's own profile and session,
offer list/clear/supersede operations, and retain a reason and replacement reference. Clearing a
decision must never execute its proposed action. Present the result as “No longer needed” or
“Replaced” in the original chat and remove it from all waiting surfaces.
