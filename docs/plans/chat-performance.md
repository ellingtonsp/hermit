# Chat and voice performance pass

## Phone checkpoints

1. Build 46: make the dictation tidy deadline and cancellation return without waiting for an independent
   request. Preserve the final transcription, faithfulness checks and message ordering.
2. Build 47: reuse cached transcript rows for incremental refresh, bound the streaming reveal delay,
   and add timings for loading, layout, dictation and call stages to Hermit Dev's local voice log.
   Start a shortcut call from cached context when available instead of waiting for the network refresh.

Keep the existing collection-view transcript, background text layout and incremental Markdown parser.
Measure before replacing them. Do not change microphone thresholds or echo cancellation based on simulator
behavior. Streaming speech and separate server speech workers need a measured server baseline and a later
bridge release; these phone checkpoints do not deploy a bridge.

## Phone checks

- Open a long chat after launching, then reopen it; scroll while a reply streams and while typing.
- Dictate a short and a long message; Send mid-sentence and during cleanup; confirm the final words and order.
- Start a call normally and through a shortcut; compare cold and warm starts, first audio, interruption,
  and an AirPods route change. Check Mac-backed and WebRTC services separately.
- Read `scripts/dev.sh stats` and `scripts/dev.sh voice` after testing. Compare the same phone, chat and
  network, and record median and slow cases rather than a single best run. Logs must not include message
  text, audio or credentials.

## Evidence

- Before changes: extracted production tidy function, 50 ms deadline with an independent 500 ms task,
  returned nil after 525 ms. This is a local Swift reproduction, not a phone measurement.
- Build 46: six staged-tidy tests passed; independent-request deadline and cancellation returned in
  about 53-54 ms. Installed and opened on the phone; the owner reported the dictation check worked fine.
- Build 47: 46 targeted tests and the full iOS rerun passed (167 XCTest and 261 Swift Testing tests).
  Non-iOS preflight passed, including 814 bridge tests. A fictional streamed reply was recorded and its
  completed layout inspected in the simulator. Installed on the phone; it must be unlocked to open.
- Build 47 real-phone latency measurements and call/scroll acceptance remain pending.
