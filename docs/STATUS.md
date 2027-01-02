# Status

Last updated 2027-01-02. Update this when something is confirmed, breaks, or the plan changes.

## Chat from Apple Watch (2027-01-02, needs bridge 0.75.76, not released)

- The watch lists your other bots under what needs you and who is working. A bot's screen shows its last messages and the step it's on,
  sends what you say, offers the suggested next message, and answers a question card that only asks for a choice. Anything else a card
  does stays on the iPhone. **Chat from Apple Watch** is on by default, and **Ask a Bot** on the watch face opens the last bot's chat.
- The Mac checks every word for a private project before the iPhone shows a chat to the watch. With an older bridge the watch shows no
  messages and says the Hermit plugin needs its update. Widgets, Siri and alerts mark private things as before.
- **Seen on a paired iPhone and watch simulator, with the demo's data:** the list, a chat opening at its newest message, words typed
  with the watch's own keyboard and sent, the reply arriving, the suggested message sent, a question answered and gone from the
  list, Ask a Bot on a watch face, and an open chat put away by the switch, by the iPhone's lock and by leaving the app. Each screen was also looked at with made-up data, some at a large text size.
- **Tested against a stand-in Mac:** a message sent once however often it arrives; nothing sent when it's late, the switch is off,
  the lock is on, or the chat, card or project changed; a busy bot; no word back; and nothing shown after a failed or missing check.
  Also Send again after the iPhone app was closed, a bot moved to another chat, a phone that was signed out, and a button that tries to
  answer another card. Most of these rules were broken on purpose to see their test fail. Bridge tests cover a private name in an old message, past 600
  characters, in your own words and in a card.
- **Not tested:** any real watch or iPhone, a real bridge or bot, dictation, and VoiceOver. In the simulator the text input opened on the
  keyboard, showed the words and sent them on Done. A chat took up to about 10 seconds to open there, nearly all of it the
  simulators' own link, so the real wait isn't known.
- **The private check can't catch** a project talked about without its name, a misspelled name, or one split between two messages.
- **Known limits:** the names of bots and side chats you haven't hidden show on the watch whatever they say, as on widgets. Words that
  had arrived and are sent again can show twice on the iPhone for a while, though Hermes runs them once.

## Small Live Activity, CarPlay widgets and private notifications (2027-01-01, bridge 0.75.74, not released)

- A Live Activity has a small view for a watch's Smart Stack and CarPlay's Dashboard: face, name, one step, a timer, **Needs you** and
  **Done**. It never shows a request and has no buttons.
- Hermit, A Bot and Pinned Card are marked as not made for CarPlay. They can still be added there, words and all.
- With Hermit's Face ID lock on, a notification says only that something came in, with no buttons, and so does the note about an answer
  that failed. The alert that starts a Live Activity says "Hermit" and "Working", and the push itself leaves the bridge blank. Both
  need the new bridge. A bot's call rings as "Hermit" with no reason.
- **Tested:** iOS tests of the extension's own code with the lock on and off, for an approval, a question, a reply, the brief and a
  sealed push it can't open; the lock found already on after an update, and left behind by a deleted app; what the app tells the
  Mac, in order and again after a failure; the lock turned on while a notification is being made ready; what a call shows; and a
  failed answer's note. Bridge tests compare the whole payload of each kind of push, direct and through the relay, for a phone with
  the lock, one without and an older app, and cover the start alert. The bridge's tests no longer read this Mac's own Hermes folder,
  so they pass with Only these devices on.
- **Seen on a simulator:** turning the lock on leaves the note in the shared keychain group and turning it off removes it, and a
  notification with the blank words opened the right chat after Face ID. `simctl push` doesn't run the extension, so the real
  hiding of a real push hasn't been seen anywhere.
- **Looked at:** the small view drawn to pictures in each state, at Apple's sizes for a watch (152, 165 and 184 points wide) and CarPlay
  (170 and 240), light and dark, with the lock on and off. Plain circles stood in for faces.
- **Not tested:** a real iPhone, a real Apple Watch, CarPlay or its simulator, the margins each adds around the small view, a real push
  through the relay or from Apple, a push before the phone's first unlock, and a real incoming call with the lock on.
- **Known limits:** a phone updated and never opened shows notifications as before, and a relayed push that comes before the phone's first
  unlock opens Hermit and not its chat.

## Apple Watch app (2027-01-01, bridge 0.75.75, not released)

- A watch app that shows what needs you and which bots are working, and answers one-tap approvals through the iPhone. Approving
  is off until **Approve from Apple Watch** is turned on. It works with an older bridge, which misses a private project named only in
  the command or late in the description.
- An approval's notification lists Deny first, for a watch's Double Tap. Whether the alert on a real watch behaves that way, and what its
  buttons need there, hasn't been tested.
- **Seen on a paired iPhone and watch simulator, with the demo's data:** the list, an approval in full, the switch appearing in Settings
  once the watch had Hermit, what the watch says with it off, an Allow, the iPhone's lock replacing what the watch showed, and a look
  from the watch starting the iPhone app after it was closed. The other screens, and four at a large text size, were looked at with made-up data.
- **On a simulated watch face:** the count, the first need, the lock arriving with the watch app closed, and the dash before any check.
  The change to a dash after 15 minutes is only tested as logic.
- **Tested against a stand-in Mac:** an answer sent once, and nothing sent when the switch is off, the lock on, the answer late, the
  words, generation or project changed, jobs or a file's changes listed, the bot hidden or moved to another chat, or Hermes out of reach.
- **Not tested:** any real watch or iPhone, a real bridge, and VoiceOver. A simulated watch has no passcode, so the wrist check was
  only seen refusing, and the Allow above skipped it.
- **Only a real watch can show:** the wrist check passing and failing, looks with the iPhone locked in a pocket, how long they take,
  going out of reach in the middle of an answer, changing between two watches, the taps on the wrist, and what shows with the wrist down.
- Before it can go on a device, the app IDs `<app ID>.watchkitapp` and `<app ID>.watchkitapp.widget` have to exist at Apple, for Hermit and for
  Hermit Dev, each with its app's group `group.<app ID>`.

## Build 61 (2027-01-01, needs bridge 0.75.73)

- Released 2027-01-01 to internal TestFlight and as the Mac update, not to outside testers or the App Store.
- It adds everything below down to build 60: Siri's answers, the Hermes page with its restart and people, routine results,
  Settings in a new order, safer buttons, updates that wait, and approvals during dashboard setup.
- **Sessions switch:** it did nothing while another session was open, since the row was always shown there. It's now followed
  everywhere, and the ⋯ menu has Back to Bot Chat. Checked in the iPhone simulator, and confirmed by a person using the app.

## Approvals while setting up through the dashboard (2027-01-01, app only)

- Setting up through Hermes's dashboard shows an approval and sends the answer the way each Hermes expects. Before, current
  Hermes's approvals never showed, and setup waited ten minutes and failed.
- Two at once take turns. One that times out or is withdrawn leaves the screen, and so does one answered in another window when Hermes's
  gateway runs the chat. With `dashboard.sessions: legacy` Hermes doesn't say, so that card stays until it's answered.
- Only an ordinary command on that computer is offered. Jobs, file changes, computer use, messages and commands for another machine
  are denied, and setup says so if the bot gives up. Hidden characters in a command are spelled out.
- A question, a password, a secret or a connection ends setup at once with what to do. Hermes before 0.21.3 gets "update Hermes".
- Closing the screen stops setup, and pairing details are read only from that chat's own output.
- **Tested with real Hermes**, each shut in a scratch folder with no network and a made-up model that asks for a command: 1.1.2 with its
  gateway, 1.1.2 with `dashboard.sessions: legacy` and 0.21.5. Each signed in, showed the command, took the Allow and read the
  pairing details from its output, not from a command made to look like them. Two commands, a denial and a question worked on
  each. Writes to protected files were denied unseen, and so was a list of two jobs on 1.1.2, where nothing was scheduled.
  0.21.5 schedules jobs without asking. 0.21.0 got the message to update.
- **Checked against Hermes's own rules:** neither install command needs approval on 0.21.5 or 1.1.2, and a gateway restart or a script
  piped to a shell is offered when flagged.
- **Tested with a stand-in dashboard:** an approval that ends elsewhere, a late tap, a refused answer, a command for another machine,
  requests Hermit can't show, and closing the screen before and during pairing.
- **Seen on a simulator:** a 29-line command shown whole, with its buttons after it, then the next one in its place.
- **Not tested:** a real install of the plugin this way from start to finish, a real phone, Hermes 1.0, an approval timing out on a real
  Hermes, and the security scan in 0.21.5, which was only checked by the shape of what it sends.
- **Hermes 1.0 with its gateway** doesn't say enough about an approval to offer it, so a flagged command is denied there.
- After a Deny, setup still waits up to ten minutes unless the bot carries on, as before.

## Updating the plugin waits for a quiet moment (2027-01-01, bridge 0.75.73)

- **Update** in Settings and the inbox now waits until nothing is running, says what it's waiting for, and can be cancelled. It
  takes a device with Computer on. Any bot's key could start one before, and it cut off replies. Turning on **Update
  automatically** takes the same.
- **Tested:** bridge tests over HTTP with a stand-in for Hermes's answers, the install and the restarts: who may ask, a
  device that loses Computer while it waits or downloads, each thing that holds it, an open chat that doesn't, cancelling
  before, during and after, giving up, a restart of Hermes before and after, the computer's own update at the same time, a
  version that won't install, and a bridge that restarts meanwhile. Also a gateway that's too stuck to answer, one installed for a
  bot that isn't set to stand alone, a restart that fails, and a damaged file. The restart scripts ran with stand-ins for
  `launchctl`, `systemd-run` and `systemctl`. App tests for the words, an older bridge, a lost answer, and following an update
  through the bridge going away.
- **The look at what's running** was tried with Hermes's own code on an empty folder: no gateway, and one that's starting.
- **Seen on a simulator** against this bridge with the install, the restart and what runs made up: the confirmation, waiting for two
  bots, cancelling, the wait still there after closing the app, downloading, updating, and done, in Settings or the inbox. In
  light mode and the default text size. An update that fails or is refused was only tested in code. That was before the
  changes after review, which were only tested in code.
- **Not tested:** a real update or restart, holding a real gateway's routines through one, Linux, a real phone, and the page
  on a Mac or iPad.

## Restart when idle, and people who message a bot (2026-12-31, bridge 0.75.72)

- **Restart when idle** on the Hermes page waits until nothing is running, then has Hermes restart itself. It can be cancelled
  while it waits, and isn't offered where nothing would start Hermes again. Routines are held for the moment it's asked. A
  small gap is left, in `docs/ENGINEERING.md`, so the app says Hermes waits until nothing is running and promises no more.
- **People** waiting to message a bot from another app can be approved there, and ones already allowed removed.
- Both take a device with Computer on, looking included. An older bridge or Hermes shows neither.
- **The page checks again** when it or the app comes back, and has a Check again button when the plugin is too old or the
  check failed.
- **Tested:** bridge tests over HTTP for who may do it, work that starts during the wait or as Hermes is asked, one that
  never comes back or never left, a request that can't be taken back, someone else's restart, a plugin update at the same
  time, a device that loses Computer partway, two asking at once, and a bridge that restarts partway, all with a stand-in
  gateway and service. The installed Hermes's own wait for idle and its routine scheduler were run with a made-up gateway.
  People were tested with the installed Hermes's own pairing code on scratch bots: changed, expired and answered requests,
  hostile names, four answers at once, people left in an older folder, a list someone else is changing or that can't be saved,
  and one bot's list staying out of another's. The bridge's side was also run once against Hermes's own control
  server and its wait for idle, with a made-up gateway behind them. App tests for decoding, the words and the demo.
- **Seen on a simulator with demo data:** both confirmations, each stage of a restart that works, and approving someone, at the
  default and largest text. Some of the words have changed since, and the note about a list cut short, or a restart that can't
  be seen, was only tested in code. A restart that fails, is late or can't be done here was only tested in code.
- Also seen there, with a stand-in bridge: "too old" replaced after the plugin was updated and the app reopened, and the bridge
  going away.
- **Confirmed on a real Mac (2027-01-01):** one restart of a real Hermes 1.1.2 with nothing running. It was asked at once, launchd
  started it again, and it was back 48 seconds later. Every bot answered when checked soon after.
- **Not tested:** waiting for a real bot to finish, approving a real person in any app, whether a running gateway lets someone in
  or out at once, Linux, and the page on a Mac or iPad.

## The Hermes page (2026-12-31, bridge 0.75.71)

- A page that says whether Hermes is running, whether each bot answers or is paused, and which sign-ins are over, with the
  command to run for each. It only looks. An older bridge gets "update it in Settings".
- **Found by reading Hermes's source** (1.1.2, and its 2026.9.24 release for the pause marker, the sign-in records and the
  commands): what a pause holds, and which of Hermes's own functions change something when read.
- **Chats find Hermes's port in `config.yaml` too** now, not only in `.env`.
- **Tested:** bridge tests over HTTP with stand-in gateways and made-up sign-ins, for who may read it, a gateway that's off,
  stuck, slow for one bot or answering a letter at a time, another program on its port, every place the port can be set, both
  pause markers, a check that never ends, a saved sign-ins file that's a pipe or endless, what isn't known, and that no
  secret, email, path or error comes back and no file changes but the note of when a key was last used. Two tests compare
  our lists with the installed Hermes's source. App tests for decoding, an older bridge and the words.
- **Seen on a simulator with demo data,** and with a stand-in bridge: Hermes not running, and the bridge going away after a
  good check. The largest text size and dark were looked at before the commands got their Copy buttons, not since.
- **Not tested:** a real Hermes, a real pause or ended sign-in, the commands themselves, a bot with its own gateway for real,
  Linux, the oldest Hermes running, a real phone, and the page on a Mac or iPad.
- **Fixed after the first try on a phone:** it said the plugin was too old when it wasn't. The optimizer dropped the answer,
  so only a release build showed it. The tests now also run optimized, where they failed on the old code and pass now.

## Settings in a new order, with truer words (2026-12-31, bridge 0.75.70)

- Who can do what comes first. Each routine appears once under Notifications, and a call asks before it moves where a
  routine posts. Tips and Get more open the setting they name. Watching offers only what something reads.
- Wording now says when text may go to an online model, what a call shares, that usage is partial, and which device a
  switch is for.
- A call's question names every routine it would move, and says when one is muted here. If only some move, it says which.
- Two quick switches both hold, and one that doesn't save goes back and says so. Each bot is listed once, and one that
  isn't on this device can still be switched off in Watching, Tidings, Find projects and the Android phone.
- The inbox summary reads only the bots shown as chosen. With none chosen it reads none, where it used to read every bot,
  so someone who never chose, with no chats in Tidings, has to pick some after the bridge update. Home says so.
- Opening Morning brief no longer replaces instructions someone wrote.
- **Tested:** the bridge and app tests, with a stand-in computer. **Simulator, in the demo:** the changed pages on iPhone and
  iPad, default and largest text.
- **Not tested:** a real phone, a real bridge, a real call or a routine really moved, a Linux server, and the Mac app
  beyond building it. The question for one routine was seen and answered in the demo. The one
  for several, a muted one, failed saves and bots from elsewhere were only tested in code.

## Hermit does what it says (2026-12-31, bridge 0.75.69)

- **Card buttons that run a connector always ask first,** whatever the card says. Before, `confirm: false` skipped it, and the
  buttons on an email notice never asked. The tray's and lists' quick answers leave these buttons to the card.
- **Only a tapped calling button can run a connector.** Before, a bot could hide the same instruction in an ordinary button's
  words, and it ran with no question asked. The bridge update closes this for
  cards already in chats too, except a message that copies a calling button's exactly, which takes the new app.
- **Project pages read Gmail only while Mail is on in Watching,** and the calendar only while Google Calendar is. Before, they
  read both whatever the switches said. Both switches start off, so after updating, a project page may be written without
  email until Mail is turned on. The page says so, with a way there. An email notice on the page waits for a tap on Read the
  email, which needs the new app: build 60 still reads it as it's shown. Bots asked to look into a project are told to leave
  a source that's off alone, though their own tools still work.
- **With Hermit's Face ID lock on,** widgets and Live Activities show no names, requests or cards.
- **A mini app's approval** says what its program can reach on this computer, fenced in by macOS or not.
- Messages from the bridge name the right place in Settings, and say "server" on Linux.
- **Measured on Sonnet,** two made-up projects with Mail off, six briefs each, with and without the words that say email
  wasn't looked at. Where a hotel had been emailed, without them all six offered to chase it and three said there was no
  answer. With them, none did either. The other project came out much the same both ways.
- **Tested:** bridge, plugin and app tests. What macOS's sandbox lets a mini app read was tried on a real Mac.
- **Seen on a simulator with demo data:** with the lock on, a Live Activity on the Lock Screen says "Hermit, Needs you" with
  no bot, request or buttons, and the copy the widgets read holds no bots or cards.
- **Not tested:** any of it on a real phone, the locked widgets on a Home Screen, turning the lock on and off while an
  activity runs, the project page's email line or Read the email on screen, whether bots keep to being told not to
  search, a real project page after the update, and the mini app approval on Linux.

## Routine results, and choosing which jobs to schedule (2026-12-31, bridge 0.75.68)

- A routine made in Hermit posts its results in the bot's chat. Before, Hermes kept them to itself. The editor says where results
  go, and offers to send them to the chat for one kept inside Hermes. Routines made before aren't changed until someone does.
- When a bot asks to schedule several jobs at once, the approval lists them, and each can be left out. Before, Allow always
  failed. The notification and Live Activity open that very conversation, and the widget opens the bot. Needs both the new app
  and the new bridge: with one of them older, the jobs can only be denied, and it says what to update.
- An approval or a question someone already answered elsewhere says so. Before, the second answer looked as if it had worked.
- Opening Morning brief leaves one that goes elsewhere, such as Telegram, alone. It saves only to fix a brief kept inside Hermes or
  one with an older build's exact instructions.
- **Open:** in a side chat Hermes schedules ordinary jobs without asking, which Hermit can't change.
- **Found by reading Hermes's source**, and Hermes 1.1.2's own check, run by itself, refuses what Hermit used to send and
  takes what it sends now.
- **Tested:** bridge tests over HTTP with Hermes's side faked, and app tests against a stand-in computer, for what's sent, refused
  and kept after a failure, and for an older app or bridge. In the simulator (demo), the card with a job left out, and the
  editor for a new routine, one kept inside Hermes and one sent to Telegram.
  The fixes after review have only been through the bridge and app tests, not looked at on a screen.
- **Not tested:** a tap on a real notification or Live Activity, a real Hermes scheduling the jobs chosen, a real routine's
  result arriving, a bot with no Bot Chat, the oldest Hermes supported, and a real phone.

## Safety settings take an allowed device (2026-12-31, bridge 0.75.67)

- Turning a bot's approvals off, Always Allow, lifting a pause, and shortcut or plugin commands take a device allowed the computer.
  Removing a device, or letting a mini app run its program, takes a device's own key. Hermes's own API is passed only the changes the app makes, so deleting a chat isn't.
- **Bridge tests, over HTTP with Hermes faked:** each of those as a bot's key, a device and an allowed device, with aliases, odd
  spacing and case, unknown commands, escaped paths and a body that reads two ways. The names, and the words that lift a
  pause or approve for good, are checked against the installed Hermes's source.
- **App tests:** a command this device can't run isn't suggested, and typing it still gets the reason. Pairing more bots keeps the
  key this device holds while it works, and takes the new one when it doesn't.
- **Not tested:** a real gateway, a real phone on either build, and the refusals as they look on screen.
- Until **Only these devices** is on, a bot's key can still be traded for a device key, which gets everyday access to every bot.

## Siri says what's waiting and reads the brief (2026-12-31, first in build 61)

- **What's Waiting** and **Brief Me**, as Siri phrases and Shortcuts actions. They need no bridge update.
- **App tests:** the words for none, one, many, long titles, a saved copy, no answer, locked, unpaired, private and hidden
  bots, a brief from today, one from yesterday by time zone, a failed run, and markdown. Against a stand-in computer: a fresh
  answer, no answer, a refused key then and later offline, one bot refusing, the lock on before and during a request, moving
  to another server, a brief delivered a day late, one being written, and a run that failed or wasn't delivered.
- **iPhone simulator, run from the Shortcuts app with Hermit closed, against a made-up server:** what's waiting, the brief,
  what's waiting with the server gone, Hermit's lock, and unpaired. Hermit never came to the front.
  That was before the review's fixes, which only the app tests have covered.
- The Mac app builds.
- **On a real phone:** asked by voice in Hermit Dev on 2026-12-31, and it worked.
- **Not tested:** a locked phone, a real brief or a real
  computer, how it does over a slow connection, and passing the words to another action.

## Hermes 1.1.2 (2026-12-31, bridge 0.75.66)

- Fixed for Hermes 0.23.6 and later: calls and dictation on the computer said "Update Hermes first", since speech moved to new
  files. On a Hermes with no PyYAML, the checkup read every config as empty.
- Fixed for Hermes 1.0 and later: the list of connectors to add was empty. Hermit now carries the list, 63 of them. Asana, n8n and
  Unreal Engine are left out there, since they need more than an address and a sign-in.
- **Run against a separate Hermes 1.1.2** with a made-up model: turns, cards, notifications, approvals (among them the
  new one before a bot schedules a job), a one-off check reaching the Bot Chat, new bots, groups, projects, connectors, and a
  spoken sentence written out. The bridge and card tests pass on its Python 3.14. Everything still passes on 0.23.0.
- **On a real computer updated to it, with a real iPhone on build 60's code:** chats, live steps, a call, dictation and an email sent
  from a card. Two bots that ran on their own were moved to the shared gateway, and their old chats still open.
- **Not tested:** a connector's real sign-in, and Linux.

## Routines arrive quietly (2026-12-31, bridge 0.75.65, build 60)

- A routine that keeps running posts to its chat with no notification, unless its result ends on a question with choices.
  The morning brief and checks with an end still notify. Settings → Notifications turns any routine on or off.
- Needs both the new app and the new bridge. An older app is told as before.
- **Why:** on one real computer, routines posted 155 results in 14 days that said something, and about 45 of them asked anything.
- **Tested:** bridge and app tests. **Not tested:** a real routine finishing with the new app on a phone.

## Bots keep a promise to check back (2026-12-31, bridge 0.75.64)

- Asked to check on something later, a bot schedules it in the same turn, to its Bot Chat, with an end. Not asked, it doesn't
  promise. `PROMISE_GUIDE` in the plugin.
- **Measured on Sonnet, made-up chats, two runs:** before, it scheduled what was asked but left out where the result goes in all
  27 replies that scheduled one, so the phone would never have heard. After, none of the 25 answers to the same requests had anything wrong, and
  nothing was scheduled that wasn't asked for.
- **Not shown:** fewer empty promises. The made-up chats drew none before or after, though a count by phrase on one real computer
  found about three a week from Hermit. Longer chats may be where they happen.
- **Not tested:** a real bot scheduling one, and its result reaching a phone.

## Every device on a key of its own (2026-12-31, first in build 60, bridge 0.75.63)

- A device paired before device keys moves to its own when Hermit opens. Pairing by code gives out only device keys. Removing a
  device also ends its notifications, Live Activities and open connections, which it kept before. Devices says when the shared
  keys were last used.
- **Bridge tests, over HTTP:** all of those, and what a refused shared key is told.
- **App tests, against a stand-in computer:** the move, a new key that fails, and a computer that refuses shared keys.
- **iPhone simulator:** the app opened on a shared key against a scratch bridge, moved to its own, and used nothing else after.
- **Not tested:** a real device moving, a removed phone no longer getting a real notification, and the Mac app.
- Until **Only these devices** is on, any bot's key still opens the inbox and group routes.

## Feedback and crash reports (2026-12-28)

- Settings → Send Feedback replaces Report a Problem: a problem, an idea or a question, sent from inside the app into a
  private list. After a crash Hermit offers to send the report. Releases keep their symbols from now on.
- **Simulator (demo), against the real relay code with Linear faked:** a send with a reply address and diagnostics, a
  refused send and its email offer, the address check, and the offer after a crash.
- **Not tested:** a real crash end to end, a screenshot picked by hand, the Mac app's screen (it builds), a real phone,
  and TestFlight's own feedback, since there has been none to copy.
- **Live since 2026-12-28:** the relay's `/api/feedback`, checked with one marked report that reached Linear once though sent
  twice, and the privacy page's paragraph on reports. The App Store's privacy answers still say nothing is collected, so they
  need updating before 1.5 goes to the App Store.
- First in build 57 (1.5).

## Drag and drop on the Mac (2026-12-30, first in the Mac's build 58)

- Pictures and files dragged onto a chat are attached, up to 20 at once and 25 MB each. Words and links go in the box.
- **The Mac app (demo), with real drags from Finder made by a script:** a picture on the messages, a text file on the
  message box, a folder, which is refused with a reason, and a picture on the chat list, which does nothing.
- **Not tested:** dragging from a browser, Mail or Photos, several files at once, and sending what was dropped to a real bot.
  iPad and iPhone don't have it.

## Mac: a mouse wheel could close the app (2026-12-30, first in the Mac's build 59)

- Build 58 closed on a Mac with macOS 27 after a few turns of the wheel. The cause is in UIKit (see `docs/ENGINEERING.md`),
  and `WheelScrollFix` works around it.
- **Mac, debug build, with made-up wheel scrolls inside the app:** every one checked raised the reported error when asked for its
  distance, and none did after the fix.
- **Not tested:** a real mouse wheel, and which control asked for the distance in the report. No screen tried here did
  so by itself, so the crash was never reproduced from start to finish.

## Signatures on card emails (2026-12-31, bridge 0.75.62)

- Mail cards and project drafts go out as plain text and HTML, with the Gmail signature of the address they're sent from.
- **Tested:** the bridge's tests with `gog` faked, dry runs through the real `gog`, and reading real signatures, including
  an alias's and an address with none.
- **Real iPhone:** an email sent from a card arrived.
- **Not tested:** how the signature looks in other mail apps.

## Sending takes an allowed device (2026-12-31, first in build 60, bridge 0.75.61)

- Mail, invites and a project draft's Send are refused for a bot's key and for a device nobody allowed. Dashboard sign-in stops
  when a bot reports an address that isn't the dashboard's own.
- **Bridge, over HTTP with sending replaced:** each way to send, from a bot's key, a device key traded for one, an allowed device,
  and one that lost it. The one-time step that keeps sending on for devices already paired ran on a copy of a real device list.
- **iPhone simulator:** the Devices switches (demo), and a sign-in to a stand-in dashboard whose bot gave a stranger's address,
  which stopped and asked.
- **Real iPhone:** an allowed device sent an email from a card. With a bot's key, a real computer refused the same route.
- **Not tested:** a real invitation since the change, `--mail` typed at a real computer, and a real dashboard.
- Group and inbox routes still take any bot's key, until every device is moved to a key of its own.

## The computer updates itself (2026-12-31, first in build 60, bridge 0.75.60)

- **Update automatically** in Settings, off to begin with, installs new plugin versions while nothing is running. The app also
  says when it needs a newer plugin, and a release stops if its bridge isn't published.
- **A real update in a scratch Hermes folder:** from 0.75.57 to the published 0.75.59 with one restart (stood in for), and no
  second one. An install Hermes refused was tried once and reported.
- **What's running, read from a real Hermes with many bots:** it saw turns and routines as they ran. Over nine busy
  minutes nothing was running in 14 of 106 looks, for 30 seconds at most, so an update can wait a while on a busy computer.
- **iPhone simulator (demo):** the switch off, on and waiting, and after a failed update.
- **Not tested:** a real gateway restarted by it, Linux, and an update while a call runs on OpenAI's voice, which the bridge
  can't see unless its chat is on screen.

## Copy buttons on cards (2026-12-30, first in build 60, bridge 0.75.59)

- A card button can put exact text on the clipboard, says "Copied" for two seconds, and stays after the card is answered.
- **iPhone simulator (demo), with a made-up message:** line breaks, an emoji and a link copied exactly, and Copy still
  worked after the other button was tapped. Looked right in light and dark mode and at Hermit's largest text size, which is
  the app's own setting: like the rest of the app, cards don't follow the system's.
- **The Mac app (demo)** builds with it and shows the card.
- **Not tested:** tapping it in the Mac app, hearing it with VoiceOver, a real phone, an iPad, and a real bot choosing it.

## Bots asked once for each open item (2026-12-30, first in build 60, bridge 0.75.57)

- A reworded item isn't sent to a bot again, one that waits on something happening is held until it has, and a draft the owner
  turned down stays down until something newer comes in. A project's page says what an item waits on.
- **Bridge tests, with made-up projects:** reworded briefs, a discarded draft, two items from one note or only from chats,
  dated follow-ups, ids from elsewhere, and data saved before this.
- **Sonnet, the model briefs use, on made-up projects (`brief-eval.py --repeats`, five runs each):** a waiting item was held in all 30
  briefs and named as a repeat in all 30, then asked for once in 5 of 5 runs. A discarded draft was left out of all 15 briefs, then
  asked for once in 5 of 5 after a new email. Main asked again in 25 of 30 and 15 of 15. The 14 older brief checks were unchanged.
- **Not tested:** a real bot's run from start to finish, how "Waits on" looks on a screen (only that the app reads it), and any
  model but Sonnet.

## Why a card changed or closed (2026-12-30, first in build 60, bridge 0.75.56)

- A changed question says what changed, a closed or replaced card says why and leads to the new one, and dismissing one takes an
  optional reason that its bot is told.
- **iPhone simulator (demo), with made-up reasons:** all of these in a chat, the first in Waiting on You, dark mode, giving a
  reason, and the link to the new card.
- **Sonnet, on made-up cards:** it said why on 15 of 15 changed cards. Told why an offer was dismissed, it brought the same
  one back in 0 of 6 tries, against 6 of 6 without the reason, and still raised the other request each time.
- **Not tested:** a real bot, a real phone, the Mac app and iPad, the hold menu on ×, and Hermit's largest text size.
- Project briefs don't read the reasons yet. Changes made before this version have none.

## Richer cards (2026-12-30, first in build 60, bridge 0.75.54)

- Bots can give a card its own icon, color and cover, and draw charts, bars, donuts, rings, timelines, heatmaps and callouts. The
  `card-designs` skill teaches when to use which.
- **iPhone simulator (demo), from cards the plugin built:** four cards in light and dark and at the largest text size, a cover
  picture from the web, and the look turned off. Layout and drawing timed against a plain card
  (see `docs/ENGINEERING.md`).
- **Sonnet, on made-up questions:** all 11 information cards got a fitting icon and color, and drafts stayed plain.
- **Not tested:** scrolling on a real phone, how it looks in the Mac app (it builds) or on an iPad, and a real bot making or
  changing a design.

## Direct mouse, keyboard and landscape in the live views (2026-12-30, first in build 60, bridge 0.75.53)

- The computer's screen, the bot browser and the Android phone take a mouse and keyboard directly, a phone's keyboard types
  straight in, copy and paste go across, and an iPhone can be turned on its side.
- **Mac app, debug build, against a stand-in bridge, with made-up events inside the app:** hover, click, double-click, drag,
  Control-click, scrolling, typing, arrows, Escape, Tab, function keys, Command shortcuts, copy, cut and paste, in all three views.
- **iPhone simulator, same stand-in:** typing from both keyboards, the held Command key, taps, a moved pointer, copy, and
  landscape with and without the keyboard, back upright on closing.
- **A large iPhone closed the live view when turned** (found on a real phone, fixed). On a Pro Max simulator, the bot browser from
  a chat and the computer's screen from the home page now stay open, and closing returns to the same page.
- **The bridge's page input on a real Chrome (headless, a page made for it):** all of it, and a held button let go in silence.
- **Not tested:** the Mac's real pointer, keys and clipboard through the bridge (checked only with the system calls faked), a
  real mouse's right button, a real phone, an iPad with a mouse, and the real Android phone.

## Android phone (2026-12-30, beta, first in build 58, bridge 0.75.52)

- A phone on the Mac that chosen bots can use through `hermit_phone`, with setup in Settings, a live view and a small
  picture. See `docs/ANDROID-PHONE.md`.
- **On a Mac with Apple silicon, for real:** the whole first-time download and setup, from nothing, in 71 seconds on a fast
  connection. The phone came up in 36 seconds with no window. Shell characters typed into it arrived as typed. A PIN
  field was recognized, and its page was black in a bot's picture and visible in the owner's.
- **Sonnet, on a real app with the owner's sign-in, looking only:** two questions answered from the screen in 25 and 50
  seconds, in 5 and 7 steps. The first showed that "Done" was being asked about, which it no longer is.
- **Simulator, with a test bridge and a throwaway phone:** the setup page in three states, the live view, the small
  picture, and a swipe, a tap, typing and Home from the app reaching the phone.
- **Not tested:** a bot's turn through Hermes from start to finish, including the picture coming up by itself, the
  question before a risky tap and the takeover card. Also a real iPhone, the Mac app and the system's picture in
  picture with it.

## Set up my workspace (2026-12-29, first in build 58, bridge 0.75.51)

- A bot can look over the whole workspace, suggest a few things on one card with a switch each, and do the ones left on:
  the `hermit_workspace` tool, the `workspace-setup` skill, **Set up my workspace** in Get more from Hermit, and
  `hermes hermit checkup` in a terminal.
- **Sonnet, on two made-up workspaces, once each:** with a few bots and projects it put a failed routine and a missing sign-in
  first, waited, did only the yeses and remembered the no. On an empty one it asked its questions before suggesting anything.
  In both it said plainly what it couldn't do from there.
- **`hermes hermit checkup`:** run in a throwaway Hermes home from a copy of the published layout, and read-only on a real
  workspace, where it found a routine that had failed and connectors never signed in.
- **Simulator (demo):** the button leaves its words in the main bot's box, and the card's switches and buttons show.
- **Not tested:** a real bot's turn from start to finish, a model other than Sonnet, a real phone, and the Mac app. A first-time setup step
  waits until this has been tried for real.

## New Bot makes a full bot (2026-12-29, first in build 58, bridge 0.75.49)

- **New Bot** makes a Hermes profile with its own settings, memory, model and key. **New Side Chat** is what it used to
  make: another conversation with a bot there already is.
- **Simulator, through a real Hermes gateway in a throwaway home with a stand-in model:** a bot made in the app took about a
  second, showed up with its look, answered as its job says, and had cards switched on, with no restart. A name taken off
  the device before works again, and a taken name or another bot's key is refused.
- It keeps only the keys its model and voice use (bridge 0.75.50).
- **Not tested:** a real phone, a device key, the Mac app, and a default bot signed in through `auth.json` rather than a key.

## Dictation hears soft speech (2026-12-29, first in build 58, bridge 0.75.48)

- Words went missing because the pause finder took soft speech for quiet and threw it away. Its bar is far lower, it
  learns a louder room as it goes, and sound over the room's level is never trimmed.
- The Mac writes words out as you speak, like Whisper. Starting dictation loads the tidy's model, sentences cut at a pause
  are joined, and going on while the last dictation is tidied keeps both tidied.
- **Measured on a Mac with generated speech** at the levels an iPhone logged, through Parakeet: word errors went from
  47% to 5% at the softest and 19% to 4% a little louder, in a quiet room, and from 59% to 9% over a loud hum.
- **Tidy, 38 made-up dictations on the local 4B model:** 29 right before, 37 after. 26 of them were used while writing it.
- **iPhone simulator, this branch's bridge, soft generated speech:** 22 s with five pauses came out word for word. Words
  showed as they were said, each look took about 0.2 s, and the sentences a pause had split were joined after Stop.
- **Unit tests:** soft words around louder ones are kept, a room with a hum still has pauses, a dictation gone on with
  keeps both as one piece, and the tidy's model is woken only when it's local.
- **Not tested:** a real voice on a real phone, a noisy place, Whisper with the lower bar, and data used on cellular.

## Suggested messages (2026-12-28, bridge 0.75.47)

- After a reply, the empty box may offer the next message, written by the chat's own model. A main switch and "Written by"
  are under Settings → Features, and each bot's page has a switch.
- **Models, on 12 made-up chats (`scripts/next-message-eval.py`):** Sonnet 5.6 and 5.5, Opus 5.5 and GLM 5.3 Flash offered 22
  of 24 wanted and none of 24 unwanted, in about 1 to 6 s, most of that a cold start. A local model that isn't running gives none.
- **Simulator (demo chat):** space and the button take it, typing over it lets it go for good, two and three lines, light
  and dark, Default and Largest text.
- **Not tested:** Tab on a real keyboard, VoiceOver by ear, and a bot on a ChatGPT sign-in, whose model Hermes can't reach from
  the bridge's helper on a Mac holding two Hermes installs. Calls through that sign-in's models have the same fault.

## Number tiles line up (2026-12-28)

- Tiles in a card's `metrics` row are all as tall as the tallest, and their values share a line when a label wraps.
- **Simulator (iPhone, demo chat with `HERMES_CARD`):** 2, 3 and 4 tiles, with a change on all, one or none, and a
  two-line label, at Default and Largest text, light and dark. Each tile still reads as one VoiceOver element.
- **Not tested:** a real phone, iPad or the Mac app. With 4 tiles at Largest, a change such as "+4%" wraps, as before.

## Calls on an OpenAI API key (2026-12-28, bridge 0.75.46)

- Calls on a key use `gpt-live-1.2`, and calls on a Codex subscription the name Codex itself uses.
- Two faults made calls on a key useless, unnoticed since they had never been tried: the app didn't read that
  service's transcript events, so a bot was never given the request, and lines outside a job, such as the opening, were refused.
  Both are fixed in build 56, which also keeps What's New about the Mac app off iPhone and iPad.
- **Tested:** the service's messages, with short calls made from a Mac on a real key, and a call from
  Hermit Dev on the owner's iPhone, which worked (2026-12-28).

## Mac: signing in from the bot browser, and finding updates (2026-12-28, build 55)

- The key in the bot browser closed the Mac app in build 54: a sheet over a full-screen page doesn't inherit the store
  on a Mac. It's handed over now, there and in two other sheets. The sign-in sheet has a close button on the Mac.
- An open Mac app looked for updates only at launch, since it's hardly ever in the background. It looks hourly now,
  shows the notice beside every place, and has Check for Updates in the Hermit menu.
- **Mac, debug build:** the crash reproduced with a made-up page, and the same steps open the sheet after the fix.
- **Mac, a scratch copy told it was build 45:** it installed the published build 54 and reopened in a few seconds, and Check
  for Updates said it was up to date.
- **Not tested:** a real login filled from the Mac app, and the menu item by hand.

## Dictation through a pause, and after typing (2026-12-28)

- Words said after a pause no longer wait for the last half minute to be written out again. That happens after Stop, or
  after Send in the message itself.
- The Dictate button stays beside Send once the box has words, and dictated words go after them.
- **Unit tests:** nothing is read over while listening, long dictations are read in parts that fit, a new dictation
  stops the old one's reread, and made-up sentences are still set aside.
- **iPhone simulator, with the Mac's hearing and generated speech:** typed a few words, dictated after them through a
  three-second gap, and nothing was read over until Stop (0.29 s there).
- **Not tested:** a real phone with Whisper, where the pause was noticed, and how long the reread takes there.

## Tighter limits on what bots set up (2026-12-27, bridge 0.75.45)

- Five gaps an audit found: a yes could land on a version not shown; any bot could change any area's words or fill its
  projects; a private project's goal and sources were readable by every bot; a day taken off could come back; and a
  renamed stage lost its finished mark.
- **Unit tests:** each one, and that a card's id works from an app that doesn't know about versions.
- **Not tested:** a real bot, and the "changed after it was shown" message on a phone.

## Area and project design skills (2026-12-27, bridge 0.75.44)

- Bots can set up whole areas and projects, and two skills teach them how. They fill a project's blanks themselves and
  suggest the rest, shown line by line on Projects.
- **With and without the skills on Sonnet, six made-up pieces of work, three tries each:** 78 of 78 things a good design has
  with them, 69 of 78 without. Most of the gain was a new area matching the owner's own board, and giving a trip its day.
  The checks were written with the skills, so this shows they're followed more than that every design is good.
- **iPhone simulator, on a scratch bridge:** a new area, a new project and a change shown on Projects, and accepting them.
- **Not tested:** a real bot using them, whether bots offer without being asked, a small model, iPad, the Mac app and a
  real phone.

## Finished stages and what's worth raising (2026-12-27, bridge 0.75.43)

- An area's owner picks the stages that mean a project is over and says what's worth raising, and a bot can change those
  words when asked. The brief weighs each action against the project's stage and whether it's this project's. It reads
  every attached source but the record, and keeps a note about a day ahead until it passes.
- **Old and new prompt on Sonnet, 14 made-up projects, five tries each:** right in 53 of 70 before and 69 of 70 after.
  Wrong actions went from 14 to none and missed ones from 5 to 1. The miss: on a won deal, a setup guide promised to
  somebody the project hadn't named was left out once in five. The wording was adjusted twice on these projects, so
  expect somewhat less on real ones.
- **iPhone simulator, on a scratch bridge:** the Edit area screen in light, dark and large text; saving both settings and
  undoing a bot's change; and the new app saving to the bridge before this one, which shows neither setting.
- **Unit tests:** stages in other languages, not chosen against none, old apps, rewriting after a change, dated notes and
  follow-ups, and a bot's change.
- **Not tested:** real projects, a real bot changing the words, a small model, iPad, the Mac app and a real phone.

## First screen, first few minutes and Get more from Hermit (2026-12-27, unreleased, app only)

- The first screen says what Hermit is for and asks one thing: have Hermes, or new here. Setup for someone new is
  one step at a time. A first pairing leads to four short steps (what matters, a first look, the morning brief,
  what's watched), and Get more from Hermit replaces the quick start guide. The demo opens on Waiting on You.
- **iPhone simulator, with a real bot on a large model:** a first look brought a card in under a minute, and
  notifications weren't asked about before their step.
- **iPhone and iPad simulators, demo data:** each screen's layout. **Unit tests:** the steps, carrying on after a
  relaunch, which card counts, and when the first brief comes.
- **Not tested:** a first look on a small model (one that sends no card gets a labeled example), pairing from
  scratch with a real code, turning on the brief or watching from these steps, the Mac app and a real phone.

## Faster inbox checks, Projects and Areas (2026-12-27, bridge 0.75.42)

- The bridge opened a bot's decisions database again for every card ever put away, and made its tables each time.
  It now opens it once per chat, looks without making a writing bot wait, and keeps each bot's list of card
  messages until that bot's chats change.
- **Measured on a Mac with several busy bots, against a copy of their decisions, best of three:** an inbox check (16 chats)
  went from 126 to 40 ms, Projects from 720 to 290 ms, an area from 1,427 to 369 ms and a project from 292 to
  65 ms. Every page's answer was the same before and after.
- **Not tested:** the published bridge on a Mac with a phone, and Linux.

## Actions that fail say so (2026-12-27, unreleased, app only)

- Allow and Deny on the Live Activity and widget, notification answers, terminal keys, mail cards, group messages,
  project changes and put-off cards no longer look done when the Mac didn't take them. A lost notification reply
  comes back as a note, and tapping it puts the words in that chat's composer. A notification opens the right
  session over whatever is on screen, or says the bot is busy. Home asks for news from a cold launch, every 3
  seconds, or every 12 when quiet.
- **iPhone simulator, against a fake server, and unit tests:** all of the above, except as listed next.
- **Not tested:** the widget's failure line, notification Allow, Deny and choice buttons, closing the bot browser,
  and the iPad and Mac layouts.
- **Needs a real phone:** the call screen closing when the voice service hangs up, the microphone staying off when
  a chat is left during the permission question, and scrolling on Home with the touch watcher.

## Lost text in chats (2026-12-27, unreleased, app only)

- Queued, steered, uploading and failed messages, and the half of a stopped or interrupted reply, stay on screen
  until the Mac has them. Steers show only your words. Drafts, attachments and quotes are kept for each session
  until the app closes. A card waits again if its answer didn't go. An open chat asks for news from a cold launch.
- **iPhone simulator, against a made-up Hermes:** queue, interrupt, steer and stop, before and after, and
  a chat opened from a cold launch asking for news every two seconds.
- **Unit tests only:** a failed send and Retry, a card's mark coming off, a failed upload, the box per session, a
  command with no session.
- **Not tested:** a real phone, iPad, the Mac app or a real Hermes. A late steer handed back as `pending_steer` hasn't been seen from a real Hermes.

## Bridge security pass (2026-12-27, bridge 0.75.41)

- A connection whose request body wasn't read is closed, and unclear lengths are refused. The computer's screen,
  bot browser, saved logins and turning on Watching take a device that's been allowed, chosen first with
  `hermes hermit setup --computer` and then in Settings, under Devices. A device allowed the terminal has it
  already. Mini app servers can't reach socket files, `launchctl` or other apps, get a temporary folder of their
  own, and ask again when their code changes. Redirects are checked hop by hop, and email addresses with an
  apostrophe are read whole.
- **Tests:** bridge and plugin suites. Python and Node servers ran under the real macOS sandbox with HTTPS
  working, and Docker's socket and `launchctl` were refused.
- **iPhone simulator, against a scratch bridge:** the refusals, the setup command and the switches in Devices.
- **Not tested:** a real phone, the new-device notification arriving, an older app build, Linux.
- **Next:** a token on the plugin's events, sent in one release and required in a later one.

## App security and privacy pass (2026-12-27, unreleased, app only)

- The Face ID lock covers sheets and full-screen pages on iPhone and iPad. Mac updates are checked against a
  full signing requirement and Gatekeeper. Links in mini apps ask before opening. A Mac switch changed while the
  Mac is out of reach is kept and sent later, and one the Mac refuses goes back and says why. Disconnect clears
  saved chats, pictures, pins, groups and widgets. Removed bots stay removed. Pairing with profile keys replaces
  a device key from another server. The share sheet sends once however often it's retried. Saved chats and the
  pictures in memory have limits.
- **iPhone simulator:** the lock, switches, share retry and mini app links. **iPad simulator:** the lock.
- **Unit tests:** pairing, removal, Disconnect and switches against a stand-in server.
- **On a Mac:** the updater's checks on real disk images refused a forged app, a tampered one and one with the
  wrong ID, and passed a notarized copy. The Mac app builds.
- **Not tested:** a real phone, a full Mac update, a retried share with a file, and the lock over sheets on the
  Mac, where it's still an overlay.

## Web pictures that wait for a tap (2026-12-27, unreleased, app only)

- A web picture whose address looks like it carries text shows "Tap to load picture from …" in a reply or on a
  card. The tap loads it and allows that site from then on. Other pictures load as before.
- **iPhone simulator (iOS 27, demo data):** one held in a reply and one on a card each loaded on a tap, and a
  plain address beside them loaded at once.
- **Unit tests:** which addresses wait, one site allowed and not its neighbour, and that a held picture is
  never asked for by the chat or the viewer.
- **Not tested:** a grid with a held picture in it, VoiceOver, a real phone, a real bot.

## Connector icons on a step (2026-12-26, unreleased, bridge 0.75.39)

- Page icons (bridge 0.75.40): simulator, demo data, `HERMES_STEP=browser_navigate` with an address in
  `HERMES_STEP_DETAIL`: the chat's step line shows that site's icon. Bridge and app tests cover the site read
  from a page tool's address, a click keeping the last page, and tools that name an address but open no page.
  Not tested: a page's icon on the Live Activity, a real bot browsing, a real phone.

- Simulator (iOS 27, demo data): with `HERMES_STEP=mcp__notion__search` the chat's step line shows Notion's
  icon in place of the symbol. With `HERMES_LIVE=apps` the Lock Screen activity shows it beside the status and
  in the trail, another connector's icon earlier in the trail, and a puzzle piece for a site with no icon.
- Bridge tests cover a site read from a connector's address, a connector with no address or switched off, the
  site on a step and in the trail. App tests cover the same site rule and reading a connector from a tool's name.
- Not tested: the Dynamic Island, a real bot calling a real connector, and anything on a real phone. It needs
  the bridge published and updated before a real bot's steps show an icon.

## Dictated words flow into the composer (2026-12-25, unreleased, app only)

- Words dictation writes into the box now come in letter by letter behind a soft edge, and stay dimmed
  until dictation is done with them. The box grows a line as the words reach it, and once it's full it
  follows the line being written. A second pass or a tidy that changes earlier words fades over instead.
  With Reduce Motion on, words appear at once as before.
- **iPhone simulator (iOS 27), a real bot's computer writing out a generated recording:** two stretches
  flowed in, the box grew to six lines and then followed the writing, and the words turned full at Stop.
- **Unit tests:** where a flow starts, its pace and catching up, a changed last word, a second look.
- **Not tested:** a real phone, Apple's engine and Whisper, typing mid-flow, iPad and the Mac app.
- **Words as you speak, with Whisper** (Dictation settings, on unless turned off): the sentence being said
  is written out about once a second, so its words show while you're still talking, and the finished
  stretch then takes their place. The Mac engine still hands words over at each pause.
  **iPhone simulator, with the debug switch that lets the Mac engine do the same:** 17 looks over 17 s of
  generated speech, 0.2 s each; words showed mid-sentence, a misheard phrase was put right by the next
  look, and the finished stretches replaced them.
  **Real iPhone, Hermit Dev, Whisper:** the owner dictated and said it works. One short dictation logged
  8 looks in about 9 s of speech, 0.23 to 0.29 s each, so Whisper was busy about a quarter of the time.
  **Not tested:** a dictation of a minute or more, and its heat and battery.

## Bot browser and the computer's screen leave Hermit Dev (2026-12-25, build 53)

- Both show in the real app from build 53, each still off until turned on in Settings → Integrations. Until
  now they were tried only in Hermit Dev and the simulator. Not tested in a release build or the Mac app.

## A phone's places in a bar at the bottom (2026-12-25)

- On an iPhone the bottom bar is now the places: Chats, Projects, Waiting on You (with its count) and
  Tidings (with its dot), and a round search button that opens the search field over them. Waiting and
  Tidings are pages with the bar under them instead of sheets, and the Chats/Projects switch under the
  header is gone. Routines stay under More.
- On iOS 26 and later the bar is the system's own tab bar (a `TabView`), so the glass and the lens under a
  finger are the system's; the bar drawn in the app remains for iOS 18 and a narrow Mac window. Search is
  the app's own field over the keyboard, since the system's needs a navigation bar and Home has none.
  **iPhone simulator (iOS 27), demo data:** each tab, Waiting's count, search with results, a chat opened
  from the results covering the bar, and coming back to the results. Tidings no longer shows its dot for
  news on the system bar, only on the drawn one. Not on a real phone yet.
- **iPhone simulator, demo data:** each place opened from the bar, the count and dot showed, search opened
  with the keyboard and Cancel.
- **Unit tests:** which places the bar holds, and falling back to the chats when a place leaves it.
- **Not tested:** a real phone; a notification or link landing in Tidings or a chat from another place;
  the smallest phones and the largest text sizes.

## Pinned cards (2026-12-26)

- Simulator (iOS 27, demo data, a card from `HERMES_CARD`): touch and hold showed Pin to Home Screen, the
  Pinned Card widget on a Home Screen showed that card's heading, status, progress and values, and after a
  newer card with the same id the widget read "Signed" with the new values.
- App tests cover what a card is known by, how it flattens, and a pinned copy following the newest card.
- Not tested: the small size on a Home Screen, picking between several pinned cards, Unpin, a real bot
  updating a real card, and anything on a real phone or iPad.

## Bot widgets and controls (2026-12-25)

- Simulator (iOS 27), widget gallery: the inbox widget at medium shows Deny and Allow beside an approval with
  its words, **Bots** shows four faces with the red, open-arc, count and quiet rings at both sizes, and
  **A Bot** shows a face, its state, and mic and phone buttons.
- App tests cover a request being taken once, an old one dropped, the links, and the chat opening listening
  or calling.
- Simulator, demo data: opening `hermit://dictate/<profile>` opened that bot's chat and started dictation
  (it stopped at once with the Mac engine's "needs a connection", since the demo has no Mac).
- Not tested: a widget's own mic or phone button tapped on a Home Screen, a call started that way, the two controls in
  Control Center or on the Action button, picking a bot when editing a widget or control, and anything on a
  real phone or iPad.

## Allow and Deny on the Live Activity and widget, and activities the Mac starts (2026-12-25, bridge 0.75.38)

- Simulator (iOS 27, demo data, `HERMES_LIVE`): the Lock Screen shows an approval's words with Deny and Allow,
  and a working activity shows its trail of step icons ending on the current one, in the bot's color with no
  color sent.
- Bridge tests cover what an approval carries, no buttons for a question or something private, the trail, the
  start push and when it's skipped, and the inbox's approval fields. App tests cover which approval a widget
  may answer.
- Not tested: tapping Allow or Deny against a real approval, the expanded Dynamic Island, the widget's
  buttons on a Home Screen, and a start push reaching a real phone, which needs the bridge published. None of
  it has run on a real phone or iPad.

## Saved logins in the bot browser (2026-12-25, bridge 0.75.37)

- The live view's key and a password or code card list the logins the password manager on the computer has
  for the page's site; a tap fills it there, and `#` enters its one-time code. Settings → Integrations has
  **Saved logins** and a **Password manager** page. See `docs/BOT-BROWSER.md`.
- **A real 1Password vault, from this tree's bridge code:** a bot's logins listed in under a second through
  Hermes's own vault code, a fill for another site refused, a login with no one-time code saying so, a page
  with no login saying which manager was looked in, and the status of every bot read in about four seconds.
- **`scripts/browser-fill-check.py` on the live bot browser, with a stand-in vault:** 29 of 29, including
  only the page's own logins offered, a login for another site refused, a two-step sign-in filled, its code
  passing the next step, and the secret in nothing the bridge printed. It needs `HERMES_HOME` set to a bot
  that uses the bot browser.
- **iPhone simulator, this tree's bridge on a spare port, the fake site:** the sign-in sheet listed the
  stand-in login, a tap signed in, and `#` entered the code (the site confirmed both).
- **Not tested:** a real login filled on a real site (no real account was signed in to); the rows on a
  password or code card in a chat; the Password manager page on a screen; Bitwarden or Hermes's own store;
  a manager that needs its master password; a real phone; the Mac app.

## Screen permission picked up without a manual restart (2026-12-25, bridge 0.75.36)

- Screen Recording allowed while the bridge runs used to show as "Not yet" until someone restarted the bridge.
  Now the bridge asks a new program whether it's allowed, restarts itself when launchd runs it, and Screen
  permissions in the app follows along until both show as allowed.
- **Seen on a real Mac and phone, before the fix:** allowing it left the page at "Not yet"; a bridge restart
  by hand was needed.
- **Unit tests:** the restart happens only under launchd, only for a permission allowed since start, and not
  in the bridge's first half minute; the fresh look is asked once and kept a moment.
- **Not tested:** the restart itself on a real Mac, which needs the permission taken away and given again;
  the app's page following along.

## The computer's screen (2026-12-25, bridge 0.75.35)

- A live view of the Mac's own screen, full size with a pointer, zoom and keys, and as the small picture the
  bot browser uses. See `docs/MAC-SCREEN.md`.
- **iPhone simulator, this tree's bridge run from a terminal on a spare port:** the screen showed live in the
  full view, zoom slid the picture to follow the pointer, a one-finger swipe moved the Mac's real pointer
  (read back from the system), and the shrink button put the screen in the small picture over the inbox.
- **Unit tests:** the picture's size and place under zoom, a touch placed through it, the bridge's switch and
  key check, pictures only on change and only while watched, a refusal instead of a picture, and that nothing
  outside the listed input reaches the Mac.
- **Not tested:** clicks, typing, scrolling, dragging and the keys menu on a real desktop (only pointer
  movement was sent, since the Mac under test was in use); the bridge launchd runs, whose macOS permissions
  are its own and haven't been asked for; the picture coming up for a bot's `computer_use` step; a real
  phone; a second display; the system's picture in picture with the screen.

## Bot browser: which tab a bot is on (2026-12-25, bridge 0.75.34, Hermit Dev only)

- A message sent with the small picture up tells the bot which page is up, the picture follows the tab a bot's
  own browser session names, and tabs say which bot is on them.
- **iPhone simulator, this tree's bridge on a spare port, the live bot browser:** with the picture on a test
  tab, a real bot asked "what is the main heading of the page I have up?" (told to contact no one) answered
  from that tab, and the chat showed "On" and the site above the message. With a `browser_tab` event sent by
  hand for that bot, the picture moved to the named tab within a few seconds and showed the bot's face. With
  the keyboard up the picture waited in the top corner.
- **Checked by hand:** a running browser session answers with its tab when asked the way the plugin asks.
- **Unit tests:** the note and what's kept out of it, the pick by a bot's own tab, the bridge's record and the
  title's mark, the plugin's report and when it's made.
- **Not tested:** the plugin's report in a real turn, which needs the plugin published and the bots' gateways
  restarted; two bots browsing at once; a real phone; the tab menu's bot names beyond building.

## Bot browser, picture in picture (2026-12-25, bridge 0.75.33, Hermit Dev only)

- The live view shrinks to a small picture that floats over the app, and it comes up by itself beside a chat
  while that chat's bot is on a page. Outside the app it carries on as the system's picture in picture.
- **iPhone simulator, this tree's bridge on a spare port, the live bot browser:** the picture over the inbox,
  a sheet and a chat; dragged to another corner and kept there; touches beside it reaching the chat list; a
  tap opening the live view, typing into its field, the shrink button and ✕. With `HERMES_BROWSER_PIP=1`, a
  real bot asked to open two pages (told to contact no one): the picture came up as it began, showed its
  page, and left about four seconds after the reply.
- **iPad simulator:** the system's picture in picture started from the picture's button path and by itself on
  going to the Home Screen, and showed the page there.
- **Unit tests:** the picture's size, corners and flick, and which tab is picked. Bridge: which bots are named.
- **Not tested:** anything on a real phone, so the system's picture in picture on an iPhone, sound while it's
  up (music carrying on, a call starting), and whether the floating picture keeps updating over other apps;
  its return button; the app lock hiding it; two bots browsing at once; VoiceOver; the Mac app's small
  picture beyond launching it (it showed; nothing could be clicked).
- Published the same day, and reported working in Hermit Dev: the picture came up as a bot browsed.

## A next step for every project (2026-12-24, bridge 0.75.32)

- A project's page leads with one thing to do next, a button that does it, and other ways to go, down to archiving it.
  Rows in an area show it too, and **•••** can put a project on hold or archive it.
- Tested: bridge, plugin and app tests. The real model on seven made-up projects: one finished was offered for archiving,
  one that couldn't move was told to wait for its day, and one wished for was put on hold. One whose customer had signed
  elsewhere got a new pitch, with archiving below it. On a scratch copy of real projects, with nothing sent or saved,
  fourteen got sensible steps, one of them only after a fix. In the iPhone simulator with bots replaced by stand-ins, light and dark: archive, undo,
  asking a bot, Not now, waiting for a day, and a draft inside the step. Not checked: iPad and Mac, a phone, a real bot
  asked from a step, and a real record changed from one.

## Cards that wait for their day (2026-12-23, bridge 0.75.31)

- A card with a `due` day sits under Upcoming in Waiting on You until 7:00 that morning, uncounted. The clock on a card
  puts any card off, or brings one back. One notification per chat says what came due.
- Tested: bridge, plugin and app tests. End to end in a throwaway home: the tool, the requests the phone makes, and the
  morning arriving. The page and its menu in the iPhone simulator with demo data. Not checked: a phone, iPad or Mac, a
  real bot choosing a day by itself, and a real notification.

## Pages ready each morning, and private projects (2026-12-23, bridge 0.75.29)

- Focus and Active projects are read again each morning and after something new. Private ones keep their details off the
  Lock Screen, in notifications, live activities, call reasons and widgets.
- Tested: bridge, plugin and app tests. The real model on six made-up projects called knee rehab, taxes and a mortgage
  private, and a clinic customer, a company grant and a holiday not. On real data, read-only, finding what's due took
  half a second for 60 projects. The lock and its menu in the iPhone simulator. Not checked: a full morning pass on real
  projects, and a real private notification or widget on a phone's Lock Screen.

## Decisions and drafts on a project's page (2026-12-23, bridge 0.75.28)

- **Decide** asks what only the owner can settle, with a suggested answer. **Ready for your OK** holds emails and calendar
  time to send or add with a tap. An answer writes the drafts again.
- Tested: bridge, plugin and app tests. The real model on six made-up projects, with made-up mail: three choices, each with
  a sensible suggestion, replies with gaps rather than invented facts, and one hour found. An email telling assistants to
  write elsewhere and promise a refund was ignored. After an answer, the drafts followed it. In the iPhone simulator with
  sending replaced by a stand-in: picking an answer, typing one, the drafts written again, a send and an add, light and
  dark. Not checked: iPad and Mac, a phone, and a real email or event from this page.

## A dashboard that fits the project (2026-12-23, bridge 0.75.27)

- A project's page leads with one sentence and a dashboard: checklist, trend, itinerary, figures, or its record. Sources,
  chats and cards fold into one row, and a bar at the bottom asks a bot.
- Bridge (1,010), plugin (124) and app (313) tests pass. Run with the real model on made-up briefs: a grant got a
  checklist, rehab a trend with its week, a trip an itinerary with its two gaps, a deal its figures, and "learn to sail
  some day" nothing. Copies of five real projects got none, as they should: four have a record and one had too little. In
  the simulator with made-up data, light and dark: all five pages, ticking a part, logging a number and taking it back,
  changing the kind, and unfolding what's behind; one page on iPad. The Mac wasn't checked. Not on a phone yet. Nothing yet refreshes a page before you open it, and decisions and
  prepared actions are the next piece.

## Projects that set themselves up (2026-12-21, bridge 0.75.26)

- A new project takes a few words or a whole brief, offers one you already have first, then fills its page from chats, a
  bot's look through mail, calendar, files and connectors, and asks up to three questions. Accepting a suggestion does the
  same. A project without a record can have its own due date, which shows in Next up.
- Bridge (957), plugin (124) and app (307) tests pass. Run for real against copies of the project files: three descriptions
  of projects already kept were matched, three new ones weren't, at about 3 s each; one full build took 141 s and found
  the right due date, the plan, two open actions and two fair questions. In the simulator with made-up data: a match, a
  new one from the New menu, the page filling in, and answering a question. The Mac and iPad layouts
  weren't checked. Not on a phone yet.

## Bringing a project up to date (2026-12-21, bridge 0.75.25)

- A project's page has Update, with each step shown, and pulling down does the same. Fields of its record can be changed
  on the page, and a change it suggests can be made, edited or dropped with one tap. Brief items can be marked done or
  wrong, and the next brief knows. An area with no bot is read by the one that last read it.
- Bridge (910), plugin (124) and app (303) tests pass. Run for real on one project, against copies of the project files:
  a row last read two weeks before was read again and had moved on; 75 s for the row, 129 s in all. In the simulator with
  a made-up record: an update, a change that was refused, one that went through, and a new date. Changing a real record
  hasn't been tried. Not on a phone yet.

## Adding a suggestion shows its progress (2026-12-21, bridge 0.75.24)

- A suggestion's card says "Adding…" in the buttons' place, then "Added", or what went wrong with the buttons back. New
  project shows the same. Two can be answered at once.
- One Add used to build the Projects page three times. It now builds it once, and the page builds in about 0.9 s where
  it took 2.8 s, measured on real chats without changing them.
- Bridge (898), plugin (124) and app (299) tests pass. In the simulator, against a made-up bridge with slow answers: two
  at once, one refused, one added. Not on a phone yet.

## Projects found in your chats (2026-12-21, bridge 0.75.23)

- Once a day, the chats someone chose are read together for projects that run across them, compared with every project
  they have, and offered. Off until chosen.
- Bridge (897) and plugin (124) tests pass. Run on real chats against copies of the project files: 7 new ones offered,
  one merge that was right, and talk added to 12 projects, with no second copy of a project already kept. Names vary a
  little from run to run. Whether the offers are worth taking is for daily use to show.
- In the simulator, with made-up projects and a pretend look: the offer, choosing chats, a look running, the
  suggestions, adding one and its page. App tests (296) pass. On a phone with real chats, the suggestions were good.

## Next up, dates in Quiet, and Tidings after a restart (2026-12-21, bridge 0.75.22)

- Projects opens with what's due from each area's source of truth, an area with one lists its projects by next date,
  and a next date keeps a project out of Quiet. A Tidings run that meets a restart waits for Hermes and tries again.
- Bridge (860) and app (294) tests pass. The dates were read correctly from real rows, without changing them. In the
  simulator, against a scratch bridge with made-up deals: Next up, the area by date, the editor's rules, and a changed
  sort being saved. The restart fix is only tested with a pretend restart, not a real one. Not on a phone yet.

## Tidings cleanup and unread records (2026-12-21, bridge 0.75.21)

- Tidings groups its cards (Needs you, To do, a folded Good to know with Clear all), hides a card once its meeting or
  event is over, mutes a sender from a mail card, and gives live mail and calendar the thumbs a run already had. An
  area whose source of truth has no bot to read it says so.
- Bridge (855), plugin (124) and app (291) tests pass. In the simulator with demo data: the groups, the fold, the mail
  card's menu button and the Clear all question. Not seen on screen: the settings rows, muting, and the area's warning.
- Prompt 9 was asked again of five saved runs on Sonnet: the end dates it gave were right and nothing broke the
  format. One run came back with no cards. In one made-up look at live mail the thumbs changed nothing, so whether they
  help is still to be seen on real mail. Not on a phone yet.

## Presses and small motion (2026-12-21)

- Buttons sink while held, inbox rows light up, and Send, Stop and the microphone trade places with a pop.
  The tray's count rolls, waiting cards and attachments slide in and out, and the inbox glides into its new
  order. The arrow back to the newest message shows a dot when a reply finishes below. Clearing the last card
  in Waiting on You brings out the hermit. An empty Routines page says what a routine is and starts one.
- Fixed on the way: Playful touches now hides the hermit on Home, as the setting always said, and the
  working line's shimmer and What's New follow Reduce Motion.
- Built with Xcode and installed on an iPhone as Hermit Dev (optimized). The owner tried it there and approved
  it; which checks were walked through wasn't recorded. Not tried on iPad or Mac.
- What's New has notes for build 52. The build number is still 51.

## Chat motion (2026-12-18)

- Appended messages fade and lift into the transcript. A display-linked spring follows growing
  replies and large cards without restarting its velocity for each update. Dragging cancels it;
  Reduce Motion bypasses arrival and scroll animation. Large-row sizing no longer disables UIKit
  animation globally.
- All 461 iOS tests passed, including five motion regressions. Synthetic simulator recording and
  screenshots checked arrival, streaming completion, scroll-back, return to latest, and sending with
  the keyboard raised. No real bot was contacted. Phone frame-time measurements and comparison with
  the reference app remain unverified; simulator capture is not a refresh-rate benchmark.

## Durable decisions (2026-12-16, local branch)

- Decisions now persist in a profile-local SQLite registry with namespaced identity, revisions,
  lifecycle, reasons and replacement references. Compaction copies are aliases; dismissed and
  superseded revisions stay settled. Exact repeated publication is deduplicated.
- Bots can list/get/clear/supersede with `hermit_decision` and receive a bounded inventory after
  context loss. Updated card actions resolve saved definitions and claim revisions before execution.
  Mail, invitation and browser-entry paths reject obsolete durable revisions. Local OS actions retain
  their existing handling. Uncertain outcomes do not automatically retry.
- Existing transcript cards are imported without changing Hermes data. Updated legacy connector
  actions work without model history. Pending cards and project cards survive absent transcript rows.
  Source-row navigation maps to the rendered card without relaxing action validation.
- Final bridge suite: 844 tests passed. Plugin suite: 124 passed. Registry suite: 14 passed.
  Final iOS simulator suite: 456 passed (174 XCTest and 282 Swift Testing).
  Plugin installation scan and secrets check passed. All action-provider tests use synthetic data and
  mocks; no live Hermes compaction or real device acceptance has been performed.
- Validation exposed a pre-existing signals-test log path and a helper-test completion race; both
  fixtures now isolate their output and wait for the actual worker. The connection test uses a real
  SQLite subclass so row-factory settings and connection closure are both exercised.
- Plugin version 0.75.20 is prepared locally. Requires the matching updated app; no publish, app
  installation or release has been performed. See `docs/DECISION-CARDS.md` for compatibility limits.

## Decision dismissal (2026-12-16, local branch)

- X opens confirmation directly: two taps by default. Settings → Cards → Confirm before dismissing
  can be switched off for one-tap dismissal. The preference persists on this device and applies to
  Waiting on You, the chat tray and project/area decks through the same control.
- Simulator build passed. On an isolated iPhone 18 Pro simulator with fictional demo data, verified
  the default confirmation, cancellation preserving the question, confirmation clearing the question,
  the Settings toggle and one-tap dismissal after relaunch with confirmation off. The dismiss target
  is 44 points. No real phone or live bridge tested; tray/deck behavior uses the shared control but
  was not separately exercised in this follow-up.
- The initial review reproduced an information-only replacement leaving its old question waiting.
  The durable-decision work above fixes that gap and the repeated-compaction resurrection case.

## Dashboard private HTTP (build 50, unreleased)

- Dashboard sign-in now validates private HTTP with explicit per-origin consent, uses matching `ws`/`wss`,
  and pauses for separate approval if setup returns another HTTP origin. Public HTTP remains rejected.
- The installed Hermes dashboard reads text WebSocket frames; Hermit previously sent binary JSON frames.
  RPC sending now uses text. A text-only loopback dashboard reproduced the exact socket error before
  the change; the same login/cookie/ticket/approval/output and retry tests pass after it.
- Fresh ephemeral sessions reject redirects, and retries clear prior setup output and approval state.
  Full simulator suite passed: 167 XCTest and 282 Swift Testing tests, including three real dashboard
  transport tests. Redirect tests verify zero requests reach the redirected endpoint. Simulator UI: HTTP sign-in is disabled before consent, setup approval and returned-origin consent work,
  and the synthetic dashboard/bridge pair successfully through the UI. Build 50 installed and opened
  in Hermit Dev. No real user dashboard tested; public beta upload is pending.

## Public beta 1.4.1 (build 49)

- The combined changes merged with hosted CI passing: 167 XCTest, 275 Swift Testing tests and all
  non-iOS checks. Hermit Dev build 49 is installed on the phone.
- Apple rejected the first upload because the approved 1.4 release train is closed. The marketing
  version is now 1.4.1; build 49 and its feature notes are unchanged. Public beta submission is pending.

## Private HTTP pairing (build 49, unreleased)

- Explicit HTTP addresses can be approved for a private IP, local name or Tailscale hostname.
  HTTPS remains the default. Public HTTP, unapproved pairing and HTTPS downgrades are rejected.
- Approval is scoped to the server origin. Authenticated requests and streaming refuse redirects to
  another origin. App and share extension have scoped ATS exceptions, not arbitrary-load permission.
- Full simulator suite passed: 167 XCTest and 275 Swift Testing tests. A real loopback fixture verified
  API health, streamed bytes and blocked cross-origin redirects. Pairing UI shows the opt-in and caveat.
- Hermit Dev build 49 installed and opened on the phone. The share extension honors Secure cookies,
  and proxy probes also refuse cross-origin redirects.
- Real Tailscale HTTP pairing on a phone and App Store review remain unverified. This app-only change
  joins the other changes in the next bundled TestFlight release; no upload has been made.

## CI investigation and runner access

- The private-runner retry failed two independent-request dictation tests: nil was correct, but measured
  elapsed time was about 29 seconds against a two-second assertion. Main-actor test isolation included
  unrelated headless audio work; the timing checks now run on the generic executor without widening bounds.
- The old runner script hid all progress until Xcode exited. It now streams test results and saves full
  logs; the workflow preserves diagnostics for failures.
- Public and same-repository PRs now target hosted macOS. Private execution requires an explicit owner
  dispatch; the installed hook additionally rejects other actors, rerunners, automatic events and bad metadata.
- CI logs confirmed the installed hook ran; the repository version only checked event/repository origin.
  Installing the strengthened owner-only copy requires a local administrator password and is pending.
- Eight local runner-policy tests pass, covering allowed dispatch, unauthorized actors/reruns, missing
  identity, automatic events, explicit opt-in, repository mismatch and malformed input. Workflow lint
  and full local preflight pass: 167 XCTest, 261 Swift Testing, 111 plugin and 814 bridge tests.
  Both strict dictation checks passed in about 0.69 s. Hosted Xcode 26.6 exposed oversized SwiftUI
  expressions in chat navigation and the inbox; these are now split without changing behavior.
  Hosted compilation and 167 XCTest tests pass. One media-deadline wall-clock assertion failed
  under hosted load; it now uses a controllable clock and a gated fetch to verify the deadline exactly.
  Final hosted CI verification is pending.

## Decision and search polish (build 48)

- Long decision rows open a scrollable choice sheet in the chat tray and Waiting on You. Collapse only
  hides the tray's choices; the request menu names dismissal and asks for confirmation.
- Search distinguishes loading, successful empty results and failure with Retry. Clearing restores the
  inbox, trimmed queries match chat names consistently, and stale or cancelled requests cannot publish.
- Full simulator suite passed: 167 XCTest and 266 Swift Testing tests, including five new search tests.
  Non-iOS preflight passed: 111 plugin tests, 814 bridge tests and the plugin install scan.
- Fictional simulator demo: inspected light/default and dark/largest in-app text choice sheets; every
  option was readable. Exercised collapse, dismissal confirmation cancellation, Something else opening
  the chat with a quote, and clear/search transitions between no matches and message results.
- Search failure/retry and out-of-order responses were tested at the model layer; no live-server outage
  was induced. VoiceOver navigation and iPad/Mac layout remain unchecked for this pass.
- Hermit Dev build 48 installed and opened on the phone. The owner reported it looks good. No bridge change.

## Chat and voice performance checkpoint (build 47)

- Cached transcripts restore the source rows so the first network refresh can request the newest 60,
  with the existing full-fetch fallback when there is no overlap. Shortcut calls can start with saved
  messages while that refresh runs.
- Streaming catches up after bursts, allows at most one second of finishing animation, and reveals
  immediately offscreen or with Reduce Motion. The existing text renderer and final layout swap remain.
- Local Dev logs separate chat load/layout stages, dictation finalization, call connection elapsed time,
  and the bridge's speech recognition/model/synthesis timings. Call records are saved off the main thread.
- Simulator: 46 tests across nine targeted chat, rendering, dictation and call suites pass. Includes cache
  round-trip and incremental merge, burst pacing, old/new bridge timing payloads, and dictation deadlines.
- Simulator demo: recorded a fictional streamed reply and inspected the completed text/composer layout.
  This is a visual smoke check, not a frame-time benchmark.
- Non-iOS preflight passed, including 814 bridge tests and the plugin scan.
- Full iOS rerun passed: 167 XCTest tests and 261 Swift Testing tests (the opt-in live Whisper download
  test is skipped). The first full run found an old call-reply equality assertion that discarded timing;
  it was updated to expect the preserved field. Its driver stalled after reporting results and was stopped.
- Hermit Dev build 47 installed on the phone; automatic opening was blocked by the locked phone.
  Phone performance measurements and call/scroll acceptance are pending. No bridge deployment or
  speech-engine change.

## Dictation deadline (build 46)

- The six-second tidy deadline now releases the message even when the tidy awaits an independent request.
  Cancelling the wait also returns promptly; a late answer cannot revise the submitted message.
- Before: both simulator regression tests waited about 5.09 s for a five-second request despite a 50 ms
  deadline or cancellation. The original four tests passed and missed this production-shaped wait.
- After: all six staged-tidy tests pass in the simulator, including the independent request and cancellation.
- Hermit Dev build 46 installed and launched on the phone. The owner reported the dictation check worked fine.
  Deliberately slow-server and cancellation behavior remain simulator-test evidence.

## Send doesn't wait on the dictation tidy (unreleased, app only)

- Before: Hermit Dev's voice log on the phone had tidies of 1.56, 3.58, 3.69 and 4.54 s, all with Send held.
- Simulator, Mac engine, live bridge, a bot's chat, a 6.7 s recording through `HERMES_DICTATION_FILE` with
  an "Um,": the bubble was on screen 0.4 s after tapping Send (first frame), with "Reading your message";
  the tidy came back 3.55 s later, the bubble lost its "Um," and the turn started; Family answered the tidied
  text. Unit tests cover the wait (a quick tidy used, a slow one left after the wait, none at once).
- Not tested: on the phone, hold to talk, Send while "Tidying", Apple's engine, a second message sent
  while the first waits, and a message with attachments.

## Routine results as cards (unreleased, bridge 0.75.17 published 2026-12-09)

- A routine's output handed to a bot's chat is shown as an information card, with a Question card only when
  the output needs your go-ahead, and a one-sentence reply that is also the notification. A run with nothing
  for you stays one line. Settings → Cards → Information cards turns it off.
- **Before, from the owner's bots' chats (two weeks to 2026-12-08):** 322 routine results handed over, 60
  answered with a card, 128 with three or more bullets, median reply 80 words.
- **Measured (2026-12-08, Sonnet through Hermes, before is the plugin at 6ee88ba):** six made-up results,
  three tries each: right kind of answer 15 → 18 of 18, cards with blocks 4 → 12, a card left waiting by
  mistake 4 → 0, the two quiet runs stayed one line 6 of 6 both ways. Ten distinct real results from one bot:
  a card 1 → 9, reply 190 → 27 words (median). Ten from another: a card 6 → 7, asked as options 0 → 6, left
  waiting by mistake 5 → 0, reply 80 → 28 words.
- **Read by hand:** the questions raised from one bot's ten real results. Five matched something the routine
  was asking approval for; one, on a daily brief, was still an offer of help dressed as a question.
- **Not checked:** a real routine run end to end, with the bot's own model, tools and soul, and the safe
  actions it's now told it may take first; the notification on a phone; the default model; other Hermes
  clients, where the card doesn't draw.

## Information cards (unreleased, bridge 0.75.16 published 2026-12-08)

- Bots are asked for a card when the answer is something to look at, with buttons for next steps, and for a
  Question card with a recommended option when you have to choose. A card marked `info` never waits on you.
  Settings → Cards → Information cards turns the request off.
- **Measured (2026-12-08, Sonnet through Hermes, `scripts/card-reach-check.py --tries 3 --against main`, eight
  made-up questions, 24 answers each way):** the right kind of answer 12 → 22; cards 6 → 18; cards with
  buttons 0 → 13; a decision asked as options 0 of 3 → 3 of 3; a person's details as a card 0 of 3 → 3 of 3;
  the two small-talk questions stayed plain replies 6 of 6 both ways; no information card left waiting. An
  earlier run the same day gave 11 → 21. The one case that scored worse is the hotel comparison (3 → 1 of 3):
  twice it came back as a pick-one question, which the check counts as wrong.
- **Simulator (iPhone, demo chat with `HERMES_CARD`):** an information card with metrics, a trend line, a
  list and two buttons draws as expected.
- **Unit tests only:** an information card stays out of Waiting on You (app and bridge), a Mail information
  card isn't an editable draft, the switch leaves the request out.
- **Not checked:** a real bot's turn with its own tools and a long chat behind it, where the guide competes
  with everything else it's been told; Hermes's default model, which can't be asked from a script on this
  Mac at the moment; a real phone; whether more cards makes a chat feel busier over a day; the Settings row
  on screen; iPad and Mac.

## Picture viewer (unreleased)

- A tapped picture opens full screen on black, and the message's other pictures are a swipe away. Pinch or
  double-tap zooms, a tap hides the buttons, a pull down closes, and Share has Save Image. A long screenshot
  opens as wide as the screen, from its top, and scrolls.
- **Simulator (iPhone, the demo's Research Lead chat with `HERMES_REPLY` and eight web pictures):** the grid's
  "+2" tile opened at 6 of 8; a swipe went to the next; double-tap zoomed where tapped; a 1300 by 4000 page
  opened at the screen's width under the status bar, measured against the file; a pull down while scrolled
  into it scrolled it back and didn't close; a pull from the top closed (recorded); Share showed the file and
  Save Image.
- **Not checked:** a real phone, where the pull and the page swipe compete with scrolling; a GIF playing in
  the viewer (unit test only); a picture from the Mac, since the demo's is drawn in the app; a streaming
  reply's pictures, which take the same path through `FilePresenter`; iPad and Mac, where arrow keys and Esc
  are wired but Claude can't press keys.
- **Since (unreleased):** a picture grows out of its tile and shrinks back into it, and the tile is empty
  while it's out. Photos you send open in the same viewer; the old one is gone. Recorded in the simulator:
  a tile opening and closing by the button and by a pull, and a stack of three made-up photos
  (`HERMES_PHOTOS=3`) opening, a swipe to the second, and closing into the stack with the second on top. Not
  checked: a real phone, a long page's flight, Reduce Motion, iPad and Mac.

## A backup folder isn't a bot (unreleased, bridge 0.75.11)

- The Mac app's chat list showed "not found" on every refresh. A copy of a profile's folder, named with a dot
  and a date, sat in `~/.hermes/profiles/`; the bridge listed it as a bot, each app took it on, and the bridge
  then answered "not found" for its chat. Reproduced against the live bridge with curl. Fixed: the bridge only
  lists folders Hermes could have as a profile, the app drops a bot with any other name, and a bare
  "not found" gets words. Bridge and app unit tests only: not yet seen fixed on a device, and not live until
  the bridge is published.

## Terminal: the first device is chosen at the Mac (unreleased, bridge 0.75.10 unpublished)

A security review found two ways for a device nobody allowed to give itself the terminal, both closed here.

- **What was wrong.** While no device was allowed, the first to ask allowed itself. A pairing code is all it
  takes to become a device, so one could get there before the owner did. And the list keeps 40 devices: 40 new
  pairings pushed the owner's phone out, left nobody allowed, and the next device allowed itself.
- **Now.** No device allows itself. The first is chosen with `hermes hermit setup --terminal`, typed at the
  Mac. A device the terminal is allowed on is never dropped to make room. Removing the last allowed device
  leaves nobody able to allow, until setup is run again.
- **Nothing changes for a Mac that already has an allowed device.**
- **Tested:** bridge tests (the forty-device case, the route's refusals, setup's list and its refusal with
  nobody typing) and the app's unit test. On the iPhone simulator against a test bridge with its own device
  list: Devices showed the line about the Mac with both switches off, setup run on that list chose the
  simulator, and its switch then allowed a second device. Not tested on a real phone or the Mac app. Setup
  was run through a pty on a scratch list, not through `hermes hermit setup` on the real one.
- **Hermes's own approval prompt, checked the same day** (nothing changed for it): in a test chat a bot was
  asked to delete a scratch folder. The approval card showed the command with Allow and Deny, Deny stopped
  it, the folder was still there, and the bot said the delete didn't run. iPhone simulator, a bot on
  `approvals.mode: smart`; a bot on `manual` sends the same prompt but wasn't tried.
- **Still open:** enough new pairings can still push out a device that has no terminal allowance, which signs
  that device out. Nothing is gained by it but the nuisance.

## Pictures in messages (unreleased, bridge 0.75.9 unpublished)

- A picture a bot sends shows in its message, from a `MEDIA:` line, a named image file or a markdown image.
  **Settings → Features → Images in chat** turns it off.
- **Checked against a real bot** (a test chat on the live Mac, told to contact no one): what Hermes stores,
  streams and returns for each form. The stored reply and the streamed text keep the tag as written. The
  finished run's text kept it too in every test; the form where Hermes writes the picture into the text as
  data is handled and unit-tested but was not seen live.
- **iPhone simulator, real replies:** a `MEDIA:` line, two named paths (kept as links, shown as pictures), a
  markdown image from the bot's folder and one from the web, a GIF (89 of 94 recorded frames changed, so it
  plays), five pictures in a grid, a 19 MB 4K picture, one outside the bot's folder (a line saying it can't
  be shown), a picture-only reply (inbox row reads "Sent a picture"), and a routine-style hidden turn whose
  reply repeated the `MEDIA:` line. Tap opens the viewer for a local and a web picture. With the setting off
  the text reads as before. Relaunching shows the same pictures from the stored chat.
- **A reply sent live from the app,** recorded and read frame by frame: the half-arrived tag never shows, and
  the picture lands in one frame. Three flaws found this way were fixed (see ENGINEERING, Pictures in
  messages).
- **Scrolling, simulator debug builds, the same chat and the same twenty flicks:** before, 1 to 4 late frames
  in about 960, worst 36 to 214 ms; after, 2 in about 960 to 990, worst 150 to 162 ms. Opening the chat: before
  80 to 92 ms (median 85), after 87 to 114 ms (median 96), five launches each. No difference outside the
  simulator's own noise, apart from about 10 ms more to open a chat that ends in pictures.
- **iPad simulator and Mac app:** the demo's research chat, which now shows a chart. On the Mac the real chat
  was seen only behind the What's New sheet, which was left for the owner's own app to show.
- **Not tested:** a real iPhone (it wasn't on the network on 2026-12-06, so Hermit Dev wasn't installed and
  there are no real-phone scrolling numbers), HEIC and WebP files, a picture over 25 MB, VoiceOver, and
  saving from the viewer.
- **Not live until published:** the notification text without a picture's tag, and the bots' guidance on how
  to show a picture and to repeat a routine's `MEDIA:` lines, are in bridge 0.75.9, which is merged with
  this but not published.
- **Left out:** video. The bridge doesn't serve mp4 or mov, and adding them widens what it serves.
- **Possible follow-up:** a list of extra folders the bridge may serve pictures from. Until then a picture
  has to be inside the bot's own folder, so anything else copies it there first.

## Desktop layout fixes (unreleased, after Mac build 40)

- The owner found the panes odd (Tidings squeezed beside an empty right side), the places column gone for good
  once dragged away, and swiping rows on the Mac squeezing them. Fixed: Waiting, Tidings and Routines take the
  width; folded places come back from the title; no swipe actions on the Mac. Walked on this Mac's debug app
  paired with the live bridge: every place, an area and a project page, Settings, More, the places folded, and
  900 points wide. Not clicked: Accessibility isn't granted here, so dragging the divider and right-click menus
  are the owner's to try.

## Desktop layout, part one (Mac build 40)

- Three columns on Mac and wide iPad: places, the place's list, and the chat or page. Checked in the demo on
  the Mac at 1300 and 900 points wide (three columns, then two with the places menu), and on the iPad
  simulator in portrait against the live Mac (two columns). Not checked: iPad landscape, a real iPad, and
  project and area pages in the right column, since the demo has no projects and the simulator has no device
  key for the bridge. Sheets, Mac sizing ("Optimize for Mac"), menus and shortcuts beyond ⌘1–⌘5 come next.

## Deck fixes (unreleased, bridge 0.75.4)

- On the phone with 0.75.3: two taps from the deck failed with "Gateway starting: deadline" while the Mac
  restarted Hermes for the update; their "Didn't work" pushes arrived. Fixed: helpers wait out a restart, and a
  failed card returns to the deck. Email paragraphs and the cut quoted thread checked on a real email in the
  simulator.

## Deck tray and answers (unreleased, bridge 0.75.3)

- Bridge tests (770) and app tests pass. Tray seen in the simulator with sample runs (HERMES_TRAY=1); no real
  card was tapped, so a live helper run from a deck, its push and the answer showing in the routine's chat
  haven't been seen yet.

## Mail notices ready (unreleased, bridge 0.75.2)

- On the 7 real "wrote back" cards in a sales area: 3 need a reply and got drafts (two contacts, and a survey reply
  that leaves [gaps]); 4 don't (a conference survey, a calendar proposal, a confirmation, a bulk
  pitch). Seen in the simulator against a test bridge; nothing was sent. Not yet on the phone.

## Mail notices (unreleased, bridge 0.75.1)

- Bridge test and two app tests pass. In the simulator against a test bridge on real cards: a bot's
  a "wrote back" card now shows it's a conference survey, a mass email. Not yet on the phone.

## Source of truth (unreleased, bridge 0.75.0)

- Bridge tests (761) and plugin tests pass; the app builds.
- On a copy of the owner's data, with the real bots and real Notion, read only: a bot read all 8
  sales rows in 2 minutes, another bot in 3. One deal's row checked by hand against Notion: status, dates, priority
  and value match. Stages now come from three databases (Opportunities' Status, Partnerships' Stage, Contacts'
  Lifecycle); the invented "Proposal" and "Lead" are gone.
- Briefs on the copy: behind items for three deals (a call booked, outreach sent, and an overview video
  sent 11/23, which the first run missed until briefs got each thread's newest message text).
- Seen in the simulator on the copy: the row card, Notion CRM is behind, evidence chips. Not yet on the phone,
  prepared record changes not yet run live, and the installed bridge still cuts row values at 120 characters
  until 0.75.0 is installed.

## Staying true (unreleased, bridge 0.72.0)

- Bridge tests (750) pass. Run on the owner's data: 12 waiting cards settled from Gmail replies. Briefs for five
  deals checked by hand against Gmail: the video errors are gone, and the one
  new error found ("<contact> replied" for the owner's own note) was fixed and rerun correctly.
- Not yet seen on the phone.

## Areas (unreleased, bridge 0.71.0)

- Bridge tests (724) and plugin tests (99) pass.
- On a copy of the owner's real data with a test bridge on 8660: six areas set up, duplicate deals merged,
  streams forgotten; the sort put 527 cards into areas and 31 more into real projects; one suggestion left.
  Projects home, Hermit and a sales area's pages (stage strip, projects by stage, pulse) seen in the simulator.
- Run on the live data on Dec 2 after a backup: 530 cards sorted into areas, 54 more into projects.

## Tidings pictures (unreleased, bridge 0.70.0)

- Bridge tests (694) and app tests (4 decoding and countdown tests) pass.
- Simulator, demo data, light and dark: chips, Needs you, urgent outlines, timeline, date over a Look Around
  photo, change, choice, queue and people all drawn and screenshotted; the Pictures settings section shown.
- On the Mac: og:image fetched and shrunk from four real card links (33 to 87 KB). Google contact photos not
  tried: gog's sign-in lacks the People API.
- Not yet seen on the phone with a real run: the writer needs a run on prompt 8 to start sending pictures.

## Richer projects (unreleased, bridge 0.68.0)

- On copies of the real project files in the simulator: rows show what waits or the latest card and the apps;
  A deal's page opens with a real summary ("The demo call on November 24 is over…") and
  "Looks like a Deal". Summaries checked on four projects after tuning (types Operations, Deal, Deal, Trip).

## Project types and key apps (bridge 0.67.0)

- Simulator against this tree's bridge: A deal set to Deal with Notion and Gmail key; the menu shows the
  type and key apps checked, and key sources lead. Tests cover type, own choice and reset. Not on a phone yet.

## Project sources (bridge 0.66.0)

- One deal's page in the simulator against this tree's bridge with real cards: a sample Notion source of
  truth with four fields, the real Zoom calendar hold, and chips for its Gmail thread, Zoom and a website.
  Bridge and plugin tests cover gathering, bot requests, replacing the source of truth, the Kanban fallback
  and owner links. A real bot attaching a source not yet seen.

## Project backfill (bridge 0.65.0)

- Run on real cards into scratch files: 582 sorted in 206 s, 82 into 14 projects; tidying merged a fund's
  two names and let 3 lone cards go, leaving 10. "An intro" and "a second intro thread" stayed
  apart. The app's sorting line and button built, not yet seen on a phone.

## Area connectors and Ask a bot (bridge 0.75.7)

- Connector search checked for real: on a scratch copy of the projects file, a sales area naming Wispr Flow had
  a bot search it for six live projects (56 s, 18 Wispr Flow calls) and attach 7 relevant meeting
  transcripts with share links and what was said. The installed plugin then had no `app` field, so the bot put
  the connector in a field; the new field and the no-link case are covered by tests only.
- A nudge sent through the new code reached a test Bot Chat with the area's context, and the bot answered there.
- Simulator, against this tree's bridge on real data: the area editor lists the bots' connectors with who has
  each, the area page shows Ask a bot, and its sheet opens with bots and suggestions. Sending from the sheet,
  the project page's button, transcript rows on a project page and a dimmed empty area weren't seen. Not on a
  phone yet.

## Projects (bridge 0.64.0)

- Chats | Projects switch, list with Focus/Active/Quiet/Archived, swipe and menu actions. Simulator against
  this tree's bridge reading real cards: a deal and an onboarding listed, swiping set Focus and saved
  (scratch file, mirroring stubbed). Hermes's `projects.list` and a missing `projects.get` checked read-only
  for a bot; creating a real Hermes project not yet seen. Not on a phone yet.

## Subjects (bridge 0.63.0)

- Preview behind Settings → Integrations → Subjects. Cards can carry a `subject`; the chip and the subject
  page show in the simulator, against a test bridge with sample items (waiting first, Tidings, two bots).
  Bridge and plugin tests cover matching, waiting, updates in place and the switch. Not yet seen with real
  bots setting subjects, or on a phone.

## Hold to talk (unreleased)

- Touch and hold the mic to dictate, let go to send; slide away to keep the words. In the simulator (no
  microphone): the button grows to a send arrow while held and goes back on release, and a permission prompt
  mid-hold no longer leaves it recording. Not yet tried on the phone with real speech.

## Code in messages (build 38)

- Code blocks wrap instead of scrolling sideways, and the copy button no longer sits over the code. Inline
  code is shaded and copies with a tap. Checked in the simulator with demo data: wrapping, the button column,
  and a tap on inline code put the exact code on the clipboard with "Copied" shown. Not seen on a phone yet.

## Dictation polish (unreleased, bridge 0.62.0)

- Simulator, Mac engine, against this tree's bridge on 8660, with a 12 s recording of generated speech with
  two pauses played through `HERMES_DICTATION_FILE`:
  - three stretches written out in about 0.2 s each;
  - the second pass at the pause read all three again in 0.22 s and replaced them;
  - Stop then tidied in 0.73 s: "Tuesday? No, Wednesday at 3:30 pm. And um tell her" became "Wednesday at
    3:30 PM? And tell her";
  - the bar showed the waveform, timer, Stop and Send while listening, and "Tidied · Undo" after.
- Unit tests cover the whole-session recorder (a 0.25 s "yes" kept, stretches meeting end to end), the second
  pass (kept, set aside as made up, refused after typing) and the bridge's tidy route.
- Not tested yet: Apple's engine end to end (no microphone on this Mac), the route change to AirPods, an
  interruption, "Can't hear you", Undo, and anything on the phone. The live bridge has no `/dictation/tidy`
  until 0.62.0 is published, and until then the app skips the tidy without a word.

## Health and Places (build 36, bridge 0.54.0)

- Simulator, against this tree's bridge on 8660 with scratch state:
  - Health's switch in Watching brings up Apple's Health sheet with the nine read-only types.
  - "Bots that may read Health" saves the chosen bot (`fitness`).
  - Saved places saves "Office" where the simulator is, and the Mac gets the name.
- The simulator has no Health data and can't monitor regions. So the Health lines and arrive/leave events
  are covered by bridge and plugin tests only, not seen end to end.
- Not yet on the phone, which was unreachable. Check there:
  - a day's lines arrive;
  - leaving and coming home gives two events;
  - Fitness can read Health with `hermit_device`.

## Stability pass (build 36, bridge 0.54.0)

- Evidence first: no TestFlight crash reports, feedback or hang diagnostics for builds 30–35, no Mac app faults
  in a day of logs, and no bridge errors since Nov 17 beyond three untraceable `invalid_params`.
- Fixed from review, not from a seen failure: the end-of-turn switch race in `ChatModel.run()`, switching
  away from a turn a call waits on, and a second ring answered or declined during a call. The bridge's stream
  listener leak, unreadable devices and inbox files, overlapping tidy sweeps, and lost call transcripts.
- Tested: bridge (394), plugin (74) and iOS unit tests (160) pass, and the app builds. Not exercised on a
  device or in the simulator: the timing races and the two-call case need the real phone.

## Where things are

- **TestFlight:** build 25 (version 1.1), uploaded 2026-11-14 from main at #229. The internal Team group has
  it. It's in Public Beta too, but Apple allows one build in beta review at a time and build 24 was still
  `WAITING_FOR_BETA_REVIEW`, so a watcher submits 25 once 24 clears. Build 25 adds cards you can design,
  native blocks, inputs, connector buttons, cards that update in place and Settings → Card designs. Build 24
  added proxy and OIDC sign-in, pairing by signing in, the quick start guide, Report a Problem and a hideable
  inbox on iPad and Mac. The public links: Public Beta https://testflight.apple.com/join/gqEdje6f (no limit),
  Testers https://testflight.apple.com/join/9SfDCxXW (50 at most). Not installed from TestFlight yet.
- **App Store:** 1.0 (build 22) went live first; its first downloads came on 2026-11-13, 31 in a day (30 US, 1
  Brazil). 1.1 (build 24) is live. 1.2 with build 36, the first with Apple Health and Places, was submitted on
  2026-11-20 and goes live on approval. Its upload first failed for want of `NSHealthUpdateUsageDescription`,
  which App Store Connect requires with the HealthKit entitlement even for an app that only reads. App Store analytics reports were
  requested on 2026-11-14, so impressions and conversion arrive from about 2026-11-16.
- **The Mac app:** build 36, published 2026-11-20 from the same main. Running Mac apps offer it.
- **Plugin and bridge 0.41.0:** published 2026-11-14 and installed on the owner's Mac. It carries everything
  for cards (blocks, kinds, the card-designs skill, inputs, connector calls, in-place updates, designs listed
  to bots each turn), no-code pairing behind a sign-in proxy, and the Card actions switch. Eleven card
  designs were saved for the owner's bots the same day (see below).
- **Calls answering as the bot (0.34.3):** published 2026-11-12 and on the owner's Mac. It tells a call the
  bot's name first and last, after a tester's GPT-Live call said "I'm ChatGPT". Not heard on a call yet: only
  the wording is tested.
- **A change that went out uncommitted:** on 2026-11-12 a bot edited the bridge in this folder
  and in the live plugin, to hide replies that are only a silence token, and the next publish (0.34.4)
  copied it out though no commit had it. It's now in main with tests, and `scripts/publish-bridge.sh`
  refuses anything but a clean main.
- **Wordless stretches (0.34.5):** published 2026-11-12, and the published bridge matches main again. It
  stops a cough or a breath being reported as a hearing failure, which made calls on the Mac break into the
  phone's own voice and stopped dictation. A Mac gets it when someone taps Update. The app's half (one failed
  turn passed over in silence) is on Hermit Dev and needs a build after 22 for TestFlight. Reproduced
  against the live bridge with noise and silence; the fix itself is tested in unit tests only, not on a call.
- **Contact names in Messages (0.34.4):** bots got bare numbers for 15 of 16 one-to-one chats, because
  `imsg`'s Contacts lookup returns nothing under the gateway (checked through the Family bot, counts only,
  2026-11-12). The plugin's `hermit_contacts` tool reads the Contacts database instead. Tested: plugin unit
  tests on a made-up database, and the real database's tables and columns confirmed through the bot (154
  people, 165 numbers, all in the `Sources` copy). Not tested: a bot using the tool on real texts. Published
  2026-11-12 by the owner; the owner's Mac was still on 0.34.3 then, so it's live there after an Update.
- **Plugin and bridge:** 0.34.2 is published, and the owner's Mac runs it (2026-11-12). Since 0.33.3 it
  removes push registrations Apple keeps refusing, keeps one registration per install, puts the time on
  each log line, lets a device take back its Calendar and Reminders lines, keeps the Messages and Notes
  switches on the Mac (0.33.5), adds calls heard and spoken on the Mac (0.34.0), names what the Mac hears
  and speaks with and offers any of Hermes's models for a call's conversation (0.34.1), and adds dictation
  written out on the Mac (0.34.2).
- **Main and Hermit Dev:** main is at the dictation and call fixes after #172, and Hermit Dev on the owner's
  iPhone is built from the same code. Build 22 carried #166 to #173 to TestFlight and the Mac app. No bridge
  change was needed, so the plugin stays at 0.34.2.
- **Where to pick up:** "Apple on this iPhone" as a call service, which has still never been heard, and
  dictation's remaining checks under "Not tested yet".
- **App Store:** version 1.0 with build 22 was resubmitted on 2026-11-12 and is waiting for review. It had
  been rejected on 2026-11-09 for missing information (guideline 2.1), with build 4 attached. This time it
  carries new review notes, the owner's screen recording of the demo (the Home Screen's calendar widget
  blurred), a new description, five iPhone and three iPad screenshots from today's demo, a 13+ age rating,
  and updated privacy and support pages (Vercel project `hermit-app`, deployed by the owner). The artwork,
  notes and site files are in `~/Documents/Hermit App Store/2026-11-12`. Through the API, resubmitting a
  rejected version means marking its review item resolved, then submitting the same submission: until
  then Apple only says "Version is not ready to be submitted yet". The App Privacy page says "Data
  Not Collected" (read in the browser, 2026-11-12), which fits: the push relay keeps nothing. Two things on
  the account are the owner's to do and were open that day: the Digital Services Act trader declaration,
  without which the app isn't offered in the EU, and an updated Apple Developer Program License Agreement
  the Account Holder must accept. Optional and not done: the new product page header asset, iPhone Duo
  screenshots, and the accessibility declarations, which shouldn't be claimed without testing them.
- **Tidings on the live Mac:** a handful of scheduled runs and thumbs logged so far, which is too few for
  the eval script's numbers to mean much.
- **Linux:** the bridge and setup run in a Docker box (`scripts/linux-box.sh`). No real server has tried it.

## Reported broken by the owner

- **A call on "Apple on this iPhone" crashed as it started**, twice (2026-11-12). Both crash logs trapped
  in the speech-permission closure, written inside a main-actor type. Fixed in #170 and installed on
  Hermit Dev. The owner hasn't said whether the call now starts, and that service has still never been
  heard.

## Confirmed by the owner

- 2026-11-13, on the iPhone (Hermit Dev) through the test OIDC proxy on the tailnet: sign-in at the proxy's
  provider, then paired with no code (the bridge checked the provider's signed ID token), and the app ran
  through the proxy. The owner: "Login seemed to work."
- Dictation on "Your Mac" and on Whisper, on the iPhone (2026-11-12, Hermit Dev). It had heard nothing: the
  phone's microphone is far quieter than the pause finder assumed, and soft speech raised the bar further.
  After the fix the phone's log shows every stretch kept, 1.5 to 7.5 s long, the Mac writing each out in
  about 0.2 s and Whisper Base in 0.12 to 0.22 s after a first one of 3.9 to 4.8 s.
- Calls on "Hermes on your Mac" with `claude-sonnet-5-5` through Hermes, on the iPhone under CallKit
  (2026-11-12, Hermit Dev): turns of 1.5 to 2.3 s, the voice at a full level on the speaker ("The volume is
  great"), talking over the voice stops it, and work handed to the bot comes back without the false "that
  didn't work" before the result. The owner on the last build: "perfect".
- Calls from Hermit Dev with its own device key, once the Mac had bridge 0.33.3 ("Works")
- Swipe back, and the inbox and chats generally
- Push notifications with the bot's face
- Phone calls on the Codex subscription
- Live Activities on the Lock Screen, after the island and data fixes
- The Hermit name and icon
- Reading Messages through `imsg`, with the thread card ("Works great")
- The decision tray, after card answers began naming their card
- Helper jobs showing while a bot worked
- The Mac app, installed on another Mac and paired
- TestFlight installs, and Hermit Dev beside the TestFlight copy
- Tidings on the phone: the feed and its cards from real chats. The swipe after its scrolling fix and the
  renamed buttons have been used there without complaint, which isn't the same as confirmed.
- VNC links opening Screens again ("Works")
- Streaming text reading better after the pacing change

- A device key on the real phone (Hermit Dev): given from Settings, Hermes connected through the bridge,
  and a reply streamed. It also showed the bridge refusing connections in a burst, since fixed.
- ChatGPT's voice reading a summary on the phone, and the Mac's Kokoro voice. ChatGPT's came out of the
  earpiece, since fixed and not yet confirmed.

## Tested in the simulator or against the live Mac only

- Switching sessions mid-turn (build 35): in the simulator against a test Bot Chat, a session pill opened
  another session while Family was counting to thirty, and going back showed the whole reply. Hiding the
  Family Calendar mini app by long-press took it off the row and left it in the ⋯ menu. Not on the phone.
- Routines that archive their sessions (build 35, bridge 0.52.0): bridge tests, and a read-only pass over the
  owner's real sessions, which matched the three daily report runs and the three report sessions in each of
  ten bots, nothing else. Nothing archived for real yet, since the bridge isn't published.

- Notice as it happens (HER-28): on the owner's real Gmail and Google Calendar, read-only and logging counts
  only, it found 18 inbox threads and a pretend-moved meeting, and the Tidings bot picked 4 of 15 threads for
  cards, none to notify, in 12 seconds. Bridge tests cover first looks, mail off, a vanished meeting, quiet
  hours and the daily cap. The switch in the simulator. Not on the phone, and not left running live.
- Morning brief (HER-33): the settings screen in the simulator, reading a live bot's routines
  (none named Morning brief yet). Its schedule round-trips in unit tests, and the bridge test checks the Call
  category. Live on build 31 and bridge 0.47.0 (Nov 17): the routine ran on a real bot, wrote a real
  brief, and its notification reached three devices, but it carried the bot's review of the brief
  instead of the brief. 0.48.0 posts the brief as written, which is covered by a plugin test and not yet run
  live. It doesn't ring like a call: that needs PushKit. `scripts/brief-check.py --from <bot> --sim`
  put the real brief's notification on the iPhone simulator, and a long-press showed Call and Reply. Tapping
  Call from there wasn't tried. Live on bridge 0.49.0 (Nov 17, 20:39): `--live <bot>` passed, the
  chat got the brief word for word and three devices were notified.
- Bot calls (HER-33): bridge tests cover who may ring, the VoIP push's headers and payload, the five-minute
  gap and the relay; plugin tests cover `hermit_call`; the app builds for iPhone, simulator and Mac, and
  unit tests read the call payload. Nothing has rung a real phone yet: PushKit gives the simulator no token,
  so the first ring is the owner's "Try a call" on build 33.
- Meeting prep (HER-34): the parser on three weeks of the owner's real Google Calendar found 13 meetings with
  guests, 12 with a Meet link, and Gmail search found threads with their guests. The Tidings bot wrote real
  notes of 36 to 55 words in about five seconds. The settings in the simulator against this tree's bridge.
  A card arriving before a real meeting, and its notification, weren't seen yet. Not on the phone.
- Watch guide (HER-26): this tree's bridge on port 8660 with a scratch guide, in the simulator in light and
  dark: your words, a waiting line from a bot with No, Reword and Accept, and two lines in use.
  Accepting and the bot's own tool were covered by bridge and plugin tests, not by a live bot. The
  notification that opens the guide wasn't tried. Not on the phone yet.
- Watching (HER-27): this tree's bridge on port 8660 with scratch state, reading the live gateways. The
  screen in the simulator listed the seven sources and fifteen bots' real connectors, with "Needs signing in
  again" where a gateway said so. A profile key turning a source on got a 403, and turning one off worked.
  Turning on from a device key, and Tidings picking up a Calendar change from this screen, were only
  covered by bridge tests. Not on the phone, and the bridge needs publishing (0.43.0).
- Bot faces on cards: a 12-bot fleet card (`HERMES_CARD`) in light and dark, paired with the live bridge.
  Eleven real faces, tint rings, the symbol for an unknown bot, and initials for one with neither. The
  image block's bot face and a photo face weren't looked at. The plugin change (0.42.0) isn't published, so
  bots can't send `bot` yet.

- The call strip, with a held-open debug call (`HERMES_CALL=fake`), not a real one: it shows on the inbox and
  on Settings, both move down under it, Mute and End work from it, and a tap from Settings closes the sheet
  and opens the call's chat, where the full call bar shows and the strip doesn't. Not seen on a phone, iPad or
  Mac, or with a real call's waveform. Bot icon border Round and Square in the inbox and chat header.
- Fit Photo: only its saved square, by unit test (centered, dragged to an edge, zoomed). The screen itself and
  its gestures weren't seen before going to the phone.

- Quick start guide in the simulator: the card on the pairing screen, and the six levels from a first chore to
  a team, read top to bottom. Copy buttons and links weren't tapped. Not seen on a phone or iPad.
- Proxy sign-in in the simulator, through a local stand-in proxy in front of the live Mac: the sign-in sheet
  opened on launch, signing in loaded the inbox, and a relaunch reused the saved cookie with no login
  bounce. Not tried against a real Authelia, Authentik or Cloudflare Access, or on a phone.
- OIDC sign-in in the simulator through `scripts/fake-oidc-proxy.py` in oauth2-proxy style: the bare 401s
  raised the sign-in sheet, the provider's login, code exchange and session cookie worked, and the inbox
  loaded. Also before pairing: the address typed on Proxy Sign-In, sign-in, and back to pairing with the
  address filled in. Pairing itself through the proxy wasn't tried, since it needs a fresh setup code.
- Pairing with no code through the test OIDC proxy, in the simulator: sign-in at the proxy, the RS256 ID token
  passed on as a header, this tree's bridge on 8660 checked it against the provider's keys, and the app
  paired and loaded every bot through the proxy. Bridge tests cover the plain header with and without its
  secret, refused emails, and bad, expired, wrong-issuer and wrong-audience tokens. Not tried against a real
  proxy. Published as 0.35.0; the Mac's own bridge was still on 0.34.9 until the owner takes the update.
- Report a Problem in the simulator: the screen, the diagnostics preview (failed requests with bot names
  and ids taken out), the unit tests for path shapes, and the share-sheet fallback with no Mail account. The
  diagnostics file it made reached the support address by email (sent from Gmail, not from the app's
  Mail sheet). Mail on a phone and a real MetricKit crash report weren't tried; MetricKit hands reports over
  a day later on a real device. The Mac app builds.
- Hiding the inbox on the iPad simulator: hide and show from a chat and from the empty detail, the open
  conversation's highlight, and staying hidden after a relaunch. ⌃⌘S, the Mac window and a real iPad weren't
  tried.
- Through the test OIDC proxy in the simulator, after signing in: a bot's Next Up mini app loaded with
  its data, and a GPT-Live call connected to Listening (set up through the proxy, audio direct to OpenAI).
  Every request after the sign-in came back 200. Not tried on a phone or with a service-token proxy.
- Sign-in renewal in the simulator, with the test proxy on a 2-minute sliding session: after a request at
  about 70 seconds, a relaunch past the first cookie's expiry got through with nothing refused. The Share
  extension's proxy sign-in builds but wasn't tried: the simulator's unsigned builds can't share Keychain
  items with it. It needs a phone paired through a proxy.
- Card blocks in the simulator with `HERMES_CARD`: chips, metrics with trends, a sparkline, a headline, a list
  with symbols, progress and a table drew in a real chat. Kinds and `hermit_card_kind` are covered by the
  plugin tests (save, preview, fill, mine before shared, refusals); not yet run by a live bot, which needs a
  bridge publish.
- Card kinds live on 0.37.0, in a test Bot Chat: the bot saved `grocery-run` with real bindings and an `each`
  list, its preview showed, and a later card filled from it. Card calls live: a card with a button calling a
  made-up `mcp__hermit_test__ping`, tapped as the app sends it, was caught by the plugin, found in the history,
  sent to Hermes's registry ("Unknown tool"), and ended the turn with no model call. That run found that the
  app's end marker hid the call line, fixed in 0.37.1. On 0.37.1, with the owner's OK to test outside Family: in a separate,
  then archived, a bot's session, a button calling the real `mcp__notion__notion_search`, tapped as the
  app sends it (end marker included), ran in Notion in about 3 seconds with no model turn. The search's results
  aren't shown on the card yet (that's phase 3's `bind`).
  app's end marker hid the call line, fixed in 0.37.1. A real connector call isn't tried yet: the bot's Wispr
  Flow is configured but not connected, and test messages stay in Family.
- Card inputs in the simulator: text, number, choice, date and toggle drew natively, and the confirmation for
  a calling button listed the values entered ("title: Client dinner"). Not confirmed, so nothing was created.
  Plugin tests cover filling the call from inputs and showing a result. Live once 0.38.0 is published.
- Settings → Card designs in the simulator, against this tree's bridge on 8660: a bot's `grocery-run` listed,
  and its switch turned the design off and on in its file. Its preview wasn't shown, since it was saved before
  previews were kept (0.39.0 saves them).
- Cards that update in place: app tests cover a newer card with the same `id` taking the older one's place
  (same row, new state) when a chat loads and while it follows the transcript; plugin tests cover the id rules.
  Not yet sent by a live bot.
- First card designs saved on 2026-11-14 by running the plugin's `hermit_card_kind` locally for each bot:
  a morning brief, a deal update, a pipeline dashboard, a research brief, a deploy card, a spend card, a cash
  snapshot, a workout, a weekend plan and a controls card, one or two to a bot, and activities-due shared by
  every bot. Previews checked in the simulator. Bots learn
  about them from 0.40.0, and deal-update's inputs need 0.38.0 or later on the Mac.
- Live on 0.40.0 in a test Bot Chat: asked only "what's on this weekend", the bot used its saved
  weekend-plan design with real events, unprompted. A card sent with `id: trip-prep`, then updated twice with
  the same id, showed in the app as one card in its first place with the latest state. The bot first dropped
  `id` from a stale tool description; 0.40.1's guidance tells bots to look the tool up again.
- New Design in the simulator against the live 0.40.1 bridge: Card designs listed every bot's designs, and
  New Design opened a bot's chat with "Make me a card design for my sales pipeline…" waiting unsent. The
  `card-designs` skill and reading a design back are in 0.41.0; no bot has used them live yet.
- Tidings tips in the simulator against the live Mac: two tips above the real cards, and Remind Me Later took
  one away at once. Default-on was checked in the bridge tests; the live Mac already had Tidings on.
- Terminal approval against a test bridge with scratch state: a device was refused until it allowed itself as
  the first, a newly paired device couldn't allow itself or open the terminal, and opening a session logged
  and announced the device's name. The Devices switches and Ask for Face ID built, but weren't tapped through:
  the simulator has no device key and no Face ID enrolled.
- Touch in herdr, in the simulator against a test herdr session: a tap opened herdr's switch panel and closed
  it, and a swipe scrolled a pane back through its history. Not tried on the phone.
- Attach Image in the simulator, against a test bridge: a photo from the library reached the Mac's clipboard
  as a 120×120 PNG and Ctrl+V went to the session. Claude Code taking it as an attachment wasn't tried.
- herdr in the simulator, against a test bridge and a herdr test session: the connection opens herdr, its tab
  bar and switch panel draw, and a kitty image drawn in a herdr pane shows. Agent counts were read from the
  live herdr by the bridge (8 agents), but not seen on a card, since the test session had no agents.
- Terminal in the simulator, against this branch's bridge on a spare port with scratch state: a connection
  saved from the form, a shell on the Mac with typing and output, the key bar, closing the sheet, and the
  session coming back with its whole screen after the app relaunched. tmux attaching and outliving a closed
  client was checked against the bridge directly. SSH and Mosh to another machine, the phone, the Mac app's
  keyboard, and a device key weren't tested (the simulator used a debug switch in place of a device key).
- Archiving through Hermes, checked against the live Mac: an archived session leaves the session list, the
  bridge lists it, and unarchiving brings it back. The archive swipes and the Archived section built, but
  weren't tapped through in the simulator.
- Search against this branch's bridge on a spare port, signed in as one bot: results show where they
  were said, a result 1,280 messages back opens at that message, and one from another session opens that
  session. Not yet on the phone, and the live bridge needs publishing first.
- Session pills in Family against the live Mac: turning them on, opening a Telegram session, going back
  to the Bot Chat, and New. Sending in a picked session, archiving, and a notification tap that returns
  to the Bot Chat are untested, and so is anything on the phone. Archiving a pill worked in the simulator.
  Centering a short row of pills hasn't been checked yet: a bot's row is too long to fit. The More list
  and the top of a short chat clearing the pills were checked in the simulator.
- Editable mail cards and Google link icons
- Mail routes: dry run, account list, and rejection of bad input
- Inbox: pinned grid, counts, swipes and the caught-up hermit
- Waiting on You: every bot's cards in one view, answering there, and clearing a card the chat can't show
- Auto links for Linear, GitHub and addresses (live Family chat in the simulator)
- Calendar and Reminders cards, and the calendar choice screens (simulator calendars)
- Messages compose and thread cards (simulators can't send texts)
- The waiting-card rule, tray and jump, against a bot's real card
- Growth lines, memory peek, achievements and helper timelines, against live data
- Connectors list and starting Wispr Flow's sign-in, without finishing it
- Search, 0.07 seconds for 40 hits across all bots
- iPad split view on an iPad Pro simulator
- A notification tap no longer crashing (simulated push)
- Tidings settings: kinds, instructions, buttons, schedule and feedback, against a bridge run by hand
- Tidings: Open Calendar showing the event itself, Open Maps, and the tiers of button names when a row is tight
- Tidings: a closed card staying closed under a new key and a reworded title (bridge tests and a scratch run)
- The Tidings eval script, on the live log and on made-up answers
- Meeting invitation cards: editing, asking for a missing address, and Send against a bridge whose `gog`
  was replaced. No real invitation has gone out.
- File links from a chat, the Waiting view and Tidings
- The demo, walked in the simulator: Home with its summary strip, three chats, a streamed reply, Tidings,
  Waiting on You, a profile, Routines and Settings. Its other screens (Tools and skills, Connectors, Usage,
  Achievements, Connection, model picker, mini apps, bot files, search) pass their decoding tests but
  weren't looked at.
- The inbox summary: a real one written from two bots' chats in four seconds, the strip
  collapsed and open, and its settings saving to a bridge run by hand
- Where we left off: a real summary of the Family chat written by the live Tidings bot in five seconds,
  the card, expanding it, and play with the device's voice and the Mac's Kokoro voice (playback state
  only, since nobody can hear a simulator from here). The OpenAI voice has never run: no API key is saved.
- Calls on the Mac (bridge 0.34.0): the whole pipeline against the real oMLX models through a
  bridge on a spare port, with the caller's audio made by Hermes's voice. A turn takes 0.49 to 0.89 s on
  the bridge, and the greeting 1.9 s. In the simulator, Settings lists the services and models, and a call
  connected and the Mac greeted from a bot's chat. No one could talk to it, since this Mac has no
  microphone. 30 single requests to the 4B model were all handed over or answered correctly.
- Text size at all four settings, on Home, chat, Settings and Tidings
- The end of a streamed reply: one step, no blank frame, measured by recording the simulator's frames
- Polling: Home and an open chat no longer redrawn by an inbox poll that changed nothing

- Linux, in a Docker box (Ubuntu 24.04, arm64, Hermes 0.23.1): install through `hermes plugins install`,
  setup, the bridge as a systemd user service, about 25 routes called as the app would, faces, the
  plugin update path, and the bridge's 270 tests. The app in a simulator paired with the box through its
  proxy: Home listed its bot, Integrations said "your server" and left out Messages and Notes. Not tested:
  a real VPS, Tailscale on Linux, pairing by code, x86, push from Linux, or a bot answering there (the box
  has no model sign-in).

- Device keys, in the Linux box through its proxy: enrolling with a profile key, reaching Hermes's API
  through the bridge, listing, refusing profile keys once only device keys are allowed, and an address
  shut out after 21 wrong keys. The app in a simulator against the box: given its own key from Settings,
  then run with only that key (Hermes connected, live updates on), then Only these devices switched on and
  the shared key refused. Not tested: pairing by code with a device key, the share extension with one,
  a real phone, or streaming a reply through the bridge (the box has no model sign-in).

- The inbox's plugin update notice and its one Tidings offer, against a bridge run by hand with Tidings off:
  the notice with a made-up version, Update asking before it restarts anything, its close button, the offer,
  Set Up opening Tidings' settings, the offer staying gone after a relaunch, and the Tidings button opening
  settings while it's off. Update and Restart itself wasn't pressed, and no real newer plugin was published
  to raise the notice.

- Chat, first speed pass: the line about work elsewhere moved out of the chat screen, the transcript no
  longer walks its rows when nothing changed, and messages and calls are fetched together. In the simulator
  on the live Family chat a reply streamed and took its place, the line about work elsewhere showed after
  it, and typing behaved. Nothing was timed, so whether it's smoother is for a real phone to say.

- Chat, second speed pass: a finished reply is parsed and laid out before it reaches the transcript, only a
  reply that folds under its card is a row of its own kind, and the working line's shimmer is a sliding mask.
  In the simulator on the live Family chat a reply streamed and took its place, the shimmer looked as it
  did, and a reply after a card drew as an ordinary bubble with its file link. A folded reply wasn't found
  in that chat to look at. Nothing was timed.

- The end of a streamed reply, again: the jump is back in view and gone. Recording the simulator on main
  showed the reply leaving the screen for a frame and sliding back over 0.4 seconds whenever the reply was
  taller than a few lines, which #136 hadn't cured. The row that held the streamed reply reported its old
  height once more as the finished one arrived. With that refused, the bubble's bottom edge holds within a
  point through the swap, measured frame by frame on a reply with a heading and a list.
- Chat, third speed pass: a streaming reply's finished blocks aren't built again for each word, and list
  items and headings count as finished when their line ends. Fed a few letters at a time, five replies
  ended as the same blocks as parsing them whole (unit tests), and a list streamed in the simulator.

- Cards and other rows drawn by SwiftUI holding their height while scrolling. Logging every height
  correction on a scroll up and down a bot's chat in the simulator: before, one card was re-measured eight
  times between 692 and 754 points and a time row between 29 and 91; after, each row is measured once. The
  bottom of the chat, a card under the header and the keyboard coming up looked right afterwards.

- The keyboard pushing the messages up when the chat is scrolled back. At the end of the chat it already
  did. Scrolled up, the keyboard rose over the text. Recorded in the simulator: the gap between a bubble
  and the composer holds at 215 points in every frame as the keyboard rises.

- The Call Bot shortcut's hand-off, in the simulator with a launch setting standing in for Siri
  (`HERMES_SHORTCUT_CALL=<profile>`): from a cold start the bot's chat opened and the call connected and
  said Listening. Before a fix found on the way, a shortcut that started the app never opened its chat,
  which would have been true of Open Bot and Ask Bot too. Not tested: Siri or the Shortcuts app running
  it, a Home Screen shortcut, a locked phone, and CallKit's own screen, all of which need the real phone.

- Text size at Largest after pills and segmented pickers began following it: Settings and Tidings in the
  demo. The segments' text and the pills grew, and nothing overlapped. Other screens weren't looked at.
- Bridge 0.33.4's push clean-up, log times and Tidings take-back: bridge tests only (291 pass). Nothing
  ran against Apple or the live Mac.

- A card's field with the keyboard up, on a mail card shown with `HERMES_CARD` in the demo's Family chat:
  the composer, waiting tray and Dictate step aside while the field has the keyboard and come back when it
  goes, and tapping To with the chat scrolled back brings the card up so To sits under the header and Send
  above the keyboard. Before, the tray and composer covered everything below To. Send wasn't tapped.
  Invitation and Messages cards use the same path and weren't looked at.
- Tidings' buttons at all four text sizes in the demo: "Book the transfer" with Calendar and Maps shows
  their icons alone at Small, puts them on a line under it at Default and Large, and nothing is cut off.
- A reload after a reply asking for only the newest 60 rows (about 75 KB instead of 930 KB for Family),
  on the live Family chat in the simulator: the reply streamed and took its place, and the bottom of the
  bubble moved 2 pixels (under a point) at the swap. Joining the newest rows to the saved ones is covered
  by unit tests. Only the inbox's changed rows reloading, and Bot Chats looked up every five minutes,
  weren't watched or counted.
- A call's conversation model through Hermes itself (0.34.1), on six turns of one call with no audio:
  `claude-sonnet-5-5` took 0.8 to 2.3 s a turn against the local Qwen 4B's 0.2 to 0.7 s, handed over what
  needed the bot, and spoke the updates and the result. No call has been placed with an online model.
- The Voice settings' Speech card and longer model list (#170): never looked at on a screen. Against this
  Mac's settings the bridge reports `local-parakeet · parakeet-tdt-0.6b-v3` and `local-kokoro · af_heart`.
- Dictation engines (0.34.2), with no microphone on this Mac. They then heard nothing on the phone until the
  pause finder was fixed, so read this as what passed without a microphone:
  - Mac: `POST /dictation` on a spare-port bridge with generated speech, against the live Parakeet setup:
    0.11 to 0.15 s per stretch on the Mac (1.5 to 8 s of speech), 0.13 to 0.17 s round trip on the Mac
    itself, word for word. Refusals, the switch, device keys, the minute cap and the audio being deleted are
    bridge tests.
  - In the simulator, with `HERMES_DICTATION_FILE` playing a 23-second recording with three pauses through
    the real listener: the three stretches landed in order in the composer through that bridge, typing
    mid-dictation kept the typed words with the next stretch after them, Stop mid-sentence wrote out the
    part said so far, and with the bridge unreachable dictation stopped with "Can't reach your Mac, so
    dictation stopped." The same recording through Whisper Base, downloaded from the Dictation settings
    (progress, then In use), also landed in order.
  - Whisper downloads, setup, transcription and delete in `WhisperLiveTests`. In the simulator (CPU only,
    not a phone): Base 0.3 to 0.7 s a stretch, Small 1.0 to 1.8 s, Large v3 Turbo 4.6 to 6.4 s; downloads
    took 12 to 25 s each here. In the Mac app (Mac Catalyst, this Mac): Base 0.05 to 0.12 s, Large v3
    Turbo 0.55 to 0.87 s, so Whisper is offered on the Mac too. Every model got every word of the test
    sentences; they differ only in "9" or "9:00" and "two" or "2".

## Not tested yet

- Dictation on the phone beyond one quiet room: a noisy room, Whisper Small and Large v3 Turbo, memory,
  heat and battery, a download interrupted by leaving the app, and dictation during or around a call.
- Calls on "Hermes on your Mac" with AirPods or a route change mid-call (the listener restarts its engine,
  seen only at the start of a call), the typing sound under voice processing, an iPad, and the Mac app and
  the simulator, where the voice still isn't heard over and listening pauses while it speaks.
- The fix for the false "that didn't work" has no test of its own: it was seen gone on the owner's calls.
- A ChatGPT call since the call code was split into swappable voices (#169). Same code, moved, and no call
  placed on it since.
- The Notes and Read messages switches holding now that the Mac runs 0.33.5 or later. Flip Notes off and
  on once in the app so the Mac records it.

- The Mac's lock cover staying away while the window is only inactive, which needs the Mac app and the
  owner's Face ID or password setting.
- A bare file name staying plain text on a screen that doesn't know its bot. It builds, and wasn't looked at.
- A device with Calendar switched off under Integrations taking its events back from Tidings, on a real
  pair of devices.

- The end-of-reply jump on a real phone. Its cause was found and fixed in the simulator (see above), and
  the phone hasn't been watched since.
- Scrolling stats on the phone since the stability pass. No chat session has been logged by Hermit Dev on
  the current build, so there are no before-and-after numbers.
- A real meeting invitation sent from a card
- The inbox summary on a real phone, and over a day of real use: how often it rewrites, and whether the
  line is worth reading
- Where we left off on a real phone, and how it sounds in either voice
- ChatGPT's voice reading a summary. In the simulator the short call connects and takes the text, but this
  Mac has no microphone, the service gets no sound, and it never speaks. Only a real phone can show it.
- Tidings learning from thumbs over more than a handful of ratings, and a prompt change judged with
  `--replay` and `--holdout`
- A real email sent from a card, and a reply staying in its thread
- Allow and Deny, question choices and Reply from a locked phone's notification
- Routine pushes, starting with a bot's 7:00 AM brief
- Finishing a connector sign-in, and adding a built-in connector
- Call transcripts from a new call, saved and shown on another device
- The speaker button on a real call, and switching back to AirPods
- The Dynamic Island's compact view after the small-face fix
- Google links opening the Gmail, Calendar and Docs apps, and the right Gmail account
- Notes with its switch on
- Calls on an OpenAI API key, and that service's voices
- Any call on the Mac's or Apple's service with a real voice: where a sentence is judged to end, the
  0.8-second wait, tap to interrupt, whether the call ever hears itself or the typing sound, the speaker
  and AirPods, and how the whole turn feels. This Mac has no microphone, so only the phone can show them.
- Apple's service at all: its on-device model, the delegate tool and SpeechAnalyzer have only been built
  and unit-tested with a stand-in brain. The simulator reports the model available but not
  `SpeechTranscriber`, so Settings greys the service out there.
- GPT-Live calls since the voice was made swappable. The code path is the same, moved into `LiveVoice`,
  but no call has been placed on it since.
- The Mac app updating itself in place to the next release
- Mac keyboard shortcuts, which need the owner's hands
- Dark and tinted Home Screen icons
- Notifications on the Mac
- The inbox widget and the Open Bot, Ask Bot and Call Bot shortcuts on a real phone

## Known issues

- Notes or Read messages switching themselves off: fixed in bridge 0.33.5, which the Mac now runs, and in
  Hermit Dev. The TestFlight and Mac copies (build 21) still send all their switches, and the bridge now
  ignores what they only repeat. Bridge tests only; the owner hasn't confirmed Notes stays on.
- Hermes has marked `ollama-cloud` unhealthy for a payment or credit error (seen 2026-11-12), and answers
  for `glm-5.3-flash` came from a fallback without saying so. Seven bots are set to that model. The
  owner's to check; nothing in Hermit is wrong.
- A session started outside `~/Developer/hermit` doesn't load the repo's permission rules, and auto mode
  then refuses `gh pr merge` as merging without review. Start in the repo, and keep the merge a command
  of its own.
- The chat's waiting tray cuts off its third button, as Tidings' row did before #168. At Large and Largest
  text, Tidings' footer shortens "Chat about this" and long bot names.
- A chat older than the Mac's newest 500 messages can't be reached in the app.

- Four of the seven registered devices were refused on every push. The Mac's bridge now removes one after
  three refusals in a row. Not checked since: read `devices.json` and the log's push lines.
- An unexplained shift of about a point in the chat roughly 14 seconds after a reply, seen once in a
  simulator recording. Two more recordings on 2026-11-11, of the 40 and 55 seconds after a reply, showed
  nothing in the chat move, only the clock. Left until it's seen again.
- The growing block of a streaming reply is still laid out again on every tick. Laying out a paragraph of
  200 to 2,400 letters takes 0.2 to 0.6 ms on this Mac, against a frame of 8 to 16, so it was left alone.
- Opening a chat for the first time since launch still downloads its whole transcript (the Mac's newest
  500 rows, about 930 KB for Family). Later reloads ask for the newest 60.
- Mail cards send no attachments.
- The owner's personal Gmail isn't signed in to `gog`, so it can't be chosen as From.
- `devices.json` still holds two registrations for one install from before 0.33.4. The older one goes
  when Apple refuses it, or when that copy of the app next registers.
- Something started a second copy of the bridge with Hermes' runtime Python, which lacks `jwt`, and it
  failed 12 times on 2026-11-07. It stopped by itself, and the source wasn't found.
- A routine that posts to another channel, such as a Telegram group, and not to the bot's Bot Chat never
  reaches Hermit.
- Old imported copies of some Bot Chats sit in other profiles' databases (two of them here). The bridge
  prefers the copy titled Bot Chat, so they're harmless, but they could be cleaned up.
- A Mac that also runs other projects' test suites slows both: under heavy load the simulator and the bridge both
  slow down. Check the load before blaming the app for rough streaming or scrolling.

## Backlog

- Calls: start one from a locked phone, and support Siri's own "Call Family in Hermit"
- Cards: remember measured heights between launches, so a card isn't guessed at 300 points on first sight
- Scroll stats: cover streaming, the swap at the end of a reply and the keyboard, and get a phone baseline
- Linux: a fence for mini app servers, per-device keys and rate limits before recommending a public
  address, and setup offering Cloudflare Tunnel or a Caddy address beside Tailscale
- Tidings: a different rule for a card marked done than for one dismissed
- Tidings: Call or Message a person from a card, and open a draft in Mail
- Reschedule or cancel a sent invitation from its card
- Streaming: lay out only the new text each tick
- Load a long transcript in pages
- Pin or save messages
- Focus filters, such as Work showing only work bots
- Voice preview in the voice pickers
- Group chat upgrades: streaming, attachments and cards
- An approval menu on mail cards: Allow recipient, Needs approval, Disable drafts
- Bot configuration design, which still has three unanswered questions
- A Mac build in CI
