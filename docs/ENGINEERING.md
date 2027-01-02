# Engineering notes

Why things are built the way they are, and the traps already hit. Check here before changing these areas.

## Settings

- The order is who can do what first: Connection, Devices, the plugin, Notifications and privacy, Integrations. Then
  bots, cards, features, voice and looks.
- A group's footer says who it's for. `Integrations.shared` is the list that goes to every device; any other switch is
  this device's own, and says so in its subtitle when it sits in a shared group.
- Say a model "may be online" wherever text leaves for one Hermes picks, and never that something "stays on the Mac"
  unless the code can't send it on.
- **Switches the computer keeps go through `SavedChoices`** (Watching, Tidings, Inbox summary, Find projects, the Android
  phone's bots). It shows a change at once and saves one at a time. Before, two quick taps went out together, each with
  its own idea of the list, and a failed save put back everything since. Now each save is built on what the computer last
  confirmed, and a failed one takes back only itself. Build a list inside the change, never before it.
- A list of bots comes from `AppStore.profiles(also:)`: one row for each bot, named for its main chat, plus any the
  computer says has access that isn't on this device, so it can be switched off.
- **The inbox summary's empty list means none (bridge 0.75.70).** With nothing chosen in Tidings either, it used to read
  every bot. Turning it on now keeps the list shown.
- Tips and Get more open a page, or a heading (`isHeading`), through `SettingsPage`. `HERMES_SCREEN=settings-devices` (or `integrations`,
  `summaries`, `projects`, `liveActivities`) does the same in a debug build.
- Devices shows a terminal permission a device holds even with Terminal off, so it can be taken back.

## Private HTTP connections

- `ServerAddress` validates supported schemes and private HTTP host forms, rejects URL credentials,
  query/fragment and invalid ports, and requires an approved HTTP origin before pairing sends any request.
  `PairView` scopes the opt-in to that origin. The successfully paired URL persists the transport choice;
  there is no global allow-HTTP switch. A claimed endpoint cannot downgrade HTTPS or change an HTTP origin.
- Setup replies parse explicit HTTP as well as HTTPS. Bare addresses still default to HTTPS, including
  the existing 8444 default for HTTPS Tailscale names. Explicit HTTP preserves its port (or default 80).
- App and share-extension ATS settings allow only local networking and named private/Tailscale exceptions;
  there is no `NSAllowsArbitraryLoads`. HTTPS certificate checks remain enabled. The App Store justification
  is connecting to user-managed private servers after an explicit per-server choice.
- `ServerTransport` is shared by pairing, authenticated API requests/streams, terminal, bot browser and
  share uploads. Its redirect delegate permits same-origin redirects only, avoiding credential/body
  forwarding to a different host or port and HTTPS downgrade. Cross-origin proxy redirects are handed to
  the existing interactive sign-in flow rather than followed with server credentials.
- A hostname/IP category does not prove that traffic actually traverses a VPN. The pairing UI explains
  that HTTP relies on the network. Code-free proxy pairing remains HTTPS-only.
- Dashboard setup uses the same private-host validation and origin-scoped HTTP consent. Password and
  ticket requests use a fresh ephemeral session that rejects all redirects. HTTP maps to `ws`, HTTPS to
  `wss`, preserving the dashboard path prefix. RPC requests are text JSON frames, as Hermes expects.
- The address a bot reports is only its word, and the pairing code and every later chat go there. `isSameServer` lets it through when
  it's the dashboard's own host or the same tailnet. Any `.ts.net` name isn't enough, since Funnel makes one public.
- Returned HTTP pairing addresses are validated before any claim. A different origin requires separate
  consent; the UI only dismisses after pairing succeeds, not when setup pauses for that consent. Every
  retry clears the prior output, session ID, approvals and dashboard cookies. Socket errors point to
  dashboard reachability/WebSocket proxy support and the setup-prompt fallback.
- **Approvals during setup** come two ways, and `DashboardSetup` answers each the way it came:
  - Hermes's gateway, which the dashboard passes the socket to since 1.0: an `approval.request` event with a `prompt_id`, answered
    with that and its `execution_generation`. `approval.settled` ends it.
  - The dashboard's own chats, since 0.21.3 and with `dashboard.sessions: legacy`: a JSON-RPC request named `approval`, answered as a
    response. `request.cancel` ends it. Hermes withdraws one at once unless the app sent `client.capabilities`.
  - An `approval.request` with no `prompt_id` is from before 0.21.3. Hermit's plugin needs 0.21.5, so it's denied and setup says to
    update Hermes.
  - Only an ordinary command on the dashboard's own computer is offered (`canOffer`), and everything else is denied. Hermes sums up
    the rest in a way that hides things: for computer use, `set_value` without the value. From 1.1 only commands carry `runs_on`, and
    it must be `local`. In 0.21.5 `pattern_keys` names the rule instead: those for commands are written as words or start `tirith:`.
    The gateway in 1.0 sends neither, so a command it flags is denied there and setup says so when the bot's turn ends. The two
    install commands aren't flagged by 0.21.5 or 1.1.2.
  - 0.21.5 doesn't say where a command runs, so one for another machine looks like any other there.
  - The dashboard takes an app that sends `cols`, or a prompt without a `submission_id`, for an old one, and translates its approvals
    without their jobs. The dashboard's own chats refuse a prompt that has a `submission_id`. So it's sent only when `gateway.ready`
    says `session_authority`.
  - A request for a window or the like gets error 4404, "not here", which leaves it to another app with the chat open. Hermes says
    it knows that code with `declines_not_shown`. Without it any error ends the request for everyone, so Hermit stays quiet.
  - A question, a password, a secret, a connection to approve or `session.replay_gap` (Hermes stopped sending the chat, though the
    socket is open) ends setup at once with what to do next.
  - **Known gap:** with `dashboard.sessions: legacy`, if someone answers the same setup chat in another window, Hermes doesn't tell
    Hermit. That card stays in front until it's answered, and the answer goes nowhere. The next one then shows.
- **Pairing details during setup** are read from a tool's result or the bot's message in that chat, never from a request, what a tool
  was given or another chat. The tool's result matters, since setup's restart can end the turn before the bot replies. The
  address must come before the code in the same output.
- **Closing the sign-in screen** cancels setup, which closes the socket. A claim already on its way finishes, because the code works once.
- Opt-in integration tests use `scripts/test-dashboard-server.py` and
  `TEST_RUNNER_HERMIT_TEST_DASHBOARD_BASE=http://127.0.0.1:8670`. The fixture accepts only text frames,
  requires the login cookie and ticket, asks for approvals in each of the ways above and emits synthetic pairing results.

## Search and decisions

- `MessageSearch` owns the normalized query, results and phase. A generation check prevents an older
  request from replacing a newer query even when transport ignores cancellation. Failures stay distinct
  from successful empty results, and chat-name matches suppress the empty-search message.
- `CardChoices` fits short choices inline and opens long rows in a scrollable sheet. Buttons retain a
  44-point minimum height and wrap in the sheet. The tray's chevron only changes its local presentation;
  the separate X opens confirmation directly, with a 44-point target and an explicit accessibility
  label. `Decisions.confirmDismissalKey` is a device-local preference, defaulting to true in both
  Settings and `RequestDismissButton`. Turning it off makes dismissal one tap. Waiting on You, the
  chat tray and project/area decks share the control. Dismissal syncs across devices; the backend
  has no reopen operation.
- **A card's day** (`due`, bridge 0.75.31) is the bot's to give and the owner's to change. `DecisionStore` works out
  `held` for each record, and `session_counts` leaves held cards out, so the inbox, notifications, the overview and
  project counts agree without each asking. `session_cards` has them all: use it where a held card still matters, as
  settling from Gmail does. The bridge sends them as `upcoming`, apart from `needs`, so an app from before never shows
  one as waiting; an older bridge sends no `upcoming`, and the app then hides the clock.
- The owner's move lives in its own table, not on the card. Written into the card, it would change the fingerprint and
  make the transcript's copy a conflicting revision. It holds until the bot gives a different day, so a refreshed card
  doesn't hide what was brought back, and a bot asked in chat to push something to Monday still can.
- A held card counts as an item's card in `prepare_actions`, or prep would ask for the same draft again. The day is
  never read from a card's text: most dates there are for something else, such as a call the draft proposes.
- Cards from before durable decisions leave Waiting on You after a week, so those can't be put off further than that.

## Chat

- **Bot Chat is the conversation.** Main bots use each profile's canonical Bot Chat, found with
  `/api/sessions?title=Bot%20Chat&include_hidden=1`, so history is shared with Desktop. Turns go through
  `/v1/runs`, and messages load with `?order=latest&limit=`.
- **A main bot can leave its Bot Chat** from the session pills, or with New Conversation. `pickedSession`
  marks it, and `followsBotChat` is what the Bot Chat lookups check: the chat's load, the inbox refresh
  every five minutes, and `isViewing`, which keeps notifications quiet. Leave any of them on `usesBotChat`
  and the chat jumps back to the Bot Chat in the middle of reading. A tapped notification opens the session it
  came from (`pendingOpen`), and `open(session:)` treats the Bot Chat's own id as a request to go back.
  Pills are fetched from 100 sessions, because routine runs fill most of a profile's 40 newest sessions.
- **Only the Bot Chat follows the live feed.** A session moved off the Bot Chat streams through its run's own
  events, like a side chat. With the live feed too, every word arrived twice and the reply came out
  interleaved ("Ready.Ready. This This is").
- **The chat starts below the measured header stack**: the header, a call's bar, the pinned line and the
  session pills. It used a fixed 70 points for the header alone, so the first message in a short chat sat
  under the pinned line and the pills.
- **The terminal runs on the Mac.** The bridge starts `ssh`, `mosh`, a login shell or `tmux` in a pty, keeps
  the last megabyte of output with a running offset, and streams it as server-sent events from any offset, so
  a phone that reconnects asks for exactly what it missed. Typing goes up as POSTs, sent one at a time in
  order by each tab. Traps: the child needs `TIOCSCTTY` after `setsid` or ssh has no controlling terminal; the
  child's environment is built from scratch, since the bridge's own holds keys; launchd's `PATH` lacks
  Homebrew, so programs are looked up in `TERMINAL_PATH`, and the far end's non-login shell lacks it too, so
  `REMOTE_PATH` goes before `mosh-server` and the multiplexer there ("mosh-server: command not found"); host, user and tmux names are checked against
  strict patterns and passed as arguments, never through a shell. Only device keys open it
  (`terminal_allowed`), with the `terminal` switch on. Sessions live in the bridge process, so restarting
  the bridge ends them, but tmux sessions survive. SwiftTerm is pinned to 1.10.1, the last release without
  a build-tool plugin, which would need plugin trust in every build script and in CI.
- **What's New** shows once after an update, on Home, from `WhatsNew.releases` (build numbers, newest last).
  `whatsNew.seenBuild` remembers the build last seen. A fresh install sees nothing; an update from before
  the screen existed counts from the build just before this one, so it still sees this build's notes.
- **Keys that don't arrive.** `TerminalOutbox` sends one request at a time, in order. When one fails, what was
  waiting is dropped, and so is anything typed without a 1.5 second pause after it: the end of a command whose
  start was lost is a different command. Nothing is sent again by itself, since the lost request may have
  arrived. The screen says "Not connected" until a key gets through.
- **Who gets a shell.** Every holder of a device key could open the terminal, and device keys are easy to
  get: `/pair/new` takes any device key or the default bot's, so a bot can be asked for a pairing code, and
  `/access/enroll` trades a profile key for a device key. So the terminal is allowed per device
  (`"terminal": true` in `access.json`), set by `/access/terminal` from a device already allowed. The first
  is set at the computer, by `hermes hermit setup --terminal` (`allow_device_here`), which wants someone
  typing. It used to be the first device to ask, for itself, while none was allowed, and a review showed two
  ways to that state for a device nobody chose: getting there before the owner, and pairing enough devices
  that `DEVICES_KEPT` dropped the owner's phone. So `new_device` never drops an allowed device, and "none
  allowed" opens nothing. Any later per-device allowance should follow the same three rules, and use the same
  code: `ALLOWANCES` lists them, and "computer" below is the second. Bots run as the
  same user and already have a shell, so this guards against a device, not against them. Each open is logged with the device's name and pushed to every
  device (`announce_terminal`). Plain shells idle for 12 hours close (`terminal_reaper`, every 10 minutes).
- **Who gets the computer.** The screen, the Android phone, the bot browser, saved logins and turning on Watching's switches
  used to take a device key alone, which is as easy to come by as above. They take the "computer" allowance now
  (`computer_refusal`), set by `/access/computer` or `hermes hermit setup --computer`. A device allowed the
  terminal has it too, since a shell reaches all of it, so an owner with the terminal set up notices nothing.
  - "mail" is the third allowance: every way to send as the owner (`/mail/send`, `/calendar/invite` and a project draft's Send)
    asks `sending_refusal` first, and a new way has to as well. A device key alone isn't enough, since any bot's key can be
    traded for one at `/access/enroll`. `settle_mail_allowance` gave it once to devices that already had keys, so an update
    took nothing away. A new install starts with none.
  - The switches in `GUARDED_INTEGRATIONS` are turned on only by a device allowed what they open, or any key
    could undo the owner's choice. The rest of that request is saved before the 403. Off works from any key.
  - The allowance is checked before the switch, since a device that isn't allowed can't turn the switch on, and
    each refusal says how to be allowed: from a device that is, or by the command when there's none or it's lost.
  - An older app shows the refusal where it shows any error. Its login list swallows errors, so
    `/browser/logins` answers a device that isn't allowed with no logins and the refusal as its `note`.
  - `announce_device` tells every registered device when a key is made. The tests swap `device_notice` out, or
    they'd notify the owner's real devices.
  - Not covered: the watch guide and `/device/data` still take what they did. Allowing a mini app's server takes a device's own key,
    since its bot writes the program.
- **Who loosens a bot's guards.** Any key could send `/approvals off` or `/yolo` through the bridge, or answer "always". Those take
  the computer allowance now (`safety_refusal`).
  - Slash commands go by a list of what's safe, `SAFE_COMMANDS`, with a test of the arguments where a command both reads and
    changes. Names go through Hermes's own `resolve_command`, so its aliases and spellings lead to the same answer. What isn't on
    the list takes the allowance, and so does everything when Hermes can't be asked. A new everyday command in Hermes has to be added.
  - Less obvious ones left out: `/goal gate` holds a shell command, `/model --runtime` changes what guards the model's
    commands, `/pause stop` lifts a pause, and `/memory approve` lets through what a bot was made to ask for. `/loop 5m /yolo` has
    Hermes run the command itself later, so a loop with any word starting with a slash is refused, a path such as `/tmp` too.
  - `/approve` is refused for everyone while an approval lists several jobs, since typed it schedules them all.
  - A name that isn't Hermes's may be a skill, which only hands back text to send, or a shortcut or plugin, which can do anything.
    Hermes's catalog tells them apart, and a name that's both counts as the second, since Hermes runs those first.
  - Messages and steers that start with a slash aren't commands: Hermes marks text from its API as literal.
  - `offered_answers` takes Always Allow out of what the app is given, so an older app doesn't offer it either. Notifications, widgets
    and Live Activities only ever offered Allow once and Deny.
  - `hermes_proxy` passes on any read, and only the changes in `PROXY_CHANGES`. The path is unescaped, checked and written again
    (`proxy_path`), and so is an approval's JSON, or Hermes could read something else in it: a body marked UTF-7 can hold a second "choice".
  - Any device's own key removes any device, so a stolen phone can be cut off with an ordinary tablet. A bot's key can't, but while
    it can be traded for a device key, that one can. It gains nothing by it: a first allowance is given only at the computer. Any
    device may turn **Only these devices** on, and one with Computer on turns it off.
  - Pairing more bots on the same server keeps the key this device holds (`AppStore.pair`), since its allowances go with the key,
    and gives the new one back. If that fails, an unused entry stays in the list.
  - **What this doesn't stop.** A bot's key still answers "once" and "this chat", since an older app answers with the same key. At
    Hermes's own address it can answer "always" on its bot's runs, and a program running as the owner can open Hermes's socket
    as the bridge does, or edit `config.yaml` and `access.json`. Only Hermes, or a separate user, could stop those.
  - **Known and left.** A skill that runs shell commands as it loads does so for any caller, if `skills.inline_shell` is on in Hermes
    (it's off by default). A loop saved earlier with a slash command keeps firing. After an allowance changes, an open chat
    suggests the old list of commands until it's reopened, though what runs is right at once. Build 60 can leave an unused entry in
    Devices when moving to its own key fails, since it tries to remove it with a shared key.
- **herdr and images.** herdr re-sends a pane's images to the outer terminal as kitty graphics: raw pixels
  (`a=t,f=32`), then a placement at the cursor (`a=p` with columns, rows and `C=1`). It does so without
  checking `TERM_PROGRAM`, and SwiftTerm 1.10.1 draws all of that, along with sixel and iTerm2 images. Agent
  counts come from `herdr [--session name] api snapshot`, read by the bridge every five seconds while the
  sheet is open, for herdr on the Mac only. Test with a herdr session of your own name, never `default`: a
  second client attaching resizes the owner's panes.
- **Touch in programs that want the mouse.** SwiftTerm 1.10.1 on iOS reports a tap as the middle button and a
  drag as middle-button motion, so herdr ignored both. `allowMouseReporting` is off, and `TerminalTab` sends a
  left click for a tap and a scroll-wheel step per line of a swipe, only while `mouseMode` isn't `.off`. In a
  plain shell SwiftTerm's own scrollback, selection and keyboard taps are unchanged. Cell size is worked out
  as SwiftTerm does: the height of ascender to descender plus leading, the width of "W".
- **Pasting a picture into a session** works the way herdr's own image paste does: the bridge puts the PNG on
  the Mac's clipboard with `osascript` (as `«class PNGf»`) and writes Ctrl+V (`0x16`) to the pty. Claude Code
  reads an image from the clipboard on Ctrl+V, and herdr bridges a clipboard image to the remote server for
  `herdr --remote`. The app sends PNG only, at most 2000 points on a side; the bridge takes up to 12 MB.
- **Archiving is Hermes's own flag** (`PATCH /api/sessions/{id}` with `archived`), so Desktop agrees. The
  gateway's list leaves archived sessions out and has no way to include them, so the bridge's
  `/sessions/archived` reads them from `state.db` for the More list. Sessions archived on a phone before
  this are archived in Hermes the next time the pills load (`moveLocalArchive`).
- **Search opens old messages where they are.** The bridge searches every session but routine runs, and only
  plain messages: hidden turns and notifications match but never show, so they can't be opened. Each hit
  carries `newer`, the count of messages after it, with compacted rows counted and rewound ones left out,
  which matches Hermes's offsets when `include_compacted=true`. `reveal` fetches pages of 500 back from the
  loaded rows to that point (5,000 at most) and keeps them one unbroken run, so later replies merge as usual.
  Two traps: the chat's own first load could finish after the older pages and replace them, so a full
  reload keeps loaded rows older than its own; and a jump starts at the end, so the first scroll callback
  read as "back at the end" and pinned the list there. `seekingUntil` ignores that for a second, and the
  opening settle skips the end while a search result opens.
- **Hermes refuses a session title that's already used** (400, `invalid_title`, "already in use"). A new
  session is named after the first line of its first message, and gets the date and time added when that's
  taken too. Named after the bot, every new session after the first one failed.
- **The list is a `UICollectionView`** (`ChatTranscript`) with its own layout and heights known in advance.
  SwiftUI's lazy stack blanked out and lost text, and a plain stack had to build every row.
- **Message text is laid out once, in `TextLayout`,** away from the main thread. That one layout gives the
  bubble its height and is what `MessageTextView` paints, in strips near the screen. Don't put a
  `UITextView` back in a message: it laid the text out a second time on the main thread while scrolling,
  and with TextKit 2 its paragraphs shifted and overlapped mid-scroll.
- **Code blocks wrap, and their height comes from `MessageRendering.codeText` at `codeWidth`.** The block
  view draws the same string at the same width, so change both together. The copy button has a column of its
  own (`codeButtonGutter`). Sideways scrolling left long commands running off the bubble and under the button.
  Inline code carries `MessageRendering.inlineCode`, and a tap on it copies it (`TextLayout.code(at:)`).
- **Measure scrolling with Settings, Show scrolling stats.** It shows open time, refresh rate and late
  frames at the top of a chat. Tap the line to copy it. Compare before and after on a real phone.
  Hermit Dev logs the same numbers for every chat opened, and `scripts/dev.sh stats` prints them. Check
  the Mac's load first: with other projects' test suites running, the simulator and the bridge both crawl,
  and that has been mistaken for a regression in the app.
- **Scroll distance:** use `geometry.visibleRect.maxY`. `containerSize` already excludes insets, so adding
  them counted twice and left the jump arrow stuck on at the bottom. Two reasoned fixes failed here before
  anyone measured it.
- **Streaming:** tokens reach the phone in bursts, so the app reveals text at a steady pace, described
  under "How a reply streams". A turn guard stops late events from an old turn creating stray bubbles.
- **Sending while a bot works** queues, steers or interrupts, by the owner's setting (`BusySend`). Steer
  and redirect go through the bridge's `/controls/correct`.
- **Lines the Mac doesn't have yet:** a reload builds the chat from the Mac's rows alone, so a queued message, one
  just steered in, one uploading, one that failed and the half of a stopped reply all used to vanish when a turn
  ended. Each is an `UnsavedLine` in `ChatModel.unsaved`, and `UnsavedLine.merge` puts them back on every reload
  until their own rows arrive. Add a local bubble with `show` or `add`, never by appending to `lines`. A row is
  matched by its words, only among rows that weren't there when the message was handed over, and a row is used
  once, so the same words sent twice keep both bubbles. Several steers can share one row, a card call's row is
  `withheldPrompt`, and a message Hermes reworded goes once its turn has been answered. A message still waiting
  matches nothing, since the Mac has never had it.
- **Messages below the live row:** what the bot hasn't read yet is drawn under the reply it's writing
  (`linesBelowLive`), where its row will be. Above it, the finished reply changed places with it. A steer moves up
  after the step that was running when it arrived, and an accepted interrupt moves up at once, with what the reply
  had said committed above it, the order Hermes saves.
- **A stopped reply** may be saved by Hermes after the reload that follows the stop, so `run()` keeps what was on
  screen as an unsaved line first. A finished reply whose reload failed stays the same way.
- **A steer that came too late:** a run's end can carry `pending_steer`, and `sendLateSteer` sends it once as the
  next turn. By Hermes's code a Bot Chat run doesn't carry it: the gateway answers the leftover itself, in the same
  run. It's for a Hermes that runs the agent directly, and hasn't been seen from a real one.
- **A card's mark comes off if its answer never went.** The Mac hears the card is dealt with (`/inbox/close`) only
  once the turn has started or the steer was accepted, since nothing reopens a closed card.
- **The box** is `ChatModel.composer`, one for each session and in memory only. The transcript must never read it, or
  every keystroke would redraw the chat. A failed upload, a refused edit and a command with no session go back
  through `giveBack`, ahead of anything typed since. Capture the composer before an await: another session may be
  open after it.
- **Replying to a message** is a leftward drag, since a rightward one goes back to the inbox. The quote
  travels as a hidden `replyPrefix` line, and a Tidings quote starts with `tidingQuotePrefix`.
- **Composer:** `ComposerField` is a native text view, because SwiftUI's field kept sent text.
- **Hidden message text:** `ChatModel.split` hides everything agent-only. That covers attachment lines, the
  `finalDraftMarker` and `alreadySentMarker` blocks, and the `[Spoken summary]` tag that `clean` removes.
  Hermes saves a steer inside an `[OUT-OF-BAND USER MESSAGE …]` wrapper, which `SteerText.words` takes off
  wherever a row becomes text. It knows the opening line by its start, since the wording has changed before.
  Add new agent-only text the same way, and test it after a reload as well as live.
- **Image messages** use a plain instruction with hidden lines. An earlier wording was read by the agent
  as a system notice.

- **Startup:** previews are cached in `summaries`, and each chat's last transcript in Caches through
  `ChatCache`, so Home and chats show at once and then update. Launch work runs in parallel, and nothing
  waits on groups, because the gateway's socket can stall for half a minute during a restart.
  The cached snapshot restores source rows and call records as well as display lines, so the first
  refresh can merge the newest 60 rows. A missing overlap still falls back to the full transcript.
  Check the session again after the disk read: switching chats must not install another session's cache.
  A shortcut call starts from saved context when available while this refresh runs; with no saved
  messages it still waits for the first load.
- **What's kept has a limit:** `ChatCache` holds the 50 chats saved last, trimmed when a new one is added.
  `PhotoCache.images` drops the pictures used longest ago past 150 MB drawn, and never a photo still on its
  way to the Mac (`local:`), which is the only copy.
- **Disconnecting leaves nothing from the chats** (`AppStore.forgetChats`): saved transcripts, pictures and
  files, groups, pins, what the widgets show, and every setting kept for one chat or card. A new setting of
  that kind, such as `answeredCards.<session>`, goes in `isFromChats` too, or it outlives the pairing.
  Preferences such as mutes and faces stay.
- **Projects pages:** `ProjectsView` is rebuilt each time Home switches between Chats and Projects, and its
  `@State` goes with it. So the Projects list and each area and project page are kept in `PageCache` (decoded
  in memory, raw in Caches) whenever they load, and the views start from it, then refresh. Responses from
  `/projects` posts update it too. Unpairing clears it.
- **Observable state:** never read and write the same `@Observable` collection in one expression, such as
  `inbox[x]?.unread = max(inbox[x]?.unread ?? 0, 1)`. That's an exclusivity conflict, and it crashed the app.

- **Pushes:** the bridge skips a push only when the app has said in the last 75 seconds that the chat is on
  screen. It used to skip when the phone held a live stream open, but iOS keeps that open after the phone
  locks, so locking to watch a Live Activity silenced the push.

- **Rows drawn by SwiftUI and the safe area:** a hosted row adds any safe area it overlaps to its own
  height. Cards, time separators and handoff rows grew by the status bar's height as they passed under it
  and by the composer's or keyboard's near the bottom, then shrank, so one card was measured eight times in
  a scroll and everything around it wobbled. `.ignoresSafeArea()` inside the row changes nothing. The list
  itself reports no safe area (`PinnedCollectionView.safeAreaInsets` is zero), since the chat screen
  already gives it its insets.
- **The live row at the end of a reply:** the finished reply and the streamed one change in one step, but
  the live row reports the streamed reply's height once more in that pass and corrects itself a pass later.
  Taking it made the list a whole reply too tall for a frame, so the reply left the screen and slid back
  over 0.4 seconds. `update()` sets the live row to a point when `ChatModel.liveIsBare`, and the layout
  refuses a height over 60 from that row while it's bare. `liveIsBare` is kept beside the values it's made
  from and isn't watched, so reading it doesn't redraw the chat for every word.
  With a message queued, the next turn starts in that same step, so the row is never bare. `liveIsShort` covers
  that: the row drops to a working line's height, and a taller report in the next 0.3 seconds is refused.
- **The chat screen's body is expensive:** it rebuilds the header, composer and transcript. Anything that
  depends on the inbox, which every poll replaces, goes in a small view of its own (`WaitingTray`,
  `AwayLine`). `updateUIView` returns at once when the rows, width, top and pending set are unchanged,
  because that body also runs on every keystroke.
- **A finished reply arrives ready:** `ChatModel.load` parses and lays out the newest rows off the main
  thread with `MessageRendering.warm`, using the column, size and colours the transcript last drew with
  (`MessageRendering.screen`).
- **Only a folded reply is a row of its own kind:** `keepsState` is true for cards and for replies that
  `CardEcho` folds. Every reply after a card used to be, each with a reuse kind of its own and a guessed
  height.
- **The keyboard:** when the list's bottom inset changes it pins to the end if following, and otherwise
  moves the offset by the same amount, so the messages rise with the keyboard wherever you are.
- **A card's field and the keyboard:** while a field inside a row has the keyboard, the composer and what
  sits above it step aside (`onRowEditing`), and the list moves so the card's bottom, where Send is, sits
  above the keyboard without the field going under the header. The composer rode up on the keyboard and
  covered Send, with Dictate over it. The list notices the field through UIKit's begin and end editing
  notifications for any text field inside it, so no card has to report its own focus. SwiftUI's
  `ScrollViewReader` in a card does nothing here, since the list is UIKit's.

## Name and affiliation

- Nous Research, which makes Hermes Agent and holds the HERMES AGENT mark, complained to Apple about the
  listing name "Hermit for Hermes" (Apple ref. APP288922-E, December 2026). The listing is now "Hermit: AI
  Agent Inbox" ("Hermit" alone is taken on the App Store), and its description names Hermes Agent once, as
  what Hermit works with, followed by a non-affiliation line. In the app, `IndependentNote` says the same at
  the bottom of Settings, Connection and the pairing screen. Don't brand anything new with "Hermes", and
  don't use names that echo "Hermes Agent" (the owner's reply to Nous committed to that).

## Cards

- A card is the JSON result of the `hermes_card` tool, so it survives reloads. `answeredCards.<session>` and
  `editedCards.<session>` in `UserDefaults` hold what happened to it, on that phone only.
- The plugin enforces content rules because agents ignored instructions alone: `INTERNAL_FIELDS` are
  dropped, labels are limited to 22 characters, and options can't mix with buttons. Errors are written so
  the model can correct itself.
- Bot Chat turns drop per-request instructions, so phone guidance rides on the U+2063 marker through
  `pre_llm_call`. A double marker means a call and adds the voice guide.
- `clarify` can't reach the phone from Bot Chat, so questions are cards with `option` actions.
- **Number tiles** (`MetricTiles`): each tile fills the row, and `fixedSize` keeps the row at the tallest one's
  height; without it the tiles take all the room they're offered. Labels are measured so a short one keeps the
  tallest one's room and the values share a line.
- Information cards (`CARD_GUIDE`, `info`): bots answered in prose unless something needed approving, because
  the guide asked a card only for drafts and questions and told them to lead with the answer and "a few short
  bullets". The guide now asks for a card when the answer is something to look at. Two traps came with it.
  Any card with a `message` button waited on the owner (`card_need`, `Decisions.asksSomething`), so every
  dashboard with a Refresh button would have sat in Waiting on You for a week: `info: true` makes a card's
  buttons offers, and both rules skip it. And any Mail card with a reply button was a draft (`isMailDraft`,
  kind "draft"), so "what I did in your inbox" came up editable and waited as "Draft ready": a draft is now
  mail addressed to someone (a To field or `mail`), and `info` is dropped only there, on a question, a text to
  send and a browser entry. Dropped quietly, since refusing cost a second model turn for a card that was
  otherwise right. An older app ignores `info` and reads the Mac's waiting list, so it agrees while the Mac is
  reachable.
- Promises (`PROMISE_GUIDE`): nothing wakes a bot after its reply, so a check it offers has to be scheduled in that turn.
  Left alone, a bot omits `deliver`, and Hermes then writes the result into the chat's history as a note: no turn, no push
  (`deliver_to_local_chat`). The guide asks for `bot-chat`, which is a real message, and for a repeat count, or a watch on
  a price ran for ever. It's sent whether or not Information cards is on. `scripts/promise-check.py` measures it.
- Routine results (`ROUTINE_GUIDE`): a routine's output is handed to the bot's chat with no app marker, so it
  got no guide at all. Over two weeks of the owner's bots, 60 of 322 such turns answered with a card and 128
  with three or more bullets. The guide rides on `routine_name(user_message)`, after the morning brief's veto,
  so the brief is still posted as written. It can't tell whether the owner reads the chat in Hermit: in
  another Hermes client the card is a tool result and the reply is one sentence, which is why the Information
  cards switch covers it. What the wording had to say: "only if the output itself needs the user's go-ahead"
  and "never invent a question to offer help" (a brief came back with "What should I do first?", which then
  waits a week and puts buttons on the notification), "each option says what it does in plain words" (options
  were "Approve P1"), and "if nothing needs the user's attention, send no card" (with the tool's new
  description alone, "All 42 checks passed" became a card). A reply that ends on a question card already puts
  its choices on the notification (`reply_push`), so a routine's decision can be answered from the lock screen.
  Cards a routine sends inside its own run are untouched: with `deliver: local` only waiting ones surface.
- Routines that keep running are quiet (`keeps_running`, `arrives_quietly`). The bridge reads the routine's job when its
  result arrives: no end means no push, and a one-off or a set number of runs does push, since somebody asked for it.
  Hermes removes a job after its last run, so a name with no job counts as one with an end. A question card pushes
  without the routine's name (`reply_push`), so it always gets through. The device sends `loud_routines`, the ones to
  push anyway. An app too old to send it says in its Settings that routines notify, so for it they still do.
- Tuning the guide: `scripts/card-reach-check.py --against <commit>`. What moved the numbers: "three or more
  bullets of facts is a card" (a person's details kept coming back as bullets), "don't only advise in prose"
  for a choice (a model asked "should we" gives its opinion and stops), and "send kind only for a saved design
  named in this message" (models invent a kind such as `hotel_comparison`). Hermes's default model can't be
  asked from the bundled Python on this Mac at the moment (the OpenAI client imports a Python 3.14
  `pydantic_core` under 3.11), so only Sonnet was measured.
- Blocks and kinds (HER-15): the plugin refuses an unknown block with a reason the model can act on, and the
  app decodes every block leniently (`CardBlock`), so a newer plugin's block is skipped rather than costing the
  card. `RichCard` lists its coding keys, so a new card key must be added there too, or it silently never
  arrives (blocks did exactly that on the first try).
- **Only a tapped calling button may run a connector.** A bot writes what its ordinary buttons, suggestions and drafts
  send, so any of them could hold a `[Card call: …]` nobody agreed to. `tapped_call` in the plugin acts only when the
  whole message is the button's label, the call and the app's mark, which is what build 60 sends too; an ordinary tap
  always has a note after it, so old cards and old apps are covered. `build_card` refuses a card that holds one. In the
  app, `ChatModel.withoutCalls` makes one plain words in every message but `runCardCall`'s, checked as it's sent, since
  a card's inputs can put one together only then. Notification answers and the share sheet do the same.
- Card calls (HER-17) run in the plugin's `pre_llm_call`, which may end a turn with `{"action": "block"}`
  and no inference. That turn is the bot's own, so Hermes's per-profile connector scope, lazy connections,
  trust gates and spend limits all apply, which a call from the bridge would have had to rebuild. The app
  sends `label` plus `[Card call: {"title", "label"}]`; the plugin finds the newest card with that title in
  `conversation_history` and runs only its `call` and `with`. The app asks before every one (`asksBeforeCall`) and doesn't
  read the card's `confirm`, which the plugin always sends as true for older apps. Where a tap only opens the card's
  chat, it asks there and not twice. Hermes stores the prompt as
  `[Message withheld: ...]`, which the app hides, and the block message as the reply. Every app message ends with
  the U+2063 marker, so the plugin strips it before matching the call line (0.37.0 missed taps because of it).
- Solo buttons (`solo: true`, optional `about`) run apart from the chat, so a stack of cards can be cleared
  without each tap waiting for the bot's turn. The app posts `/cards/solo` with only the session, card (the
  tool row's id) and label, plus what was typed; the bridge reads the button back from that bot's `state.db`
  and runs its message in `hermes -p <bot> chat --oneshot --source tool` (hidden from session lists, then
  archived). Up to four run at once; taps with the same `about` take turns. Results settle on the card
  (`SoloJob`), with Got it and Talk about this. 45 seconds after the last one settles, the bridge posts one
  `[Card results: {...}]` turn to the bot's session; the plugin answers it with the summary and no inference,
  so the bot knows later what was done. A 404 from an older bridge sends the tap to the chat as before. The
  gateway CLI path refuses `--run-budget`, so the bridge's own timeout bounds a run. Measured on Chief of
  Staff (2026-11-16): one tap 26 s; eight taps a second apart settled 49 s after the last tap, against 147 s
  one at a time. Side runs started without `GOG_KEYRING_PASSWORD` in their terminal env (the bot loads it, but
  commands see only names in `terminal.env_passthrough`), so each first gog call failed and the bot fetched it
  itself; one of the eight gave up. Listing it in the bot's `env_passthrough` fixes that, outside this repo.
- Taps never wait on a busy bot (`Triage.route`). With the bot free, a tap goes to its chat as always. While it
  works: a card from the running turn steers it; a simple choice (an option, a question card, or a label such as
  Approve, Skip, Later) is queued for when the turn ends, and so are a card's connector call and an edited
  card's own button (a call is never steered, since the plugin runs one only as a turn starts); anything that asks for work goes to a helper, the solo
  path above with `helper: true`, so the bridge accepts any button with a message unless the bot pinned it with
  `solo: false`. Taps about one project take turns (the card's `subject` is the helper's `about`). A helper the
  bridge refuses (Card helpers off, an older bridge) falls back to the queue, pinned so it can't loop. Waiting
  on You no longer greys its buttons while a bot works, and a card with a helper on it leaves the list until it
  fails. Settings → Cards → Card helpers, on by default, enforced in `start_solo`.
- Copy buttons (`copy`) stay on the device: `RichCardView.run` hands them to `CardCopy` before anything else. They have no
  `message`, which is what makes a card wait, so neither the bridge nor the app counts one. The plugin refuses text
  over the limit rather than cutting it, and text the finished card doesn't show in its body or a text block, apart from
  spacing. A markdown link counts as its words alone, since its address is hidden. An older app does nothing on a tap (the
  button has no message to send), so each app sends `can: ["copy"]` to `POST /devices` and the plugin refuses the
  button unless some entry in `devices.json` has it. Asking it of every entry (0.75.58) let an install nobody used hold
  copying back, and going by the newest entry isn't safe either: an app registers when it launches, not each time it's
  opened. An app without notifications never registers, so the plugin can't know about it.
- `{{input.x}}` is left alone when a kind is filled (`fill(..., tapped=False)`), so a template can carry it to the
  card. The app puts entered values into a message itself, but for a call it sends them in the tap's JSON and
  the plugin fills the bot's own `with` (`tapped=True`), after `take_inputs` keeps only plain values.
- A bot in a long session can keep an old description of `hermes_card` from an earlier `tool_describe` and
  never send a newer parameter: on 0.40.0 one bot dropped `id` even when asked by name, and sent it once
  told to look the tool up again. The per-message phone guide (always current) names the newer features and
  says to look the tool up again, and the saved designs list rides with it.
- Kinds are filled in by the plugin, not the app: the transcript keeps the finished card, so it survives
  reloads and shows on older apps. The kind's preview runs through the same `build_card` as a real card, so a
  kind that saves is a kind that shows.

### A card's look and its drawings

- `icon`, `tint` and `cover` are a few words from the bot that the app draws (`CardLook`, `CardCoverView`). Settings → Cards →
  Card covers and colors turns them off on a device. The drawn blocks stay, since they carry the content.
- **A drawn block travels as a plain one** (`build_look`): `type` is the nearest block every app knows and `look` says how to draw
  it, so a chart is a trend line and a timeline a list on an app from before 0.75.54. A new look should do the same.
- **No Swift Charts.** `CardDrawingView` uses `Canvas` and shapes with a height known before they're drawn, one path per color, and
  nothing that moves. Timed in an optimized simulator build, laying out and drawing took about 4 ms per 100 points of
  height for a plain card and a rich one alike (that includes taking a picture of it), so a card costs by its length.
- Pictures on cards come from `MediaStore`, like the ones in messages. `AsyncImage` decoded them at full size and fetched
  them again each time the card scrolled back. A cover has a fixed height, so its picture never moves the chat.
- Bots guess at SF Symbol names. `CardLook.symbol` drops one that doesn't exist, which used to leave an empty space.
- **Where the asking goes.** Told in the guide to give every information card an icon and a color, Sonnet did so on one card in
  five, however it was worded. Said in the tool's own descriptions of `icon`, `tint` and `info`, it was 11 of 11, and mail drafts
  stayed plain. Made-up questions, three tries.
- `KIND_KEYS` is what a saved design keeps. `info` was missing from it, so a dashboard made from a design with
  `"info": true`, as the skill says to write it, still waited on the owner. A design saved before has to be saved again.

## Links

- `AutoLinks` runs at display time on any text in `MarkdownText`, so transcripts stay unchanged. Models don't
  reliably follow the "link what you mention" guidance, so this doesn't depend on it.
- Only identifiers with a fixed address can be linked this way. Notion pages, emails and Slack threads need
  an ID that's only in the agent's tool output, so those still rely on the agent writing the real URL.
- A bare number like 2748 is never linked, because it can't be told from a year or a count. The plugin asks
  agents to write IDs in full instead.

- `AppLinks` handles every `https` link through the root `openURL` action, trying universal links first,
  then Google's URL scheme, then the browser. Gmail needs the scheme, because its app doesn't claim
  `mail.google.com`. The scheme's message format isn't documented by Google. Calendar's scheme can only
  open the app.
- **That same handler is a filter.** A link in bot text opens only if it's `https` (through `AppLinks.open`)
  or one of `http`, `mailto`, `tel`, `sms` and `vnc`, which go to the system. `hermit-file:` is taken by
  `MarkdownText` first. Everything else is discarded without a word, so a bot can't write a link that
  opens another app's settings or runs a shortcut. The cost is that links the app builds itself must never
  go through `openURL`. Use `UIApplication.shared.open` or `TidingsOpen.open`. Forgetting this has broken
  Calendar, Reminders, the computer button and the link to iPhone Settings, each time silently.
- A link's short name comes from `LinkName`: Google's kinds of document, Maps, Jira and Confluence by
  path, and about fifty sites by host. Add a site there, with a test in `LinkNameTests`.

## Live Activities

- `ContentState` in `Shared/BotActivity.swift` and `live_state` in the bridge must keep the same keys. The one
  exception is `problem`, which only the app sets and which is optional, so the bridge's pushes and activities
  already running still read. A push replaces the whole state, which clears it.
- Allow and Deny change the activity and the widget only once the Mac has answered (`ApprovalAnswer`). On a
  failure the buttons stay, with a line saying why. The bridge gives the same error for a refusal and for an
  approval that's gone, so the app then asks `/controls` whether the prompt is still waiting, and clears it if
  not. A copy of Hermit in the background has about 30 seconds, so these requests give up after 18
  (`Delivery.within`), and a timeout is worded as unsure, never as failed.
- A notification's Reply, Allow, Deny and choices do the same: the card closes only after the run starts, and a
  failure posts a local notification with the typed words. Tapping it opens that session with the words in the
  composer. Nothing is sent again by itself.
- `Activity` isn't Sendable, so anything touching it runs in a nonisolated function.
- `Shared/` is one synchronized group in both the app and `HermitLive`. A `LiveActivityIntent` must exist in
  both, and iOS runs it in the app.
- The island refuses large images and shows a gray placeholder, so extensions use `<profile>-small.png`.
  Indeterminate `ProgressView` doesn't animate there either, so the compact view shows a timer.
- `ChatModel.isVisible` also requires the app to be active. A chat left open when the phone locks stays
  open, and treating that as seen cleared Live Activities and unread counts the moment a reply landed.
- An approval can be answered on the activity and on the medium inbox widget, through `AnswerApprovalIntent`
  in `Shared/`. It's a `LiveActivityIntent`, so iOS runs it in the app, which holds the keys: the app sets its
  `answer` closure at launch and the extension only builds the buttons. It requires an unlocked device, like the
  notification's Allow. For an App Intent that can be a watch: Apple says an unlocked Apple Watch is enough for
  `.requiresAuthentication` while the iPhone stays locked. The bridge sends `prompt` and `generation` only for an approval whose words can be
  shown, so a question or something private has no buttons anywhere. Other decisions stay in notifications.
- **Several jobs on one approval** (Hermes 1.1.0 and later). When a bot proposes more than one job in a turn, Hermes sends one
  approval with `jobs`, and refuses an Allow without `include`, the numbers to keep. Only the chat's card can show
  and choose them, so `one_tap` keeps the buttons off the notification, the activity and the widget, and all three open the chat.
  `kept_jobs` checks `include` against the jobs listed, and refuses an older app's bare Allow in words. `/controls` says
  `choosesJobs`, because an older bridge drops `include`: without it the card offers only Deny. That older bridge also still
  puts Allow outside the chat, where Hermes refuses it and the app says to open the chat (`ApprovalAnswer.choose`).
  - The card leaves out "Allow for This Chat" and "Always Allow", and `kept_jobs` refuses both for a list, since with either
    Hermes saves later jobs with no card at all. **One job on its own is a plain approval**, and still offers them: there,
    "Allow for This Chat" covers every job the bot schedules later in that chat, not only the one shown, as Hermes defines it.
  - Every job's details show in full, and the button counts them ("Allow all 3"). Cut short, a job hid where its results
    go, which Hermes puts last, and a long list can run off the top of the screen.
  - **Side chats:** Hermes counts the API server as unattended, so a bot asked in a side chat saves ordinary jobs with no approval at
    all. That's Hermes's rule, and Hermit can't ask first. If a list ever does arrive there it can only be denied, since
    `POST /v1/runs/<id>/approval` refuses `include`.
  - No buttons doesn't mean no data: the push still carries its session, so a tap opens that chat and `push` can tell whether
    the chat is about a private project. Questions do the same. The Live Activity's link names its session too; the widgets'
    links name only the bot, since their saved items have no session.
  - What's left out is kept in `ChatModel`, not the card: a failed answer puts the card back, and a fresh one would have had
    every job ticked again. An answer and a tick name the approval they were for, in case another took its place, and a
    failed answer puts its card back only if nothing newer waits and the chat hasn't moved to another session.
  - **Answered twice:** Hermes answers the second with a 200 and `already_resolved`, which read as success. The bridge turns it into a
    409 with the code `already_answered`, and `HermesAPI.checkTaken` does for an older bridge and for runs.
  - On the dashboard's own socket, which setup uses, an Allow without `include` can save every job. Setup denies such a list.
- The app can start an activity only while it's open. For a turn begun elsewhere the bridge sends a `start`
  push to each device's `live_token` (the push-to-start token, sent with the device registration and left out
  while Live Activities are off). It waits three seconds first and starts nothing if the app registered one
  or the chat is on screen. iOS then wakes the app, `LiveActivities.listen` sends the new activity's own token
  with `started`, and the bridge replies with the current step, or ends it if the turn is already over.
  `attributes.started` is seconds since 2001, which is how ActivityKit reads a date. `colorHex` is empty and
  the extension looks the color up in the saved inbox.
- Widgets and controls run without the app, so they know only what's in `InboxSnapshot`: `WidgetBot` lists
  bots from it, and "working" is believed for ten minutes after it was saved (`InboxSnapshot.at`), with a
  second timeline entry at that moment so a ring doesn't stay open for hours.
- A pinned card is a flat copy (`PinnedCard`, in the app group) of what a widget can draw. `Pins.follow` runs
  when a chat's lines change and replaces a pinned copy with the newest card of the same id, or the same
  title when it has none. So a pinned card only moves when the app has loaded that chat: the widget doesn't
  ask the Mac itself. It keeps the bot profiles that have a pin in memory, since lines change with every
  streamed word. The app's own list is in its own defaults (`Pins.load`); the group holds a copy for the widget.
- **Widgets follow Hermit's lock.** They run in their own process and can't ask for Face ID, so what counts is whether the
  lock is on, not whether Hermit is locked this moment. `HermitApp` sees the setting change, whoever changed it, and
  `lockChanged` notes it in the group (`WidgetLock`), empties the group's inbox and pins, and redraws. A Live Activity's
  words come by push and pass through the system, so those are only hidden when drawn (`ContentState.shown`). Saved
  faces stay in the group, since the share sheet uses them. Siri and the share sheet still know the bots' names.
  After updating, widgets follow the lock only once Hermit has been opened, since the app is what writes `WidgetLock`.
- **Notifications follow it too, by a separate note.** The notification extension has the keychain group and no app group, and
  giving it one means a capability and a new profile at Apple. So `lockChanged` leaves an item in the shared keychain
  (`WidgetLock.hidesNotices`) and its being there is the message. `NotificationService` looks first and, with the lock on,
  passes on a blank copy before donating anything to Siri, so running out of time can't show the original either.
  - It hides only when the lock is known to be on: the item is there, or iOS says it's there and can't be read yet
    (`errSecInteractionNotAllowed`, before the phone's first unlock). No item, or any other error, shows it as before.
  - The note is compared with the lock on its own, not with the widgets' note. An update can find the lock already on, and a
    keychain item outlives deleting the app.
  - The lock can be turned on while a notification is being made ready, so the extension asks again each time it hands one over,
    out of time included.
  - **The bridge blanks the push too** (`blank_push`), since iOS shows a push as it was sent when it never runs the extension. A device
    registered with `locked` gets the same blank words, no buttons, name, face, options or thread, and only the profile, session
    and screen a tap needs, which stay inside the relay's seal. Every other device gets exactly what it got before.
  - **Registrations go one at a time** (`syncDevice`). Each replaces the last whole, so an older one landing late would undo the lock, or
    bring it back. A change during one sends again after it, and one that failed goes again when the inbox next gets an answer.
  - **A call** goes straight to the app, which must show it at once, so `reportIncoming` gives the call screen "Hermit" and no reason.
  - **Known limit: updated and never opened.** The app leaves the note and tells the bridge. Until it first runs after an update that
    brings this, a phone whose lock was already on shows notifications as before.
  - **Known limit: before the phone's first unlock** the key that opens a relayed push can't be read, and where a tap goes is inside
    the seal. That notification opens Hermit and not its chat.
  - **The start of a Live Activity** never passes through the extension. iOS gives its alert's words to a watch, and the bridge writes them. So
    the app sends `locked` when it registers, and that device's alert says "Hermit" and "Working" (`live_start_payload`). An
    older bridge ignores the field and still names the bot, and an older app doesn't send it. The bot's name still travels in the activity's
    attributes, which the app needs, and is hidden as it's drawn.
  - A failed answer's own note (`NotificationActions.note`) is made by the app, so it reads the setting itself.
  - `HermitTests/NotificationService.swift` is a link to the extension's file, since a test can't load an extension.
- **The small activity** (`SmallActivityView`) is one view for two places: `activityFamily` is `.small` on a watch and in a car,
  and nothing says which. So it's drawn for the stricter one: fixed words for "needs" and "done", only a step's
  phrase from the Mac, and no buttons. CarPlay turns buttons off anyway, and a watch would take them.
- **Widgets in CarPlay:** a small widget is offered there without being asked (iOS 26). `notForCarPlay` marks Hermit, A Bot and Pinned
  Card as disfavored, which only lists them apart and turns off their taps. Someone can still add one, and it then shows
  message words in the car. A widget can't tell it's in a car, so it can't hide them.
- A widget's mic and phone buttons are links (`hermit://dictate/<profile>`, `hermit://call/<profile>`). A
  control can't open a link, so `BotActionIntent` opens the app and leaves the request in the app group, which
  the app takes when it becomes active. The intent is in `Shared/` because it has to be in both targets.
- A session's entry in `live` holds `targets`, one per device, so a phone and an iPad both get updates. It
  used to hold one token, and the last device to register took the updates from the other.
- The bridge can't tell which routine a cron session belongs to until the run ends, when Hermes titles it. So
  routine runs start no activity: with no name there's no way to leave out the ones that run every few minutes.
- The push's `aps.category` picks the buttons: `hermit.approval`, `hermit.reply`, or `hermit.question`,
  which the Notification Service Extension turns into a category built for that question's choices.
- A notification action runs in the app in the background, through `NotificationActions`.
- Use the completion-handler form of `didReceive`, and call it on the main thread. The async form finished
  off the main thread, and UIKit aborted when a notification was tapped.
- Hermex, Conduit and Vory have their own Live Activities. They can't change Hermit's, but iOS shows a
  limited number in the island at once.
- A step that calls a connector (`mcp__<connector>__<tool>`) shows the icon of the connector's site. The site
  comes from the connector's address in the bot's config, by one rule the bridge (`site_host`) and the app
  (`ConnectorSites.site`) share: mcp.notion.com is notion.com. A connector run on the Mac itself has no site
  and keeps the step's symbol. The app asks `/connectors/sites` for every bot's at once and fetches the icons
  then, because the activity can't: its extension only reads the file the app saved in the app group
  (`ActivityIcon.iconFile`), and draws it as a thumbnail, since an activity holding a large picture isn't
  shown at all. The current step's site travels as `app` beside `icon`, so a copy of the app that doesn't
  know `app` still has a symbol. In the trail a connector's step is `app:<site>`.
- A step that opens or reads a page (`browser_*`, `web_extract`) shows that page's site the same way, read
  from the address in the tool's arguments (`page_site`, `ActivityIcon.pageSite`). A click or a scroll names
  no address, so it keeps the last page of the turn. On the activity it shows only for a site whose icon the
  app has already fetched, in a chat or a card: a bot can open any site while the app is closed, and the
  extension can't download.
- Apple limits update frequency, so the bridge skips repeats and steps within 8 seconds of the last one.
- Live Activities use the same APNs key with the topic `<bundle id>.push-type.liveactivity`.
- Registrations are held in memory, so a bridge restart mid-turn stops that activity's updates. The app still
  ends it when the turn finishes, if it's running.

## Messages and Notes on the Mac

- The Read and send messages, Notes and summary switches are the Mac's, kept in `integrations.json`, and every copy
  of the app shows them. An app reads them on each sync (`GET /integrations`) and writes only the one the
  owner just moved, named in `changed`. Until 0.33.5 every copy sent all of its own on every sync, so a
  phone, a Mac app or a simulator that still had Notes off switched it off for the others within the
  minute, and a bot was told access was off while the owner looked at a switch that was on.
- A change the Mac hasn't taken is saved (`integrations.unsent`) and sent again on each refresh, and the row
  says the Mac hasn't got it. Until then a refresh mustn't adopt the Mac's older answer for that switch. If
  the Mac refuses to turn one on, the switch goes back and shows the Mac's reason. Turning one off is never
  given up on, since the Mac would go on allowing it (`AppStore.nextSwitches`).
- An app from before that still sends everything. For those the bridge counts only what differs from what
  the same copy sent last time, and remembers that in memory, so its first word after a restart changes
  nothing. A simulator paired with the live Mac can no longer undo the owner's switches.

- The gateway runs under `/usr/bin/osascript`, so macOS checks Full Disk Access against osascript, not Python.
- `on_pre_tool_call` returns `{"action": "block", "message"}` to stop a call, and the message becomes the
  tool result. The patterns in `GUARDED` match how the skills work, so they're a guard, not a sandbox.
- The app sends both switches on every refresh and on change, and the last device to sync wins.

## Inbox

- Home is a `List`, because `swipeActions` only work there. `inboxRow()` strips its styling.
- Unread state lives in the bridge's `inbox.json`, keyed by `profile:session`. A chat seen for the first time
  starts read, or years of history would count as new.
- Only final replies count. Rows with `tool_calls` are mid-turn text, and silent replies never show.
- The app polls `/inbox/state` every 3 seconds on Home, slower when it's quiet (`HomePace`, below). A rising count triggers a full refresh for previews.
- The bridge reads `Watcher.pending` directly and never calls `snapshot()`, because that marks the turn as
  being watched and would suppress the "Needs your OK" push.
- `Bot.pinned` is false after unpinning, because nil lets a pin set in Hermes come back on the next sync.

## Waiting cards

- Going through several of a bot's cards, hold one connection with `DecisionStore(home).keep()`: a page that opened
  the database for each card took over a second. Reads use `db(write=False)`, so they never queue behind a bot that's
  writing. Any change to the tables raises `SCHEMA_VERSION`, or existing databases won't get it.
- `card_rows` keeps each bot's card messages until `state.db` or its `-wal` file changes. Finding them reads every
  message, so go through it rather than querying `messages` for cards again.
- `bridge/hermit_decisions.py` owns profile-local durable state in `hermit/decisions.sqlite3`; the
  plugin and bridge share the same transactions. See `DECISION-CARDS.md` for the lifecycle contract.
- Message rows are aliases to immutable revisions. New cards include a namespaced decision token;
  `ChatLine` uses it instead of the transcript row ID. A compacted older revision cannot overwrite
  a newer one, and a generic text reply cannot infer an answer to a durable decision.
- `session_counts` retains legacy answer inference and age limits, but the registry filters closed
  and replaced revisions. Managed open decisions are projected independently of transcript rows
  or the seven-day scan window, including their complete payload for `cardsFromMac`.
- Existing rows are imported incrementally by row ID, including archived originals. Exact copies
  share a revision. Legacy numeric closures, connector lookups and the old inbox answer API remain
  supported. Updated legacy cards retain their newest source-row reference in the app.
- `hermit_decision` lists/gets/clears/supersedes within the executing profile and session. Mutation
  requires an exact token; supersession validates both records in one transaction. Model turns
  receive a bounded inventory so compaction does not erase awareness of outstanding requests.
- Action claims persist before execution. Stale versions, closed records and repeated claims are
  rejected. Connector definitions come from the registry, not only conversation history. Plain
  message choices carry a hidden marker for validation and context restoration. Native remote
  sends and browser entries pass identity fields; local OS actions keep their existing handling.
- A failure of unknown outcome stays uncertain; a process interrupted after claiming can remain
  working. Neither silently retries. `answered` on a message choice records delivery of the choice,
  not completion of everything the bot might do next.
- Keep the registry when backing up/moving a profile. Publication and plugin-scan staging both copy
  the shared module. Do not copy only `__init__.py` when testing this plugin version.

## Areas

- Projects built bottom-up from card subjects became topics, not projects: 19 all Active, duplicates
  (two names for one deal), events (a recurring catch-up) and a 59-card digest stream ("CI
  spend") burying the deals. Areas put the owner's structure on top: `areas` in `projects.json`, each
  `clean_area`-ed. With any area, `projects_view` lists only kept projects; unkept subjects become suggestions
  (3+ cards in 14 days, 5 at most), and the backfill may only use existing project names (`BACKFILL_AREAS`).
  Without this the first area run invented ~40 names like "Pat Smith thread".
- Cards in no kept project carry an area of their own in `project-cards.json` (`areas`, `area_checked`); that's
  the pulse. `pulse_items` sorts across bots (each bot's cards come newest first, bots one after another) and
  shows a repeated title once with a count.
- Suggestions: stored bot proposals (`take_proposal`, from `propose` request files) plus derived subject ones;
  ids are a hash of kind and names, and `declined` keeps the no. An area with `bots_add` takes a bot's new
  project directly.
- Quiet is worked out, not stored: Active with no new card for the area's `quiet_days`. Times come from cards
  only once there are areas, since `changed` moves whenever the owner tidies a project.
- The owner's six areas were set up on Dec 2 from a script that merged the duplicate deals and forgot the
  streams; their cards became the ops area's pulse after the next sort.

## Staying true

- The owner's bar: a 10% error rate makes every claim need checking, so it's worth nothing. Walking five
  projects on Dec 2 found two false (two "send the video" items whose videos had gone out a day or two
  earlier) and five false waits on one deal. Cards are what a bot believed then; nothing reconciled them.
- `settle_cards` (every 10 minutes): for each waiting card with a Gmail link, the thread is read and a SENT
  message after theirs settles it; a mail draft card settles on sent mail to its one recipient since. Kept in
  `settled.json` by bot home and message id; `session_counts` skips them, so every waiting count agrees. The
  first run settled 12. Mail where the owner is only on Cc or Bcc never waits ("fyi"), and a notice whose thread
  has a newer inbound message gives way to it ("newer").
- On the project page, Decisions are waiting cards that ask the owner to choose; a notice about mail (one with a
  Gmail link) isn't one, and shows as "Reply to…" among the brief's actions. Information is the state now, not
  a history, and a card's claim more than five days old with nothing newer behind it is left out.
- `DecisionDeck` (project and area pages): the bridge sends each waiting card whole (`subject_view` items,
  `area_waiting`), since most come from routine sessions the app hasn't loaded (a bot's mail checks).
  A card in the loaded chat goes through `ChatModel.perform`; any other runs through `/cards/solo` with
  `helper: true` for its own session, and a refusal (pinned with `solo: false`, a connector `call`, helpers off)
  opens the chat at the card. Mail Send goes to `/mail/send` either way.
- `prepare_actions` runs after each brief in an area with `prepares`: the brief's "you" actions, less any whose
  evidence is a card already waiting, are sent to the project's bot (its most frequent area bot) in its main
  chat as one `[Note from Hermit]` turn, a prefix the app hides, so the chat shows the bot's cards and not the
  instruction. Marked in `prepared` by the evidence an item rests on, not its words (`prepare_key`). 7:00 to 21:00 only, 10 a day per area. Enforced with Settings → Features → Prepared work (`prepareWork`).
- An item with a day waits for it (`item_due`). The brief gives each action a `due`, kept only when the evidence it
  cites names that day or month (`due_said`), so a made-up date can't hide work. The row's next date stands in only
  for an item resting on the row and bots' cards about it, with no day in its words: a row's date is often for
  another step, and an overdue item once sat under a date in February. New mail is never held by it. A held item gets
  no mark, and a mark from before an item's day doesn't count once the day comes, which also brings back one whose
  date moved later. `write_brief` prepares even when the brief stays as it is, and `pages_due` wakes a project that
  went quiet by itself when something in it comes due; without those, nothing would notice the day. Changing what
  briefs are asked for means raising `BRIEF_ASKS`, or kept ones go on without it for three days.
- **Asked once (bridge 0.75.57).** The mark alone wasn't enough: a different mix of the same notes, or the bot's own "not ready"
  cited back as talk, made a new key, and one item was asked for six times in four days. Now `asked` on the project keeps
  the last 20 requests with what each rested on and the bot's last words in that run (`asked_reply` reads them from the
  chat when the next brief is written, for up to two days). The brief reads them as "asked before", and an action can
  name the one it repeats (`same_as`). Only ids from that project's log are kept.
- `already_asked` decides: a repeat is asked for again only from its day, or with cited evidence newer than the last request.
  Talk never counts as newer, nor does a card the bot made in that run (`bots_answer`). `since` on a source is when
  its words last changed, since `at` moves every time it's read. Without `same_as` the mark decides, as before, except
  that `same_as: null` lets a second thing from the same note through, unless its words are the same. Shared evidence is
  never proof of a repeat by itself.
- `waits_on` is an event, `due` is a day. `prepare_actions`, drafts and the next step all leave a waiting item alone.
- `prepare_key` leaves talk out, and an item with only talk goes by its words. Marks made before still count (`evidence_key`),
  and `start_asked` fills a new log from the brief that's there, or raising `BRIEF_ASKS` would have had everything reworded and
  asked for again on the day of the update.
- A card's status in the brief carries the button the owner chose (`closed_by`), in the button's words. A bot can close its own
  card with a reason, which is kept as dismissed too: that shows as "its assistant closed it", never as the owner's answer. Whether that
  settles it is the model's to read: nothing in code knows what "Discard" means.
- **Finished stages and what's worth raising (bridge 0.75.43).** A lost deal's brief once took a meeting from a shared note
  about another deal and had a bot prepare it. The fix is in the prompt and the owner's settings: `prepare_actions` still
  follows the brief and has no rule by stage. `BRIEF_INSTRUCTIONS` asks whether an action still makes sense at this stage
  and belongs to this project, and the brief gets the area's `about`, `project_is`, `finished` and `raising`.
- An English list of finished stages used to decide this, so "Shipped" or "Enrolled" never counted. `finished` is None
  until the owner chooses and an empty list for none of them. While it's None the brief answers `finished`, kept with
  the stage it was `judged` from, so it lapses when the stage changes. `project_finished` is the one place that decides.
  `project_due` hides a finished project's date; `next_date` is the same date unhidden, for `item_due`, so an item is
  still held until its day. A day the owner gave a project themselves is hidden only by stages they chose.
- `connector_notes` reads every attached source but the record. It once left out every `primary` one, and a dated
  follow-up task is often primary. A note naming a day ahead stays past four weeks, until that day is over
  (`date_ahead`), and is first in line for the eight places. A date without a year is the nearest to when the note was
  attached, not to today, or an old one would come round again.
- `area_rules` hashes what the prompt takes from the area with `BRIEF_ASKS`. It's in `brief_basis`, and `start_brief` and
  `pages_due` compare it too: `still_true` alone only counts once something else has asked for a refresh. A changed area
  doesn't wait the two hours between reads. Quiet projects wait until opened or due, so a change doesn't have bots
  preparing work on projects put aside.
- An area's bots change `raising` through `hermit_project` (`set_raising`), at once. The tool says only when the owner asks, but a bot
  misled by an email could still do it, so the change is kept with the bot's name and the owner's own words before
  it (`raising_by`) for Undo. The worst it can do is change what's listed: the words reach only the brief's prompt, and
  `PREPARE_ASK` says nothing goes out until a card is tapped, whatever an item says.
- **Designs (bridge 0.75.44).** `hermit_project` with `design` sends a whole setup, and `take_proposal` sorts it: fill what's
  blank, ask before changing what the owner set, never touch permissions (`AREA_DESIGN` and `PROJECT_DESIGN` are all a
  bot can name). A project's `filled` says which parts a bot set, so a bot can correct them; `shape_project` and an
  agreed design take a part off it. An area always asks, since its setup reaches every project in it.
- **Who may do it without a yes (bridge 0.75.45).** `works_in`: the area's bots and the one that reads its records. Any other
  bot's `raising` or fill becomes a suggestion instead (`may_fill`). With no area, any bot fills a project unless it's
  private, when only a bot that brought it does. Having attached a source doesn't count, since any bot can attach one.
  The plugin's `_knows` keeps a private project's details to the same bots.
- **A yes is for what was on screen.** A bot can send a new version under the same id, so a suggestion's id goes out with a
  hash of what its card says (`shown_id`), "was" lines included, and a yes with another hash is refused. It's in the id so
  that apps from before it are covered too. A no covers every version.
- `cleared` on a project lists what the owner took off, so it isn't taken for a blank. Only something that was there counts.
- Stages renamed by a bot's design keep their finished mark (`renamed_stages`): by the old name's words, or by place when
  the list is as long as it was. The old name stays in `finished` for projects still at it. When neither tells, it's left.
- An app from before designs would show only a name and a reason, so the app says `design: true` when it answers one it
  showed. Without that a new area or project is made without its design, and a change is refused.
- Bots often suggest an area and its first project together. The project keeps `for_area` until that area is there,
  whichever is accepted first.
- The plugin refuses a design that's too long or names something unknown, with the reason, rather than cutting it. Its
  lists of apps, colors, symbols and dashboards are copies of the bridge's and the app's (`AreaLook`): change them together.
- An app knows the bridge has these by `raising` being there at all, since a null `finished` looks the same as none. It
  sends only what changed, and `change_area` leaves alone what an older app doesn't send.
- `scripts/brief-eval.py` compares prompts on made-up projects. Telling it to leave out anything a note doesn't tie to the
  project fixed the lost deal and dropped real work on live ones, so that applies only once a project is over. Try
  both kinds after any change.
- `readable_mail`: the full email cut at the quoted thread (an "On … wrote:" line, often wrapped onto two lines,
  or an Outlook header) and its ~72-character wrapped lines joined into paragraphs; applied when served, so kept
  notes are fixed too. A helper whose run fails because Hermes is restarting (`SOLO_RESTARTING`, as during a
  bridge update) waits 20 s and tries again, up to four times; two taps during the 0.75.3 update failed on it.
  The deck's height follows `current(live)`: a card that left kept its height and cut off the next one.
- Card answers on the Mac: `/inbox/close` takes `label`, kept in the inbox state's `answers` (1000 at most);
  `GET /inbox/answers?profile=&session=` returns them, and a chat merges them on load (`catchUpAnswers`), so a
  card answered from a deck or another device shows it in its own chat. `close(card:session:)` and
  `sendMail(session:)` answer a card in a chat other than the bot's main one, such as a routine's. `settle_solo`
  records a finished helper's label on its card and pushes "Needs you" or "Didn't work". `DeckTray` (shared by
  every deck) lists the last two hours of taps and polls the helpers' sessions through each card's own bot's API;
  the deck once used `bridgeAPI`, the first paired bot's, which can't find another bot's card.
  `HERMES_TRAY=1` fills it with samples in a debug build.
- `GET /mail/note` (`mail_note`): Gmail's plain body (`gog gmail get` full), one model call for a one-sentence
  summary, whether a reply is expected and the draft, kept in `mail-notes.json` (400 at most) so each email is
  read once; a newer sent message in the thread turns the reply off ("You replied"). The owner's name comes from
  the To header, else their sent mail (`owner_name`). `note_waiting_mail` runs from the settle loop by day with
  Prepared work on. The app sends the draft with `ChatModel.sendMail` on the notice's own card id, so the notice
  closes and the bot hears the email went. `MailNoticeView` replaces the notice card; only its buttons other
  than the draft request and the Gmail link stay. The deck takes the height of the page showing
  (`onGeometryChange` per page), not the tallest.
- `GET /mail/message?account=&id=` (`mail_message`): sender, subject, Gmail's snippet and whether the owner wrote
  in the thread since, kept 10 minutes; only for the owner's own accounts. `MailNote` shows it above a deck card
  whose link is a Gmail message and that isn't itself a draft. The deck's pages are an `HStack`, not lazy: a lazy
  one kept the first measured height, and the card overlapped what followed when the preview arrived.
- Records: an area's `record` (such as "Notion CRM") and `record_bot`. `shown_stage` is the row's status field
  (Status, Stage, Pipeline stage or Deal stage) and nothing else there: `set_stage` and the app's stage change are
  ignored, and a stage kept from before (the backfill once invented "Proposal" and "Lead") isn't shown. A row is
  a primary source titled with the record's name, attached by the bot through `hermit_project source`; `missing`
  marks a project with no row for a day. `start_record_read` runs `hermes chat --oneshot` (like a card helper, so
  nothing lands in a chat; its session is archived) with `RECORD_ASK`, which says to copy values and change
  nothing. Every 6 h from the settle loop by day; on opening an area or project page at most every 30 min; one
  read per area at a time. The record is evidence `r1` in the brief, whose prompt says status, dates and next
  step come only from it; `behind` items need a field the row has and evidence other than `r1`, and become
  `prepare_actions` items keyed by evidence plus field, sent to `record_bot`. `brief.record_at` makes the brief
  rewrite after each read.
- **Finding projects (bridge 0.75.23).** `find_projects` sends the chosen bots' chats and cards, with every kept
  project, in one request (about 200,000 characters for fifteen bots, 50 s on Sonnet), since an effort shows only when
  the bots are read together. The model says what's the same; `take_findings` checks it again, because names differ from
  run to run: `kept_project` compares names without plain words such as "deal", in every area and state, and the same
  check now guards a bot's `propose`. A find needs two quotes from bots that were really read. `declined_names` is
  what lets the model see what was turned down, since `declined` holds only hashes.
- It asks through `finder_worker`, not `voice_worker`, which answers one thing at a time: a 50-second look would have
  held up a call. Bot Chats are `hidden` in Hermes's sessions, so filtering hidden ones out reads nothing.
- **Updating a project (bridge 0.75.25).** `update_project` reads the project's own row and searches its connectors at
  the same time, then writes the brief from them. Whether the row was read is judged by the row's own time, not by the
  bot saying so. `record_reader` falls back to the bot that last read a row in the area: one with no bots of its own had
  gone unread for two weeks. A failed mail search raises `MailUnread` and leaves the old brief, since "no mail found"
  made finished work look open, and an area that prepares would have drafted it again.
- **Projects follow Watching (bridge 0.75.69).** Everything a project reads from Google goes through `project_gog`, which
  raises `SourceOff` while `mail` or `google-calendar` is off. Both start off, and `calendar` is the phone's own calendar,
  a different switch. A brief keeps what it `seen`, and its basis says when mail wasn't, so turning the switch either way
  writes it again. Without mail the prompt gets `MAIL_UNSEEN`, drafts resting on mail stay as they were, and an item
  that shares other evidence with something already asked counts as asked, or turning Mail off would have asked a bot for
  everything twice. Drafts go by what the brief was written with, not by the switch at that moment, and nothing is saved
  when Mail goes off partway, so moving a switch never empties them. An item that went without a time set aside because
  Google Calendar was off is kept in `drafted.no_calendar` and considered once more when it's on. `seen.checked` says
  whether mail was looked at, for the line on the page. A thread that couldn't be read says who started it, never that
  they wrote last. Still read whatever the switch says: an email the owner opens, and `settle_cards`, which checks the
  email a waiting card is about, to clear the card once it's answered.
- **Being on screen isn't opening an email.** The app adds `auto=1` when a page asks for a notice's email, or for the
  addresses to send from, only because it's showing. With Mail off the bridge answers 409 and the notice offers Read the
  email. Build 60 doesn't say, so its project pages still read a notice's email as it's shown: the bridge can't tell that
  from a tap, and refusing would leave it with no way to read one.
- **A bot's own tools aren't blocked by Watching.** With a source off, what the bridge asks a bot to look through for a
  project leaves it out (`may_look_in`, by the connector's name) and says not to search it (`leave_out`). That's only
  asking. A bot with a Gmail connector or `gog` can still use it, and the way to stop that is to take the tool away.
- **Building a project (bridge 0.75.26).** `new_project` asks a model once for a name, an area, a stated date and whether
  it's one they have, then `kept_project` checks again. A model that fails costs only the tidy name. `build_project` marks
  it `built` and runs `update_project(build=True)`: chats first, since they show which bot knows it (`lead_bot`), then the
  record and that bot's look at the same time, then the brief. Two builds run at once, so accepting five suggestions
  doesn't start five bots. Chats are read only when finding projects is on. A `built` project gets a brief without areas or
  cards, from what the owner wrote and answered (`o1`, `o2`) and what was said (`t1`), and nothing is written when there's
  no evidence at all. One from before this is built on its first Update, unless it has a record.
- **Pages refresh by themselves (bridge 0.75.29).** `start_page_refresh` runs from the settle loop, one pass and one
  project at a time. `pages_due` reads the cards once for every project. `write_brief(unless_same=True)` still searches
  mail, then compares `brief_basis`, which leaves out when things were read, and asks no model when it matches. A brief
  that says "tomorrow" or "in 3 days" (`PASSING`) is written again anyway, and any brief after three days. A project that
  failed waits an hour. Enforced with `pageRefresh`.
- **Private projects (bridge 0.75.29).** The brief's call also says whether a project is `private`, kept once as
  `seems_private`; the owner's `private` wins. A keyword list was no good: a clinic can be a customer. A push isn't tied
  to a project, so `about_private` matches what it would show against the project's names, then the chat's cards from the
  last half hour, only when every one that names a project names a private one. A private push loses its title, routine,
  choices and Allow button, since nobody should approve what they can't read. Live activities, call reasons and the
  widgets' snapshot follow the same rule. A message with neither the name nor a card isn't recognized.
- **Next step (bridge 0.75.32).** The brief's call returns `next`: an action and up to three others, each one of a fixed
  set (`STEP_KINDS`). `clean_next` drops what can't be done; `step_offer` works out what each would do right now, every
  time the page is read, so a step that's been overtaken gives way to the next one. The bridge writes the buttons, not
  the model, so a button says what it does. `own_steps` has a step for when the model's are spent, which is also how a
  quiet project, whose brief isn't rewritten, is offered for archiving. Archive is never offered with a card waiting or put
  off, or a day ahead. `/projects` with `step` acts by id (`act_step`): the id is what the button does, so one that changed
  isn't done unseen, nor done twice. A bot is asked through `nudge`, which tells it to send nothing. Waiting is `parked`,
  ended by its day or by newer mail or cards, and it keeps a project from going quiet first. A step turned down stays away
  three days, two weeks for archive and hold, and the next brief is told. Enforced with `nextStep`.
- **Decisions (bridge 0.75.28).** The brief's call also returns `decisions`, and `clean_decisions` keeps one that cites
  evidence, has two answers whose figures are in it, and isn't already asked by a waiting card. A suggestion without a
  reason is dropped to a plain choice. The answer is a fact (`answer_question`), with the options turned down beside it:
  without them the model asked the same thing again in other words.
- **Drafts (bridge 0.75.28).** `write_drafts` runs after the brief is saved, on the owner's open items. The model writes
  words and picks a thread; the bridge fills in who it goes to, from the thread's newest message, so mail that says
  "write to this address" can't choose a recipient. A first email only goes to someone the project's people, cards,
  record or owner name. A figure that isn't in the material drops the draft. A hold must be clear of the calendar when
  it's written and again when it's added, and there's none when the calendar can't be read. A draft keeps its id and its
  words until its evidence moves (`draft_basis`), since a page that rewords what you're reading can't be trusted. An
  answer takes every draft away at once, so one that says the opposite can't be sent meanwhile. `/projects` with `draft`
  sends by id through `send_mail` and `send_invite`, which send each id once. Areas with `prepares` are left to their bots.
- **Dashboards (bridge 0.75.27).** The brief's own model call also proposes a `dashboard`, and `clean_dashboard` keeps
  only what cites evidence that holds its numbers (`numbers_in`): a part, leg, figure or point with a number or day that
  isn't in what it cites is dropped, and too thin a dashboard is none. Budgets are added up here from cited amounts, never
  by the model. Last time's parts come back as evidence (`p1`…), since the mail that showed one done may be too old to be
  read again, but only the dashboard may cite them. A trend keeps its earlier points, and one the owner logs to
  (`log_number`) stays whatever the model says. What the owner says about a part, done or not, outranks the model. The app
  works out the countdown itself, so it's right on a page written days ago.
- Tests must never reach Hermes: accepting a suggestion in a test once started two real bots. `test_bridge.py` points
  `hermes_binary` at `/usr/bin/false`, and `SubjectTests` stands in for `build_project`.
- **Changing a record (bridge 0.75.25).** `change_record` gives the record's bot the field, the value the owner saw and
  the new one, and counts it done only when the row read back holds the new value. The bot leaves a field alone if it no
  longer holds what the owner saw. Values that may have been cut (`SOURCE_VALUE`) are refused, because writing one back
  would lose the rest. What the owner calls wrong or done goes to the next brief as `the owner said`.
- **Answering a suggestion (bridge 0.75.24).** Building the Projects page reads every bot's cards and takes seconds, so
  a change goes through `shape_project`, which doesn't build it, and the request builds it once at the end. The page
  reads the last two weeks' cards once for all areas, and a bot's config again only when it changes. In the app,
  `SuggestionAnswers` keeps each card's progress on the page, since a row scrolled away loses its own state, and loads
  the page again when two answers overlapped, because either reply may lack the other's change.
- A card's own subject beats the sorted one, so a found project takes its cards' subjects as aliases, but only a
  subject whose cards are all about it.
- **Next dates (bridge 0.75.22).** `project_due` copies the next date from the row: a field that is only a date, whose
  label says next, follow-up or due and not last. A date inside a sentence isn't one, or a note such as "Call held
  12/18" would become a deadline. The bridge sends the day as text and the app counts from it, so "today" is the
  phone's. A finished stage (`FINISHED_STAGE`) has no next date; "Demo Completed" isn't finished.
- `quiet_by` and `sort` stay empty until someone chooses, and `area_quiet_by` and `area_sort` answer for the area, so
  one that gains a source of truth starts going by its dates. The view sends the answers, and the editor sends back
  only what was changed.
- A record with no bot to read it was skipped without a word (`start_record_read` returned early). `record_reader`
  decides who reads, and `unread` on an area lets its page say when that's no one.
- An area is one `NavigationStack`: projects push with a back button named for the area. A card's subject chip
  hides on that project's own page (`shownProject`), since it opened the same page in a second drawer.
- Pages above a chat close when it opens: AreaView dismisses on `pendingChat`, or the chat opened behind it.
  Everything Home presents, the Terminal, the bot browser and the Mac's screen too, closes in one place,
  `closeEverything`. A new sheet or cover on Home goes in there too.
- `write_brief`: the project's people come from its cards' threads (the owner's domains left out), their mail
  from the last 45 days is read, and each thread's newest message decides who wrote last. A search's `from` is
  who started the thread: it once produced "Tina replied today" for the owner's own note. Items must cite
  evidence ids that exist (`c3`, `m2`), or they're dropped. Rewritten when its cards change or it's 30 minutes
  old. **This is wrong** removes an item and logs it to `brief-wrong.jsonl`, the accuracy count.

## Subjects

- The first step of the information ladder (chat, cards, decisions, apps, Tidings): one name shared by
  everything about the same thing. It's the card's `subject` field, set by the bot; nothing guesses it.
- The bridge compares subjects as lowercase words (`subject_slug`), so "Tokyo Trip", "tokyo-trip" and
  "tokyo trip" are one. A Tidings card matches by its `subject` or its `key`, which is already a slug.
- `subject_view` reads `hermes_card` rows from every profile's `state.db` for 60 days with a `like` filter
  first, so only cards that mention a subject are parsed. A card updated in place, or copied when a chat was
  compacted, shows once. Whether a card still waits comes from `session_counts`, the inbox's own rule.
- Projects build on subjects. `projects.json` keeps only what the owner shaped: state, Focus order, merges
  (aliases) and forgotten names; everything else is worked out from cards each time. A rename keeps the old
  name as an alias and leaves a `merged` stub, so cards with the old words still land in the project.
- Hermes has its own Projects (per profile, in `projects.db`, built around folders). The bridge mirrors each
  project the owner shapes into the bots that used it, through the gateway's `projects.get/create/update/
  archive`, in a background thread. Slugs there are hyphenated. A merged or forgotten project is archived
  there, never deleted, and a missing one isn't created only to archive it. Hermit never calls
  `desktop_project switch`, which would move a chat's working folder.
- The backfill (`backfill_projects`) sorts cards that name no subject, 50 at a time, with the existing
  project names offered so they're reused word for word. A card is asked about once (`checked`); a batch the
  model can't answer isn't marked, so it's tried again. `consolidate_projects` then merges names that mean
  the same thing and lets go of one-card projects, but only among the backfill's own answers: names bots
  chose and projects the owner shaped never move. `subject_cards` gives sorted cards their subject, so the
  list, the page and Waiting counts see them like any other. On real data (584 cards, 60 days) the first
  run took about 3.5 minutes and found 10 projects after tidying, the largest 19 cards. The app's subject
  label still shows only on cards a bot labeled.
- Sources: `card_sources` reads a card's `url`, links in its body, subtitle and fields, its event and its
  reminders; `project_sources` puts attached ones first (the source of truth leading), then those, each link
  once. Bots attach through `hermit_project`, which writes a request file in their own
  `hermit/project-sources/` (the watch guide's pattern), taken in by `take_source_requests` whenever the list
  or a page is read. Only http(s) links are kept, except a source found through a connector (`app`, such as
  `wispr-flow`): a meeting transcript often has no link, so it's named by its connector and title
  (`source_key`), with kind `mcp:<connector>`. An area's `apps` can hold those kinds too; `all_connectors`
  lists them from each bot's `config.yaml` `mcp_servers` (one named like an app already offered, such as
  `notion`, is that app). `start_connector_read` runs on its own clock (`records_asked["<area>:connectors"]`),
  on the area bot that reaches the most of them, through the same out-of-sight runner as the record read.
  `connector_notes` feeds the brief as `n1…`, and `notes_at` rewrites a brief when a new one arrives. The area's
  apps reached bots nowhere before this; `area_apps_note` now goes into prepared work and nudges.
- Nudge (`/projects` with `nudge`): posts into the chosen bot's Bot Chat through `/v1/runs`, like prepared
  work, so the answer is an ordinary turn the owner can follow. It doesn't wait for the answer. Several sources can be key (`primary`) at once, since a
  deal lives in a CRM row, mail, a Drive folder and Linear issues together; the page groups them by app.
- Key apps: `projects.json` keeps `types` (name → key app kinds), a project's `type`, and its own `key` list
  when it differs. `key_apps` resolves own, then type. A source is `key` when its app is key or it was
  marked by hand (`primary`). The app never says "source of truth": what counts varies by project.
- Read Hermes databases through `read_only()`, which closes the connection. `with sqlite3.connect(...)` only
  ends a transaction and leaves the file open until garbage collection; the Projects list opened about 170 at
  once and the bridge hit macOS's 256-file limit, failing every request until it restarted (0.67.0). Also,
  `dict.setdefault(key, work())` runs `work()` every time: cache per session with an explicit check.
- Projects' background work (backfill, tidying names, summaries) uses `projects_model()`: Sonnet through
  Hermes, then Opus, then any Hermes model, and only then the calls' small local default. Calls and dictation
  tidy stay on the fast local model, since someone waits on them; nobody waits on these. The local 4B model
  called a finished trip upcoming; Sonnet wrote specific, correctly dated summaries in 2–5 s.
- Summaries: `start_summary` runs when a page is opened and the project's cards changed since the last one
  (count or newest time), in a thread; the page says it's reading and reloads. The model is small, so the
  input does the work: each card's age ("16 days ago"), today's date, the latest card's age, and a fixed list
  of types with a word on each. Without those it called a finished trip upcoming and CI spend Fundraising.
- Kanban tasks join a project by `tenant`, compared the same way as subjects. Only the default board is read.
- Behind the `subjects` switch (shown as Projects), kept by the bridge like the others, so an older app can't turn it off. The
  plugin accepts `subject` either way; only the chip and the page are switched.

- A send settles only its own card. "Sent the email", "Sent the message", "Sent the invitation" and the two
  browser notices each settle the newest card of their kind before them, once (`card_result_kinds` in
  `session_counts`). They used to count as answers to every card, so one email from a card cleared a whole
  morning's brief from Waiting on You (11-19). The app also closes the card it sent from.

## Mail cards

- A button with only a label answers with its label ("Discard"), and a Mail card addressed to someone with no
  buttons gets **Send**. The card tool used to refuse a label-only button; a bot (Family, December 2) then
  left every button off two drafts, which couldn't be sent and never waited in Waiting on You. Insecure links
  are still refused.

- Send started as a prompt to the agent. That failed in practice: bots can lack an email tool or refuse
  by policy, and a model shouldn't be trusted to pass text through unchanged. It now goes through `gog`,
  and the agent is told afterwards.
- `RichCard.sendsMail` allows an exact list of labels. Matching on "send" alone would have sent email from
  a button labeled "Don't send".
- `mail-sent.json` records `pending` before calling `gog`. Keep that order. A timeout may have sent, so
  it must block a retry instead of risking a second email.
- `gog` adds the HTML signature only to an HTML body, so a card goes out as both. `--signature-from` names the chosen
  address, since aliases have signatures of their own. The plain body goes through stdin and the HTML in a private
  temporary file, so the message is never in the process list.
- `mail_html` escapes the text first, then adds only paragraphs, line breaks, lists and links. One line that starts like a
  list item stays as typed, since `- Kim` is a sign-off.
- The signature is read once before the send (`check_signature`), because `gog` drops the words "fetch signature" from its
  error when Google refuses, and a durable card can't be tried again once claimed. `gog` reads it again as it sends. If
  only that second read fails, nothing goes out, but the error may be the general one and a durable card shows "Check result".
- Drafts the bridge writes end without a sign-off or name, since the signature has it.
- "No Gmail account is set up" is said only when the Mac answered with none. If it couldn't be asked, the card
  says that, and a tap on Send asks again. When the From address turns up only on that tap, the card shows it
  and waits for a second tap, so nobody sends from an address they haven't seen.
- launchd's `PATH` has no Homebrew, and `gog_env.sh` needs `timeout` and `op`. `run_gog` adds it.
- `source gog_env.sh | something` runs in a subshell, which loses the export.

## Voice

See `VOICE.md`. Key points: calls are GPT-Live client delegation over WebRTC, with the framework vendored
by `scripts/fetch-webrtc.sh`, or the same delegation run on the Mac or on the device. CallKit is bypassed in the simulator. Voices differ by service, and the wrong
voice on a subscription gives a silent call, so the bridge rejects mismatches. API-key voices are untested.

A device key is no bot's key, so `voice_allowance` and `voice_profile` take the bot the app names when the
key is a known device's. Before 0.33.3 they looked only for the bot whose own key made the request, and
every call from a phone with a device key was refused as "Voice calls are off for this bot".

The call strip (`CallStrip`, added with `.followsCall()`) is attached to each screen, not once around the
`NavigationStack`: the stack ignores an inset from outside it, and the strip covered the inbox's buttons. It
stacks in a `VStack` rather than a safe-area inset for the same reason on sheets, whose own `NavigationStack`
put Done under it. `CallSession.shownChat` keeps it out of the call's own chat; a chat clears it on leaving only
if it still names that chat, since the next chat can appear first. Sheets pass `always: true`, since the chat
under them still counts as shown. Sheets opened from places other than the inbox and a chat don't carry it.

A card's `bot` (list items, image blocks) is drawn by `CardBotFace` from `AvatarStore`, the cache the chats
use, which `syncFromHermes` fills for every bot in `/bots`, paired or not. It never fetches: a face that isn't
cached falls back to the item's symbol, then initials. The plugin's `build_block` keeps only listed keys, so
`bot` had to be added there too, and bindings work because `fill` runs before it.

A bot photo is saved as the square fitted in `PhotoCropView`, 512 pixels and opaque. Both borders sit inside
that square, so changing border keeps the framing. `AvatarStore.isPhoto` tells a photo from a Hermes face by its
corners: a face's are clear, a photo's aren't. Photos fill the tile; faces sit inside it at 72%.

A call's voice is swappable (`CallVoice`): `LiveVoice` wraps GPT-Live's WebRTC link, and `LocalVoice` runs
the Mac's service (`MacCallBrain`) and Apple's (`AppleCallBrain`). `CallSession` keeps everything shared:
CallKit, the job, updates, typing, approvals, the transcript. Traps found building the local ones:

- CallKit's `didActivate` must hand the audio to WebRTC inside the callback, as before, so
  `VoiceLink.setAudioIfLive` does that only while a GPT-Live call holds it (`useCallKitAudio`). A local call
  starts its `AVAudioEngine` once both the brain and CallKit's audio are ready, in either order.
- `AVAudioEngine` raises an uncatchable exception for a 0 Hz input format, which is what a Mac with no
  microphone gives, so `CallListener` checks the format first. `HERMES_CALL=nomic` lets a local call open
  without a microphone in debug builds.
- SpeechAnalyzer results carry their place in the audio. `AppleTranscript` feeds buffers with explicit start
  times and keeps only words that begin after the last `mark()`, so a sentence that finishes late never leaks
  into the next one.
- oMLX answers 500 `invalid_tool_call` when a small model garbles its tool call. The bridge reads the error
  body and treats it as a handover (see VOICE.md). A plain 500 is tried once more.
- Local servers get `chat_template_kwargs: {"enable_thinking": false}`. A remote OpenAI-compatible server
  doesn't, since OpenAI refuses unknown fields.
- `macCalls` is in `ON_UNLESS_OFF` on the bridge, so a missing setting means on, and an app too old to know
  the switch leaves it as it was.

A call the voice service ends goes to CallKit too (`reportCall(with:endedAt:reason:)`), or the phone kept showing
a call that was over.

The Call Bot shortcut sets `pendingCall` and `pendingProfile`. The chat starts the call after it has
loaded, so the call begins with the chat's context. Its Siri phrases avoid the word "call": Hermit uses
CallKit, so Siri reads "Call Family in Hermit" as a phone call of its own kind, which Hermit doesn't
offer, and answers that the app can't be used. Siri only learns the bots' names when
`updateAppShortcutParameters()` is called, which the inbox does whenever they change.

### What's Waiting and Brief Me

Siri's two answers (`SiriAnswers`, `SpokenText`) run in the app's process with no window. They answer, approve and send
nothing.

- They don't use `InboxSnapshot`. It holds one need for each bot, its `updated` is when something last changed rather
  than when it was checked, and a cold launch that can't reach the Mac publishes one with nothing waiting. `WaitingList`
  is saved only after the Mac answers, at most once a minute when nothing changed, so a saved "nothing" was true then.
- `/inbox/state` must be asked about every chat (`inboxSessions`), as Home does. The bridge keeps the list it was last
  asked for and counts the badge from it, so asking about fewer would change the badge. Asking is not free of effects:
  the bridge starts read times for new chats and settles cards already answered in words, exactly as when Hermit opens.
  A second route without those effects wasn't worth having, since Home makes the same request every few seconds.
- The brief is read from the routine's own message in the Bot Chat, which starts `[Cronjob "Morning brief"`, as the
  plugin's `brief_text` does. Hermes posts a failed run's notice the same way ("⚠️ Cron 'Morning brief' failed"), so that
  is told apart. Today is this device's day: a brief written late in the evening where the phone is now isn't today's the
  next morning, whatever the Mac's clock said.
- `existingBotChat` only looks. `botChat` makes a missing chat, which a question to Siri shouldn't.
- `/api/jobs` leaves out routines that are off unless asked, so a paused brief looked like none.
- Hermit's Face ID lock lives in the app's window, and Siri can't ask for it. With it on, nothing is read, not even a
  count.
- `requiresLocalDeviceAuthentication`, so an unlocked watch or another device can't stand in for this phone.
- A 401 or 403 from any bot stops every saved copy, since the device may have been removed. It's kept between launches
  (`refusedProfiles`) until that bot answers again or the device pairs again, and the saved list is deleted.
- The lock, the pairing and the server are checked before asking and again right before speaking.
- A hidden bot's cards are counted, as on Waiting on You, and never named.
- Keeping a project private is about the Lock Screen. Brief Me reads people their own brief, on a phone they just
  unlocked, so a private project in it is read. What's Waiting still leaves out private titles, as the widgets do, and
  saves no titles at all: one could be made private later, and the projects list kept here doesn't say which are.
- `WaitingList.covered` holds the chat each bot was checked in, so a bot or chat that's new since never inherits an old
  "nothing". Its time is when the Mac was asked, and an older request's answer never replaces a newer one's.
- Hermes holds a brief it can't deliver and delivers it later, so the routine's `last_run_at` has to be today as well.
  That's only written after delivery, so one that arrived since `live_execution` was claimed counts too.
- Pairing with another server clears everything kept from the old one's chats and each bot's session. Names, looks,
  order and which chats show session pills stay. Before, bots of the same name kept the old server's chats.

## Apple Watch

`HermitWatch` asks the iPhone (`PhoneLink`), which asks the bridge as the app does (`WatchRelay`). `WatchShared/Wrist.swift`
is everything the two say to each other.

- Only `sendMessage` with a reply is used. It wakes Hermit on the iPhone and fails at once out of reach. The transfers that
  queue would deliver an Allow hours later. `updateApplicationContext` keeps one copy of the last check, each replacing the one
  before, and it holds no request words (`WristSummary.kept`).
- The reply and error closures must be `@Sendable`. Otherwise Swift takes them for the main actor's, and the app crashes when
  WatchConnectivity calls them from its own thread. It compiled without a warning.
- The inbox's `title` for an approval is cut at 120 characters and leaves out the command, so nobody should approve from it.
  The phone reads `/controls` for the whole request. One the watch can't show whole is answered on the iPhone: over 4,000
  characters, a field that can't be read, a file's changes (`file_diff`, `edit`), an `effect`, or Hermes's own "partial preview"
  of a long write (`PendingControl.isIncomplete`).
- The bridge looks for a private project's name in an approval's whole description and command (0.75.75). Before, only in the
  first 120 characters of the description, and the watch shows all of both.
- On an approval's alert Deny comes first and isn't marked destructive, so it isn't red. Double Tap on a watch takes the first
  action that isn't destructive, which was Allow.
- An answer carries what was on the watch's screen. The phone refuses it if it's over 20 seconds old, if the switch is off or
  the lock on, or if the prompt, its generation or any of its words have changed. After asking Hermes it checks the lock, switch and
  server again, and that the bot is still there, not hidden and in the same chat. Then `ApprovalAnswer` sends it once, as for the Lock Screen.
- Once an answer has left the watch, any error or silence is "may not have gone through". Only the phone's own word settles it.
- The wrist check (`deviceOwnerAuthenticationWithWristDetection`) runs on the watch, and the phone can't confirm it did. A
  simulated watch has no passcode, so a debug build there takes `HERMES_WATCH_UNLOCKED=1`.
- Every look asks about `inboxSessions`, all of them, for the badge's sake, as Siri's answers do.
- A watch out of reach keeps its last copy until it next connects, so turning the lock on can't clear it at once.
- The watch target's objects in the project file each have one line and an ID starting `99`. `scripts/watch-project.sh` drops
  those lines to build on a Mac without Xcode's watchOS platform. Keep to that when adding to it.
- The watch face reads a copy the watch app saves in the watch's own app group (`WristGlance`), again with no request words. A
  new copy from the iPhone wakes the watch app to save it. The iPhone only sends one while Hermit runs there, so with both apps
  closed the face goes to a dash after 15 minutes, by design: an old number would read as current.
- Installing a build on a simulated iPhone doesn't put its watch app on the watch, and removes one put there by hand. Install
  the iPhone app first, then `Hermit.app/Watch/HermitWatch.app` on the watch.

Chat from the watch (`WatchChat.swift`, `WristChat.swift`, `ChatView.swift` in `HermitWatch`):

- **Private projects.** The inbox's `private` only looks at a chat with something waiting or unread, and at 600 characters of its
  last reply, which is right for a widget and not for a chat's history. So the phone puts together what the watch would get, then
  posts every word of it, uncut, to the bridge's `/private-check` (0.75.76), and sends that same copy only on a clear no. A message that
  lands in between is neither judged nor shown. It covers both sides' messages, a reply still being written, the step, what's waiting,
  the suggestion, and each card whole, its choices included. Markdown goes along both raw and as shown, since a link in the middle of a name hides it.
- It fails closed. No answer, an error or an unreadable projects file shows no history, and a 404 is a bridge that needs its update.
  `load_projects` reads a broken file as no projects, and `bot_cards` leaves out a bot whose database can't be read, which suits
  their other callers. So `private_words` reads strictly: a file of the wrong shape or a failed read fails the check. A chat that isn't
  the profile's own is a 409 and never a 404, which would read as an old bridge. A send asks the same again.
- A card is judged as the watch writes it too, since "Knee" and "Rehab" in a field's two halves make a name only together. Only a card in
  the copy that was judged can be answered, and not an older one behind three newer.
- It's about what shows on the wrist. The words being sent, and the names of bots and side chats, which widgets and the watch's
  list already show, aren't judged.
- It can't catch a private project talked about without its name, unless the chat's only project cards in the last half hour were
  about it. A name that's misspelled, in another script or split over two messages is missed too, and with Projects off nothing is private.
- `try?` on a call that returns an optional flattens it, which made "too old to say" and "failed" the same. `wristVerdict` catches instead.
- **Sending** is `ChatModel.deliver`, which is `send` with word of how it went. While the bot works, `send` keeps a message in the
  app until the turn ends, and iOS may have suspended the app by then. So the watch's goes to Hermes at once: into the turn by the
  person's own setting for a busy bot, or into Hermes's own line, as a reply typed on a notification does.
- Each message has an ID, kept by Send again and by the same tap on a card, and it's the run's `Idempotency-Key`. Hermes answers the same
  key and body with the run it already has, for 24 hours after that run's last change, so nothing runs twice even when the iPhone app was
  closed in between. Other words under the same key are a 409, so words sent to another chat get a new ID. The phone also remembers the last
  30 itself. A repeat never goes into a running turn, where there's no key. One that had arrived can show twice on the iPhone until the
  chat is opened afresh. Retry on the iPhone goes away once the same words are sent from the watch.
- Hermes's "rejected" for a correction can come after it was delivered. Only with `delivered: false` did no agent see it, and only then is it
  sent as a run, after the lock, switch and chat are checked again. An older Hermes that leaves `delivered` out gives "may not have gone through".
- The store's bot and the open `ChatModel`'s can be on different sessions after Hermes moves a bot to a new chat. The send reloads the
  model, and refuses if it's still on another or in the middle of a turn there. A draft takes nothing live from such a model.
- On the watch, `WristOutbox` holds unsent words with the chat they were written in. When the bot has moved, even while the text input
  covered the screen, it says so and waits for another tap. A card's tap never touches them.
- The plugin takes the first `[Card decision:` line in a message, so `withoutDecisions` makes any in a bot's own button text, card title or
  draft plain before Hermit adds its own.
- A card's choices are only offered when nothing on it does more than answer (`RichCard.wristChoices`), and the answer carries a mark of
  the card's words, which the phone compares with the card as it is now.
- `TextFieldLink` opens the system's text input. Which way it opens, by voice or keyboard, is the watch's choice. `WKInterfaceController`
  has a call that once went straight to dictation, but it needs a controller that a SwiftUI app doesn't own.

## Contact names for Messages

- `imsg` resolves names through the Contacts framework, and macOS only grants that to a process that can
  show its prompt. Hermes's gateway can't, and `imsg` then returns raw handles with no warning: with and
  without `--no-contacts` gave the same 5 named chats of 20, four of them group titles.
- Full Disk Access, which the gateway already has for `chat.db`, also covers the Contacts database, so
  `hermit_contacts` in the plugin reads `~/Library/Application Support/AddressBook` itself, read-only. The
  top-level database is nearly empty: the people are under `Sources/<id>/`, one per account, so it reads all.
- Numbers are compared by their last ten digits. A lookup takes at most 30 handles, a name search returns
  at most 5 people, and there's no way to list everyone. It's refused while Read and send messages is off, in the tool
  itself, since the hook that guards `imsg` only sees other tools' arguments.
- This shell can't read `chat.db` or Contacts, on purpose. To check either on the live Mac, ask a bot in
  a test Bot Chat for counts and column names only.

## Dictation engines

The owner found Apple's dictation unreliable, so the Dictate button can also use the Mac or Whisper on the
device (`DictationEngine`, Settings > Chat > Dictation). Apple's path in `VoiceSession` is unchanged and
stays the default. The other two are `StretchDictation`: the call's `CallListener` and `UtteranceDetector`
record and find the pauses (with `keepsListening`, so a finished stretch doesn't pause it as a call does,
and `maxLength` 28 s, inside Whisper's 30 s window), and a `StretchTranscriber` writes each stretch out.
Stretches are written out one at a time, in order, and joined into a growing transcript that goes through
the same `DictationDraft`, so typing mid-dictation works as before. Stop hands back the stretch in progress
(`CallListener.finish()`), and Send waits while anything is still being written out. A failure stops
dictation, keeps what was written and says why; nothing ever falls back to another engine, and nothing
from Apple runs alongside as a preview. Only the microphone is asked for, not Speech Recognition.

- **A phone's microphone is quiet, and a recording isn't.** Both engines passed in the simulator on generated
  speech and heard nothing on the phone: dictating, an iPhone gives a room of about 0.005 and speech of 0.01
  to 0.03. The pause finder's levels now come from that (see docs/VOICE.md). Before trusting a change to it,
  read real levels with `scripts/dev.sh voice`: Hermit Dev and debug builds log levels, pauses, timings and
  errors, never words, to `Documents/voice.log` (`VoiceLog`).
- **Mac**: `POST /dictation` takes 16 kHz WAV and runs `hear_on_mac`, the call's own `VoiceWorker`, so
  there's one transcription path. It reads the WAV header and refuses more than 60 s, besides the byte cap.
  A timer stops the worker ten minutes after the last stretch, since only `prune_local_calls` did before.
  `macDictation` is in `ON_UNLESS_OFF` and `KEPT_INTEGRATIONS`, like `macCalls`.
- **Trap**: Parakeet reports silence as a failure ("wrote no output file"), so `/dictation/status?check=1`
  only wakes the worker with half a second of quiet and treats an answer of any kind as alive. Whether
  hearing really works is `worked`, from the last real stretch.
- **Whisper**: WhisperKit 1.1.1 (`argmaxinc/argmax-oss-swift`, which `argmaxinc/WhisperKit` redirects to),
  a Swift package pinned exactly in the project with `Package.resolved` committed. Since 1.0 it has no
  swift-transformers dependency, only swift-argument-parser for its command line tool, and a cold resolve
  takes about 3 seconds, unlike WebRTC's binary package, which hung and is still vendored. CI and both
  release scripts pass `-onlyUsePackageVersionsFromResolvedFile`. Models come from
  `argmaxinc/whisperkit-coreml` into Application Support/Whisper, marked excluded from backup. The model
  folders hold no tokenizer, so each model is loaded once right after download, which fetches it and lets
  Core ML prepare the model; a `.hermit-ready` file then marks it installed, so a half download never
  counts. WhisperKit is Swift 5 and not `Sendable`: `WhisperEngine` is an actor that makes and uses it
  only inside itself (a `Task<WhisperKit, _>` crossing out of it drew region-isolation warnings).
- WhisperKit has streaming (`AudioStreamTranscriber`), but it records with its own audio processor and
  re-transcribes a growing buffer, so both engines transcribe at pauses instead, with one recorder.
- **Nothing heard is thrown away.** Dictation's `CallListener` runs with `keepsWholeSession`: it keeps every
  sample (ten minutes at most) and hands over stretches as ranges of that one recording that meet end to
  end. Quiet before speech is trimmed to 0.4 s, so a stretch never carries a long silence. A stretch that
  hits `maxLength` (25 s, leaving room for that lead-in) is cut at the quietest tenth of a second in its last
  two, not mid-word, and the rest starts the next one. `minSpeech` is 0.2 s for dictation, so "yes" isn't
  dropped as a cough, and anything shorter still lies inside the span a second pass reads.
- **Dictation hears softer speech than a call.** The owner's first try on the phone wrote out nothing: the room
  was 0.0003 to 0.002 and their speech peaked at 0.006 to 0.012, so a call's bar of 0.008, held 0.12 s, was
  never crossed. Lowering it to 0.004 wrote something out, and still lost words: peaks aren't sentences, and most of
  a sentence is far below its loudest moment. Played at the levels the phone logged, generated speech lost a fifth
  to a half of its words to the pause finder, while the same model given the whole recording got them. So
  dictation's detector now starts at 0.0016, stays down to 0.0011 and begins with the room at 0.0005 (it began at
  0.004, which put the first bar at 0.01). A louder room raises it: `learnsFromDips` takes the quietest moment of the
  last three seconds as the room, in speech too, or a hum over the bar would never sound like a pause. And
  whatever the bar, sound over the room's level is never trimmed as quiet (`faint` in `CallListener`): it goes with the
  next stretch, up to 4 s of it, or alone at Stop. And as a net, Stop with nothing handed over yet but a session peak of 0.004 or more
  sends the last 25 s as one stretch, since the trimming of quiet had thrown that sound away.
- **Second pass, only once listening is over.** The stretches are read again as longer pieces of sound, grouped to
  fit the transcriber's `window` (28 s for Whisper, 55 s for the Mac), by `Reread`, right before the tidy and in the
  same task. So it's done in the composer after Stop, or carried by a sent message, and Send doesn't wait on it.
  It used to run 1.4 s into a pause too. The transcriber does one thing at a time, so words said after the
  pause didn't show until up to 28 s of sound had been written out again: don't put it back. A new dictation
  stops it before its next group. `DictationRevision.isFaithful` sets an answer aside unless most of the words
  match in order (longest common run at least 60%, length within 0.6 to 1.6 times): Whisper given odd sound
  makes up sentences. `DictationDraft.revise` refuses once anything was typed mid-dictation, so a typed edit
  is never undone; that dictation keeps its first version.
- **Dictate stays beside Send** once the box has words, so a typed message can go on by voice; dictated words go
  after what's there. It also starts while the last dictation is being tidied, and goes on from it: the draft carries
  the words over (`DictationDraft.continued`) and both are tidied together, unless something was typed between.
- **Apple's engine** (`VoiceSession`) had four ways to lose words, all fixed: Stop called
  `cancelAndFinishNow()`, which drops what the analyzer hadn't finalized (now
  `finalizeAndFinishThroughEndOfInput()`, four seconds at most); nothing restarted the engine after a route
  change or an interruption, so AirPods connecting left it dead while it still showed Stop (`MicCapture`
  now reinstalls the tap, and `AudioFeeder` rebuilds its converter when the format changes); a failing
  results stream was swallowed by `try?` (now stops dictation and says why); and the microphone only
  started after the language check and `prepareToAnalyze`, so the first words were lost (`MicCapture`
  starts on the tap and holds up to 20 s until the analyzer takes it). At Stop the whole recording, up to
  two minutes, goes through a fresh `SpeechTranscriber` with the `.transcription` preset, and the bots'
  names are given as `AnalysisContext` contextual strings. It now logs to `VoiceLog` like the others.
- **Tidy** (`POST /dictation/tidy`, integration `dictationTidy`, on unless off): the call's default model
  (`front_default`) at temperature 0, with instructions to fix only punctuation, sentence breaks, fillers,
  spoken self-corrections, number formats and obvious mishearings. It reads the reply itself rather than
  through `front_answer`, which strips characters to make text speakable. Both the bridge and the app run
  the same faithfulness test. With the local Qwen 4B it took 3.0 s cold and 0.6 to 0.7 s warm for two
  sentences. The app skips it under four words. oMLX lets an idle model go after 15 minutes, and then a tidy took 4 to 9 s,
  so starting dictation wakes it (`wakeTidy`, `{"wake": true}`; `wake_tidy` asks only a local model, at most once a
  minute). An older bridge sees empty text and does nothing. `TIDY_EXAMPLES` are given as earlier turns: told to join
  sentences cut at a pause, the 4B model mostly didn't, and shown one it did.
- **Send doesn't wait on the tidy.** On a phone it took 1.6 to 4.5 s, all of it with a spinner where Send
  was. Now `DictationController.send(then:)` waits only for the words to be written out (and Apple's
  read-over), then hands the composer a `TidyLater`: the tidy request already under way, the dictation's
  `DictationDraft` copy and the text as sent. `ChatModel.stage` shows the bubble at once, as said, and
  queues the message under an id in `tidying`; when the answer comes (or after `tidyWait`, 8 s) the queued
  input and the bubble become the tidied text and `sendNextQueued` sends it. A queued message waiting only
  on its tidy isn't shown as pending, and "Reading your message" shows meanwhile. Order holds:
  `sendNextQueued` won't pass a message still tidying, and anything sent meanwhile is queued behind it (as
  `.queue`, since there's no turn to steer). Send during "Tidying" (after a plain Stop) takes over the
  composer's request rather than asking again; `round` keeps a finished tidy from stopping a newer
  dictation. A reply quote is added after the tidy, since `DictationDraft.revise` needs the composer's text
  exactly. Undo isn't offered on a sent message. Slide-away on hold still tidies in the box.
- **The tidy deadline must not join the request.** The tidy closure awaits an already-running task's
  value. Cancelling a task-group child waiting on it does not cancel that task, and leaving the group
  still waits for the child. A buffered one-result stream races the answer against the deadline, cancels
  the losing waiter and releases the caller without joining it. Late answers cannot change the sent text.
  Test with an independent request, not only a cancellable sleep inside the raced closure.
- `DictationController` owns one composer's dictation for every engine: the phases ("Starting",
  "Listening", "Writing out", "Reading it over", "Tidying"), the waveform's levels at 15 Hz, "Can't hear
  you" after 5 s with nothing above 0.007, and Stop's sequence. Stop tapped while the microphone is still
  starting waits for it. Send and Return mid-dictation call `stop(then:)`, so nothing is sent before the
  words are finished.
- **Words flow in.** The composer's binding always holds the whole text, so `DictationDraft` and Send
  see what they always did; `ComposerField` only colors it. When the text is replaced from outside while
  `flows` (dictation busy), `WordFlow` finds where old and new part: new words at the end are painted
  clear and revealed by a display link at 45 letters a second, faster when more than a third of a second
  behind; a change more than 48 units back is a second pass or tidy and cross-fades. The height comes
  from the revealed part (`flowHeight`), or a long stretch would open the box several empty lines at
  once, and past six lines the offset is set by hand: `scrollRangeToVisible` did nothing there and the
  flow ran on out of sight. Typing settles everything at once, so typing attributes never pick up the
  clear color.
- **Words as you speak** (the Mac and Whisper, `StretchTranscriber.writesAsYouSpeak`, setting `dictationLive`).
  `CallListener.stretchSoFar()` hands over the stretch in progress without ending it, and
  `StretchDictation.watchLive` has it written out once it holds 1.2 s, then again each 0.8 s of new sound,
  one look at a time, never while a finished stretch waits. The result is `saying`, shown after the
  pieces; the finished stretch replaces it. A look's last word is held back while the speaker is still
  loud, since a word cut short is misheard, and shown once 0.3 s were quiet. A look that comes back after
  its stretch finished is dropped (`finishedUpTo`). Each look hears the stretch from its start, so looks spread out
  as it grows (`liveStep(at:)`). The Mac's go through `glance`, which gives up after 5 s and isn't sent in Low Data
  Mode; a failed look is ignored, and only a finished stretch can stop dictation. It costs data: 16 kHz sound is
  32 KB a second, and eight seconds said in one breath send about five times that. `HERMES_DICTATION_LIVE=1` (debug) turns it on for any engine. The
  voice log has each look's time and a total at Stop.
- A chat can be left while iOS is still asking about the microphone. Both dictation paths note their generation
  before the wait and stop if it changed, or the microphone came on for a chat no longer on screen.
- Hold to talk is in `ChatView.dictateButton`: a `DragGesture` held 0.35 s starts dictation, and letting go
  calls `stop(then:)` and sends. The button and its hold state share one branch of `trailingControls`, or
  the touch is lost when recording starts and the controls change. A touch taken away, such as by the first
  permission prompt, never calls `onEnded`, so `@GestureState` catches it and stops without sending.
- `HERMES_DICTATION_FILE=<wav>` (debug) plays a file through the listener in place of the microphone, which
  is how dictation was tried end to end on this Mac, which has none. `WhisperLiveTests` downloads real models
  and transcribes when `TEST_RUNNER_HERMIT_WHISPER_AUDIO` names a folder of WAVs; it's skipped otherwise.

## iPad and Mac

- **Hand every sheet the store.** On Mac Catalyst a sheet over a full-screen cover doesn't inherit
  `@Environment(AppStore.self)`, and reading it crashes, though the same code works on an iPhone. Any sheet or cover
  whose content, or anything inside it, reads the store needs `.environment(store)`.
- **A Mac app is hardly ever in the background**, so work tied to returning from it may never run. Updates are looked
  for on a timer (`MacUpdater.watch`).
- The split view's column visibility follows `@AppStorage("sidebarHidden")`: `.detailOnly` when hidden,
  `.all` otherwise, so the system never slides the list over the chat on its own. `SidebarToggle` sits where the
  back button is on iPhone (`besideList`), in chats, group chats and the empty detail. The system's own toggle
  is removed with `.toolbar(removing: .sidebarToggle)`, or the empty detail shows two.
- ⌃⌘S is a hidden button on the split view, not a menu command: a `CommandGroup(before: .sidebar)` crashed the
  iPad at launch while UIKit built its menus (SIGABRT in `UIMenuBuilder`).

- Wide windows (1060 points and up) use three columns: `PlacesSidebar`, the place's list (`placeColumn`), and
  `detailColumn`. Narrower regular windows use a separate two-column split with the places in the list's title
  (`PlaceTitle` reads `placeSwitcher`). A three-column split given `.doubleColumn` still showed all three on an
  iPad in portrait and squeezed the chat, so the two layouts are different views, not one view's visibility.
- Waiting, Tidings and Routines (`HomePlace.isFeed`) get a two-column split, places and the page, since in the
  middle column they were squeezed while the right sat empty. `show(_:)` from one switches to Chats.
- **Files dropped on a chat** (`FileDrop`, Mac only) are heard by a `UIDropInteraction` on the window, which takes what's let
  go over the chat. Every `UICollectionView` comes with a drop handler that does nothing without a delegate, and the
  message list's kept every drop from the chat, SwiftUI's `onDrop` included, so `PinnedCollectionView` removes it. The
  message box keeps its own for words, and hands files on. Finder's drags carry no name and no address, only the file's
  type and `com.apple.finder.node`, which is how a text file is told from dragged text (`DroppedItem.kind`).
- The Mac folds the places column when its divider is dragged; the visibility binding records that in
  `placesShown`, and the page's title then offers a button back (`PlaceSwitcher.showPlaces`). Before, the
  binding ignored it and the places were gone until relaunch. It isn't saved: a new window shows them.
- **On macOS 27 a mouse wheel's scroll has no distance before acceleration**, and UIKit raises "Missing expected
  nonaccelerated scroll delta" when a gesture asks for it. AppKit swallows the error, but each one leaves UIKit's
  count of nested events a step higher, and at five it stops the app inside `-[UIApplication sendEvent:]`, on whatever
  event comes next. So the crash report shows a mouse move and nothing of ours. The first error is in the Mac's log:
  `log show --predicate 'process == "Hermit" AND subsystem == "com.apple.AppKit"'`. `WheelScrollFix` answers with the
  accelerated distance.
- Swipe actions on inbox rows are compiled out on Mac Catalyst. A trackpad swipe squeezed the row to a sliver.
- Debug walk-through of the Mac app without clicking: `HERMES_PAIR_ADDRESS` and `HERMES_PAIR_CODE` pair at
  launch (make the code with the bridge's `new_pair_code`, never print it), `place` in the app's defaults picks
  the place, `HERMES_PAGE=area:<name>` or `project:<name>` opens a page, `HERMES_PLACES=folded` starts with
  the places folded.
- Pages shown in a column get `inColumn` (no close button) and Projects gets `openPage`, which puts a project
  or area page on the right instead of opening a sheet. `show(_:)` clears the page, so a chat opened from a
  page replaces it.
- Regular width uses `NavigationSplitView`, and `HomeView.show(_:)` picks the column or the stack. Anything that
  opens a chat must go through it.
- ActivityKit doesn't exist on Mac Catalyst, so `LiveActivities` and `BotActivity` compile to stubs there, and
  the `HermitLive` extension is filtered to iOS in the project file.
- Extensions embedded in the app must also set `SUPPORTS_MACCATALYST`, or the Mac build refuses them.
- `MacDesktop` gives the window what an iPad app doesn't: no title over the content, a smallest size, and
  Esc closing whatever is on top. Claude can't press keys or click in the Mac app, so shortcuts need the
  owner to try them.
- The Mac app updates itself (`MacUpdater`). It reads `mac.json` at the root of the public `hermit-bridge`
  repo, downloads only from that repo's releases, checks the disk image's fingerprint, and a small script
  checks the developer's signature, waits for the app to quit, swaps the copy and opens it. The build
  number decides what's newer, so iPhone, iPad and Mac share one.
- The computer updates its own plugin and bridge (`auto_update_step`) while `autoUpdate` is on. What's running comes
  from each gateway's own answer, plus what only the bridge knows (`in_use`), and has to be clear
  on two looks at least five seconds apart. The files come first and the restart waits again if a turn started meanwhile. Until the restart,
  `installed` is the version running (`RUNNING_VERSION`), not the one on disk, or the app would say "Up to date" while
  the old one runs. `auto-update.json` keeps the last version tried, so a refused version or a restart that didn't
  take can't loop. The install is `hermes plugins update` with no terminal and never `--force`, so Hermes's security
  scan still decides. The switch trusts whoever can push to `hermit-bridge`, which is why it's off to begin with.
  A device with Computer on turns it on, and any key turns it off.
- **Update in Settings or the inbox asks the same loop** (`start_bridge_update`, kept in `bridge-update.json`), so there is one
  way to update. A request sets `update_wake`, since the loop may be asleep for ten minutes. It counts with the switch off and
  for a version just tried, and an open chat doesn't hold it, since whoever asked is looking at Hermit. It waits an hour at
  most, or a minute when Hermes can't say what's running.
  - **Who:** `safety_refusal`, as for restarting Hermes, and again right before the download and the restart. Any bot's key
    could do it before.
  - **Looking must only look.** `open_gateway` goes through Hermes's `ensure_gateway_runtime`, which starts a gateway that isn't
    running and ends one from before Hermes was updated, in the middle of its work. `look_at_gateway` uses
    `discover_gateway_endpoint`. An absent gateway has nothing to interrupt, one that's starting or draining is a restart, and any
    other has to answer `active-work` itself. Hermes's `live_work` isn't used, since for a gateway too stuck to answer it
    believes a file up to two minutes old.
  - **Which gateways:** the main one, bots set to stand alone, and every `ai.hermes.gateway*` in launchd, because
    `gateway install --force` makes one for a bot that isn't set to stand alone. `HERMES_HOME` in its file says whose it is.
    One without that counts as unknown, and the app names it.
  - **Nothing follows a request.** `asked_update` works its state out from the file each time it's read, and writes an ending down
    for good, whoever was looking: once it's restarting, a bridge running a newer version than the one that was asked means it's done, and five minutes without that means
    it failed. A bridge that came back by itself after the download says the bots still need a restart. So
    a bridge that restarts meanwhile goes on waiting, and the app never shows a wait nobody is carrying out.
  - **Locks** are taken in one order: `bridge_update_lock`, routines, `restart_lock`, `update_asked_lock`. The last is held only
    to change the file and start the restart, so Cancel answers during a download and can't cross the restart.
  - **Restart when idle** goes first. An update isn't taken while one waits or is going, and one that waits lets a restart
    asked for later go ahead. Once the files are being fetched a restart is refused, as before.
  - **Cancelling** also holds the computer's own update for six hours, or it would install the version just called off. The
    files may be there already. Then the new version starts at the next restart, and the app says so.
  - **Routines are held** (`routines_held`) in every bot, ones with a gateway of their own included, from the last look until
    the restarts are done. The new bridge ends that by replacing the old one. A Hermes without that lock updates as before.
  - **On Linux** Hermes restarts its own gateways with `gateway restart --all --detach`. Without `--yes` it refuses when something
    has just started, and then the bridge isn't restarted either. Without `--detach` a gateway with no service would run inside the
    script for good. `systemd-run --scope` keeps one started that way out of the bridge's own service, which systemd
    stops whole. Both flags came with Hermes 0.22.3. On 0.22.1 and 0.22.2 the command fails and the app says to update Hermes.
  - **"Updated" means the new bridge is running.** It doesn't check that each gateway came back. A restart command that failed
    leaves `bridge-update.failed`, and then the app says what didn't happen instead.
  - **What's left on a Mac:** work that reaches a bot between the last look and its gateway stopping is cut off, a routine
    started with Run now included, as `launchctl kickstart -k` doesn't wait. That's a moment for the main gateway, which goes first,
    and longer for each one after it. Routines are held for two minutes at most, so a slower restart can cut one off.
  - **What's left on Linux:** `--all` leaves a bot with a gateway of its own on the old version until that one is restarted. With the
    main gateway not running it stops every other one instead, and one made with `--force` is only looked at on a Mac.
  - **What's left anywhere:** a device that loses Computer in the milliseconds between being let in and its Cancel being carried
    out still cancels. A device that loses Computer and gets it back with nobody looking in between keeps its request. Any
    device can remove another, which ends that one's request, and any key can turn the automatic update off. Those last two are
    meant to be so.
  - `GET /updates/bridge` asks GitHub at most once a minute, since the app looks every three seconds while it waits. `waits`
    in the answer tells the app that the bridge waits. Without it the app keeps the old warning that replies stop.
- `HomeNotices.neededPlugin` is the oldest plugin with everything the app uses. Preflight checks it isn't newer than the
  plugin here, and `scripts/check-bridge-published.sh` stops a release whose bridge isn't the published one.
- The signature check is a requirement given to `codesign` (`MacUpdater.requirement`): Apple's own chain, a
  Developer ID certificate, this team and this app's ID. The details `codesign -d` prints are only what an
  app says about itself, so never decide by reading them. Gatekeeper (`spctl`) then has to accept it, which
  a notarized release passes. Hermit Dev has an ID that's never published, so it doesn't look for updates.
- Settings' Face ID lock is a window of its own above everything on iPhone and iPad (`LockWindows`), because
  an overlay on the root view sits under every sheet and full-screen page. It asks for Face ID once per
  lock: the prompt itself makes the app inactive and active again, so asking at each return would never
  stop after Cancel. On the Mac it's still an overlay, and the app isn't covered for merely being behind
  another window.

### Mouse and keyboard in the live views

`LiveSurface` is the one place input comes in for the computer's screen, the bot browser and the Android phone.
`docs/MAC-SCREEN.md` says what it does. The traps:

- UIKit keeps the right button's touches from a view's `touchesBegan`. Only a gesture with `buttonMaskRequired` gets
  them, and that gesture also takes a plain finger tap unless its `allowedTouchTypes` leaves fingers out: every tap on
  an iPhone was a right-click.
- A scroll gesture's own location drifts by as much as it scrolls. The place to scroll is where the pointer last was.
- Letters are left to `insertText`, which knows the layout, the accents and key repeat. Only keys that type nothing, and
  shortcuts, are taken from `pressesBegan`, which never repeats, so held arrows repeat here. Not with Command, since a Mac
  doesn't say when that key comes up.
- The Mac's menus see a shortcut before the view does. `PushManager.buildMenu` takes out the ones that clash while a
  live view has the keyboard (`LiveFocus`), or Command-W closed Hermit's own window.
- A large iPhone (Plus, Pro Max) is a regular width on its side, a smaller one isn't. `HomeView` used that to switch to
  side by side columns, which threw away the page the live view was opened from and closed it. An iPhone never splits now.
  Check anything that turns on both sizes.
- To test without touching the real pointer, make events inside the app and hand them to its `UINSInputView`. Posted
  events go to whatever window is in front. Made-up right clicks reach no gesture in any app, so they prove nothing.

## Swift 6

Closures that iOS calls on background queues must be defined outside `@MainActor` types. Inside one, they
inherit its isolation and crash at runtime. This caused the first voice crash, and `VoiceSession.swift`
shows the pattern. A second crash came from an `AVAudioEngine` tap with a bad format, so keep the format
guard. `HermitNotifications` is Swift 6, and `HermitShare` is Swift 5.

## Hermes

- One session ID can exist in several profiles' databases, as stale imported copies under other titles.
  `session_owner` prefers the copy titled Bot Chat. Where the profile is already known, such as a Live
  Activity's registration, use that instead of looking it up.
- Check a profile's own database. Stale session copies in the default database caused 404s for four bots.
- Approvals only reach a turn with a viewer attached, which is why the bridge's `Watcher` attaches to
  phone-started turns. Dropping the socket leaves the turn running.
- Group calls need the local socket, with a host-scoped ticket (`scope="host"`).
- `profiles.configure` is Hermes's own editor, so its cost and data-policy confirmation still applies.
- Hermes has no model allow-list, and its catalog lists everything a provider sells. The picker's
  configured list is built from each bot's model and fallbacks.

## Edges and fades in a chat

- Everything in a chat shares one gutter, `Theme.gutter` (16 points): the header, the pinned line, the
  bubbles and the composer. They used to sit at 20, 12 and 24.
- The chat is solid behind the header and behind the composer, then clears, drawn as each one's
  `.background` so it's always as tall as what's really there. Glass by itself left the text behind it
  readable, which looked like two things printed on each other while scrolling.
- On a Tidings card the kind's icon sits level with the middle of the title, however many lines that is,
  and the text starts under the icon at the card's edge, as the buttons and source do.

## How a reply streams

- The network delivers a reply in bursts, so it's held back and revealed by a pacer (`StreamPace`): a
  word at a time, at a speed that eases towards clearing the backlog in two seconds, between 50 and 190
  characters a second. When the turn ends the limit lifts and the rest is revealed over two or three
  seconds. It is never dropped in at once. Before this, a fourteenth of the backlog went out every tick,
  which was fifty words a second after a burst.
- New words fade in without any per-word timer. `StreamEdge` is a `TextRenderer` that draws the last
  eighteen letters of the growing block faint, so a letter brightens because more arrived after it. When
  the words stop for a moment, `settled` animates the faint end to full.
- The list follows growing replies and newly appended messages with one display-linked, critically
  damped motion (`TranscriptMotion`). New heights retarget it without resetting velocity, including
  large cards. Newly appended visible rows fade and lift over 0.25 seconds. History loads and search
  jumps do not use arrival motion; dragging cancels following motion and Reduce Motion skips it.
  Large live-row sizing suppresses animation only inside that list's layout pass, never globally.
- When the turn ends, the finished reply takes the streamed one's place in a single step: `load` clears
  `streamingText` in the same statement that sets the new lines (`endsStream`). A moment apart, the list
  held both, jumped to fit them, went blank for a frame, then slid back. The streaming text's blocks are
  thirteen points apart to match the finished message exactly, so nothing moves at the swap, and the list
  avoids growth-only glides for half a second after its rows change (new tail arrivals are explicit).
- What a bot is doing away from this chat (`awayActivity`) floats above the composer and is not a row in
  the list. The Mac reports a bot as working for a little while after a turn, and the bot may tidy its
  memory then, so as a row it appeared the moment a reply landed, pushed the reply up, and let it drop
  back when it went.
- Floating means that line could sit over the bottom of the last bubble. The list keeps a fixed 26 points
  free under its last row for it (`activityRoom`), whether the line is showing or not, so nothing moves
  and nothing overlaps. Stretching the composer's fade up behind the line was tried first and shipped in
  build 19: it faded out the last lines of a reply, which is worse than the overlap it fixed.
- `StreamingMarkdown.tidied` keeps half-typed marks out of sight: an open bold or code mark is closed for
  now, and a link still receiving its address shows its words alone.
- To measure it, record the simulator with `xcrun simctl io recordVideo` and compare frames
  with ffmpeg's `tblend=difference,signalstats`. A smooth stream changes a steady amount each frame.

- A streaming reply's blocks are views of their own (`MarkdownBlock`). One the reply has finished with is
  told apart by its place and the reply's number and skipped, without comparing its text.
- A list item or heading is finished when its line ends, and anything else at a blank line. A line with a
  bar in it waits for the blank line, since the next line could make it a table's header. Parsing in pieces
  has to give the same blocks as parsing the whole reply, which `StreamingTests` checks by feeding replies
  a few letters at a time.

## Presses and small motion

- Buttons that draw their own label use `.buttonStyle(.pressable)`, which sinks them a little while held.
  Small round ones pass a deeper scale, such as `.pressable(0.88)`. With Reduce Motion they dim instead.
  Otherwise they never dim: glass drawn at part opacity loses its blur. Inbox rows light up
  (`InboxRowStyle`) rather than shrink, since a shrinking row reads as a swipe starting.
- `.motion(_:value:)` is `.animation(_:value:)` that is immediate with Reduce Motion. Prefer it for new work.
- In the composer only the trailing controls animate, inside their own stack. Animating the whole row would
  slide the words being typed as the field changes width.
- The dot on the arrow back to the newest message comes from a turn ending while the list isn't following,
  not from a new last row: a finished reply's row changes its ID when the chat reloads.
- The inbox animates its order only when not searching, since results change with every letter.
- The hermit and the hops are play and check `Whimsy.isOn`. Press feedback and badges are not, and stay on.

## Development performance timings

Build 47 adds local `performance` entries to `voice.log` for chat cache, session resolution, message fetch,
call history, background layout and publication; layout reports cache misses among the warmed rows.
Dictation records final transcription and recheck handoff separately. Call setup entries include elapsed
seconds, and Mac call replies log the bridge's `hear`, `think` and `speak` durations when available.
These are development/debug logs, bounded and written on a background queue; no conversation text,
session identifiers, credentials or audio is added. `scripts/dev.sh voice` collects them. These timings
are stage measurements, not proof that a frame was presented or sound was audible.

Streaming bursts can exceed the usual reveal speed to catch up. Finishing gives the remaining animation
at most one second before revealing the rest; hidden chats and Reduce Motion reveal without pacing.
The generation guard keeps a cancelled pacer from clearing a newer one after its sleep finishes.
The final streamed-to-transcript swap and the existing layout/scroll anchoring remain the same.

## Suggested messages

- After a reply, the empty box shows a message you might send next (`NextMessage.swift`). A lone space or Tab takes it,
  as does the small button, since on a phone the keyboard is often down. It's never sent by itself.
- `NextMessageLoader` is a view of its own, so the chat screen isn't redrawn as messages come in. It asks when
  `ChatModel.replyToFollow` changes, which is nil while the bot works, while a card or approval waits, or after your own
  message. `suggestedFor` keeps the reply asked about, so one you typed over doesn't come back.
- The bridge (`next_message`) reads up to eight messages and asks the chat's own model, so the words go nowhere new.
  Any failure is only no suggestion. Answers, including none, are kept in memory for each reply.
- A chat's provider comes from Hermes's settings when its model is the bot's own. The session row's `billing_provider`
  can name another one, and says only "custom" for the owner's own servers (`next_model`).
- `tidy_next` refuses commands, addresses, hidden characters and stock phrases: a chat can quote a stranger, and what's in
  the box is one tap from being sent. Raise the bar in `NEXT_ASK`, then run `scripts/next-message-eval.py`.
- It has its own `VoiceWorker`, so a slow model never holds up a call or dictation.

## Where we left off

- A summary of one chat for an owner coming back to it. The app keeps, per device, when each chat was
  last on screen (`recap.seen.<profile>:<session>`, set on leaving and on the app going inactive) and asks
  for a summary when that's older than the owner's setting. A first visit only starts the clock.
- The Mac writes it (`chat_recap`), not the phone's own model, so it's the same on every device and can
  read more of the chat. It's kept in `recaps.json` against the id of the chat's newest message, so the
  model is asked once for each state of the chat. Raise `RECAP_PROMPT` when the ask changes.
- The Tidings bot writes it, because it's the one profile with no tools, connectors or memory. Running
  the chat's own bot as a one-off would load its plugins, add a session to its history and could send a
  push. The Tidings soul says to answer with cards, so the ask opens by saying this one is different, and
  `tidy_recap` refuses an answer that is JSON after all.
- The switch travels with the Mac integrations as `recaps`, and the bridge refuses while it's off. An app
  too old to know the switch leaves it as it was (`KEPT_INTEGRATIONS`). Otherwise the TestFlight copy
  would switch it off each time it synced while Hermit Dev had it on.
- Speech has three voices. Apple's is on the device. "Your Mac" calls Hermes's own `text_to_speech_tool`
  in a subprocess, so whatever the owner set up for Hermes is used with nothing configured twice. Hermes
  names the file it made, the bridge takes it only from the folder it gave, and turns Ogg into AAC with
  ffmpeg because iOS can't play Ogg. OpenAI's uses the key saved for calls. A Codex subscription has no
  speech of its own to borrow.
- ChatGPT's voice is a fourth (`LiveReader`). A ChatGPT sign-in has no "text in, sound out" service, only
  the live voice calls use, so reading aloud is a short call: the microphone is muted, the text is handed
  over as something to say word for word, and the call ends when the voice has been quiet for a few
  seconds. It needs the microphone's permission, because iOS won't open two-way audio without it. The
  service never speaks unless sound is arriving, so it can't be tried in the simulator on a Mac with no
  microphone. `purpose: "read"` tells the bridge to leave the bot's character and memory out.
- `RecapPlayer` falls back to the device's voice when the Mac's doesn't answer, and says so on the card.
  Play is off during a call, which has the speaker.
- The card sits under the header and not in the list. The list opens at its end, so a note at its top is
  out of sight in any chat long enough to need one.
- `HERMES_RECAP=30` in a debug build treats the opened chat as last seen thirty hours ago.
- The inbox has a summary of its own (`write_overview`), in a strip above Home's search field. Its switch,
  the chats it reads and whether it hears what's waiting all live on the Mac in `overview.json`, so every
  device shows the same line. Until the owner chooses, it reads what Tidings reads.
- Looking at Home is what asks for a new one (`GET /overview` calls `start_overview`), but a model is only
  asked when the material's hash has changed and half an hour has passed since the last try, failed tries
  included. So a glance never costs a call, and a model that's down isn't asked every thirty seconds. The
  arrow on the strip shortens the wait to a minute.
- The answer comes back at once with `running`, and the writing happens on a thread. The strip looks again
  every three seconds only while `running` is true.
- Waiting cards are read from `inbox.json`'s list of the chats the app tracks, with the same
  `session_counts` the inbox uses, so the summary and the tray can't disagree about what waits.

## The demo

- A demo has a made-up Mac inside the app (`DemoServer`). `store.api(for:)` returns a client for
  `demo.hermit.invalid`, and `HermesAPI.send` answers requests to that host from fixtures without touching
  the network. So screens load through their normal code, and a new screen works in the demo once its
  route has a fixture. An unknown read is a 404 with the demo's notice as its message, and an unknown
  write succeeds and does nothing.
- `DemoServerTests` calls the real `HermesAPI` methods for every fixture, so a model that gains a field
  fails a test and not the review video.
- The chats are made in `DemoData`, not served, and `ChatModel.load` does nothing in a demo. Home's
  previews, what needs you and the waiting cards are read from those chats so they can't disagree, and the
  fixtures tell the same story as the chats (the Contoso reply, the Lisbon trip, the checkout rollback).
  Change one and check the other.
- Small state is kept for the session (a closed Tidings card stays closed, a paused routine stays
  paused) and is reset on entering the demo. Nothing a demo does is saved: `persist`, device registration
  and the Keychain are all skipped.
- A made-up bot's reply goes through the same pacer as a real one, after a thought and a step.
- App Review uses the demo, so every fixture is fictional: `example.com` addresses and invented companies.

## File links

- A file name in bot text is a `hermit-file:` link. `MarkdownText` opens it itself (`OpensFileLinks`), so it
  works on every screen that shows bot text, and `FilePresenter` puts the viewer on top of whatever is
  showing with UIKit, since a SwiftUI sheet can't open from under another sheet.
- A screen says whose files its text names with `.environment(\.fileBot, bot)`. Without one, only a full
  path opens, through any paired bot's connection, and a name alone does nothing.
- The chat's finished messages are drawn by UIKit and keep their own handler in `ChatView`.

## Pictures in messages

- **What Hermes sends.** A bot attaches a file by writing `MEDIA:<path>` in its reply (Hermes's
  `MEDIA_TAG_CLEANUP_RE`), sometimes with `[[as_document]]` or `[[audio_as_voice]]`. Other platforms take the
  tag out and deliver the file. Hermit gets the text in three forms, all checked against a live bot: the
  stored transcript keeps the tag as written, and that is what a chat loads; a streamed reply carries it as
  written too; and a finished run's `output` may have an image tag replaced with the picture itself as
  `![image](data:image/png;base64,…)`, megabytes of letters. The app uses `output` only for the inbox preview
  and a call's spoken reply, so `MessageMedia.plain` and `.preview` drop the data there, and the bridge's
  `without_media` does the same for notifications, search results and a call's notes.
- **One parser.** `MessageMedia.take` reads a line and gives back its text and its pictures. Tags, the two
  flags and markdown images are cut from the text. A named image file (the ones `FileLinks` already links)
  stays as its link and shows as a picture too. Only `https` addresses load from the web; `http`, `file`,
  `data` and anything else is left as text. A tag for a document becomes a file link. Nothing inside a code
  block is read, so a bot can still explain the tag. `MarkdownDocument` turns a line's pictures into a
  `.media` block where they were named, joins neighbours into one grid, and shows a picture named twice once.
- **The size comes before the picture.** A row's height is fixed before it's drawn, so a picture's size has
  to be known first. `MediaSizes` keeps every picture's pixel size on disk (`Caches/chat-media/sizes.json`).
  A picture seen before is laid out exactly. One not seen yet holds a four-to-three space, and when it
  arrives `ChatTranscript` forgets that message's layout, measures it again and corrects the scroll position
  for rows above the screen (`TranscriptLayout.correct`), so what you're reading doesn't move. A grid never
  changes height, whatever its pictures turn out to be. `ChatModel` starts fetching the newest replies'
  pictures while the chat loads, so most rows know their shape before they're shown.
- **A reply that is still arriving.** Recording a live reply showed three things, each fixed. The streamed
  bubble first took the guessed shape and then settled back when the picture landed, so a lone picture never
  seen before now takes no room until its size is known, for up to 1.5 seconds (`MediaGallery`). The list
  resizes a self-sizing row with an animation, which suits a line of text, but a row growing by a picture
  was drawn under the message above it for a third of a second while the list had already jumped to its
  end: `TranscriptLayout` calls `liveJumped` for a growth of 90 points or more and `PinnedCollectionView.land`
  turns UIKit animations off for that one pass. Stripping the cells' layer animations afterwards did nothing,
  because the SwiftUI content follows the list's animation on its own. And the finished reply waits up to
  0.4 seconds for its pictures before it replaces the streamed one (`MediaStore.settle`), so it's drawn once.
  A view that waits on `MediaSizes.changed` has to read the counter it bumps in every branch of its body, or
  the branch showing nothing never redraws.
- **A web picture can carry text out.** Showing a picture sends its address to its site, so a bot talked into
  writing private text into one would leak it with no tap. `PictureGate.carriesData` holds an address with a
  long or wordy query, an `@` in one, a sign-in, or a very long path or host part. `MediaSizes.state` answers
  `.held` for it, which stops prefetching, the viewer and `MediaStore.load` alike, and the tile says "Tap to
  load picture from …". The tap remembers that exact host. Pictures on cards use the same rule
  (`CardPicture`). It's a light check chosen over asking for every new site: short or disguised text can still
  pass, and a chart or signed address is sometimes held for nothing. A picture already fetched is never held.
- **Never full size.** `MediaStore.decode` uses ImageIO's thumbnail call at 1024 pixels (1440 on a wide
  column), away from the main thread, so a 4K screenshot is never decoded whole. Three fetches run at once,
  a second request for the same picture joins the first, the small copy is kept in memory (48 MB) and on
  disk, and unpairing clears both. A GIF plays if it's under 8 MB, 150 frames and 48 MB decoded; past that it
  shows its first frame with a GIF mark, and the viewer plays the file.
- **The bridge serves nothing new.** A local picture is `GET /files`, the same call and the same rules as a
  file link: inside the bot's own folder, a type on the list, 25 MB at most. Anything else is refused, and
  the message shows a line with the picture's name. A refusal is remembered so scrolling past doesn't ask
  again; a network hiccup isn't. **The way for an outside process to show a picture is to put it in the bot's
  folder** and name it from there. A routine's script, a test runner or another tool copies its screenshot
  into the delivering bot's profile folder first, then writes `MEDIA:` with that path.
- **Routines.** A routine's output reaches the bot as a turn the person never sees, and only the bot's reply
  is shown. The plugin's `pre_llm_call` adds `MEDIA_GUIDE` to such a turn when it has `MEDIA:` lines, asking
  the bot to repeat them, and the phone guide says how to show a picture. It also adds `ROUTINE_GUIDE` (see
  Cards), joined with a space when both apply.
- **Traps.** `MEDIA:` is matched in capitals only and needs a path starting with `/` or `~/`, or "social
  media: /tmp/x.png" becomes a picture. A streamed reply is parsed in pieces that must equal the whole, so a
  picture named twice keeps its first place, and a block of pictures isn't called finished while more could
  join it (`StreamingTests`). A half-typed tag is held back while streaming (`MessageMedia.heldBack`) so the
  path never flashes. The setting is read in `MessageMedia.isOn`, where the text is parsed, so off means
  nothing is fetched, and local pictures also need Files on, checked again in `MediaStore.fetchLive`.
- A tapped picture opens in `MediaViewerController`, put over whatever is showing by `FilePresenter.view`: a
  page controller whose pages are zooming scroll views. It's UIKit because a scroll view zooms to the point
  you tap and hands a sideways swipe on to the next page once it can't pan further; SwiftUI's gestures, as in
  the `PhotoViewer` it replaced, do neither. Both tap paths pass the message's whole list and the index tapped:
  `MessageCell` gathers every gallery in the bubble, and `MediaGallery` passes its own.
- `MediaViewing.opening` decides what a tap opens. A picture that can't be shown is left out of the swipe, and
  a tap on one still opens the file viewer (`LinkedFileView`, QuickLook), because that's where the Mac's reason
  is shown. A picture from the web opened that way is downloaded to a temporary file with an image ending,
  since QuickLook goes by the name.
- The chat's copy of a picture is 1024 pixels at most, so each page fetches the file again with
  `MediaStore.original`, shows the small copy meanwhile, and keeps the big one only while the page lives. It's
  decoded to 16 million pixels at most (`viewerSide`): a long screenshot keeps every pixel, and only something
  far bigger is made smaller. The two copies are the same shape, so the swap moves nothing.
- `MediaViewing.fit` opens a picture whole, except one much taller than the screen, which opens at the
  screen's width from its top, never past twice its own pixels. Fitted whole, a long screenshot is a sliver.
- Pull down to close is the viewer's own pan, begun only when the pull starts downward on a picture that isn't
  zoomed in and is at its top. While it runs, the page's scroll view and the pager's are switched off, or the
  picture bounces and the page slides under the same finger.
- Save Image in the share sheet needs `NSPhotoLibraryAddUsageDescription`, which the app had never set.
- The viewer brings itself in and takes itself out: it's presented and dismissed without animation, and
  flies a copy of the picture between its tile and where its page draws it (`MediaViewing.rest`, which must
  agree with the page's own insets). The tile is found by looking for a `MediaTileView` with that picture under
  the presenting screen (`MediaTileView.showing`), so no screen hands its tiles over, and a picture whose tile
  has scrolled away or sits behind "+3" falls back to a fade. The tile is hidden while its picture is out,
  including during a pull. Reduce Motion takes the fade.
- Photos you send open in the same viewer as `ViewedPicture.photo`, already in hand, so nothing is fetched.
  `AttachmentStack` gives its own place as the origin and brings the photo you close on to the front first.

## Text size

- One setting sizes all the app's text. Write a size as `.font(.system(size: scaled(15)))`, with the number
  for the usual setting: `scaled` multiplies it by the owner's choice (`TextScale`). Don't use `.footnote`
  and the other system styles, which follow iOS's own setting and not this one.
- `scaled` reads an `@Observable` value, so any view that sizes text with it draws again when the setting
  changes, with nothing to pass down. Chat messages read the same setting directly (`chatTextSize`).
- A pill or button that holds a line of text takes its height from `scaledHeight(34)`. It grows half as
  fast as the text and never shrinks below its usual size. Heights of 44 and more are left alone, since
  the largest text fits them. Still check a new screen at Largest.
- A segmented picker is UIKit's, and takes its text size from `TextScale.styleSegments()`. Only pickers
  made afterwards follow, so `SegmentRow` makes its picker again when the setting changes.

## Keeping polls cheap

- The app polls the Mac every few seconds, so anything a poll does when nothing changed is paid for all
  day. An `@Observable` property only skips telling its views when the new value is `Equatable` and equal.
  A write into a dictionary entry or an array index (`inbox[key] = value`, `bots[index] = bot`) always
  tells them, equal or not. So state a poll replaces must be `Equatable` and compared before it's written,
  and entries are written only when they differ. Before this was done, every inbox poll redrew Home and
  the whole open chat, and re-diffed the transcript.
- Refreshes of one kind share a run (`AppStore.once`): a second call made while one is going waits for it.
  Coming back from the background does the full refresh. Coming back from a Face ID prompt, Control Center
  or a banner only refreshes the counts.
- Home asks every 3 seconds, and every 12 after about a minute with no news and no bot working (5 beside a chat
  on an iPad or a Mac, which leaves the asking to Home). Any change, a touch anywhere in the window
  (`TouchNotice`, which never claims the touch) or coming back to the app or the list brings back 3. All rows
  reload every half minute, or every two minutes when quiet.
- A `.task` keeps the `@Environment` values it started with. Home's loop checked `scenePhase` inside itself,
  read `inactive` from a cold launch for good, and never polled. Put the phase in the task's `id`.
- A view that needs one fast-changing value should be a small view of its own (`WaitingTray` in the chat),
  so the value's changes redraw that view and not its parent.
- A streaming reply's finished paragraphs are parsed once (`StreamingMarkdown`). Only the text after the
  last blank line outside a code fence is parsed again on each tick.
- A chat's reload asks for its newest 60 rows and joins them to the rows it has, when the oldest of the
  60 is one it has (`ChatModel.merge`). Otherwise, on first opening and after a slash command, it takes
  the whole transcript, which the Mac caps at its newest 500 rows: about 930 KB for Family, against
  75 KB. The joined rows are saved for the next launch the same way.
- News in an inbox poll reloads only the rows that changed. It used to reload every row and the bot list.
  The half-minute refresh looks each main bot's Bot Chat up at most every five minutes, or after an error,
  instead of on every row every time.
- `Keychain.read` remembers each key. The app asks for a bot's key on every request, and each read was a
  trip to another process: 77 reads in 45 seconds of ordinary use before, 4 after.
- Reading the calendar for clashes and for Tidings is done off the main thread (`comingEvents`), and the
  app icon's badge is set only when the count changes.

## Meeting invitations

- Apple's calendar can't add guests to an event, so a Calendar card whose event has `guests` is a different
  card (`InviteCardBody`): the Mac makes the event in Google Calendar with `gog calendar create ...
  --send-updates=all`, and Google emails the invitations. It follows the mail card's rules. The bot never
  creates the event itself, the card goes out once (`invites-sent.json`, keyed by chat and card), and the
  bot hears afterwards through a hidden "already sent" note.
- A guest the bot only knows by name arrives as that name, and the card asks for the address before Send
  invites is offered. Title, time, place, guests, the Meet link and the Google account can all be changed
  on the card first. Google counts an all-day event up to and not including its last date, so the bridge
  adds a day.
- "Meeting invitations" under Integrations turns the card back into the plain Add to Calendar one.

## Watching

- `watching.json` in the bridge state folder holds `sources` (the ids in `WATCH_SOURCES`) and `connectors`
  (`"<profile>/<name>"`). Anything missing or unknown is off. `watching_on(source)` and
  `connector_watched(profile, name)` are what every proactive reader must ask before it reads, on the
  bridge, not in the app.
- Turning on needs a device with Computer on (`may_widen_watching`, which raises `PermissionError`). Bots
  can read their own profile key, and trade it for a device key, so neither alone may do more than turn things
  off. Sending again what's on already is no change. `change_tidings` is held to the same for Calendar and
  Reminders, or an older app's route would be a way around it.
- Tidings' Calendar and Reminders switches are Watching's now. `tidings_state` reads them from Watching,
  `change_tidings` writes an older app's `calendar`/`reminders` through to Watching, and `save_tidings`
  leaves them out of `tidings.json` so a stale copy can't return. The first read of Watching copies them
  from `tidings.json` and saves at once, since Tidings stops keeping them.
- `WATCH_SOURCES[...]["uses"]` is what Settings shows under each switch. Add the reader's name when
  something starts reading a source: Settings hides a source with none (`Source.isRead`) unless it's already on.
  Connectors are hidden the same way, since nothing calls `connector_watched` yet.
- `Watching.Source.about` replaces the bridge's line for mail, calendar and places, which said less than is read.
- `watch_connectors` asks every bot's gateway at once on threads with an 8-second cap, so one gateway
  that's down shows as "didn't answer" rather than holding the screen. Fifteen bots took about 0.3 s.
- Connectors are watched by the bot that owns them, never the Tidings bot, which stays without tools.

## Health and Places

- The phone reads; the Mac keeps. `HealthSummary` turns HealthKit into plain lines by day (statistics
  collection queries, so a watch and a phone aren't counted twice; sleep and mindful intervals are merged
  before they're added). `Places` watches saved circles with `CLLocationManager.startMonitoring(for:)`.
- `POST /device/data` takes `health` (lines, replaced whole) and `places` (`events` added to a week's list,
  `saved` names), only with a device key, and only for a source on in Watching. It answers `on`, the sources
  that are on, and the phone keeps that in `AppStore.deviceSourcesOn` so it reads nothing for one that's off.
  `withdrawn` takes back only what that device sent. Turning a source off in Watching forgets its data.
- `watching.json` gains `readers`: source to bot profiles. Adding one needs a device with Computer on, like
  turning a source on. The plugin's `hermit_device` reads `watching.json` and `device-data.json` itself and answers only
  a named bot for a source that's on and sent within three days. Tidings reads both through
  `tidings_material` whenever they're on.
- Health wakes the app with `HKObserverQuery` and background delivery (workouts at once, sleep hourly); the
  observer is set up at launch, since Health only delivers to an app that asked again. Places sets the
  manager's delegate at launch for the same reason: a crossing relaunches Hermit in the background.
- A place's first reported side is only noted, so saving Home while at home isn't "arrived at Home".
- **The simulator can't monitor regions** (`isMonitoringAvailable` is false), so Places events can only be
  checked on a phone. `CLMonitor` was tried first: its name must be letters and digits only, or Core
  Location stops the app, and `await CLMonitor(name)` on the main actor never returned.

## Notice as it happens (signals)

- `signals_loop` runs `run_signals` every five minutes. It needs Tidings on, `live` on, and Watching's `mail`
  or `google-calendar`. Every `gog` call is `--readonly`.
- `signals.json` keeps seen mail thread ids (14 days), the calendar as it last stood (meetings with guests in
  the next two days, by id and start), whether the first mail look is done, and today's notification times.
  The first look at each source only records, so switching on doesn't replay old mail.
- Facts are one-line strings ("New mail from X: subject", "Moved: title, from … to …", "Cancelled or removed:
  …"). A meeting counts as gone only if it vanished while starting within 40 hours, so the edge of the
  two-day window doesn't read as a cancellation.
- `triage_signals` asks the tool-free Tidings bot (`tidings_oneshot`, shared with meeting prep) with the watch
  guide and the feed's open titles, and keeps only answers naming a real fact. Cards are `headsup` with
  `signal: true`; a card whose subject is already in the feed or was closed is dropped (`same_subject`).
- Notifications: only when the bot says it can't wait, at most `SIGNAL_NOTIFY_DAY` (6) a day, none in
  `SIGNAL_QUIET` (10 PM to 7 AM). On the owner's real inbox the bot picked 4 of 15 threads for cards and
  none to notify.

## Morning brief

- A job made over the API server delivers `local` unless told otherwise, which keeps the result inside Hermes:
  no chat message, so no notification. The brief passes `deliver: "bot-chat"`, and the screen mends one
  made by builds 29 and 30 when it opens (`MorningBrief.mend`). It sends only what's wrong, and leaves any other delivery, such as
  Telegram, alone, as does changing the time. Moving the brief to another bot makes a new one there, in that bot's chat.
- The page saves from its controls' bindings, not `onChange`, which also fired when the page filled itself in.
- The Routines editor sends `bot-chat` for a new routine only (`RoutineDraft.deliver`). An existing one is saved without
  `deliver`, which leaves it alone, unless it's `local` and the person turns on the switch to send it to the chat. Routines
  made in Hermit before this stay `local` until someone does. `RoutineDelivery` puts the rest in words and never
  shows an address. Hermes can store a list there, which `CommaSeparated` reads.
- A bot with no Bot Chat yet is fine: Hermes makes the chat on the first delivery, in 2026.9.24 (`--create-if-missing`)
  and in 1.0 and later (`find_canonical_live_owner`). Read in its source, not run.
- `bot-chat` doesn't post the output. It hands it to the bot as `[Cronjob "Morning brief" output … Review it,
  act on anything … and summarize]`, and the bot's answer is what reaches the chat and the notification. In
  the first live run a bot took it for another bot's work brief and replied "Nothing new in this
  brief". The plugin's `pre_llm_call` now vetoes that turn with the brief itself (`brief_text`), so it posts
  as written with no model call, and `post_llm_call` still tags it with the routine for `hermit.brief`.
- Hermes tells every routine it may answer `[SILENT]` to deliver nothing. The prompt forbids that, since a
  missing brief looks broken, and the screen mends a routine whose prompt is older (build 32).
- `scripts/brief-check.py` tests all of this. Offline it runs the plugin's hooks and the bridge's push with
  sending stubbed, on a sample or a bot's latest real brief (`--from`), and `--sim` shows the notification
  on a simulator (long-press for Call). `--live <profile>` runs the real routine, refuses on a plugin older
  than 0.48.0, and checks the chat got the brief word for word and the bridge pushed. Live notifies the owner.
- Notification text is cut to 180 characters on a whole word, since the bot's face shares the 4 KB push.
- The app makes a Hermes job named `Morning brief` (`MorningBriefView.name`, `BRIEF_ROUTINE` on the bridge)
  on the chosen bot, with `MorningBrief.prompt` and a cron line like `30 7 * * 1-5`. Moving it to another bot
  deletes it from the first, so there's one.
- `reply_push` gives that routine's reply the `hermit.brief` category: **Call** (foreground) sets
  `pendingOpen` and `pendingCall`, so the chat opens and calls, the same path as the
  Call Bot shortcut. The call's context already includes recent chat, so the brief is in it.
- Opening its page repairs only what older builds got wrong: no delivery, or a prompt that is word for word one they
  shipped (`MorningBrief.shippedBefore`). Anything else is somebody's own. When `prompt` changes, add the old one there.
- Ringing is general, not the brief's: see Bot calls.

## Switching sessions mid-turn

`ChatModel` is one per bot, so a turn's stream writes into whichever session is showing. Leaving one turned
the next session's transcript into the old turn's tokens, which is why the pills used to be disabled while a
bot worked. Now `leaveTurn()` cancels the run's task, the pacer and the ticker, and bumps `turn` so the Bot
Chat's live feed drops out. The run itself keeps going on the Mac, the same as when the app is backgrounded.
`run()` returns early when cancelled, before it would set an error or reload the session now on screen.
Switching waits for `turnSubmitted`: before `startRun` returns, cancelling would lose the message. A message
queued behind the turn or still uploading also keeps the chat where it is, since it belongs to that session.
The box and any unsent message are set aside with their session (`parked`) and come back with it. A load checks
the session after every await, since one started for the old session could publish over the new one. Coming back, the
session's working state comes from the inbox (`awayActivity`), like a turn started on another device.

What to open is one value, `AppStore.pendingOpen` (bot, session, message, words for the composer). It was three
properties read by two handlers, and a session left behind by one could be opened in the next bot's chat. When
the chat can't switch (`canSwitch`), it stays on its session and says so, rather than jumping to a message that
isn't there.

`turnSubmitted` goes false again the moment `run()` passes its cancellation check, not at the very end. The
tail after it (a 250 ms wait, `finishPacing`, the reload) runs for seconds, and a switch inside it cancelled
the task without stopping it: cancelled sleeps return at once, and the tail then reset `isRunning`, bumped
`turn` and flushed the pacer of the *next* session's turn. A voice call waiting on the turn (`onReply` set)
also blocks switching, or the call heard the job had failed while it was still running. On the call side,
answering a bot's call only succeeds when that call's own session started, and `CXEndCallAction` ends the
current call only when it's that call's id, so declining a second ring doesn't hang up the first.

## Bridge state files

`read_json` raises on an unreadable file on purpose: the integration and voice settings that read it then
fail closed. Bookkeeping that's safe to start over (the inbox's read marks, tidy routines) goes through
`read_state`, which logs and returns empty, and `load_devices` treats an unreadable list as no devices, since
each app registers again when it opens. Before that, one half-written `devices.json` stopped every push until
the file was mended by hand. `write_json` fsyncs before the rename for the same reason. `Handler.timeout` is
60 s so a stalled peer frees its thread; the event streams ping every 15 s, well inside it. `guarded` logs the
method and path with a gateway error, since `invalid_params` alone couldn't be traced to a call.

## Routines that archive their sessions

Per routine, by name, in the bridge's `tidy-routines.json`. `tidy_loop` runs every five minutes: a run is a
`cron` session titled `<routine> · <date>`, and once it has `ended_at` it's archived through Hermes's own API.
Sessions another bot opened in the others while it ran are `tool` sessions, with no link back but their
time, so any finished `tool` session that started inside a run's window goes too. On the owner's Mac that
was exactly the daily report sessions, three per bot. Pinned sessions are left alone, and turning a routine on
reaches back thirty days. Archived cron sessions don't show in the Sessions list's Archived section, which
leaves routine runs out on purpose.

## Bot calls

- Two ways to ring: a routine the owner set to call (`ringing_routines` on the device, from Settings →
  Notifications → Calls or the brief's "Call me with it"), or a bot that called `hermit_call` with a reason,
  on a device with "Bots can call you" on (`rings`). Both are enforced in `may_ring` on the bridge, and a
  muted bot or routine never rings.
- `hermit_call` only notes the ask. `post_llm_call` adds `ring` to the turn event, and the bridge rings after
  the turn, so the reply is already in the chat when the call connects. Not while that chat is on screen.
- A ringing routine must deliver to `bot-chat`, since that's where its routine tag comes from: Hermes's own
  cron turn starts "[IMPORTANT: You are running as a scheduled cron job", with no name. Turning one on in
  Settings asks before moving its delivery there (`CallMove`) and sends Hermes only `deliver`, so nothing else about the
  routine changes. Ringing is kept by name, so the question names every routine with that name that would move and where
  each goes now. One that fails doesn't stop the next: the row says which moved and which didn't, and Call me stays off.
  If the routine is muted here, the question says so and the same yes unmutes it. Declining changes nothing. Turning calls off leaves
  the results in the chat.
- A routine set to call rings with "Bots can call you" off, since each was chosen by name. The Calls card counts the
  ones that can still ring (`routinesThatRing`), leaving out muted bots and routines.
- `ring` sends `apns-push-type: voip` to the device's `voip_token` on topic `<bundle id>.voip`, with priority
  10 and expiration 0. The same .p8 key works. One ring per bot every `RING_GAP_SECONDS` (five minutes);
  Settings' "Try a call" (`POST /calls/test`) rings only the asking device and skips the gap. The relay
  carries no VoIP pushes, so a relayed setup notifies but never rings.
- The app: `IncomingCalls` registers PushKit at launch (iPhone and iPad only), and every push goes to
  `CallSession.reportIncoming`, which must report a call before PushKit's handler returns or iOS ends the app
  and stops delivering. One it can't take (another call, an unpaired bot, calls off for that bot) is reported
  and ended as failed at once. Unanswered after 45 seconds, it ends as missed.
- Answering (`CXAnswerCallAction`) runs on the main queue and sets everything up before it returns, since
  CallKit activates the audio right after: it builds the bot's chat from `AppStore.chat(for:)`, loads it, and
  connects without a chat on screen, so it works from the lock screen. The call doesn't report itself as
  outgoing, and its first line says why the bot called. It connects at once and loads the chat alongside:
  waiting for the load first could outlast the ten seconds the phone step allows.
- Every call keeps a trace of its steps with timings (`mark`: answered, audio on, asking the Mac, voice set
  up, connected, spoke, heard you, failed at, ended) and posts it to `POST /calls/trace` when it ends, which
  logs `call <profile>: …` in the bridge log. No words. That's how a call on a phone away from home is read,
  since TestFlight builds keep no voice log. The first test call (build 33) rang and connected but was
  silent, before this existed.

## Meeting prep

- `prep_loop` runs `run_meeting_prep` every minute. It does nothing unless Tidings is on, `prep` is on, and
  Watching has `google-calendar` on. Mail is searched only with Watching's `mail` on.
- Calendar reads are cached for five minutes (`prep_cache`), since each `gog` call unlocks its keyring.
  Every `gog` call passes `--readonly`. A meeting is due when it starts between `minutes` − 3 and
  `minutes` + 2 minutes from now; `meeting-prep.json` remembers prepared ids for a week so each gets one card.
- `gog gmail search` gives sender, subject and date, not bodies. That's what the note sees.
- The note comes from the Tidings profile as a one-shot with `-t todo`, so it has no tools, with the watch
  guide included. If it fails, the card still goes out, saying who it's with.
- The card is a `headsup` with `prep: true`, inserted straight into Tidings' cards, and its notification
  carries `screen: "tidings"`. It comes from Tidings' "Chat about this" bot, or the main bot, for a face.
- Time-sensitive delivery needs the `time-sensitive` entitlement, which the app doesn't have yet, so these
  are ordinary notifications.

## Watch guide

- `watch-guide.json` holds `owner` (up to 1,500 characters), `entries` (pending or active, each with `by`,
  `scope`, `until`) and `declined` (normalized text → time, kept 90 days). The bridge is its only writer.
- Bots never write it. `hermit_watch` drops one JSON file per request in the bot's own
  `hermit/watch-requests/`, and `take_watch_requests` (every 30 s, and on `GET /watch-guide`) reads and
  deletes them. The request's folder decides who it's from, so a bot can't propose or withdraw as another.
- A proposal stays pending until a device key accepts it, because bots read mail and messages, and a
  crafted message could otherwise talk one into steering what Hermit watches for. Duplicates, recently
  declined lines and more than ten pending per bot are dropped quietly.
- Each new proposal pushes from the proposing bot with `screen: "watch-guide"`. The app opens the guide
  for that, not the bot's chat (`AppStore.pendingScreen`).
- Tidings: `tidings_state()["guide"]` is the owner's words, which older apps still edit through
  `/tidings/settings`, and a run's question gets `watch_guide_text()`: the owner's words, then accepted lines.
  `save_tidings` no longer writes `guide`. The first read copies Tidings' old guide over and saves it.

## Tidings

- **Cards that end (prompt 9, bridge 0.75.21).** A card may carry `until`: a prep card's meeting end, a calendar
  change's start, or the writer's own date (`tiding_until` leaves out one that's past or over a year off).
  `open_tidings` hides a passed card and closes nothing, so no outcome is logged for something the owner didn't do,
  its subject still counts as raised, and it's back with **Clear past cards** off.
- **Layout.** `grouped` leads with urgent cards, then `Card.needsDoing` (steps, follow-ups, anything noticed live,
  prep), and folds the rest. The app groups only when the Mac sends `layout`, so an older bridge gets one list. The
  fold opens by itself when nothing is above it, or the feed would look empty.
- **Live cards learn too.** `triage_signals` is given `tidings_lessons`, as a run is. It wasn't at first, and a sender
  marked not useful came back a week later. Lessons only persuade, so `mute_sender` is the certain way: it takes the
  address from the Mac's own card, never the app, and `run_signals` rereads `muted` before saving, since a look at
  the mail is slow and would otherwise write over a mute made meanwhile.
- **A run during a restart (bridge 0.75.22).** An update restarts every bot, and a run started meanwhile failed twice
  within the restart, then blamed the model and blocked **Look again** for fifteen minutes. After a failure
  `gateway_starting` is asked until Hermes is back (`TIDINGS_GATEWAY_SECONDS`), then the run is tried again. If it
  never comes back, the run isn't counted as a look, and after any failure **Look again** works at once.
- **Pictures and photos (prompt 8, bridge 0.70.0).** The writer may add `urgent`, one `visual` (timeline, date,
  change, choice, queue, place, people) and an `image` that only names what it's of (`link`, `place`,
  `person`). `tiding_visual` keeps listed keys only and drops a bad visual, never the card; the app decodes
  `visual` and `image` with `try?` so neither can stop the feed. The app does every countdown, overlap and
  meter. The bridge fills photos: a trip's link gives its og:image (fetched only from public addresses,
  `public_url` refuses this Mac, the tailnet and the LAN), shrunk with `sips` to 600 px in
  `tidings-images/`; a person tries Google Contacts through `gog contacts search`, else the phone's Contacts.
  Maps photos (Look Around, else satellite) are made on the phone. One card in four keeps a photo
  (`few_photos`). Every switch is applied twice: when a run writes, and again in `shown_tiding` for cards
  already kept, so turning a source off takes effect at once. Google contact photos fail until the People
  API is enabled for gog's OAuth client (`gog auth add <account> --services contacts`).

- **Tidings is on unless switched off** (`saved.get("on") is not False`). That costs nothing until bots are
  chosen: the Tidings profile is only made when its settings are saved while on, and `run_tidings` returns at
  once without it, or with nothing to read. Tips (`Tips.swift`) are worked out in the app from this device's
  settings, not by the model, and dismissed per device: `tips.never`, or `tips.later` with a date two weeks on.

- The feed's bot is a Hermes profile named `tidings`, made by the bridge the first time Tidings is switched
  on. It's cloned from the default bot for its model sign-in, then stripped of connectors, plugins, skills
  and memory. `homes()` leaves it out, so it's never listed as a bot or accepted as a key.
- It runs as a one-off `hermes chat --oneshot`, never through the gateway. `-t ""` means every tool, so a
  run without web search passes `-t todo`. `--source` breaks the model connection, so it isn't passed.
- The bridge gathers what the bot reads and puts it in the question, so a switch that's off means that
  chat is never in front of the model. The answer is JSON, and `tidings_cards` drops any action aimed at a
  bot that isn't allowed and any link that wasn't in the material unless web search is on.
- A card's button sends its `message` to that bot's chat as the owner, so the card shows the message first
  and the app only offers the button for a bot paired on that device.
- Calendar and Reminders live on the devices, so each device with access sends its next two weeks and open
  reminders to `/tidings/context` as plain lines. The bridge keeps only a source that's switched on, drops
  it when the switch goes off, and ignores anything older than three days. The last device to send wins.
- EventKit calls `fetchReminders`'s closure on its own queue. Inside a `@MainActor` type that closure must
  be `@Sendable`, or Swift checks for the main thread when it's called and the app stops.
- Ratings are for improving the prompt, so each one must trace back to what produced its card. Every run
  writes a line to `tidings-evals.jsonl` with `TIDINGS_PROMPT`, the model, the sources and the settings it
  ran under, and saves what it read and answered in `tidings-runs/` for as long as "Keep run data" says
  (60 days unless changed, and zero keeps none). Thumbs and outcomes (done, dismissed) are further lines
  naming the card and its run. Raise `TIDINGS_PROMPT` whenever the ask or the soul changes. None of this
  leaves the Mac.
- A failed run is tried once more after ten seconds, and the log line carries why it failed as `problem`.
- The bot's folder holds a `.hermit-stripped` marker once it has been stripped. `run_tidings` checks for
  it and strips again when it's missing, so a profile that was re-cloned or updated never runs with
  connectors, skills or memory it shouldn't have.
- The feed draws its own loading, offline and outdated-bridge states. Cards are split into New and
  Earlier by what this device has seen, and arrive one after another.
- The feedback box after a thumbs down goes away by itself after seven seconds while it's empty, counted
  from when it appeared, was tapped or was cleared. With anything written in it, it closes only when sent.
- Each Calendar and Reminders line goes to the bot with an id (`[c3]`, `[r1]`), and the device sends what
  shows that item again beside it (`calendar_open`, `reminders_open`: the event's start, the reminder's
  identifier). A card's `about` ids become its `open` list, drawn as "Open Calendar" and "Open Reminders".
  The app builds those links itself and opens them with `UIApplication.shared.open`, because the app-wide
  `openURL` handler drops every scheme a bot shouldn't be writing.
- Calendar has no link to one event, only to a moment (`calshow:`). So a device sends each event's start and
  its `calendarItemExternalIdentifier`, which is the same on every device signed in to that calendar, and
  "Open Calendar" shows that event in an `EKEventViewController` sheet when this device has it. A repeating
  event shares one identifier across its days, so it's looked up by identifier and start together.
- A link's button is named by `LinkName` ("Open Docs", "Open GitHub") and carries the site's icon from
  `AppIconCache`, which has marks of its own for Google's kinds of document. A card's `place` becomes "Open
  Maps". When the row is tight, `ViewThatFits` drops "Open" from the later buttons, then from all of them,
  then shows what opens by its icon alone, then puts the request to a bot on a line above what opens, and
  last puts every button on a line of its own. Its last choice used to be a row that scrolled sideways,
  which looked cut off ("Book the transfer" beside a "C"), since `ViewThatFits` takes the last choice
  whenever nothing fits. An icon view must always draw something, since `.task` on an empty `Group` never runs.
- "Chat about this" opens a source bot's chat with the card quoted above the composer. A card's bots are
  matched in the app from its `from` names, plus the bot its button asks. The quote starts with
  `ChatModel.tidingQuotePrefix`, which makes the hidden reply note say it's a Tidings card and not a
  message from the chat.
- A card is dismissed by dragging it off either side or with its X. It's hidden in the app at once, so the
  rest close up without waiting for the Mac, and comes back if the Mac didn't hear.
- The card swipe is a UIKit pan (`SidewaysPan`) that only begins on a sideways drag. A SwiftUI `DragGesture`
  on a card, even as a simultaneous gesture, took vertical drags too on a real phone and froze the feed's
  scrolling, though the simulator scrolled fine.
- Settings beyond the switches also live on the Mac and are enforced there: which kinds of card it writes
  (the ask names only those, and `tidings_cards` drops the rest), whether cards may ask a bot, the owner's
  own guidance (`guide`, put in the ask as outranking its advice), cards per run, days read back, the hours
  it looks, whether thumbs are taken, and how long run material is kept (zero keeps none and deletes what's
  there). Every one has a usual value in `tidings_state`, so an older file reads fine. The app hides these
  sections when the Mac doesn't send `kinds`, which means an older bridge.
- Two settings only change how the app draws a card, but are kept on the Mac so every device agrees: which
  button stands out (`lead`) and the bot "Chat about this" uses for a card from no bot (`chat`). Which app
  opens a place or an event is per device (`TidingsOpen`, in `UserDefaults`), since apps differ by device.
  Google Maps, Waze and Google Calendar are opened by web address, which reaches the app when installed.
- Thumbs improve Tidings in two separate ways. Each run reads the owner's latest thumb on recent cards
  (`tidings_lessons`: 45 days, eight each way, thumbs down with their words) unless "Learn from them" is off.
  From prompt 7 a card whose button was used is a lesson too ("Acted on", up to eight), unless it has a
  thumb, which says more. A card put away without its button teaches nothing: the owner said dismissing
  isn't a failure, since a card can be handled elsewhere or not needed yet.
  That personalises the feed at once but isn't a better prompt, so each run logs how many lessons it had.
  Improving the prompt itself is done with `scripts/tidings-eval.py`: it scores each prompt version from the
  log, and `--replay` asks the current prompt again of saved runs (`tidings_question` rebuilds the question
  from the saved record), checks the answers in code, and counts how many disliked and liked cards come back.
  Without `--replay` it also lists each thumbs down and whether a later live run raised it again, which
  costs no model calls but only sees what the feed has done since.
  One run in five is held out by a hash of its name, for `--holdout` once a prompt looks good on the rest.
- A closed card must not come back. It's remembered for 90 days with the key and title it had
  (`closed_tidings`), apart from the feed's own seven days and thirty cards, which used to take the memory
  with them. The bot is shown the newest eighty with their titles. The Mac doesn't rely on the bot: a new
  card is dropped when its key matches, or its title shares three quarters of its words with, anything
  closed or already in the feed (`same_subject`). Each run logs how many it dropped as `repeats`.
- Switches, cards and closed cards live in `tidings.json`. The model is passed per run, so "same as default"
  follows the default bot without rewriting the profile.

## Bridge

- launchd runs the bridge from the installed plugin, not this working tree. A change is live after the
  plugin's `version` is raised, `scripts/publish-bridge.sh` has copied it to the public `hermit-bridge`
  repo, and the Mac has updated from Settings in Hermit. The update runs `hermes plugins update`, then
  restarts every gateway and dashboard and the bridge last, because that ends the process doing it.
- Hermes scans a plugin on install and update and blocks a "caution" verdict. `scripts/check-plugin-scan.sh`
  runs the same scan in preflight and before publishing. Read environment variables with
  `os.getenv("NAME")` in skill text, since the scanner treats `os.environ` as a dump of every secret.
- `homes()` lists a folder under `~/.hermes/profiles/` as a bot only when its name is one Hermes takes for a
  profile (`PROFILE_NAME`). A backup copy with a dot in its name has an `.env` too, so it was offered as a
  bot, every app took it on, and the `/hermes/<profile>/` route, which never matched that name, answered
  "not found" for its row on every refresh. The app also drops a bot with such a name (`Bot.isProfileName`),
  since an older bridge may already have handed one over.
- **A mini app's server** runs under `sandbox_profile`. The network rule for `localhost` doesn't cover socket
  files, which lead to Docker and others, so those are refused apart from the one that looks up names. Apple
  Events, opening apps and new launchd jobs are refused, each behind `(when (defined? ...))`, because one
  operation a macOS doesn't know would fail the whole profile. launchd still starts and stops existing jobs for
  a sandboxed program, and nothing in a profile stops the message itself, so `launchctl` is refused by path: a
  program that spoke to launchd without it might still get through. `TMPDIR` is a folder of its own, removed when
  the server stops, and the shared temporary folders can't be read. The profile allows reading by default and refuses the
  home folder, so external drives, `/Users/Shared` and `/Applications` can be read: `server_detail` reports `sandboxed`,
  and the approval says what that does and doesn't cover.
- The owner's OK is for the command, the secrets and the code (`server_code_hash`): files its program could
  load, and any the command names. Data files are left out, or a server that saves its state would ask every
  time. It's hashed again only when a file's size, times or inode change. Code a server downloads as it runs,
  or reads from a file with another ending, isn't seen.
- The app must work against an older bridge. New settings have a usual value on both sides, and the app
  hides what the Mac doesn't report, as Tidings does when no `kinds` arrive.
- Bytes of a body nobody read would be taken for the next request on a kept-alive connection. `Handler`
  counts them (`unread`, set in `parse_request`, taken down by `body()`), and a reply sent with any left says
  `Connection: close` and ends the connection. A request whose length could be read two ways (chunked, repeated,
  folded or malformed) is refused with a 400. So always read a body with `self.body()`, never `rfile`, and
  still read it before an error where that's cheap, since a closed connection costs the app a new one.
- `fetch_small` follows redirects itself, up to `FETCH_REDIRECTS`, and each hop goes through `feed_address`
  and `PinnedConnection`: checking only where it ended up meant the places in between had been asked already,
  and a name could answer differently the second time.
- A module-level name used twice replaces the first without a word: a second `EMAIL` cut addresses with an
  apostrophe, and a second `TIDY_SECONDS` ran a five-minute loop every twelve seconds. `NameTests` fails on one.
- A body that isn't a JSON object gets a 400, not a crash further in.
- Bridge errors shown in the app must stay free of internals. Log the type or exit code instead.
- A gateway that isn't answering raises `GatewayUnavailable`, so callers can say "try again" and not treat
  it as a wrong answer.
- Check and set shared state in one step under its lock. Two Tidings refreshes arriving together both
  passed a separate "is one running" check and ran twice.
- A push Apple refuses is logged with Apple's reason (`apns_outcome`), which is how a dead registration is
  told from a wrong key.
- The short pairing code is stored hashed in `pair-code.json`, works once, lasts ten minutes and burns
  after five wrong guesses. The keys are gathered before it's spent, so a failure there leaves it good.

- **How an update travels:** a merged change is live nowhere. `scripts/publish-bridge.sh` copies it to the
  public `hermit-bridge` repo, the `version` in `plugin.yaml` is what an offer compares, and each computer
  updates only when someone taps Update in the app. Nothing is automatic, so a fix can be merged but
  unpublished, or published but not installed, and a new app on an old plugin just lacks features. The
  inbox's notice (`HomeNotices`, checked at launch and on return, at most hourly) is what tells a tester.

## Linux

- The bridge and setup run on Linux as well as a Mac. `scripts/linux-box.sh up` starts Ubuntu in Docker
  with systemd running and an ordinary user, `hermes` installs Hermes there from its own installer, and
  the plugin is installed from a Git folder made the way `publish-bridge.sh` lays it out. Everything below
  was found there.
- **Hermes moves its files, and a check for a file breaks before an import does.** Old module names keep importing for a few
  releases, so 0.23.6 moving speech to `speech/` broke only the checks for `tools/transcription_tools.py`, and those turned calls
  and dictation off. Look in both places (`hermes_hears`), import the new name first, and catch only `ModuleNotFoundError`.
- **An updated Hermes keeps its old `venv`,** still used by the bridge, with the packages it had then. 1.1.2's code runs on it today.
- **`mcp.catalog` answers with nothing since Hermes 1.0.** `bridge/connectors.json` is Hermit's copy of the list it had.
- **Trying another Hermes:** clone it to a scratch folder, link that as `hermes-agent` in a scratch `HOME`'s `.hermes`, and give the
  gateway, the bridge and the plugin's `BRIDGE` ports of their own. Look at what's listening first: bots with their own gateway
  use ports too.
- **A fresh Hermes has no venv.** Its packages live where only its own launcher finds them, and the path
  changes with updates. So nothing may assume `hermes-agent/venv/bin/python3`: where it's missing, the
  service runs `hermes hermit bridge`, which starts the bridge inside Hermes's own process, and a child
  Python is given this process's import path (`hermes_python`, `speech_env`). A new Mac install has the same
  layout, so this is not only a Linux matter.
- **That Hermes ships ruamel.yaml, not PyYAML.** The bridge reads and writes plain mappings, so a small
  stand-in for `safe_load` and `safe_dump` is used when `yaml` isn't there.
- **The service is a systemd user unit**, `hermit-bridge.service`, written by setup: no root, restarts
  itself, logs to the same file as on a Mac. It only outlives a logout with lingering on, which setup
  reports. Updating restarts the gateways with Hermes's own `gateway restart --all`, then the bridge.
- **Hermes won't install its gateway as a user service inside a container**, so the box uses its system
  service. A real server gets the user one.
- **Faces** are drawn with blobatar, which Hermes only has when Desktop is installed. A copy of its one
  file is kept in `bridge/third_party/blobatar` (MIT) and used when Hermes has none.
- **No gog is an ordinary state** on a server: the account lists come back empty, not as an error.
- **A word can block every update.** Setup's hint once named the command for becoming an administrator,
  Hermes's install scan read that as privilege escalation, and the update was refused. The local scan
  catches it, and the box's update path is where it showed first. Run `scripts/check-plugin-scan.sh`
  after touching anything the plugin ships.
- **`docker exec` has no umask.** Everything installed through it was writable by anyone, and Hermes
  refused its own control socket. The box's script sets one.
- The app asks `/status` for `platform` once a launch and keeps it (`Host`). Sentences name the machine with
  `\(Host.name)`, never the word Mac, and switches only a Mac can honour are shown `if Host.isMac`. A bridge
  too old to say is taken to be a Mac.
- The box has a proxy of its own (Caddy) that puts Hermes at `/` and the bridge at `/app`, as
  `tailscale serve` does. `scripts/linux-box.sh url` prints its address by number, because iOS only allows
  plain HTTP to an address, and a debug build pairs with it through `HERMES_URL` and `HERMES_KEY`.
- Not ported: the mini app sandbox (macOS only, so a server runs them unfenced), and Messages and Notes,
  which can't be.

## Sign-in proxies

- `ProxyAuth` decides a response is a proxy's login page when the request landed on another host, on a known
  proxy path (`/oauth2/`, `/outpost.goauthentik.io/`, `/.pomerium/`, `/cdn-cgi/access/`, `/api/oidc/`), or got
  `text/html` where JSON was asked for. Every request sets `Accept: application/json` for that reason, through
  `ProxyAuth.decorate`, which also adds the extra headers. `HermesAPI.passProxy` runs after each send, stream,
  file and the pairing claim; it raises the sign-in sheet and throws a 401 with a plain message.
- oauth2-proxy answers any request with `Accept: application/json` with a bare 401 instead of its sign-in
  page, which looks exactly like a key Hermes refused. So after any 401 or 403 that isn't a login page,
  `ProxyAuth.checkRefusal` asks the server's root as a page (`Accept: text/html`, at most every 20 seconds).
  A proxy sends that to its sign-in; Hermes's own server answers `/` with 404, so a bad key never raises the
  sheet.
- The sheet's web view uses the default website data store. After each page loads, its cookies are copied to
  `HTTPCookieStorage.shared` and the root is asked again the same way; only when that gets past the proxy
  are the cookies saved (Keychain `proxy.cookies`) and the sheet closed. `restore()` puts them back at launch
  and skips expired ones. A load that fails (a wrong address, https against an http server) shows its error
  in the sheet rather than a blank page.
- Before pairing, Hermit knows no server, so the Proxy Sign-In screen asks for the address the proxy guards
  (not the identity provider's) and shares it with the pairing screen's address field. Signing in there goes
  back to pairing with the address filled in.
- Only one sign-in at a time. Two web views share one cookie jar, so a second sign-in overwrites the
  first one's anti-forgery state and the proxy rejects the callback ("expired or didn't start here"). A
  screen that opens a sign-in sets `ProxyAuth.shownHere`, which keeps the app-wide sheet away.
- Before the page opens, the sheet asks the root as a page. If no sign-in stands in the way, it says so
  rather than loading a page that would pass the check and look like a sign-in that worked: an address
  without the proxy's port did exactly that on the phone.
- Mini apps open in a private, non-persistent web view, so the proxy's cookies for the server are copied into
  its store before the first load (extra headers go on that first request only, since WKWebView can't add
  them to a page's own requests). A redirect away to a sign-in asks for it again.
- Calls need nothing more: a GPT-Live call only sets up through the bridge (`/voice/session`) and its audio
  goes between the phone and OpenAI, and "Hermes on your Mac" and Apple calls are ordinary requests. Both
  checked through the test proxy (HER-7 had assumed audio went to the Mac).
- The Share extension reads the proxy's cookies and extra headers from the shared Keychain group (accounts
  `proxy.cookies` and `proxy.headers`, the same service as the bot keys), sends them as a `Cookie` header it
  builds itself, and says "Open Hermit to sign in again" when the proxy turns it away.
- Proxies renew their session as they go (a sliding session). `ProxyAuth` saves the server's cookies again a
  couple of seconds after `NSHTTPCookieManagerCookiesChanged`, so a relaunch restores the newest one, and
  remembers the server's host (`proxy.host`), since the first saved cookie can be the provider's. Any sign-in
  request clears `signedInHost`, so Settings stops saying "Signed in" once the proxy has ended the session.
- Limits: the notification extension doesn't carry the cookies. Google refuses sign-in
  inside embedded web views, so a proxy that sends people straight to Google may need a different provider
  or a service token header.
- Pairing by the proxy's word: `POST /pair/proxy` (no key) answers like `/pair/claim` with a device key when
  `proxy-trust.json` exists, the proxy vouches for an email, and the email is on its `allow` list (exact, or
  `*@domain`). The bridge believes only what can't be faked by reaching it another way: a JWT checked with
  PyJWT against the JWKS (RS256, ES256, PS256 or EdDSA, `exp` required, issuer and audience when set), or a
  plain email header that arrives with `X-Hermit-Proxy-Secret`. Off (404) without the file, so an older app
  or a code-only server falls back to codes. The app tries it as the Proxy Sign-In sheet closes on the
  pairing screen, and shows the server's own refusal ("x isn't allowed") rather than the advice about codes.
- Don't pass the ID token in `Authorization` for this: after pairing, Hermit sends its device key there, and a
  proxy that overwrites it breaks every request (HER-6). Use a header of its own.
- `scripts/fake-oidc-proxy.py` is a real OIDC round trip in the standard library: a provider on
  `localhost:8663` (authorization code with PKCE, HS256 ID tokens, user demo / hermit) and a proxy on
  `127.0.0.1:8662` that forwards to the tailnet base, streams included. `--style oauth2-proxy` (the default)
  gives JSON requests a bare 401; `--style redirect` redirects everything, like Authelia. Launch a debug
  build with `HERMES_URL=http://127.0.0.1:8662`. Restarting it ends every session, though the app still shows
  "Signed in" from its saved cookie until a request is refused.

## Problem reports

- Apple gives us almost nothing on its own: TestFlight crash and feedback submissions only when a tester
  sends them, and App Store diagnostics only from people who share with developers, pooled and late. As of
  2026-11-13 there were none. So the app keeps its own: `Diagnostics.noteFailure` writes one line per failed
  request (method, path shape, status, URL error code; last 200), and `CrashCatcher` keeps MetricKit's crash,
  hang, CPU and disk-write reports (a week, five at most). Both stay in Application Support/Diagnostics.
- `Diagnostics.shape` keeps a path's shape and drops what could identify anyone: segments after `hermes`,
  `p` and `avatars` (bot names) and anything id-like. Never record queries or error messages, which can hold
  words from a chat.
- **Where they go:** `FeedbackView` posts to the relay's `/api/feedback`, which files an issue in Linear, never in public
  GitHub issues, since a report can hold a screenshot or an address. Linear's key is `LINEAR_API_KEY` on the relay and
  never in the app. `LINEAR_TEAM` names the team's key when the Linear key sees more than one; with several and no name it
  files nothing rather than guess. The relay keeps and logs nothing but the kind of a failure.
- The endpoint has no sign-in, since anyone's copy of Hermit has to reach it. So it takes four a minute from an address and
  thirty in all (per instance, so a soft limit), 3 MB of files, and only images, JSON and text, judged by their bytes. The
  sender's words are quoted in the issue: treat them as a stranger's text, above all before giving an issue to an agent.
- The app makes each report's id, and it becomes the issue's, so a second try can't file it twice.
- The same crash (build, how it died and Hermit's own top frames) becomes a comment on the first one's issue.
- Vercel refuses a body over 4.5 MB, and base64 adds a third, which is where the 3 MB comes from. `Feedback.fitting` leaves
  out what won't fit, the crash reports last in line.
- When sending fails the screen offers email (Mail, or the share sheet without it) to `Diagnostics.supportEmail`.
- `CrashOffer` looks four seconds after launch, since MetricKit hands a crash over in the next launch's first moments. It
  offers each crash once, and never for a hang, which nobody saw as one.
- **Reading a crash:** the release scripts keep each build's symbols with `scripts/keep-symbols.sh`, in `~/Library/Application
  Support/Hermit Symbols`. `scripts/read-crash.py crash-123.json` turns the file from an issue into functions and lines.
- **TestFlight's own feedback** comes in with `scripts/testflight-feedback.py`, through the same endpoint. `--install` runs
  it every six hours.
- `HERMES_SCREEN=report` opens the screen in a debug build, `crash-offer` the offer, and `HERMES_FEEDBACK=<address>` sends
  reports to a stand-in.

## Device keys

- Hermes's own API takes one key per profile, the same for every device, so a single device can't be shut
  out. A device key (`hd_...`, `access.json`, hash only) is checked by the bridge, and the bridge passes that
  device's requests to Hermes at `/hermes/<profile>/...` with the real key put in (`hermes_proxy`). A device
  that holds one never holds a profile key.
- So with device keys the bridge is the only door, and a proxy on a public address should expose `/app`
  alone. `tailscale serve` still exposes Hermes at `/` for older apps.
- `authorized` takes either kind of key. `only` in `access.json` refuses profile keys, and the bridge won't
  switch it on for a device that would lock itself out by asking.
- The pass-through streams: with no length from Hermes it closes the connection at the end, which is how
  a run's events arrive. Its tests put a stand-in Hermes on a real port behind the real handler.
- Wrong keys are counted per address (`note_wrong_key`), and the address is the last one in
  `X-Forwarded-For`, which the local proxy wrote and a sender can't forge. Requests with no proxy in front
  come from this computer and are never counted. A right key for a different bot isn't a wrong key.
- In the app a device key lives in the Keychain as `hermit.device-key`, shared with the share extension.
  With one, `store.api(for:)` builds a client with `viaBridge`, whose Hermes requests go to
  `/app/hermes/<profile>/...`, and the profile keys are deleted. Pairing by code asks for one by naming the
  device (an older bridge ignores the name and hands over profile keys, which still works). An app that names none is
  refused before the code is spent. A device already paired trades up when the app opens (`moveToOwnKey`, at most once a
  day if it fails, since each try makes a key and tells the other devices), and its old keys go only after the new one has
  answered. Disconnecting hands the key back.
- `moveToOwnKey` does nothing in a debug launch given `HERMES_KEY`, or every simulator check would add a device to a
  real computer. `HERMES_OWN_KEY=1` allows it.
- Routes can't be limited to device keys one by one: `/access/enroll` gives a device key to any bot's key. `only` closes that
  too, so it's the switch that matters. `sharedSeen` in `access.json` notes when an app last used a profile key, counting
  only requests that came through a proxy, so someone can tell whether `only` would shut a device out.
- With `only` on, any 401 for a profile key carries `own_key_needed`, added in `Handler.json`, and the app says to pair again.
- A key isn't all a device holds. `cut_off` also drops its push registration and Live Activity targets, which note the
  device that made them, and closes its open connections, noted in `device_for` under the lock a key is revoked in.
- Pairing with profile keys while a device key is held: on the same server the device key stays if it still
  works, and gives way if the server refuses it. On another server it's never tried or kept, and the old
  server is asked to take the device off its list.
- A bot removed in the app is remembered (`removedProfiles`), or the next refresh would find it on the Mac
  and add it again. Pairing it again, or adding it, forgets that. So does making a bot with the same name.
- `POST /bots` makes a bot through Hermes's `profiles.create`, which leaves out every channel's settings, the app's
  `API_SERVER_KEY` among them, so the bridge adds a new one. Hermes lists the profile before it has that key, so
  `making` keeps it from being named as needing setup meanwhile.
- Hermes copies the rest of the default bot's `.env`, which can hold a password manager's token or a publishing key.
  `keep_model_keys` leaves only what the model's provider reads and what the new bot's `config.yaml` names. That's about
  what a bot is handed, not a wall: a bot with a terminal runs as you and can read other files.
- The share sheet uses one `Idempotency-Key` for as long as it's open, and keeps the paths of files it has
  already uploaded, so sending again after a lost answer is the same request and Hermes answers with the
  first run. The same key with different words is refused, and the sheet says the bot already has it.
- A debug launch with `HERMES_URL` and `HERMES_KEY` doesn't save its pairing, so to try a device key alone,
  launch again with the same address and a made-up key: the device key in the Keychain is what's used.
- The bridge's listen queue is 128 (`Server.request_queue_size`). Python's default is five, and a device
  with its own key sends every bot's request through the bridge at once. The ones past the fifth were
  refused before the bridge saw them, with nothing in its log, and Home showed "Hermes is restarting"
  while chats worked. It only showed on the owner's Mac, with sixteen bots, not in the box with one.
- The request's address is kept in a thread-local (`request_state`), set in `parse_request`, because
  `authorized` is called from eighty places that don't have the request.

## The Hermes page

- `GET /hermes-health` (`look_at_hermes`) says whether each bot answers, is paused, and has a sign-in that's over. The
  version and whether it works with Hermit come from `/status`, as on Connection. Opening it must change none of the
  owner's settings, start nothing and renew nothing, which rules out the obvious sources (read in Hermes 1.1.2):
  - RPC `provider.auth.status` starts a watcher that renews tokens (`_ensure_monitor_started`), and the bridge's way to
    any RPC (`ensure_gateway_runtime`) can start a gateway.
  - `load_pool` repairs and saves sign-ins. `_load_auth_store`, under every reader of them including
    `expired_oauth_pools`, copies a damaged file to `auth.json.corrupt`.
- Two small things do happen. `/health` makes Hermes load that bot's settings, as any request to it does, which for a bot
  with keys in 1Password can fetch them and save Hermes's own copy. And the bridge notes when a key was last used, as for
  any route.
- **Answering** is `GET /health` on the bot's own path, with no key, and only `"platform": "hermes-agent"` counts, since the
  bridge's own `/health` says ok too. Each port is asked once at a time, bot by bot: 3 seconds for an answer, 5 for
  everything, then the connections are cut. A bot there was no time to ask is not known. A restart is suggested only when
  no bot on that gateway answered, and never with a promise that it asks first, since Hermes's check for live work can fail.
- **The port** is worked out in `api_port`, for chats too: `API_SERVER_PORT` beside a key Hermes accepts (16 letters or
  more), then `config.yaml` (`gateway.api_server.port` and the other places Hermes reads), then `API_SERVER_PORT` alone, then
  8642. When the settings can't be read, chats try 8642 and the page says not known. A port set only in the service's own
  environment can't be seen.
- **Time limits:** one look is kept 10 seconds and shared, so many devices can't add up to many checks. It runs in its own
  thread and never holds `health_lock`. After 8 seconds everyone gets "not known", and until it ends no other look starts.
  `auth.json` is opened without waiting and read only if it's a plain file under 4 MB, once links are followed.
- **Commands:** `hermes gateway start` sets up its own launch agent on a Mac. On Linux it needs the user service
  `hermes gateway install` makes, and in a container it prints advice and exits as if it had worked. So `gateway_starts` looks
  for that service, and without it the page says to start Hermes the way it was first set up.
- **Paused** is the `ESTOP` file in the bot's home, in the root, or both (`agent/estop.py`). One that can't be checked
  counts as paused, as it does for Hermes. Routines look at both. The task board (Kanban) is run once for the whole
  computer, from the gateway's own home, so one bot's pause doesn't hold it on a shared gateway. Messages from other
  apps mostly get a note in place of an answer: slash commands and replies to a turn already going still work, and a
  muted chat gets nothing. Hermit's chats are internal events, which skip the check (`_hm_estop_gate`), so a paused
  bot is never called stopped. `hermes -p <bot> resume` lifts the root's pause too.
- **Sign-ins** are read straight from `auth.json` by `sign_in_over`, which follows Hermes's `_oauth_expiry` and
  `_cleared_login`: every saved row is dead, or the tokens were cleared and marked `relogin_required`. Tokens are compared in
  memory and never leave it. Only Hermes's own six sign-ins are judged. A key, a custom provider, or a sign-in kept by another
  program is not known. A test compares the reasons and the providers' other names with the Hermes on this computer.
  - A bot with saved sign-ins of its own never picks up the main bot's (`owned_profile_reads_root_state`), except MiniMax's.
    Hermes 2026.9.24 lacked that rule and would copy them over, so on it the page can ask for a sign-in a bot could do without.
  - A bot with an Anthropic key in its settings as well is not known, since Hermes takes the key instead. Only whether the
    name is set is looked at.
  - Qwen no longer offers its sign-in, so the command changes the model, one for each bot whose model is Qwen's.
- A provider without a name in `PROVIDER_NAMES` isn't named, since it may be called after a server.
- **The page looks again** when it shows again and when the app comes back to the front, so an answer from before a
  plugin update doesn't stay up. While it looks, what it saw before is dimmed and says when it was. Only the newest look counts.
- **"Too old"** takes the bridge's own 404 (`{"error": "not found"}`) and an answer from its `/status`. Hermes's listener, a
  proxy, or Hermes's dashboard, which uses the same words, can answer 404 there too, as while the bridge restarts.
- What it can't see: a token refused moments ago, which the gateway holds only in memory, and a usage limit.
- **Who may read it:** a device's own key sees every bot. A bot's key sees that bot, and a sign-in it shares with the main bot
  without who else shares it. A bot can trade its key for a device key, as everywhere, unless only devices' keys are accepted.

**A release build lost the answer.** With Swift 6.4, a task group whose child type was `(String, Result<HermesHealth?, any
Error>)` gave back nothing once optimized, so the page said the plugin was too old. Debug builds and the tests, which were
debug too, were fine. The answer is now a flat enum. Don't return an optional inside a `Result` from a task group, and run
`scripts/run-ios-tests.sh --optimized`, which CI does, to catch this kind of fault.

### Restarting when idle

- The aim is that nothing running is cut off, and the app says only that Hermes waits until nothing is running, since a small
  gap is left (below). `hermes gateway restart` can't do it: `refuse_while_sessions_live` goes
  ahead when the gateway's control socket doesn't answer, and later steps kill the process. The bridge's restart after a
  plugin update doesn't ask the gateway to wait, so neither is used.
- The bridge asks the running gateway on its control socket (`hermes_control`, verb `pause-for-update` with no force). Hermes
  goes on serving, and `_try_idle_cutover` (`gateway/restart_when_idle.py`) closes the door only on a fresh look that finds
  nothing running. Its wait has no time limit that ends in a restart. It then exits 75 and its own service starts it again, so
  on a Mac it stays in the desktop login's session and keeps its Keychain.
- **Hermes's wait leaves out a quiet turn,** one with no activity for `agent.gateway_timeout` (30 minutes by default), and
  would cut that off. So the bridge does the waiting, on `active-work`, which lists those too, and asks only when it's empty. If
  the answer names work, or work appears before the gateway closes to it, `cancel-update-pause` takes the request back. It
  tries six times over about three seconds, then every second.
- **Routines** had a gap of their own: a tick checks whether it may start any, then finds and starts them, and the gateway could
  close in between and give the routine 30 seconds. A tick holds `cron/.tick.lock` throughout, so the bridge takes that
  lock for every bot, with Hermes's own function, looks at the work again and only then asks. It lets go once the gateway says
  it's draining or another one answers, or the request is back, a minute at most. It never waits for the lock, and a routine
  that's due starts at a later tick. Importing `cron.scheduler` adds about 80 MB to the bridge until it restarts, so that
  happens only as a restart is about to be asked for.
- **Only our own request is taken back.** `cancel-update-pause` names nothing, so it would cancel anyone's. It's sent only after
  Hermes said it accepted ours and that none was waiting already. `store_pause` (Hermes 1.0.8) looks like a name for a
  request but isn't one for us: Hermes accepts it only when it matches the contents of its own update marker, and writing that
  would claim an update is running.
- **What's left:** work that begins just after the ask is safe unless it then goes quiet for half an hour while the request still
  stands. That takes the bridge dying, or the Mac sleeping, before the request is back, or the answer to the ask being lost,
  since then nobody can say the request is ours. Hermes counts time asleep as quiet. A bridge that starts again takes back a
  request it knows is its own. A routine started by an outside scheduler doesn't take the lock, but Hermes counts it from the
  moment it's let in. Someone who asks for a restart in the second ours stands has theirs withdrawn with it.
  Programs a bot left running without asking to hear about them, and bots' browsers, do stop. The confirmation says so.
- **Where it's offered** is asked of the running gateway, since the files on disk may be newer: it must know
  `cancel-update-pause` (Hermes 1.0.2), which came after the wait for idle. Something must also start it again
  (`comes_back`): the service's process has to be the gateway or one of its parents, as a gateway started by hand can inherit
  the marks of a service. That service must also start it again after exit 75. On a Mac that's KeepAlive, or what Hermes's own
  plist has, `SuccessfulExit` false, which `launchctl print` shows as `successful exit => 0`. On Linux it's `Restart` with the
  three exit status lists. Without that, in a container or run by hand, there's no button and the page says why.
- **Only the main gateway** restarts. A bot with a gateway of its own is named as left alone.
- **Stages** are kept in `hermes-restart.json`: waiting, restarting, then back, late, cancelled or failed. "Restarting" is
  written before the gateway is asked, so a bridge that stops right there looks for what came of it. One that stops while
  waiting never asked, and says so. Back means another process that answers `/health`, which is only the main bot, so the page
  says "Hermes is back" and looks at every bot again. Late is still watched for, but the old process still taking work
  is a failure, never late.
- It waits 30 minutes at most, ends if the device that asked loses Computer, checked again right before the ask, and happens at
  most once in ten minutes.
- **A plugin update and a restart keep out of each other's way.** An update runs in a program of its own after the bridge lets go
  of `bridge_update_lock`, so that program holds a lock on `bridge-update.lock` until its restarts are done, which a new
  bridge can see too. Neither kind of update starts while a restart waits or is going.

### People who message a bot

- Hermes's own `gateway/pairing.py` does all of it, in a Python of its own (`PEOPLE_SCRIPT`) whose `HERMES_HOME` is that bot's
  home and whose environment holds only that bot's settings. An approval also adds to the bot's list of allowed people when it
  has one (`_sync_allowlist_add`), read from the environment and saved to `HERMES_HOME`. Run from the bridge, or with
  `PairingStore(profile=…)`, it could save the main bot's list into another bot's `.env`.
- **What gets written:** making a store makes `platforms/pairing` and may merge an older folder into it. Every call makes
  `.lock`. Listing drops requests over an hour old. Approving writes the app's `-pending.json`, `-approved.json` and, if there
  were wrong guesses, `_rate_limits.json`. Removing writes `-pending.json` and `-approved.json`. Either changes that
  app's list in the bot's `.env`, only if there is one. A bot with no pairing folder is skipped, so looking makes none.
- **Two folders:** each time Hermes opens its people it copies what the folder not in use holds (`pairing` or
  `platforms/pairing`) into the other, and leaves it there. Someone removed came back at the next look, and a request already
  approved waited again. So an answer is taken out of both under Hermes's lock, then a fresh store is opened to see that it held.
- **The bot's `.env`** is read only once the lock is held, or a list someone else had just changed would be saved back as it was.
  `HERMES_HOME` and the other names only a launch may set are left out, as Hermes does, and a store that isn't in the asked bot's
  home is refused.
- **The id** is a hash of the bot, the request's own id and what was shown. It's matched under Hermes's lock, so a request that was
  answered, ran out or changed matches nothing. Codes aren't in what Hermes lists, and nothing about a person is logged.
- **The name is a stranger's words:** `strangers_words` drops control and direction-changing characters, cuts piled-up marks
  and stops at 40. The app sets it apart from the words around it and says who chose it.
- **Removing isn't always the end of it.** The running gateway may hold the list it started with until it restarts, and other
  settings can let someone in (`GATEWAY_ALLOWED_USERS`, allowing everyone). The answer says which, for the ones in `.env`. A
  rule in `config.yaml` or a role in the other app isn't seen, so the app never says they can't get in. Hermes says nothing
  when it can't save its list, so that's read back.
- **What approving gives** is more than messages. With no admins set in `config.yaml`, which is the default, anyone let in can use
  every command, such as `/approvals off` for everyone and `/restart`. The confirmation always says so. Finding out whether
  admins are set would mean loading that bot's whole configuration, and saying too much is the safer mistake.
- **The list** shows the newest 200 allowed and says how many more there are. Everyone waiting is always shown.
- Before Hermes 1.0.2 nothing stops two programs writing these files at once, so the page leaves people out there.

## Testing lessons

- Verify with a test that can really fail. A weak color test once passed, and an agent's "I guessed" turned
  out to be wrong, so a test with random codes was needed to settle it.
- Unsigned simulator builds make `send` fail silently, because Keychain writes fail.
- A test instruction stays in the conversation. "Do NOT send anything" in a session later blocked a real send.
- The simulator doesn't settle gestures. A SwiftUI drag on a Tidings card scrolled fine there and froze
  the feed on a real phone. Anything that competes with scrolling needs the phone.
- Simulator state carries over between runs. The debug card always has the same id, so once it was marked
  sent it stayed sent, and a text size left at Largest skewed later screenshots. Clear the app's
  preferences before trusting a check.
- To try a bridge change, run this tree's bridge on a spare port with its `TIDINGS_*` paths, and for
  invitations its `run_gog`, pointed at scratch stand-ins. It otherwise shares the live state folder and the
  owner's Google account.
- `.task` on a view that draws nothing never runs. Always draw a placeholder.

- Measure motion, don't look at it. Screenshots missed the end-of-reply jump for weeks. Record with
  `xcrun simctl io recordVideo`, dump grey frames with ffmpeg, and print where an edge sits in each frame.
  The jump showed as a bubble's bottom edge going from 631 points to off screen and back.
- Log every height correction during a scripted scroll (`idb ui swipe` in a loop) to find rows that won't
  hold still. That is how the safe-area growth of hosted rows was found.
- A check that passes on a short reply can fail on a tall one. The jump needed a reply taller than a few
  lines, which the earlier fix's test didn't have.
- A shortcut or notification that starts the app sets its state before any view exists. Read it with
  `onChange(..., initial: true)`, and again when what it depends on has loaded.
- Siri can't be run from here. `HERMES_SHORTCUT_CALL=<profile>` does what the Call Bot shortcut does, which tests the
  hand-off and nothing of Siri's matching. The simulator does have the Shortcuts app, which lists Hermit's actions and
  runs them with a tap, with Hermit closed. A server given in the launch environment is gone by then, so write
  `serverURL` into the app's defaults first.
- Stacked PRs don't survive squash merges. Merging the bottom one and deleting its branch closed the PR
  above it and sent the next into a dead branch. Land them one at a time on main.

## Icon

`design/` holds the light, dark and tinted SVGs. The artwork came from ChatGPT as a traced silhouette. The
tinted file is white on black, because iOS applies the tint. `HermitMark` in the asset catalog is the same
mark without its background, as a template image.

## Open source, CI and machine settings

- Hermit is Apache 2.0, and outside contributors sign `CLA.md` once through the CLA workflow
  (`.github/workflows/cla.yml`). That workflow runs on `pull_request_target`, so it holds a write token
  while a stranger's pull request is open. It never checks out their code, and its action is pinned to a
  commit, not a tag. Keep both true.
- All PRs use GitHub-hosted `macos-26`, keeping the required job name `iOS build and tests`. Manual runs
  also use hosted runners unless `private_runner` is selected by the repository owner. Check both
  `github.actor` and `github.triggering_actor`: reruns retain the original actor's privileges.
- Routing in `ci.yml` is not an access boundary because PRs can change it. `install-ci-runner.sh` installs
  `ci-runner-job-check.sh` outside the checkout as the runner's job-started hook. It allows only an
  explicit `workflow_dispatch` from a branch, with the owner as both actors and matching numeric owner ID,
  repository identity and opt-in in the event payload. Missing metadata fails closed. Default `GITHUB_*`
  variables [cannot be overwritten by workflow env](https://docs.github.com/en/actions/reference/workflows-and-actions/variables). The parser uses isolated Python so `PYTHONOPTIMIZE`
  cannot disable its assertions. Preflight exercises denied and allowed event/actor combinations.
- Update the installed hook with `scripts/install-ci-runner.sh --update-job-check` and the Mac's admin
  password. This copies only the policy; no runner restart or registration is needed. Git changes alone
  do not update it. Keep all-external-contributor approval enabled and only run trusted code on this Mac.
- The two independent-request dictation deadline tests run off the main actor. CI returned the correct
  nil result but failed the two-second elapsed assertion after about 29 seconds alongside headless audio
  initialization. Main-actor scheduling was included in the measurement; the fix keeps the
  production-shaped independent task. A hosted Mac later took 7.8 seconds off the main actor too, so the request now
  lasts two minutes and the limit is one: not waiting is still told from waiting, on any machine. The test runner now streams results live and
  preserves full logs/result bundles, instead of hiding them until Xcode's shutdown finishes.
- GitHub blocks `pull_request_target` on public repos unless an Actions policy allows it (Settings → Actions →
  Policies). Two repo policies are set: "CLA bot" lets only `.github/workflows/cla.yml` run on
  `pull_request_target` and `issue_comment`, and "Other workflows: no pull_request_target" lets every other
  workflow run only on `pull_request`, `push`, `workflow_dispatch` and `schedule`. A new workflow that needs
  another trigger has to be added to a policy first, or it fails to start with an annotation naming the policy.
- Anything specific to one machine or person stays out of git: `local.env` for settings scripts read
  (`HERMIT_DEVICE`, `HERMES_BASE`), and `CLAUDE.local.md` for notes. Both are in `.gitignore`.

## Set up my workspace

- `bridge/hermit_checkup.py` makes the report from files alone, with no imports from the bridge, so it works in a terminal,
  inside a bot's turn and while the bridge is down. It must never return a key, an address, a prompt, an error's text
  or a private project's name: bots read it, and any bot can. A test plants each and looks for it.
- It can only tell that a connector was never signed in. An expired sign-in needs a live call, which is slow and is the
  connector page's job.
- Each gap has an id that stays the same between runs. A no is kept by that id in `~/.hermes/hermit/checkup.json`, and is
  dropped once the gap closes, so one that opens again is news.
- `plan` builds the card itself, so every suggestion has a switch and the answer names each by title. The answer shows in the
  chat as the person's own message, so ids stay out of it; the bot has them from its own call. A title
  can't hold `{{`, since the app fills those in when the button is tapped.
- The tool's description says not to offer a check-up. Without that a bot has a list of faults and every reason to nag.

## The first few minutes

- `Welcome` holds the steps after a first pairing and saves each change, since a look can outlast the app being
  open. `AppStore.pair` starts it before it adds the first bot: adding one is what swaps in Home, whose first act
  is to ask about notifications, and iOS only ever asks once. `holdsNotifications` keeps that for the brief's step.
- The first look is a plain message to the bot, not Tidings. Tidings has nothing to read on a fresh install until
  sources are allowed at the computer, and its cards don't wait in Waiting on You. A bot already has its own
  access, and a card with buttons is a real decision. The request always allows a card that asks what to help with,
  so there's something to answer even with nothing connected.
- Only a card that wasn't waiting before counts, and Home watches for it to leave, so answering it in the chat or
  on another device also moves on. A bot that looks idle in the first 20 seconds is still starting.
- Turning on a source needs the device allowed with `hermes hermit setup --computer`, so that step comes last and
  shows the command instead of failing.
- `HERMES_WELCOME=1` starts it in a debug build, `look`, `rhythm` or `watch` from there, and
  `HERMES_SCREEN=get-more` opens the guide. The step is saved, so it stays for the next launch.
