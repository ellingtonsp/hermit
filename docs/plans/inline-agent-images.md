# Plan: images from a bot show inline in the chat

Status: waiting for approval. Nothing here is built yet.

## What happens today

Checked in this tree and against the Hermes installed on this Mac (source and stored transcripts, read-only).

**`MEDIA:` lines.** Hermes's attachment convention is `MEDIA:<path>` in the reply text, optionally wrapped in
backticks or quotes, with `[[audio_as_voice]]` and `[[as_document]]` as flags beside it
(`MEDIA_TAG_CLEANUP_RE` in `gateway/platforms/base.py`). Telegram, Slack and the rest strip the tag and upload
the file. The API server, which Hermit talks to, does three different things with it:

- The stored transcript keeps the tag as written. That is what Hermit loads, live and after a reload.
- Streamed deltas carry it as written too (`_delta` passes text straight through).
- The finished run's `output` has each image tag under 5 MB replaced with
  `![image](data:image/png;base64,…)`. Hermit only uses that text for the inbox preview and a call's spoken
  reply, so today a reply with an image can put megabytes of base64 into a preview.

The brief says `ChatModel.split` hides `MEDIA:` lines. It doesn't: `split` only handles the `[Attached: …]`
notes on messages the owner sends. Nothing in the app, bridge or plugin mentions `MEDIA:`. A bot's
`MEDIA:/path/chart.png` shows as that raw text, and isn't even a link, because `FileLinks.barePath` refuses a
path that follows a colon.

**Cron and `hermes send`.** A cron job delivered to a Bot Chat arrives as a hidden user turn
(`[Cronjob "name" output — …]` plus the output), and the bot's reply is what the owner sees. So an image shows
only if the bot's reply names it. `hermes send` has no Bot Chat target on this install; it reaches Hermit only
through a bot's turn in the same way.

**File links.** `AutoLinks.display` runs `FileLinks.link` when Integrations → Files is on. A full path in
running text, or a path or name alone in backticks, becomes a `hermit-file:` link (images included). A tap
goes to `ChatView.open` or `FilePresenter.show`, which opens `LinkedFileView`. That fetches
`GET /files?profile=&path=` and shows text itself and everything else in QuickLook, with Share.

**What the bridge serves.** `bot_file` and `bot_file_allowed`: a file inside that bot's own folder, no hidden
parts, none of Hermes's machinery folders, not another bot's folder, a listed type (png, jpg, jpeg, gif, webp
and heic among them), at most 25 MB. A bare name finds the newest file of that name in the folder. This is
narrower than Hermes's own rule, which delivers any file outside a denylist.

**Card images.** A card's `image` block takes an `https` url or a bot's face. The app draws it with
`AsyncImage`. The plugin refuses anything else.

**Markdown images.** `![alt](url)` goes through `AttributedString(markdown:)`, which shows the alt text only.

**How a message is drawn.** `MarkdownDocument` parses text into blocks, off the main thread. For finished
messages `MessageRendering.render` turns blocks into segments, works out every height before anything is
drawn, and caches the result by text, column and text size; `MessageCell` (UIKit) places the segments and
`TranscriptLayout` trusts the height. The streaming reply, folded replies and other screens use SwiftUI's
`MarkdownText` over the same blocks.

## Design

One parser, one size table, one image store, two thin views (UIKit and SwiftUI) over the same layout maths.

### Finding the images: `MessageMedia` (new, `Hermit/Core`)

A pure function from a message's text to its text without the tags plus an ordered list of images. It runs
inside `MarkdownDocument.parse`, so live text, reloaded history and every screen agree.

| Written by the bot | Text shows | Image |
| --- | --- | --- |
| `MEDIA:/full/path/shot.png` (also `~/…`, in backticks or quotes, several on a line) | the tag is removed | yes |
| `MEDIA:` with a document, audio or other type | a file link in its place, as a named path gets today | no |
| A full path in text, or a path or name in backticks, ending png, jpg, jpeg, gif, webp or heic | the link stays, as today | yes, under that paragraph |
| `![alt](https://…)` | removed | yes, alt is its accessibility label |
| `![alt](/full/path.png)` and `![alt](<path with spaces.png>)` | removed | yes |
| `![image](data:image/…;base64,…)`, which only Hermes's own rewrite produces | removed | no: the stored reply carries the `MEDIA:` tag, which is what's drawn |
| `[[audio_as_voice]]`, `[[as_document]]` | removed | |
| Anything inside a code block, or `MEDIA:` inside inline code that isn't the whole span | untouched | no |
| `http:`, `file:` and every other scheme | untouched (alt text, as today) | no |

A new block, `MarkdownDocument.Block.media([MessageMedia.Item])`, sits where the images were named. Neighbouring
ones merge and a path named twice appears once. `MessageMedia.plain(_:)` gives the text with tags and data
URLs gone, for previews, the spoken reply, Copy and Reply.

While a reply streams, a last line that is still a half-typed `MEDIA:` tag or image link is held back
(`StreamingMarkdown.tidied`), as Hermes's own stream consumer does, so a path never flashes up.

### Where the bytes come from: `MediaStore` (new)

- A local path goes through `HermesAPI.file(_:)`, the same `/files` call a file link makes, with the chat's
  bot. The bridge's rules are untouched, and Integrations → Files off means no local images, as it means no
  file links.
- An `https` URL loads directly with an ephemeral `URLSession`: no cookies, 25 MB cap, images only.
- Decoding is `CGImageSourceCreateThumbnailAtIndex` in a detached task, to the widest a bubble gets times the
  screen scale. The full-size bitmap is never made, on any thread.
- Decoded thumbnails live in an `NSCache` with a byte limit (about 48 MB). Thumbnails are also written to
  Caches (`chat-media/`, complete file protection, trimmed to about 150 MB, cleared on unpair), so reopening
  a chat fetches nothing. At most three fetches run at once, and one in flight is shared.
- A GIF within limits (8 MB, 150 frames, 48 MB decoded) has its frames downsampled the same way and plays in
  the bubble. Past those it shows its first frame with a GIF mark and plays in the viewer.

### Height without a jump: `MediaSizes` (new)

The transcript needs a row's height before the image exists.

- `MediaSizes` maps an image to its pixel size. It is kept in memory and on disk, and `MessageRendering.render`
  reads it from any thread. A known image is laid out at its real shape the first time, on every later open.
- An image never seen before gets a placeholder of a fixed shape (4:3 at the bubble's width, capped).
  When its size arrives the row is measured again once, moving the scroll by the same amount if the row is
  above the screen and staying pinned if the chat is at its end. `TranscriptLayout` already corrects rows
  this way.
- For a new reply this correction mostly never shows: the streaming row draws the image as soon as its line
  completes, that row grows as it streams anyway, and by the time the finished reply replaces it the size is
  known. `ChatModel.load` also asks for the sizes of the newest rows' images as it builds them, without
  waiting.
- An image that can't be had (outside the bot's folder, missing, too big, Files off) settles to a one-line
  tile with its name, and a tap shows the bridge's own explanation through the usual file viewer.

### Several images: `MediaLayout` (new, pure)

One function from the images' sizes and the width to frames, used by both views and by the height pass.

- One: the bubble's text width, real shape, at most 320 points tall (a tall image narrows instead).
- Two: side by side, cropped to fill equal tiles.
- Three or more: a two-column grid of equal tiles (three columns in the wide column on iPad and Mac), six at
  most, the last one marked "+N".

### Drawing

- `MessageRendering.Segment.media` with its frames; `MediaGalleryView` (UIKit) in `MessageCell`, which shows a
  fill, then the thumbnail with a short fade. A tap inside the gallery opens the viewer and never starts a
  reply swipe or the text's link handling.
- `MediaGallery` (SwiftUI) for the `.media` block in `MarkdownText`: the streaming row, folded replies, and
  the other screens that show bot text.

### The viewer

Tapping an image opens it through what file links already use: `LinkedFileView` in QuickLook, which gives
pinch and double-tap zoom, Share with Save Image, and plays GIFs. A local path takes the existing
`hermit-file:` route unchanged. `LinkedFile` gains a remote `https` source, which `LinkedFileView` downloads
to the same temporary folder. One image opens at a time in this change (see open questions).

**Since replaced:** a tapped picture now opens in `MediaViewerController`, which pages through the message's
pictures. See "Pictures in messages" in `docs/ENGINEERING.md`. The file viewer remains for a picture that
can't be shown.

### The setting

Settings → Features → **Images in chat**, on by default, key `chat.inlineImages`: "Pictures a bot sends show
in its message". It is read in `MessageMedia`, where images are found, so off means the parser does nothing
and every screen is exactly as today, raw `MEDIA:` text included. Changing it clears the parse and layout
caches, as the Files switch does.

### Not in this change

- **Video.** The bridge doesn't serve mp4 or mov, and adding them widens what it serves. A `MEDIA:` video
  becomes a file link that says it can't be opened, as any unsupported file does.
- **Card image blocks with a local path.** A plugin and card schema change of its own.
- **Images in a cron job's hidden turn.** Only the bot's reply is shown.

## Files

App, new: `Core/MessageMedia.swift`, `Core/MediaStore.swift` (store and `MediaSizes`), `Core/MediaLayout.swift`,
`Views/MediaGallery.swift` (both views).

App, changed: `MarkdownDocument.swift` (the block), `MessageRendering.swift` (segment, height, forgetting one
message's layout), `MessageCell.swift` (the view and its taps), `ChatTranscript.swift` (re-measure when a size
arrives), `MarkdownText.swift` (the block, and holding back a half-typed tag), `ChatModel.swift` (clean
previews and spoken text, ask for sizes on load), `ChatView.swift` (open a remote image), `LinkedFileView.swift`
and `FilePresenter.swift` (remote source), `SettingsSections.swift` (the switch), `AutoLinks.swift` (refresh),
`AppStore.swift` (clear the cache on unpair), `DemoFixtures.swift` (a demo reply with a picture),
`WhatsNew.swift` is left for the release PR.

Tests, new: `MessageMediaTests`, `MediaLayoutTests`, `MediaStoreTests` (downsampling, GIF limits, size table),
plus cases in `MarkdownDocumentTests`, `MessageRenderingTests`, `StreamingTests`.

Bridge: one small change, `plain_text` drops `MEDIA:` tags, the two flags and data-URL images, so a
notification never reads `MEDIA:/Users/…`, and reads "Sent a picture" when that was the whole reply. With a
test in `bridge/test_bridge.py`. No change to what `/files` serves.

Plugin: one line in `PHONE_GUIDE` telling a bot how to show a picture (`MEDIA:` and a full path on its own
line, the file inside its own folder), with the version raised to 0.75.9. The API server gives bots no such
hint, unlike Telegram and Slack.

**The app half works with the bridge that's installed now.** The notification wording and the bots' guidance
need `scripts/publish-bridge.sh` and the Mac to update, which I won't run.

Docs: `README.md` (the feature and its switch), `docs/ENGINEERING.md` (a section on images: the three forms
Hermes produces, sizes before pixels, the traps), `docs/STATUS.md` (what was tested where).

## Testing

- **Unit, written first:** every row of the table above, including paths with spaces, tags in code, a tag
  glued to prose, duplicates, and the setting off returning the text untouched; streaming fed a few letters at
  a time gives the same blocks as the whole reply; `MediaLayout` for one, two, three and nine images at phone
  and wide widths; a message's height with known and unknown sizes; downsampling never returns a bitmap past
  the limit; GIF frame limits.
- **Bridge:** `plain_text` cases. `/files` access for images is already covered and stays as is; I'll add
  cases only if a gap shows (an image outside the folder is refused, a symlink out is refused).
- **Real Hermes:** a turn in Family's Bot Chat (told to contact no one) for each form: a `MEDIA:` line, a
  named path, a markdown image with a path and one with `https`, a GIF, and five images at once, using files
  put in that bot's own folder. I'll confirm the stored row, the streamed text and the run's `output` match
  what the source says, and report which were seen live.
- **Simulator (iPhone):** screenshots of each of those live and again after a relaunch, of the setting off,
  of an image outside the folder, and of the viewer. A screen recording of a reply ending with an image,
  with frame differences, to show the swap doesn't jump.
- **Scrolling:** the same chat scrolled by script before and after, with Settings → Show scrolling stats, on
  the simulator; on the phone with `scripts/dev.sh stats` before and after if it is reachable. Numbers reported.
- **Mac app and iPad simulator:** the same chat at a wide column, with real data.
- **Phone:** Hermit Dev with `scripts/dev.sh` if the phone is on home Wi-Fi and unlocked; otherwise said plainly.
- `scripts/preflight.sh`, then `scripts/clean.sh`.

## Risks

- **A height correction that shows.** Only for an image never seen on this device, in a row on screen, in a
  chat that isn't streaming. Measured with the recording above; the fallback is a fixed-shape tile.
- **Memory.** Bounded by the cache's byte limit and the GIF limits, and checked in Instruments' allocations on
  a chat with many images.
- **The text and its taps.** The gallery is a segment of its own, so `TextLayout` and link taps are untouched.
- **Matching Hermes's tag rule.** Its regex has grown many special cases. I'll port the rule's core (opening
  characters, wrappers, known endings, code masking) and test it against the tags stored on this Mac, read-only.
- **Remote images** tell their host the device's address when a message is drawn, as a card's image block
  already does. The switch turns it off with everything else.

## Open questions

1. **Images outside the bot's folder.** Real `MEDIA:` tags stored on this Mac point at `/tmp/…`, a shared
   scratch folder and other bots' folders as well as the bot's own. Under today's bridge rule those won't
   show, which is likely to include screenshots a Claude Code session leaves in its own worktree. This plan
   keeps the rule, as asked, and shows a named tile. If you want them shown, the narrow way is a list of
   extra folders in Integrations, images only, decided by the owner. That is a bridge change and a publish,
   and I'd do it as a separate PR. Keep the rule for now?
2. **One image at a time in the viewer**, through QuickLook, or swiping between a message's images with the
   existing `PhotoViewer`? The first reuses the file viewer and plays GIFs; the second pages but needs its
   own GIF and full-size handling. I recommend the first now.
3. **The bridge and plugin lines** (notification wording, guidance for bots): include them in this PR, to be
   published when you choose, or leave this PR app-only?
4. **Local images when Integrations → Files is off:** not shown, since they are files from the Mac. Agreed?
