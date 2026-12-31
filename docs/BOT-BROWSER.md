# Bot browser

One Chromium that every bot can use, signed in as the owner, that the owner can step into from Hermit when a
bot needs them: a captcha, a sign-in, or a look before something important. This replaces handing over a whole
Linux desktop by VNC, which showed a desktop at phone size with no sense of touch.

## The design

- **One browser, many bots.** Chromium runs in the `hermes-sandbox` container on the Mac that runs Hermes, on its own
  screen, with its profile in the container's volume (`/config/bot-browser`). Each bot drives its own tabs
  over DevTools. Sign-ins live in that one profile, which is how they last and how every bot has them; a
  bot that needs keeping apart from them would get an isolated context, without the owner's sessions.
- **Google, once, by hand.** The owner signs in to their Google accounts through the live view, so a bot
  never types a Google password and Google never sees an automated sign-in. Bots pick an account with
  `authuser=`. Google Chrome has no Linux build for Apple silicon, so this is Chromium; signing in on the web
  is the same, only Chrome sync is missing.
- **1Password.** Hermes's vault already fills logins model-blind from 1Password, bound to each login's own
  site, with one-time codes. A profile that has the 1Password service account set up needs nothing more for the bot browser.
- **The live view.** The bridge streams one tab with Chrome's own screencast and sends taps, drags, scrolling
  and typing back as input events. While someone watches, the page is laid out at the phone's size, and put
  back when they leave.
- **Typing from a card.** A bot asks for a password, a code or an answer with a card whose `browser` names
  the page's site (and, if it likes, the field). What the owner types goes from the card to the bridge and
  into a tab on exactly that origin, never into the chat, the bot's context or a log; the bot hears only
  "Entered it in the browser". A password field hides what's typed, and a code field offers the one from a
  text message. Until it's entered, the card waits in Waiting on You like a question.
- **Finding the field.** A card needn't name the field. The bridge looks on the page for the one that fits,
  starting with the focused field: a password box for a password, else a box made for a one-time code
  (`autocomplete=one-time-code`, a name or id with code or otp, a numeric box), else an empty text box. It
  types a key at a time, so a code split over six boxes that move along as you type fills them all. With
  nowhere that fits, it types nothing and says so. `scripts/browser-fill-check.py` checks all of this
  against a fake sign-in site in the sandbox.
- **A mouse and a keyboard** go straight to the page, and on a phone the keyboard button types straight into it, as on the
  computer's screen (`docs/MAC-SCREEN.md`, which also covers copy and paste and turning a phone on its side). Letters are
  sent as key presses, so a page's own shortcuts hear them. The browser is Chrome on Linux, so Mac habits are translated
  (`LiveKey.onLinux`): Command becomes Control, and Command or Option with an arrow goes to the line's end or over a word.
  Chrome's own shortcuts, such as a new tab, never reach it.
- **Two ways to touch the page.** Touch: a tap clicks where you tap, a swipe scrolls. Trackpad: a finger
  moves a cursor (the page sees it hover), a tap clicks under it, two fingers scroll. In both, touch, hold
  and move drags, for sliders. The choice is kept.
- **Approvals (next).** Before an important action, the bot pauses and sends a card with a screenshot:
  Approve, Deny or Take over, in Waiting on You and the notification like any other card.
- **Handing over (next).** A bot that hits a captcha asks for the owner, a notification says where, a tap
  opens the live tab, and Done hands it back. Hermes's browser already has a takeover lock that holds the
  bot's commands while a person has the page; this should use it rather than add another.

## Bots on the bot browser

- **Passwords never go through the chat.** Every bot sees it in `hermit_browser_help`'s description, on
  every channel, and in the app's guide: for a password, code or other secret it doesn't have, try
  `browser_vault`, then call `hermit_browser_help`; never ask in chat, and if the owner sends one there
  anyway, don't type it in. It's guidance, not a guard: nothing stops a bot that ignores it (0.59.0).
- **The bridge keeps it running.** With **Bot browser** on in Integrations (a preview, off until turned on), the
  bridge starts Chromium in the sandbox when it isn't running and forwards its DevTools port to
  `127.0.0.1:9230`, checking every 30 seconds. Off, the forward stops and the browser is left as it is, with
  its sign-ins. The hand-run `scripts/bot-browser.py` was retired in 0.59.0: it leaked a process per connection, and the
  bridge's forward is the one that's fixed.
- **Connecting a bot** sets its `browser.cdp_url` to that port with `hermes config set`
  (`scripts/connect-bot-browser.py`, which keeps the old value for `--undo`). Hermes then gives each of a
  bot's browsing sessions a tab of its own in the shared browser. A bot that already has a Chrome of its own,
  or drives the owner's real profile, is likely signed in to things there, so the script leaves it alone
  unless told `--force`. `--list` shows which bots are connected.
- **What the vault can see is set in 1Password, not here.** With a service account, Hermes reads only the
  vaults that account was granted, never a personal one, so a login a bot should use has to be in one of
  those, with the site's address on it (a fill is refused unless the page's origin matches) and its
  one-time-code key if the bot should pass that step alone.
- **The vault** fills saved logins and authenticator codes from 1Password in any browser a bot uses, so it
  needs nothing here. A bot asks the owner only for what the vault can't answer.
- **Saved logins, picked by name.** The owner can fill from the same password manager without a bot: the
  key in the live view, and a card that asks for a password or a code, list the logins saved for that
  page's exact site (name, username, which manager). A tap has the bridge fill it, and the `#` beside it
  enters the login's one-time code. The bridge asks Hermes's own vault code (`bridge/hermit_vault.py`, a
  short program run under Hermes's Python with one bot's home, since Hermes keeps each bot's secrets apart),
  so 1Password, Bitwarden and Hermes's own store all work and nothing is set up here. The password goes
  from that program to the bridge over a pipe and into the page; it never reaches the phone, the chat, a
  bot or a log, and a failure never quotes what the program printed. The site is checked twice: the tab
  must still be on the site the sheet showed, and that site must be one saved on the login. When nothing
  fits, the sheet says why: no login for that site in what the bots can see, the manager not open to this
  bot, or none set up. `GET /browser/logins`, `POST /browser/login`, both behind a device that's
  allowed the computer (Settings → Devices, the first by `hermes hermit setup --computer`) and
  **Settings → Integrations → Saved logins** (on unless turned off). **Password manager** under it lists
  each bot, how many logins it can see and, for 1Password, in which vaults (`GET /browser/vault`).
  Passkeys still can't be used: see below.
- **When a bot is stuck,** it calls `hermit_browser_help` with the page's address. Hermit reads the page
  itself (Chrome's view of its fields: `autocomplete`, type, label, a captcha's frame) and posts the card
  that fits: a password, a new password, a code, another answer, a captcha to do by hand, or else a look at
  the page. The card names the very tab it came from, so a second tab on the same site never gets what's
  typed, and a tab that has moved to another site gets nothing. Labels come from the page and are shown only
  as labels; the site on the card comes from the tab's address. A take-over card opens the live view on that
  tab and has **Done**, which tells the bot "Done in the browser".
- **Clipboard, right-click and passwords in the live view.** Paste puts the phone's clipboard into the page's
  focused field and names it ("Pasted into Email"); with nothing focused it says "Tap a field on the page
  first" (with the trackpad, "Move the pointer onto a field and tap first", since a tap clicks at the pointer,
  not under the finger) rather than typing into nothing, which it used to do silently. Paste is SwiftUI's
  `PasteButton`: reading `UIPasteboard` from a plain button came back empty with no Allow prompt on the
  simulator (iOS's paste privacy), and the system button is the permission itself. Copy sends what's selected on the page to the phone (never a password field's text). A
  double-tap is a double-click, which selects a word; touch, hold and move selects more. A two-finger tap is
  a right-click, which reaches a page's own menu, such as a web app's; Chrome's own menu belongs to its
  window, not the page, so it never shows in the picture. The key opens a sheet whose fields iOS fills from
  Passwords or 1Password; the bridge puts the username and the password into the page's fields (found as a
  card's are) and presses Enter, only while the tab is on the site shown. It's one request
  (`POST /browser/signin`) so the Mac can wait out a two-step sign-in: Google shows only the username box,
  then the password on its next page, so the bridge types the username and Enter, waits up to 12 seconds for
  a password box, then types the password. On a page that already shows the password box (Google's second
  page) it skips the username. Before 0.60.0 each half was its own fill, and Google's first page failed with
  "Couldn't find where to type it". Field matching reads `autocomplete` as a list of words, since Google's
  is "username webauthn".
- **Pop-ups and new tabs.** `/browser/tabs` gives each tab its `opener`, from Chrome's `Target.getTargets`
  (its `/json/list` leaves it out). The live view checks the tabs every 1.5 seconds, switches to a new tab
  opened from the one shown, as a sign-in pop-up or a link to a new tab is, and goes back to the opener when
  that tab closes. A tab a bot opens has no opener on the shown tab, so it never takes the view. Chrome lists a
  new tab a moment before it reports its opener, so the view follows any tab whose opener is the shown one
  and that wasn't already open from it when the view started, not just tabs new since the last look; and the
  tabs are checked on their own 1.5-second loop, since a picture can take five seconds to come on a still page.
  Measured in the simulator: followed in 1 to 3 seconds, and back to the opener within 2 when a pop-up closes.
- **A resize sends a fresh picture.** The page is laid out at the view's size, which shrinks while the
  keyboard is up. Chrome sends a picture only when the page paints, so after the keyboard closed a still page
  kept its short picture and half the view was black. The bridge restarts the screencast after each resize.
- **Browser controls.** A bar under the type bar: back, forward, reload, the address (editing starts empty
  with the tab's address faintly behind; it goes in this tab, words without a dot search Google), + for a new
  tab, and a tabs button with the count, whose menu has Close this tab and Close Chrome's prompt first (kept
  nearest the button, since a long tab list pushed them out of reach) and then the tabs. The top-left button
  is ✕ and closes the live view, so it isn't mistaken for Back. Bridge: `/browser/input` kinds `back` and
  `forward` (Chrome's history; "Nothing to go back to" at the start), `reload`, `navigate` (web addresses
  only) and `close`. Tried in the simulator against the live bot browser (November 22, 2026): each control,
  a search, back past the start, and closing the shown tab, which moves to its opener or the tab beside it.
- **Passkeys soft-lock the page.** Google asks some accounts for a passkey ("Use your fingerprint, face, or
  screen lock"). This browser has none, and no Bluetooth to reach a phone's. Continue opens Chrome's own passkey
  window, which isn't part of the page, so it's not in the live view's picture (and the 1280x900 window at
  Chromium's scale is 3840x2700 on the sandbox's 1024x768 screen, so it's off-screen there too); the page is
  dimmed and takes no input until it's answered. On a page whose title asks for a passkey, the live view shows
  "This browser can't use a passkey. Tap Try another way on the page" and **Unstick**; the tab menu has **Close
  Chrome's prompt** for any prompt Chrome draws itself. Both send `kind: "prompt"` to `/browser/input`, which
  brings the tab forward and presses Escape in the browser window with `xdotool`. A bot's help card on such a
  page asks the owner to sign in another way. Tried: `WebAuthn.enable` with no virtual authenticator doesn't
  refuse a request, it hangs, so it doesn't help. Measured with an `alert()` (also drawn by Chrome): the page
  stops answering, Escape frees it, and the next request opens a fresh socket ("Lost the tab; try again" once).
- **Local addresses** typed in the address bar (localhost, `.local`, an IP) open over http, others https.
- **UAT, November 22, 2026** (simulator, the real app against this tree's bridge on 8660 with the device-key
  check off, the live bot browser): paste in Touch and Trackpad modes, a two-step sign-in (fake site), a
  one-page sign-in on a real https site (the-internet.herokuapp.com's public test login), a `window.open`
  pop-up and its close, a link with `target=_blank`, and Google's sign-in page read for its fields without
  submitting. Google turned down a real sign-in that day ("You didn't provide enough info for Google
  to be sure this account is really yours"), its risk check for a device it hasn't seen, not a fill problem;
  "Try again" and approving on a signed-in phone is the way through.
- **Picking it up.** While Bot browser is on, a globe in the inbox's top bar and in each chat's opens the live
  view. From a chat it opens the tab that chat's bot last asked about on a card, when it's still open, else
  the first tab; the title switches tabs.
- **Taps on a zoomed-out page.** A desktop page in the phone layout is drawn at its page scale (0.35 for
  Wikipedia's desktop site), and input goes in page coordinates, so `BrowserView.point` divides the spot by
  the scale from the screencast's metadata. Before, a tap in the middle of such a page landed a third of the
  way across it, and its right half couldn't be reached (UAT, December 2, 2026). Scrolling is divided the same
  way, so the page follows the finger.
- **The watched tab stays in front.** Chrome draws only the front tab of its window. When a bot opened a tab,
  or the owner switched tabs and back, the watched one went to the back, stopped sending pictures, and the
  last picture stayed while the page moved on. Now, after 1.5 s with no picture, and before a tap or a
  navigation, a hidden watched tab is brought forward and pictured again (measured: back in 1.6 s).
  Bots open their tabs inside the one window (Hermes's `Target.createTarget` without `newWindow`), so with
  two bots at once one of their tabs is always behind, and its screenshots are slow; tabs the bridge opens
  get windows of their own and stay drawn. Fixing the bots' side needs Hermes's browser tool to open windows.
- **Help cards wait in Waiting on You.** `hermit_browser_help` stores its card as its own tool's result, and the
  bridge read only `hermes_card` rows, so a bot waiting on the owner showed nowhere but its chat. Both are card
  tools now (`CARD_TOOLS`).
- **The card's own tab, and a way out.** A take-over card opens the live view on the tab it names; when that
  tab has closed, the view says so. From Home, the view opens on the tab you last watched, not whichever tab a
  bot opened last, and a tab you switch away from goes back to its own size. An entry that can't be typed
  offers **Open the page** and **Tell the bot**, which sends "Couldn't enter it in the browser: <why>" so the
  bot looks again instead of waiting. A code card gets the number pad.
- **A page held by a prompt.** A dialog stops a page's scripts, so reading it for a card hung until the bot's
  tool timed out. After 4 s with no answer the card says "<site> is waiting on a prompt" and takes over.
- **Errors you can read.** The live view's message and spinner are white on the page's black in both modes, with
  **Try again**; typing with nothing focused says "Tap a field on the page first", as paste does.
- **Only bots on the bot browser.** The help card reads the bot browser's tab, so a bot on a Chrome of its own
  was handed a card for some other page. Now
  `on_bot_browser()` (the bot's `browser.cdp_url` is the bot browser's port, and Integrations → Bot browser is
  on) decides both the guidance line and the tool: anyone else gets an error saying to tell the user plainly
  what the page needs. With several tabs on the page's site, only the exact address is used; the bot is asked
  for it rather than handed some other tab.
- **One connection into the sandbox.** Every connection to the browser used to start its own `docker exec ... nc`
  (0.7 to 2.5 s under load, before a request began: tabs listed in 2 to 3 s, a fill check took 3 minutes). Now one
  long-lived `docker exec` runs a small multiplexer (`MUX_SCRIPT`, `BrowserMux`) that carries every connection as
  numbered frames; measured, requests take 1 to 5 ms, the tab list 0.05 s and a live view's first picture 0.08 s.
  If it isn't running, a connection goes the old way. A plain socket to the container's own address would be
  7 ms, but macOS keeps Python off the local network without a permission prompt ("No route to host"), so the
  bridge under launchd couldn't count on it.
- **Health.** The bridge asks Chrome for `/json/version` every 30 s, inside the sandbox (asked through its own forward, the loop that would accept the connection was the one waiting, so 0.68.6 restarted a healthy Chrome every 70 s); two misses in a row
  (a hung Chromium keeps its port open) restart it. A settings file that can't be read for a moment keeps the
  last answer instead of turning the browser off until the bridge restarts (it did, twice, when the bridge ran out
  of files). Closing the last tab opens a blank one first, since Chrome on Linux quits with its last window.
- **The very field.** Reading the page, the help card records each field's id (or a name only one field has) and
  types into exactly that one; "Name" once went into the phone box beside it, since the finder preferred a
  `tel` field. A code split over boxes ("Digit 1"…) is asked for as "Code" and typed from the first box. With no
  field named, the finder looks for one whose label, placeholder or name is the card's label first, and now
  counts search boxes, which it skipped (a Wikipedia search card found nowhere to type).
- **Small things.** Scrolling the page puts the keyboard away; the tab menu shows each tab's site under its
  title.
- **No takeover lock yet.** Hermes's lock that holds a bot's commands while a person has the page covers
  only its own Bot Desktop browser, not one reached by `cdp_url`. A bot that asks for help stops its turn and
  waits for the card, so it isn't typing meanwhile, but nothing enforces that.

## The spike (November 2026)

- A hand-run script (since retired; the bridge does it now) started Chromium in the sandbox and forwarded
  its DevTools port to `127.0.0.1:9230` on the Mac over `docker exec`, the way Hermes reaches a sandbox browser.
- Bridge: `GET /browser/tabs`, `POST /browser/open` (web addresses only), `GET /browser/frame?tab=&after=`
  (the next JPEG, waiting up to five seconds, with `X-Frame-Seq` and `X-Frame-Size` in page pixels) and
  `POST /browser/input` (`tap`, `drag` with points, `scroll`, `text`, `key` for Enter, Backspace, Tab and
  Escape, and `fit`/`unfit` for the phone layout). Points are fractions of the picture. Only a device
  allowed the computer may use any of it, since the tab is signed in as the owner (its own key alone was enough
  until 0.75.41). A tab's view stops after a minute
  nobody asks for a picture.
- App: `BotBrowserView`, from Settings → Integrations → Bot browser, or
  `HERMES_SCREEN=browser`. Tap clicks; dragging scrolls, or drags in Drag mode, for sliders; the bar types
  into the page; another bar opens an address.

What was measured, on 22 November 2026, through this tree's bridge on port 8660:

- From the bridge: the first picture arrived 0.08 s after asking, and a tap took 0.02 s. Typing into
  Google's search box showed its suggestions.
- In the simulator: the tab streamed, the page took the view's size (402×624), scrolling moved Wikipedia's
  page, a tap on a link opened the article, and the title and address followed.
- Not tried yet: the iPhone (it needs the bridge published, or a debug build reaching a test bridge), the
  pace over the tailnet, a real captcha, and Drag mode on a slider.

Added the same day, measured in the simulator against this tree's bridge: a card asking to search Wikipedia
typed "Ada Lovelace" into the search field and pressed Enter, the tab went to her article, and the chat got
only "Entered it in the browser"; the trackpad's cursor showed and moved with a finger. A page that sets no
mobile viewport, such as Wikipedia's desktop site, is laid out wide and shrunk in the phone layout, as
Safari would; the trackpad is the easier way around one.

`scripts/browser-fill-check.py`, run on 22 November 2026: the fake site's password page and both code pages
(one box, six boxes) were filled from "cards" naming no field, a tab on another site and a page with no
password box were refused, and the secret appeared in nothing the bridge printed: 9 of 9. Typing the code
all at once instead, as the first cut did, fails the six-box page and types into the wrong place where there's
no password box, which the check catches.

`scripts/browser-fill-check.py` with page reading, the same day: on the fake site the help tool asked for the
password (labelled "Password"), then the code on both code pages, a look at the page once signed in, and a
take-over on the captcha stand-in; each entry went in at the card's own site and tab. It also refused a tab
that wasn't the card's: 17 of 17. The first run found that with two tabs on one site the entry went to the
newer one, which is why the card names its tab.

A real bot, on the iPhone, 22 November 2026: a bot on the bot browser was asked to sign in to the fake
site. Hermes's browser guard refused `localhost` (private addresses are blocked, as they should be), so the
page was opened for it; real sign-in pages are public. The bot typed the email, called `hermit_browser_help`,
and Hermit read the page and posted "Your password for localhost". The owner entered it in Hermit Dev, the
site took it, the bot read the next page and posted "The code for localhost", and the code signed it in.
Neither value was in the bot's transcript or the bridge's log. On the phone, a field on the card itself jumped
when the keyboard moved the chat and wouldn't hold still for paste, so the card now opens a small sheet with
the field focused there.

Known gaps:

- Chromium says it's a desktop browser, so a site that picks its layout by browser (Google's home page,
  Wikipedia without `m.`) sends its desktop page into the phone-sized view. Changing the browser's identity
  while signed in could worry Google, so it's left alone for now.
- No handover or approvals yet.
- A bot uses this browser only once it's connected (`scripts/connect-bot-browser.py`). One left on a Chrome of
  its own can't be shown or typed into from Hermit.
- Nothing steers a bot toward the browser over its search and page-reading tools. Being connected only decides
  which browser its browser tool drives.

## Picture in picture

The live view shrinks to a small picture of the page that floats over the app, and over the phone's other apps.
It's for watching: a tap opens the live view, which is where a page is used.

- **Two ways it shows.** The live view's shrink button (beside the title), and by itself beside a chat while
  that chat's bot is on a page: a `browser_` step in an open chat brings it up, and it goes four seconds after
  the bot's turn ends. Closed by hand, it stays down until that turn is over. Settings → Integrations has
  **Show a bot's page as it browses** and **Keep the picture up outside Hermit**, both on unless turned off,
  and both read where the work happens (`BrowserPiP.botBrowsing`, `BrowserVideo.wanted`).
- **Only bots on the bot browser.** `/browser/tabs` also returns `bots`: the profiles whose `browser.cdp_url`
  is the bot browser's port (bridge 0.75.33). A bot with a Chrome of its own never brings the picture up, since
  its page isn't in these tabs. An older bridge sends no list, so nothing shows by itself; shrinking still works.
- **Which tab.** The bot's own browser session says (see "Which bot is on which tab" below), and the picture
  goes where it goes. Before a bot's first word, or with a bridge older than 0.75.34, `BrowserTile.pick` reads
  the step: the tab on the address it named, else a tab that's new since the step began, else one whose
  address moved, looked for over three seconds, else the first tab. It also follows a tab opened from the one
  shown, and closes when the tab does.
- **It doesn't resize the page.** The live view lays a page out at the phone's size; the small picture never
  does, so a bot keeps the size it's working at and the picture shows what the bot sees.
- **A window of its own.** The picture is UIKit in a second window over the app's (`BrowserTileWindow`), so it
  stays up over sheets and full-screen covers, and lets every touch that isn't on it through. The picture is a
  plain view moved by a pan: SwiftUI in a pass-through window can't tell a touch on its content from one beside
  it. Let go, it settles in the corner a flick would carry it to (`BrowserTile.corner`), kept for next time,
  and it moves up for the keyboard. The live view it opens is presented from that window, which takes the
  keyboard while it's up and gives it back after. The window copies the app's Appearance setting, and hides
  while the app is locked or covered for the app switcher (`BrowserPiP.covered`, set in `HermitApp`).
- **Outside the app** it's the system's picture in picture, made from the same frames: each JPEG is drawn into
  a pixel buffer and queued on an `AVSampleBufferDisplayLayer` under the picture (`BrowserVideo`). Leaving
  Hermit carries it out by itself, and the picture's own button does it by hand. With the app lock on only the
  button does, since a locked app shows nothing of a page until it's opened. The system gives it no touches.
  Its ✕ closes the small picture too; its button to return brings the small picture back.
- **Sound.** iOS floats a picture only for an app set to play, so while the picture is up the audio session is
  `.playback` mixed with others (music elsewhere carries on), left alone when a call or a recap already has
  the sound, and put back when the picture closes.
- **Traps.** A `CAGradientLayer` from clear to black under the caption drew as white on iOS 26 (red drew
  right), so the site sits on a dark pill. In the Mac app `isPictureInPicturePossible` never turns true for a
  picture made of frames, so the Mac has the small picture only. The iPhone simulator has no picture in
  picture at all; the iPad simulator does.

## Which bot is on which tab

A bot's browser session stays on one tab between steps, and that tab needn't be the one in front. Asked to
"look at the page", a bot once worked in a tab the owner couldn't see, while the owner watched another. Two
things fix it, and neither asks the owner to describe a tab.

- **The bot is told which page you have up.** A message sent while the small picture is up by your own hand
  carries a hidden line with that page's address and tab, and says to work in that tab
  (`BrowserTile.pageNote`, added in `ChatView`'s send). The chat shows a small "On example.com" above the
  message. Only the address and the tab id go: a page's title is the page's own words, and would be a way to
  put text in front of a bot. Not sent for a picture that came up by itself (that's the bot's tab already),
  to a bot that isn't on the bot browser, or with **Tell a bot which page you have up** off.
- **The bridge knows the tab a bot is on.** Hermes's browser tool runs a bot's steps through a session that
  can say its current tab. After each `browser_exec` on the bot browser, the plugin's `post_tool_call` asks
  it, with one line of the tool's own code on the route the step just took, and sends the bridge
  `browser_tab` with the bot and the tab. It runs on a thread of its own, so a turn never waits, and a failure
  says nothing. The bridge keeps one tab per session (`browser_owners`) and forgets a tab when it closes.
- **`/browser/tabs` says so.** Each tab has `bot` when a session has named it, and `held` when the tool's own
  mark is on it (Hermes puts a horse at the start of a held tab's title; the bridge takes it off the title).
  The app's tab menu names the bot beside each site, or "a bot" when only the mark is known.
- **The picture follows the bot.** While it's up for a bot, by itself or after a message that named its page,
  the tabs are read every 1.5 seconds and the picture moves to the tab that bot's session names, with the
  bot's face beside the site. A picture put up by hand follows only until that bot's turn ends.
- **Watching still brings the tab forward.** Chrome draws only the front tab, so a picture of a tab left
  behind would stand still. Following the bot's tab is what stops the picture and the bot wanting different
  tabs in front.
- **With the keyboard up** the picture waits in the top corner of its side: at the bottom it sat on the
  composer, whose height changes as you type.

