# Hermit

**Your agents come to you.** Most AI waits for you to ask. Hermit brings your
[Hermes](https://github.com/NousResearch/hermes-agent) agents to you: what they noticed, what they need you to
decide, and a way to act on it in one tap. It's a native app for iPhone, iPad and Mac.

- **Insights: they notice.** Say what matters in your own words, and your agents look out for it in the chats,
  calendars, mail and apps you choose. (Watch guide, Tidings, Morning brief)
- **Information: they bring it to you.** What they find arrives as a card made for the subject, not a wall of
  text. Ask a bot to design your own for anything you check often. (Cards, Card designs)
- **Decisions: they wait for you.** When something needs you, it stays in Waiting on You until you deal with
  it, on every device.
- **Actions: you finish it.** Send, accept or update right from the card, the Lock Screen or a notification.

A customer writes back unhappy. Hermit notices, shows you what they said with a reply drafted, and keeps it
waiting until you tap Send.

Around that is a full client: a messages-style inbox with a bot for each Hermes profile, streaming replies,
group chats, phone calls, Live Activities, widgets, projects, a shared bot browser and your Mac's screen.

The app talks to your own Hermes install over Tailscale. There's no hosted backend, and nothing is
reachable from the public internet.

The app is called Hermit. The agent it talks to is still Hermes. The icon has light, dark and tinted
versions in the asset catalog, and iOS picks one from your Home Screen setting.

## Contents

- [Features](#features)
- [How it works](#how-it-works)
- [Requirements](#requirements)
- [Setup](#setup)
- [The hermes-cards plugin](#the-hermes-cards-plugin)
- [The Mac bridge](#the-mac-bridge)
- [Project layout](#project-layout)
- [Security and privacy](#security-and-privacy)
- [Known limits](#known-limits)
- [Development](#development)
- [Troubleshooting](#troubleshooting)

More reference material:

- [CLAUDE.md](CLAUDE.md): working notes for coding sessions, with commands, deploy steps and rules
- [docs/ENGINEERING.md](docs/ENGINEERING.md): why things are built this way, and the traps already hit
- [docs/STATUS.md](docs/STATUS.md): what has been confirmed on a real phone, what hasn't, and the backlog
- [docs/VOICE.md](docs/VOICE.md): how phone calls work

## Features

### iPad and Mac

A wide window has places on the left (Chats, Waiting on You, Tidings, Projects and Routines, with ⌘1 to
⌘5). Chats and Projects show their list in the middle and what you opened on the right: a chat, or a
project's or area's page. Waiting on You, Tidings and Routines are pages of their own and take the whole
width; a chat opened from one opens in Chats. Settings, More and New sit at the top of the places. Drag the
places away on the Mac, or use iPad in portrait or a narrower window, and the page's title becomes a menu
of places, with a button to bring the column back. On the Mac, right-click a chat for Pin, Mute, Hide and
the rest; swiping is iPhone and iPad only.

The conversation you have open is highlighted in the list. The button at the chat's top left hides the
inbox for a full-width chat and brings it back (also ⌃⌘S), and Hermit remembers which you chose.

Hermit runs on iPad and as a native Mac app, from the same code. On wide screens the inbox stays on the left
and the open chat sits beside it, like Messages, with chat text kept to a readable width. On the Mac the
window has no title bar over the chat, Return sends (Shift-Return starts a new line, and Command-Return
always sends), Esc closes whatever is open on top, and calls use the Mac's microphone. The Mac has no Live
Activities or text-message compose sheet, so those are iPhone and iPad only. Build the Mac app with the
Mac Catalyst destination in Xcode, or:

```bash
xcodebuild -project Hermit.xcodeproj -scheme Hermit -destination 'platform=macOS,variant=Mac Catalyst' \
  -derivedDataPath build/tests -allowProvisioningUpdates -allowProvisioningDeviceRegistration build
```

**Mac updates:** the Mac app checks `mac.json` on the public `hermit-bridge` repo, so it finds updates with
no pairing and from any Mac. **Update** downloads the disk image, checks it against the published
fingerprint, the developer's signature and Apple's notarization, waits for Hermit to quit, swaps the new copy in and opens it. If
the copy can't be replaced where it is, the disk image opens for you to drag Hermit across.

### Inbox

Every paired Hermes profile is a bot in one list with your group chats, sorted by latest activity. The
top has Settings, **Your Bots** (routines, tools and skills, connectors and usage) and **+** for a new bot,
side chat or group. On an iPhone, a bar at the bottom moves between **Chats**, **Projects**, **Waiting on You** and
**Tidings** (Projects and Tidings while they're on), with Search at its end. On iOS 26 and later it's the
system's own tab bar.

- Search shows when messages are loading, offers Retry after a failure, and says No matches only after
  a successful search with neither matching chats nor messages. The clear button resets the query.
- **Search:** typing in Search also finds messages in every bot's Bot Chat and its other sessions (not routine
  runs), with the matches in bold. Each result says where it was said, like "Bot Chat" or "Telegram · Trip
  plan". Tap one to open that session at that message, however far back it is.
- **Pinned:** pinned bots and groups sit in a grid of large faces at the top. A ring shows a bot that's
  working, and a red ring shows one that needs you.
- **Unread:** rows and pinned faces show a count in the bot's color, and the app icon shows the total.
  Counts live on the Mac, so they survive a reinstall. Groups show a dot, tracked on the phone.
- **Live status:** a row shows "Working" while a bot is busy. What needs you replaces the latest message:
  "Needs your OK", "Waiting on your answer" or "Draft ready".
- **Waiting on You:** its place in the bar carries a count and shows every waiting card from every bot in one view, as
  described under [Waiting on you](#waiting-on-you).
- **Swipe:** swipe right for read or unread. Swipe left for pin, mute and hide. Long-press has the same
  actions, plus customize and remove. Mute can be for an hour, until tomorrow morning, or until you unmute.
- **Hidden:** hidden chats move to a section at the bottom.
- **Inbox summary:** a thin strip above the bar says, in one line, what matters across your
  bots: what's waiting on you first, then what got done. Tap it for the whole summary, a play button and a
  way to ask for a new one. It's off until you switch it on in **Settings → Summaries**, where you also
  choose which chats it reads and whether it's told what's waiting on you. Until you choose, it reads the
  chats Tidings reads.
- **Widgets:** the inbox widget shows what's waiting on you and unread counts, on the Home Screen and Lock
  Screen, with Allow and Deny beside an approval at medium size. **Bots** shows your bots as faces, each in a
  ring: red when it needs you, an open arc in its color while it works, a count when it has something new.
  **A Bot** is one bot you pick, with a microphone button that opens its chat already listening and a phone
  button that calls it. In CarPlay only **Bots** is offered as made for the car. The others show message words, or mostly
  open the app, which can't open there. You can still add them in iPhone's CarPlay settings, and they then show what
  they show on the Home Screen.
- **Pinned cards:** touch and hold a card in a chat and choose **Pin to Home Screen**, then add the **Pinned
  Card** widget and pick it. The widget shows the card's heading, status, a progress bar and up to six values.
  When the bot sends a newer version of that card, the widget changes with it the next time Hermit loads that
  chat. A bot gives a card it means to update an `id`; a card without one is matched by its title.
- **Controls:** **Ask a Bot** and **Call a Bot** go in Control Center, on the Lock Screen's corners and on the
  Action button. Each is for a bot you pick, and opens its chat listening or calling.
- **With Hermit's Face ID lock on,** the widgets say only that Hermit is locked, a Live Activity says that something is
  working or needs you without who or what, and the controls lose their bot's name but still open it. A notification says
  only that something came in, with no bot, words or buttons, on the phone and so on a watch that mirrors it. Tapping it
  still opens the right chat once Hermit is unlocked. Turning the lock on clears the notifications already showing, and
  turning it off brings names and words back for new ones. A bot's call rings
  as Hermit, and answering it reaches the right bot.

### Chat

Main bots use their canonical **Bot Chat**, the same permanent conversation Hermes Desktop shows, so
history carries across surfaces. An open chat also picks up new messages from other surfaces.

- **Streaming:** replies reveal a word at a time at a steady pace, because tokens reach the phone in
  bursts. New words fade in, the chat glides down as lines are added, and half-typed bold, code and links
  stay tidy until they're complete.
- **Quiet activity:** there are no tool names. The bot's face sits beside a short phrase, which rotates
  until the first step, then describes the work in plain language, such as "Checking emails against
  Notion". Apple's on-device model writes those lines, with plain phrases as the fallback.
- **Scrolling:** the view stays pinned to new text until you drag away, and re-pins when you return to
  the bottom, tap the chevron or send.
- **Colors:** your bubbles and the main action button take the color of the bot's face, and text flips
  dark or light to stay readable.
- **Drag and drop (Mac):** drop pictures and files anywhere on a chat to attach them, up to 25 MB each. Dropped words
  and links go in the message box.
- **Messages:** long-press to copy, share, read aloud, or edit and resend. Drag a message left to reply to
  it. What you send while a bot is working queues, steers the turn or interrupts it, as chosen in Settings.
- **Links:** each link shows the linked app's real icon inline, and Gmail, Calendar and Docs links show
  the Google mark. The app also links what agents leave plain: `owner/repo#123` for GitHub, your own
  identifiers such as Linear issue IDs, and pasted addresses, which get a short name. Google links open in
  Gmail, Calendar, Docs, Sheets, Slides or Drive if installed, and in the browser if not.
- **Files:** a document or image a bot names, by path or just by name, is a link that opens the file from
  the bot's folder on the Mac. It works wherever bot text shows, and **Settings → Integrations → Files**
  turns it off.
- **Pictures:** a picture a bot sends shows in its message: a screenshot, a chart, a GIF. One picture keeps
  its shape, several make a grid, and a GIF plays. Tap one and it grows out of its place to full screen: swipe through the message's
  pictures, pinch or double-tap to zoom, pull down to close, and save or share it. A long screenshot opens as
  wide as the screen and scrolls. A bot
  sends a picture by writing `MEDIA:` and the file's path, by naming an image file, or with a markdown image
  (`![chart](https://…)`). Pictures from the Mac come from the bot's own folder, like file links, and one
  from anywhere else shows as a line with its name. A web picture whose address looks like it carries text,
  such as a long string after the `?`, waits for a tap, which also allows that site from then on. **Settings → Features → Images in chat** turns it off,
  and the text reads as the bot wrote it. Video isn't shown yet.
- **Tables:** markdown tables render as tables, and scroll sideways when wide.
- **Code:** code blocks wrap long lines, with wrapped parts indented, and copy with the button in their corner.
  A tap on inline code copies it, as in Telegram.
- **All Conversations:** browse and search everything a profile has done on any surface, read-only.
- **Sessions:** turn on Sessions in a chat's ⋯ menu for a row of pills under the status bar: the bot's face
  for its Bot Chat, the three most recent sessions, New, and More. Tap one to continue that session right
  there. More opens every session, with archived ones at the bottom. Long-press a pill or swipe a row to
  archive it. Archiving uses Hermes's own flag, so Desktop and your other devices see it too. Routine runs
  aren't listed, but All Conversations still has them. With the row hidden, Back to Bot Chat is in the ⋯ menu. You can switch while a bot is answering, once the
  Mac has the message: the reply finishes in its own session, which shows it working until then.
- **Editable:** name, description and face. Choose from 10 Hermes silhouettes, shuffle for new faces, or
  use a photo. These save to Hermes itself, in the files Desktop uses.
- **Model:** switch it from the profile, as described under [Models](#models).
- **Read-only:** everything else, so a mistake on the phone can't break a live bot.

### Approvals and Stop

When a bot needs permission, an approval card shows the exact command in plain language, with Allow, Deny
and choices such as "Allow for This Chat". When a bot asks to schedule several jobs at once, the card lists them with when
each runs, and you can leave any of them out before you allow the rest. The bridge watches every phone-started turn, so if you've left
the app you get a "Needs your OK" push, and the card is waiting when you open the chat. Stop cancels the
running turn in Hermes, including a command already in progress.

### Models

Tap **Model** in a bot's profile to switch it, or **Default model** in Settings to change Hermes Core and
optionally every bot. The picker lists the models your bots and fallbacks actually use, with a link to show more from your
signed-in providers. Non-chat models are always hidden. Changes use
Hermes's own editor, so its warning for expensive models or data-policy concerns still appears first.
The next turn uses the new model. Each chat header shows the current model and how full its context
window is, and the readout turns red at 85%.

### Notifications

A finished Bot Chat reply sends a push that shows the bot's face, using the same message style as iOS
Messages. Tapping it opens that bot. A routine that keeps running posts to its chat without an alert,
unless its result asks you to choose something. Turn alerts on for any routine in **Settings → Notifications**. The
morning brief, and a check with an end that you asked a bot for, do alert. Silent replies never alert, chats you
have open don't alert, and each bot can be muted. The app tells the Mac which chat is on screen, so
a reply you're watching doesn't also buzz, and a locked phone always gets the push.

### Live Activities

When you send a message, the bot appears on the Lock Screen and in the Dynamic Island with its face, what
it's doing in plain words, and a timer. It keeps updating over push even if you close the app. Under the
status, small icons trail the steps it has taken so far. A step that calls one of the bot's connectors shows
that connector's own icon, and one that opens or reads a web page shows that site's, here and beside the step in
the chat. When the job is done it disappears, and the reply
arrives as a notification.

When a bot needs your OK to run something, the activity shows what it wants to do with **Allow** and **Deny**,
on the Lock Screen and in the expanded Dynamic Island. The phone has to be unlocked for either to count. The
medium inbox widget has the same two buttons beside a bot that's waiting on an approval. A question that needs
typing, a list of jobs to choose from, or anything about a private project has no buttons and opens the chat.

On an Apple Watch's Smart Stack, and on CarPlay's Dashboard with iOS 26 or later, the activity is small: the bot's face
and name, one step or **Needs you** or **Done**, and the timer. It never shows what was asked, and has no Allow or Deny.

A turn you start away from the open app gets one too: a reply typed on a notification, an answer from the Lock
Screen, a shortcut. The Mac starts it by push, and only on devices where Live Activities are on. A routine's
own run doesn't show one yet.

### Waiting on you

A card that asks something, such as a question, an approval-style choice or a draft, is a durable decision.
It stays available until answered, dismissed or superseded, even when Hermes compacts the conversation.
Older cards retain their seven-day waiting policy. Messages after a decision do not count as answers.
An information card never waits, whatever buttons it has: they're offers.
Open decisions sit in a tray just above the composer, so you can answer from there wherever the card is in
the chat. Tap the title to jump to the card, the chevron to collapse its choices, and "1 of 2" to see the
next one. Long choices open under **Choose an option**, in a readable list. Drafts show **Review**,
which jumps to the card. Tap **×**, then **Mark as not needed** to dismiss the request. In **Settings → Cards**, turn off
**Confirm before dismissing** for one-tap dismissal on this device. Confirmation is on by default.

**Say why…**, beside **Mark as not needed**, keeps your reason with the card, and its bot is told so it doesn't ask the same
again. Hold **×** for it when confirmation is off. It's always optional. Cards say why too: "Changed today: Dana moved the date" when a bot revises one, with
earlier changes a tap away, and "Replaced yesterday: …" with **See the new card** when another took its place.

When none of a card's choices is right, a question card has **Something else** under its options, and a
card with buttons has a speech-bubble button beside them (**Chat about this**). Either one quotes the card above the composer,
as swiping on a message does, so you can say what you'd rather. In Waiting on You and on project pages, it
opens the card's chat with the card quoted.

**Waiting on You**, in the bar at the bottom of Home, lists every bot's waiting cards in one view. A choice
is answered right there and the bot carries on in its own chat, tapping a card opens its chat at that card,
and **×** clears one after confirmation (unless disabled in Settings), including a card too far back for the view to show. Home, the tray and this view use
the same rule, and the Mac keeps the answered and dismissed cards, so every device agrees.

Ask a bot to check back, such as "tell me if Dana hasn't replied by Thursday", and it sets up a routine for it in the same
reply, whose result comes to its chat and your phone. It shouldn't promise a check it hasn't set up.

A card can be for a later day. The bot says which when it sends one, such as a follow-up agreed for January 4, and the
clock on a card puts any card off to a day you pick. Until 7:00 that morning it sits under **Upcoming**, at the end of
the page, with no count. Then it joins the rest, and one notification says what came due. The clock on an upcoming card
changes its day or shows it now. A card past its day says how long it's been overdue. Cards without a day ask at once.

### Clearing cards fast

A tap on a card never waits for a busy bot. While it works, a card from its current turn steers that turn, a
simple choice (yes, no, an option, Approve, Skip) is queued for when it's free, and a button that asks for work,
such as Draft reply or Add to CRM, runs in a short helper session of its own and reports back: the card shows
how it went, and the bot gets one summary when the helpers are done. Up to four run at once per bot, and taps
about the same project take turns. **Settings → Cards → Card helpers** turns helpers off; a bot can keep
a button to its own chat with `solo: false`.

### Decisions in notifications

Notifications carry the buttons. An approval has **Allow** and **Deny**, which need the phone unlocked, except one that
lists several jobs, which opens the chat. A
reply that ends on a question card has its choices, up to three. Every reply has **Reply**, so you can
answer without opening the app. A card you've answered anywhere shows as Answered in the chat. iOS only lets
the app start one while it's open, so turns started elsewhere don't appear.

### Calendar and Reminders

A Calendar card shows the event with a date tile, its time and place, and any events it overlaps if Hermit
can read your calendar. **Add to Calendar** saves it to your default calendar. A Reminders card is a
checklist: **Add to Reminders** saves the items, and then you tick them off right in the card. Both use iOS
directly, so they sync through iCloud, and a card never adds the same thing twice. If an event with the same
title and start already exists, for example because a bot added it on the Mac, the card uses that one.

Every card shows which calendar or list it will use, and you can change it before adding. It picks, in
order: your choice on the card, a calendar the bot named if you have one by that name, the bot's own
setting in its profile, your default in **Settings → Integrations**, then iOS's default. Integrations also
sets which calendars count when checking for clashes.

**Meeting invitations.** Apple's calendar can't add guests, so a Calendar card with guests is sent through
Google Calendar on the Mac. The card shows the title, time, place, guests, a Meet link switch and the
Google account, all editable. A guest the bot only knows by name is asked for by address before **Send
invites** appears. Send creates the event and Google emails the invitations, once per card, and the bot is
told afterwards. **Settings → Integrations → Meeting invitations** turns the card back into the plain Add
to Calendar one.

### Projects (preview)

**Areas** come first once you set them up (**Sort projects into areas** at the bottom of Projects). An area is a
part of your life or work, described in plain words: what it's about, where its truth lives (Notion, Gmail,
Linear…), what a project is there, its stages, its bots, and two rules: whether bots may add projects without
asking, and how many days without anything new before a project goes Quiet by itself. Projects opens on your
areas, each with a one-line **pulse** and how many things wait on you; an area with nothing in it yet is listed last, dimmed.
An area's page shows its projects by stage, then its pulse: cards from its bots that aren't about any project,
such as digests and cost reports, newest first, repeats shown once. Hold a pulse card to make it a project.

With areas, cards attach to projects but never make one. Bots **suggest** new areas and projects, merges,
archives and moves (`hermit_project` with `propose`), and a subject bots keep naming (three cards in two weeks)
is suggested too. Suggestions sit at the top with **Add**, **Rename**, **More** (another area, or merge into a
project) and **Not this**, which is remembered. Bots keep each project's stage from its source
(`hermit_project` with `stage`), and one closed in its source is suggested for archiving. A project's page has
an area and stage menu.

**Bots set up your workspace:** a bot can design a whole area (what a project there is, its stages, which ones mean it's
over, what's worth raising, its apps and connectors, its symbol and color) or a project (what done looks like, its day,
its dashboard), and is told to when work has outgrown its setup, without waiting to be asked. The `area-design` and
`project-design` skills teach it what makes a good one: what leads each page, which dashboard or visual answers which
question, and what evidence it needs. An area's own bots fill in its projects' blanks at once. A new area, a new project, and a change
to anything you set or took off wait on Projects for one tap, with every line shown and what it says now. Bots never set which bots
work in an area, whether they add projects, or whether they prepare work.

**Set up my workspace:** tap it in Get more from Hermit, or ask a bot to. It looks over your bots, connectors, routines,
areas, projects and Hermit's features, asks up to three questions, then shows one card of suggestions, each with a switch.
It does only the ones you leave on, tells you where to go for the ones only you can do, and doesn't raise the rest again.
Bots can't use it to widen what they can reach. `hermes hermit checkup` prints the same report in a terminal and changes
nothing (`--all` includes what you turned down, `--json` gives all of it).

**Found in your chats:** choose which bots' chats may be read (the offer on Projects, or **Settings → Features → Find
projects**), and once a day Sonnet, through Hermes, reads the last 45 days of them and their cards for efforts that
run across chats, whether or not they have a record anywhere. It's off until you choose, and it only suggests: a new
project with where it was said, or a merge of two you have that look the same. Every project in every area is compared
first, with archived ones and ones you turned down, so what belongs to a project you have joins it instead. A project
you add starts with its cards, what done looks like, and **In your chats**, the lines that led to it.

Project and area pages open with **Waiting on you**: the real cards, full size, one at a time, swiped
sideways with a count ("2 of 7"). A draft can be edited and sent, a choice answered, right there. A card from one
of a bot's routine chats runs through the Mac for that chat, as a card helper, and the bot hears how it went;
one that can't opens its chat at the card.

**Connectors as sources:** an area can name connectors its bots have, such as Wispr Flow's meeting transcripts
(area editor → Connectors, listed from the bots' own connectors). A bot in the area searches them for each live
project every six hours by day, and when a page is opened if it's been half an hour, attaching what it finds as
sources with what was said. The project's brief reads them with its cards and mail. Bots preparing work or
asked about a project are told where the area lives.

**Email and your calendar on a project page:** the page reads your Gmail only while **Mail** is on in Watching, and looks
for clashes and free times only while **Google Calendar** is. With Mail off, the brief is written from cards and
connectors, doesn't guess whether anyone replied, and the page says so in one line with a way to turn it on. What was
already prepared stays, and an email notice on the page waits for you to tap **Read the email**. Bots looking into the
project are told to leave your email or calendar alone, but a bot's own tools aren't blocked. If Mail is on and couldn't be read, the page says that instead.

**Finished stages and what's worth raising:** in the area editor you can pick the stages that mean a project is over,
in your own words and any language, and write a few lines on what to bring up, such as "Once a trip is over, only raise
refunds and receipts." Until you pick, Hermit judges from each project's stage and what the area is about. A finished
project's next date is hidden and it's offered for archiving, but a follow-up with its own date still comes up on its
day. You can ask a bot to change those lines (`hermit_project` with `raising`); the editor says which one did, with
**Undo**. They only guide what's listed, and nothing is sent or changed without your OK.

**Next up:** in areas with a source of truth, Projects opens with what's due: today, what's late, then the next
seven days, across areas, with the next step from its row. The area's page lists its projects by next date too, and
a next date keeps a project out of Quiet until it has been past for the area's quiet days. Each has a setting in the
area editor: **Show its dates in Next up**, **Sort projects by** (next date, stage or recent activity) and **Quiet
counts from** (cards and dates, or cards only). Without a source of truth nothing changes.

**Asking a bot from a page:** the speech-bubble button on a project or area page sends what you type to the bot
you pick, in its Bot Chat, with the project or area, its record and where it lives. The bot's cards about it carry
its subject, so they come back to the page.

**Prepared work:** in an area with **Prepare drafts and updates** on (area editor), what's open on your side
of each project is made ready by its bot in its main chat: a mail draft with Send, a CRM change showing the old
and new values with Approve, an invite, or a question. An item with a date waits until the morning of that day ("in
January" is January 1), and is prepared again if its date moves later. One that can't be done until something happens, such as
a contract being signed, shows what it **waits on** and is prepared once that has happened. Anything else is prepared when it comes up. Each open item is otherwise
prepared once, however later briefs word it, and again only when something newer changes it. A draft you turned down stays down
until then too. Nothing is prepared at night, ten a day per area at most, and nothing is sent until you tap. **Settings → Features → Prepared work** turns it off
everywhere.

**Working through a deck:** taps on project and area pages never wait. A card from a loaded chat goes the way
the inbox sends it (apart in a helper, or queued or steering while the bot is busy); one from a routine's chat runs
as a card helper. The card leaves, and a strip under the deck shows each one: working, done, sent, or **Needs you**
with **Finish**, which opens the card. The **×** on any deck card dismisses it as not needed, everywhere, using the same confirmation setting. A helper that ends needing you, or fails, sends a notification. What you
chose is kept on the Mac, so the card shows it answered in its own chat too.

**Mail notices, ready to act on:** in the deck, a card that only says someone wrote ("Dana Reyes wrote back")
becomes the email itself: who, the subject, what they want in one sentence, and **Show the whole email**. Under it
is your reply, drafted in your voice, with **Edit** and **Send** (sent from the Mac, as a reply in the thread), or
"No reply needed" and why (a survey, a bulk pitch, a confirmation), with **Not needed** first. Send stays off while
the draft has a [gap] for you to fill. With prepared work on, the waiting ones are read and drafted ahead, by day.

[docs/AREAS-GUIDE.md](docs/AREAS-GUIDE.md) is the user guide for areas, projects and sources of truth.

**Source of truth:** an area can name where its projects' truth is kept, such as **Notion CRM**, and the bot that
reads it (**Read by**, in the area editor). Then a project's stage, dates and next step are copied from its row
there and never guessed: the page leads with the row (**Open** goes to it), with when it was read. The bot reads the
rows out of sight every six hours by day, and when you open a page whose row is older. **Update**, or pulling the
page down, reads the row, the area's connectors and the mail again right then. Tap a field to change it: the bot
changes the row and reads it back, and only then does the page show it. When newer mail or cards show the row is out of date (a demo booked, a reply
in), the page shows **Notion CRM is behind** with the old and new values and **Update**, **Edit** or **Not this**, and with prepared work on, the bot that
keeps the record prepares each change as a card to approve; after you approve, it reads the row again.

An area opens as one drawer: a project inside it opens in place with **‹ Area** to go back, never another drawer
on top. Chips say where they lead (↗ to Gmail, › to a chat).

A project's page opens with one sentence on where it stands, then a **dashboard** that fits the project: a countdown
with a **checklist** of its parts, a **trend** toward a goal with this week's sessions, an **itinerary** with its gaps
and budget, or a few **figures**. A project with a record shows the record there, with how far along its stages it is.
Hermit picks the kind, and **•••** → **Dashboard** changes or hides it. Tap a part's ring to say it's done, or **Log
today** to add to a trend. Tap a part or a leg to see the mail, chat or card it came from: a number or date that isn't
there is left out, and with too little to go on there's no dashboard. Then come the cards waiting on you, what's **Still
open** (yours with a solid ring, what you're waiting on dashed), and one row, **Everything behind this**, that unfolds to the
facts, sources, chats and cards. The bar at the bottom asks a bot about the project. The Mac writes the page
from the project's cards and its people's recent mail, with mail as the record of what happened, so a video
a card asked for doesn't stay "owed" once you've sent it. An item that can't be tied to evidence isn't shown.
Mail you're only copied on never waits, and a notice gives way to newer mail in its thread. Tapping a ring marks
an item **Done**, and holding one offers **This is wrong**; the next brief knows, and the Mac keeps count. Separately, every few minutes the
Mac checks waiting cards against Gmail: a "wrote back" card you've replied to, or a draft you've sent, stops
waiting everywhere.

Every project's page leads with a **next step**: what to do now and why, with a button that does it and other ways to go
below. When a project is over, that step is to archive it. A bot asked to prepare something brings back a card, and nothing
is sent until you approve it. **Settings → Features → Next steps** turns it off.

**Decide** puts to you what only you can settle, one question at a time. Where your mail, cards or notes point to an
answer it's marked **Suggested**, with why; **Something else** takes your own words. **Ready for your OK** has emails
written in your voice and time found on your own calendar for what's still open. Read one, change its words, then
**Send** or **Add**: nothing goes out until you tap, each goes once, and one with a [gap] can't be sent. An answer
writes the drafts again. Areas with **Prepare drafts and updates** on get their bots' cards instead, and
**Settings → Features → Prepared work** turns both off.

Pages of projects in Focus and Active are read again each morning, and by day within a few hours of a new card or
answer, so they're ready before you open them. With nothing new, no model is asked. **Settings → Features → Refresh
project pages** turns it off. A project about your own health, money or family starts **private**, with a lock by its
name: notifications and widgets say only that something private came in. **•••** → **Keep off the Lock Screen**
changes that for any project.

Without areas, Projects works as before:

Turn on **Settings → Features → Projects** and Home gets a **Chats | Projects** switch. Projects lists
every project: Focus first in your order, then Active, with Quiet and Archived folded away. Each row shows
the bots involved, its cards and Kanban tasks, and a red count for what waits on you. Swipe right to focus,
left to quiet or archive, and long-press to rename, merge into another, move within Focus or forget one
(its cards stay in their chats). **New project**, there or under **+**, starts one yourself: write
two words or a whole brief. If you already have it, you're offered that one first. Otherwise its page opens and fills in:
the chats you chose for finding projects are read, then a bot looks through the mail, calendar, files and connectors it
can reach, attaching what it finds and changing nothing. **Decide** then asks at most three things it couldn't
find. Accepting a suggestion sets its page up the same way. A project without a record can have a due date of its own. Projects come from the subjects bots
put on cards, and each project you shape is mirrored into the Hermes Projects of the bots working on it, so
it shows in Hermes Desktop and a Kanban board can be bound to it. Hermit never moves a chat into a project.
Kanban tasks whose tenant is the project's name show on its page.

A project's page has **Sources**, grouped by app: where its truth lives outside Hermit, usually across
several apps at once. The links on its cards gather by
themselves (Gmail threads, Linear issues, Drive files, websites), with their calendar events and reminders.
Bots attach others with the `hermit_project` tool and mark the ones that hold the truth as key, each with up
to six fields: the Notion CRM row's stage, value, owner and next step, a Linear issue's status and assignee.
They refresh them when they read or change them, without posting in the chat. **Add a link** adds your own;
long-press a source to mark it key or remove it. Kanban tasks show only for a project with nothing marked key.

Each project row says what's happening: what waits on you, else its latest card, with the apps it lives in.
A project's page opens with **where it stands**, two or three sentences Claude Sonnet (through Hermes) writes
from its cards when they change, and a guess at its type (**Looks like a Deal · Set**) until you choose one.

Which apps are key depends on the work, so it's yours to say. The menu at the top right of a project's page
gives it a **type** (Deal, Trip, Launch, or one you name) and picks the **key apps** for every project of
that type, such as Notion and Gmail for deals or Linear for product work. **Choose for this project only**
sets them for one project, and **Use Deal's key apps** goes back. Sources in key apps lead, and bots see each
project's key apps in `hermit_project list`, so they know which records to keep current.

Cards sent before bots named subjects, or without one, are sorted into projects by Claude Sonnet through
Hermes (the Mac's local model if Sonnet isn't set up): the last 60 days at first, in batches of 50, then new ones about once an hour while the list is
open. Names that mean the same thing are merged and a project made for a single card is let go. **Sort
older cards into projects** at the bottom of the list runs it now. Your chats aren't changed; the Mac
keeps which card belongs where in `project-cards.json`.

A card can name what it's about, such as "Tokyo trip" or
"Contoso renewal", shown as a small label under its title. Tap the label for one page with everything about
that subject: what's still waiting on you first, then cards from every bot's chats over the last 60 days,
and Tidings cards about it. Tap a card there to open its chat at that card. Bots set the subject with the
`subject` field of `hermes_card`, using the same words whenever the same thing comes up. The Mac answers
only while the switch is on.

### Tidings

Tidings is a feed of cards beside the inbox: a step you said you'd take and haven't, a clash or a gap
before something coming up, an idea for a trip, something worth reading. A bot of its own writes them, a
few times a day, from only what you allow it to read. It's on unless you switch it off in **Settings →
Tidings**, but it reads nothing, and runs no model, until you choose which bots it may read.

- **Pictures:** a card can carry a small picture of what it says: a time strip for a clash, a date tile
  with a countdown, a number or version that moved, the options on offer, a short list of waiting things with
  their age, a map of the place, or the people it's about. Cards that need you today lead under **Needs you**,
  outlined in their kind's colour, and chips at the top filter by kind.
- **Background photos:** a trip, a place you're going to or a person can show a faded photo behind the top of
  the card: the linked page's own photo, a Look Around or map view made on the device, or the person's photo
  from Google Contacts, then the phone's Contacts. Nothing is a stock or made-up picture. **Settings → Tidings
  → Pictures** turns off the pictures, the photos, or each source, and the Mac honours them too. Google
  contact photos need the Google People API enabled for gog's sign-in on the Mac.
- **Tips:** before and after that, the feed opens with tips about parts of Hermit you aren't using yet, such
  as the terminal, session pills, Calendar, or choosing what Tidings reads. They're worked out on the device
  from its own settings, two at a time, each with a button to the right setting. Dismissing one asks
  **Don't Show Again** or **Remind Me Later**, which brings it back in two weeks.

- **What it reads:** each bot's chat has its own switch, and so do Calendar, Reminders and web search. A
  source that's off never reaches the model. The Tidings bot has no connectors, skills, memory or tools
  beyond optional web search, and it contacts no one.
- **Cards:** each has a kind (a step to take, a trip, a follow-up, a heads-up, or a link), a title and a
  line or two, with where it came from and the faces of the bots involved. New cards sit above earlier
  ones, and a hermit appears when you're caught up.
- **Buttons:** a card can ask one of your bots to do something, showing the message it will send first.
  Links are named for what they open, with the app's icon: Open Docs, Open GitHub, Open Maps for a place,
  Open Calendar for the event itself and Open Reminders. **Chat about this** opens the source bot's chat
  with the card quoted above the composer.
- **Layout:** what needs you today leads, then **To do** (steps, follow-ups, live mail and meeting prep), and the
  rest folds under **Good to know**, with **Clear all**. **Settings → Tidings → Layout** has one plain list instead.
- **Past cards:** a card about a meeting or an event leaves once it's over. **Clear past cards** turns that off.
- **Dismissing:** swipe a card off either side, or tap its **×**. A closed card's subject is remembered for
  90 days and doesn't come back under another name.
- **Thumbs:** rate a card up or down, with a note after a thumbs down. Recent ratings shape the next runs
  and what's noticed as it happens, and all of it stays on your Mac.
- **Notice as it happens:** with this on in Tidings' settings, and Mail or Google Calendar on in Watching,
  the Mac looks every five minutes for new Gmail threads in your inbox and for meetings with guests in the
  next two days that are new, moved or gone. The Tidings bot, which has no tools, weighs them against your
  watch guide. Most need nothing; what matters becomes a card, and only what can't wait sends a
  notification, at most six a day and none from 10 PM to 7 AM. The first look after switching it on only
  notes what's already there, so you don't get a day of old mail. It reads the sender, the subject and
  the first lines. **⋯** on a mail card has **Never from** its sender, undone under **Muted senders** in the settings.
- **Meeting prep:** with **Meeting prep** on in Tidings' settings and Google Calendar on in Watching, a card
  arrives 5, 10, 15 or 30 minutes before a meeting that has guests, with a notification. It says who it's
  with and, with Mail on in Watching too, what your recent Gmail with them was about, written by the
  Tidings bot, which still has no tools. Its button joins the call, or opens the event. Declined,
  cancelled and all-day events, and meetings with no one else invited, get no card, and each meeting gets
  one. The Mac reads Google Calendar every five minutes, read-only, through `gog`.
- **Morning brief:** **Settings → Features → Morning brief** has a bot you pick write your day at a set time, on
  weekdays or every day: what's on, what's waiting on you, what your bots did overnight, and what your watch
  guide flags. It uses that bot's own connectors. It's an ordinary Hermes routine named "Morning brief", so
  it also shows in Routines, and its notification has **Call**, which opens the bot's chat and calls it,
  with the brief as the latest message for the call to talk through, and **Reply**. With **Call me with it**
  on, the bot rings you instead when the brief is ready. Both need it to go to the bot's chat, so a brief you've set in Hermes to
  go elsewhere, such as Telegram, stays there and has neither.
- **Bot calls:** a bot can ring your iPhone or iPad like a phone call. **Settings → Notifications → Calls**
  has **Bots can call you**, off until you turn it on, for a bot that decides something needs a talk (it
  calls `hermit_call` with a reason, shown on the call screen). Each routine below has **Notify me** and **Call
  me**: one set to call rings whenever it finishes, even with **Bots can call you** off, and the page says how many
  do. A call needs the routine's result in its bot's chat, so Hermit asks before moving one that goes elsewhere. Answer from the lock screen and the call opens with that bot's chat in context, and
  the bot says why it called. Each bot rings at most every five minutes, a muted bot never rings, and **Try a
  call** rings you once to check. It needs the Hermit bridge sending straight to Apple; the relay can't carry
  calls. The Mac doesn't ring.
- **Settings:** which kinds of card it writes, your own instructions, whether cards may ask a bot, which
  button is highlighted, the Maps and Calendar apps to open, cards per run (up to 10), how far back it
  reads (up to 14 days), the hours it runs (7 AM and 4 PM unless changed), the model, and how long run data
  is kept.

### Messages

A Messages card is a text a bot drafted. You can edit the recipients and text in the card, then **Send**
opens Apple's compose sheet with it filled in, and you send it from there. Hermit never sends a text by
itself. Once sent, the card locks and the bot is told it went out. Simulators can't send texts.

When a bot reads your texts (see below), it shows the conversation as a thread card, with your messages on
the right like in Messages, and **Reply** opens the compose sheet to the same people.

### Terminal

Turn on **Terminal** in Settings, under Integrations, and a terminal button appears beside the inbox summary.
It opens your sessions, shown as cards with their last lines, and your saved connections: a shell on the Mac,
or a server over **SSH** or **Mosh**, optionally attached to a **tmux** or **herdr** session. Tap a
connection to start a session, or a card to go back to one.

**herdr** connections open your herdr session, tabs, agents and all. Images that programs draw in its panes
show in the terminal, through the kitty graphics protocol, as they do in iTerm2 or a shell without herdr. For
herdr on the Mac, the session's card and title bar show how its agents stand, like "1 working · 4 done".

**Attach Image**, in a session's title bar, sends a photo or a copied image to the session as if you'd pasted
it at the Mac: it goes on the Mac's clipboard, and the session gets Ctrl+V. Claude Code takes it as an
attachment, and herdr carries it to the remote machine when it's attached with `herdr --remote`. It replaces
whatever was on the Mac's clipboard.

Everything runs on the Mac. It makes the connection with its own keys in `~/.ssh`, so the phone holds no
secrets, and Mosh needs nothing more than `brew install mosh` there and on the server. A session keeps
running while the sheet is closed, the app is in the background, or the phone is off; the app picks up the
output exactly where it left off, and takes in sessions it hadn't seen, so the Mac app sees the phone's.
Closing a session stops it, except that a tmux or herdr session carries on to attach to later.

**Who can open it.** Only an app with its own device key, and only a device you've allowed in Settings →
Devices: the switch beside each device. The first device is chosen on the Mac itself: run
`hermes hermit setup --terminal` in a terminal there and pick it from the list. After that, only a device
that's allowed can allow another, so a newly paired device never gets a shell by itself, and an allowed
device is never dropped from the list to make room for new ones. Every device
gets a notification when a session opens, naming the device that opened it. A plain shell nobody has typed
in for 12 hours closes; tmux and herdr sessions carry on. **Ask for Face ID**, under the Terminal switch,
covers the terminal until Face ID passes, each time Hermit comes back to the front. The Mac refuses all of
it while the Terminal switch is off.

### Messages and Notes on the Mac

**Read and send messages** lets bots read and send your texts on the Mac with `imsg`, and **Notes** lets them use
Apple Notes with `memo`. Both start off. The hermes-cards plugin enforces them: while one is off, any tool
call that reaches Messages or Notes is stopped, and the bot is told to point you to the setting. This catches
the ways the skills work, but it isn't a sandbox, since a bot with a terminal could find another way in.

**Names for numbers.** `imsg` gives a bot phone numbers, not names, because it asks macOS for Contacts access
that a background service can't be given. So the plugin has a `hermit_contacts` tool that reads the Mac's
Contacts database itself: a bot passes the numbers or emails it read and gets their names, or passes a name
and gets that person's numbers before drafting a text. It answers only what's asked, at most five people for
a name, with nothing but names, numbers and emails, and only while **Read and send messages** is on. A thread card
shows the name for a bare number even when a bot forgets to look it up. The names do reach the bot's model,
as the texts themselves already do.

Reading needs Full Disk Access for `/usr/bin/osascript`, because Hermes runs its gateway through it. That
gives everything the gateway runs access to your files, not just Messages.

### Playful touches

Small moments, never in the way: a burst of the bot's color when you send a mail or text, add an event or
tick off a whole checklist, a little hop when a reply lands on Home, a face that breathes while its bot
works, your message springing into the chat, a bot that hops when you open an empty chat, and a hermit at
the bottom of Home when you're all caught up. Tap it. It also turns up when you clear the last card in
Waiting on You. **Settings → Appearance → Playful touches** turns these off, and Reduce Motion is always respected.

### Integrations

Settings starts with what decides who can do what: Connection, **Devices**, the Hermit plugin, **Notifications and
privacy** (with Live Activities) and **Integrations**. Then come **Bots** (model, pairing, connectors, tools),
**Cards** (designs, status bars, Information cards, Card helpers, Card actions), **Features** (Projects and Prepared
work, Tidings, Morning brief, Routines, Summaries, Watching), **Voice** (voice service, dictation, and calls and
dictation on the Mac), Chat, Appearance, Usage and Help. A line under each group says whether it's for this device
or every device.

**Settings → Integrations** is access to apps and your Mac, in two groups. On this iPhone: Calendar,
Meeting invitations, Reminders, Health, Places and Write messages. On your Mac: Files, Read and send messages,
Notes, Terminal, Remote desktop and the bot browser. Every integration gets a control, and each is
enforced where the work happens. If the Mac can't be reached when you change one of its switches, the row says
so and Hermit sends the change when it can. If the Mac won't turn one on, the row says why.

**Watching**, under Settings → Features, is what Hermit may keep an eye on without being asked, so it
can tell you about something before you ask. Everything is off until you turn it on, and your Mac refuses
to read anything that's off. There's a switch for each source: from this iPhone, Calendar, Reminders, Places
(arriving at or leaving a place you've saved, never a trail) and Health; on the Mac, Mail and
Google Calendar. Under each switch is what reads it today. Focus, Messages, Notes and each bot's connectors have no
switch to turn on, since nothing uses them yet; one you turned on before still shows, so you can turn it off. Only a device with Computer on, in Settings → Devices, can turn something
on, so a bot, which holds only its own profile's key, can't widen what Hermit reads. Turning something off
works from any key.

**Health and Places** come from the iPhone. Turn each on under Integrations first (Health asks which types
Hermit may read, Places asks for location Always), save places under **Saved places**, then turn them on in
Watching. Health sends a line for each of the last seven days (sleep, steps, exercise minutes, active energy,
resting heart rate, HRV, mindful minutes), the week's workouts and the latest weight, at most every half
hour and when a workout or a night's sleep is saved. Places sends "arrived at Gym" and "left Office", never a
trail. Tidings reads both while they're on. Under each, **Bots that may read** chooses the bots that may read
it for themselves, through the plugin's `hermit_device` tool: Fitness for Health, say, or Family for Places.
Turning one off on the phone or in Watching takes back what the Mac had.

**Watch guide**, at the top of Watching and in Tidings' settings, is what Hermit should look out for, in your
own words, such as "Flag anything from investors the same day. Skip newsletters." Tidings reads it every
run, and so will each proactive feature that follows. You can add short lines of your own, each with an
optional last day. Bots can suggest lines too, through the plugin's `hermit_watch` tool, for example "Replies
from Dana about the lease, until Friday" after you mention it. A suggestion sends you a notification and
waits under **Waiting for you** with **Accept**, **Reword** and **No**. Nothing a bot suggests is used
until you accept it, a line you turn down isn't suggested again for 90 days, and your own words always
come first. Accepting and writing need a device's own key; removing a line works from any.

### Voice

The mic dictates into the text box. The waveform button places a phone call through CallKit. A live voice
agent talks with you, hands jobs to the bot in its Bot Chat, and speaks back a short summary, while the
full reply lands in the chat. During a job it gives short spoken updates, and quiet typing plays so silence
never feels dead. A speaker button in the call bar switches to the iPhone's speaker, and turning it off
returns to AirPods or the earpiece. Calls can run on your Codex subscription or an OpenAI API key, chosen in Settings. Each
service has its own voices, with a default in Settings and an optional per-bot override in the bot's
profile. See [docs/VOICE.md](docs/VOICE.md).

Two more services keep a call off the internet. **Hermes on your Mac** hears with Hermes's own
speech-to-text, speaks with Hermes's own voice, and talks through a model you pick from Hermes's providers,
by default a small one on the Mac. **Apple on this iPhone** uses Apple's speech recognition, its on-device
model and its voices, and needs iOS 26 with Apple Intelligence on. Both work like GPT-Live: the model
chats, hands real work to the bot, and puts updates and the bot's answer into its own words. On an
iPhone or iPad, talk over the Mac's voice and it stops and listens, and you can keep talking while it thinks.
Apple's service doesn't hear you over its own voice yet, so tap the call bar to stop it and talk. Calls on the Mac can be switched off in
Settings → Voice, and the Mac refuses them while they're off.

Leave the call's chat and the call follows you: a small strip at the top of the inbox, every other chat and
most sheets shows the bot, what the call is doing and how long it's run, with Mute and End. Tap it to go back
to the chat.

When a call ends, it's saved in the chat where it happened as a quiet "Voice chat · 4:12" line. Tap it for
what each side said. Transcripts are kept on the Mac, so every device shows them.

### Dictation

The mic in the composer can use one of three engines, picked in **Settings → Voice → Dictation**:

- **Apple** (the default): Apple's speech recognition on the device, with words appearing as you speak.
- **Your Mac** ("Your server" on Linux): the device records, and each time you pause it sends that stretch to
  the bridge, where Hermes's own speech-to-text writes it out (Parakeet on a local model server here, about
  0.15 s a sentence, or whatever `stt.provider` names). The audio is never kept on the Mac. It has its own
  switch in Settings → Voice, and the Mac refuses it while that's off.
- **Whisper on this iPhone**: OpenAI's Whisper models running on the device through
  [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift). Nothing downloads until you tap Download in
  the Dictation settings: Base (147 MB), Small (486 MB) or Large v3 Turbo (627 MB, compressed for phones).
  Models are kept out of iCloud backups, can be deleted there, and the engine can only be picked once one is
  installed. It works on the Mac app too.

While you dictate, with any engine, a small bar above the composer shows a waveform that follows your voice
and how long it's been listening. It says when the microphone hears nothing at all, and where the sound went
if it moves to AirPods. The words flow into the box a letter at a time, dimmed until dictation is done
with them. The Mac and Whisper write out the sentence you're in the middle of about once a second (Words as you
speak, in the Dictation settings; the Mac waits for a pause in Low Data Mode). The finished words land a moment
after each pause.
Nothing is read over until you stop or send, so a pause never holds up what you say next.
Send is there while you dictate: it finishes the words first, then sends. It never waits on the reading over or the tidy: with
the Mac or Whisper, the message shows straight away, as said, and goes to the bot tidied a moment later (the bubble changes to match),
or as said if the Mac takes more than eight seconds. A late tidy never changes a message already sent.
The mic stays beside Send once the box has words, so you can type part of a message and say the rest.
Touch and hold the mic to talk instead: let go and the words are finished and sent, tidied the same way. Slide your
finger away before letting go to keep them in the box instead.

Stop doesn't throw away the last words. It lets the engine finish them, reads the whole dictation over once
more, then, with Settings → Voice → Tidy dictation on (the default), has a model Hermes is set up with, which may be online, fix
punctuation, numbers and the corrections you said out loud ("Tuesday, no, Wednesday"). The bar says "Writing
out", "Reading it over" and "Tidying" meanwhile, and "Tidied · Undo" for a few seconds after. Send is there
while it tidies, and takes the tidy along. A second look
never replaces words you typed during the dictation, and one that loses or adds too many words is set aside.
Typing while you dictate still works. If the Mac can't be reached, dictation stops and says so, and what was
already written stays; it never switches engines on its own. Dictation is off during a call.

### Everything else

**Hermes** (Settings) says whether Hermes is running and works with this Hermit, and whether each bot answers or is
paused. It names sign-ins Hermes says are over, with the command to run on the computer for each. What Hermes doesn't
say, such as whether a provider's key still works, is shown as not known. It only looks, and changes none
of your settings. Pull down to check again. Needs Hermit plugin 0.75.71.

**Send Feedback** (Settings) sends a problem, an idea or a question to the people who make Hermit, with a
screenshot and a reply address if you like. It goes from inside the app through Hermit's relay into a private
list, or by email if that doesn't work. A problem can carry a diagnostics file you can read first: app, system
and device versions, the bridge and Hermes versions, how the server is reached (never its address), recent
failed requests by status and shape with bot names and ids taken out, and Apple's crash and hang reports from
the last week. No keys, server addresses or chat content. After Hermit closes unexpectedly it offers, once, to
send the crash report. Nothing leaves the device until someone taps Send.

- **Routines:** make, view, run, pause and resume Hermes scheduled jobs. A new routine's results go to its bot's chat. The
  editor shows where an existing one's go, and can send them to the chat if Hermes was keeping them to itself.
  **Archive when done** archives each run's session once it finishes, along with any sessions it opened in other
  bots meanwhile, such as a daily report that asks every bot for theirs. The Mac checks every five minutes.
- **Tools and skills:** browse toolsets and skills.
- **Soul, Memory and Skills:** read and edit a bot's own files from its profile, in a Markdown editor. The
  Mac keeps the earlier version of anything you save.
- **Usage:** tokens and cost for each bot.
- **Shortcuts and Siri:** **Open Bot** opens a chat, and **Ask Bot** opens it and sends a message. **Call Bot** opens it and starts a phone call, so "Talk to Family in Hermit" works from Siri, and a Call Bot shortcut can sit on the Home Screen. Siri keeps the word "call" for phone calls of its own kind, so that word doesn't reach Hermit. The phone has to be unlocked, since the call starts in the app.
  **What's Waiting** and **Brief Me** answer without opening the app. Ask "What's waiting in Hermit" for how many things
  need you and the first three, or "Brief me in Hermit" for today's morning brief, shortened for listening. Nothing
  can be approved, answered or sent this way. When Hermes can't be reached you hear which bots were waiting at the last
  check, without titles, or today's brief if its chat was saved, and that it's a saved copy. The phone has to
  be unlocked, and with Hermit's own Face ID lock on they read nothing. Both hand their words on to the next action in a shortcut.
- **Computer button:** add a VNC address in Settings and a button opens it in your VNC viewer, such as
  Screens or RealVNC.
- **Computer screen** (preview): watch and use the Mac's own screen from the app, with no
  viewer and no password, full size or as a small picture that comes up while a bot uses the Mac. Off until
  turned on, and the Mac has to allow it too. See `docs/MAC-SCREEN.md`.
  A mouse and keyboard work on it directly, in the Mac app or connected to an iPad or iPhone, and a phone's own
  keyboard types straight in. Copy and paste words between the two, and turn an iPhone on its side for a bigger
  picture. The bot browser and the Android phone work the same way.
- **Android phone** (beta): a phone that runs on the Mac, for what only an app can do. **Settings → Integrations →
  Android phone** sets it up in four steps. The bots you choose can open its apps, read the screen and tap, a small
  live picture comes up while they do, and you can take over at any time. They ask before a tap that buys, sends,
  posts or deletes, and never type a password. Needs Apple silicon, about 15 GB of disk and 6 to 9 GB of memory while
  it's on. See `docs/ANDROID-PHONE.md`.
- **Devices:** **Settings → Devices** lists the devices that hold a key of their own, and
  removes one by itself, which is what to do if a phone is lost. A device paired by code gets its own key,
  one paired earlier moves to its own by itself the next time Hermit opens, and **Only these devices** makes the server
  refuse the keys every device used to share. The screen says when those were last used. Removing a device ends its
  notifications and anything it has open. Any device with its own key can remove any other. The others are told when a new device gets a key.
  **Disconnect** also removes saved chats, pinned cards and what the widgets show.
- **The computer, device by device:** the **Computer** switch beside each device there allows it the Mac's
  screen, the bot browser, saved logins, and turning on what Hermit watches. The first device is chosen on the
  Mac itself: run `hermes hermit setup --computer` in a terminal there and pick it from the list. After that, a
  device that's allowed can allow another. One allowed the terminal has it already. Each still has its own
  switch under Integrations, and only an allowed device can turn those on, or the Terminal's.
- **A bot's safety settings** take a device with Computer on too: Always Allow on an approval, commands such as
  `/approvals off`, `/yolo` and `/pause off`, and your own shortcut and plugin commands, which can do anything. Other
  devices still allow something once or for one chat, pause new work, and run everyday commands. The list of commands
  leaves out what a device can't run, and typing one says why.
- **Restart Hermes when it's idle,** in Settings → Hermes, from a device with Computer on. Hermes waits until no bot is
  working, then is away for a minute or two. You can cancel while it waits. It needs Hermes 1.0.2 or later, run by
  the service `hermes gateway install` sets up, and the page says so or leaves it out where it can't work.
- **Choose who may message a bot** from another app, such as Telegram, on the same page and with the same permission: approve
  someone who is waiting, or remove someone you let in. The name shown is the one they gave themselves. Someone you
  approve can ask that bot for anything it can do and use all its commands, unless you've set admins in Hermes.
- **Sending, device by device:** **Send mail and invites** beside each device lets Send work there, on cards and on a project's
  page. Devices paired before bridge 0.75.61 keep it. On a new install the first is chosen on the computer, with
  `hermes hermit setup --mail`, and it can allow the others. One with Computer or Terminal on has it already.
- **Text size:** Small, Default, Large or Largest, for every screen in the app and not only messages.
- **Bot icon border:** None, Round or Square (with rounded corners) puts each bot's face on a tile of its own
  color, everywhere a face shows. A photo fills the whole tile instead. Choosing one ("Use a photo" under
  Change Face) opens Fit Photo first: drag and pinch inside the square, with the round border drawn as a guide.
- **Settings:** theme (System, Light, Dark), text size, Return key sends, what a message does while a bot is
  working, haptics and typing haptics, per-bot notifications, Face ID lock, voice service (Codex
  subscription, OpenAI API key, Hermes on your Mac with its model, or Apple on the device), default model, and a Connection screen showing Hermes, the Hermit plugin and
  whether this device allows notifications.
- **Plugin updates:** Settings shows the Hermit plugin's version and offers **Update** when a newer one is
  published, from a device with Computer on. It waits until no bot, routine or helper is running and no call, terminal or
  live view is in use, then updates the plugin and bridge and restarts every gateway, so the bots are away for a minute or two.
  While it waits it says what for, and you can cancel. It gives up after an hour. The inbox has the same **Update** in a
  notice above the search field, which can be closed until the app next starts. With a plugin older than 0.75.73 it
  restarts at once and a reply in progress stops, and Hermit says so first.
  **Update automatically**, off until you turn it on, has the computer install new versions by itself. It waits until no
  bot, routine or helper is running and no chat, call, terminal or live view is in use, then the bots are away for about a
  minute. A version that doesn't install is left for six hours, and Hermit offers **Update** again. Turning it on takes a
  device with Computer on.
- **Demo:** **Try a Demo** on the pairing screen opens the app with six made-up bots and no server. Every
  screen has content: chats with cards, Tidings, Waiting on You, both summaries, profiles, routines, usage
  and connectors. A made-up bot answers with a streamed reply that says it's a demo, and nothing is sent
  anywhere. It's also how App Review sees the app.
- **Haptics:** a soft bump when a reply starts, a faint typewriter tick as it streams, a double beat when
  it finishes, and firmer taps for cards.
- **Reading back:** while you're further up a chat, the arrow back to the newest message gets a dot in the
  bot's color when a reply finishes below.

## How it works

```mermaid
flowchart LR
    subgraph iPhone
        App[Hermit app]
        NSE[Notification extension]
        Share[Share extension]
    end
    subgraph Mac["Mac running Hermes"]
        TS[tailscale serve :8444]
        API[Hermes API server]
        Bridge[App bridge]
        Plugin[hermes-cards plugin]
        Gateway[Hermes gateway]
        Gog[gog CLI]
    end
    APNs[Apple Push Service]
    Gmail[Gmail]

    App & Share -->|HTTPS over tailnet| TS
    TS -->|/ and /p/profile| API
    TS -->|/app| Bridge
    API --> Gateway
    Gateway --> Plugin
    Plugin -->|loopback UDP events| Bridge
    Bridge -->|group RPC over local WebSocket| Gateway
    Bridge -->|alerts| APNs
    APNs --> NSE
    Bridge -->|mail and invitation cards| Gog
    Gog --> Gmail
    Bridge -->|one-off run| Tidings[Tidings bot]
```

| Path | Purpose |
|---|---|
| App → Hermes API | Sessions, transcripts, runs, jobs, toolsets |
| App → Bridge `/app` | Live tokens, faces, bot details and edits, groups, uploads, device tokens |
| Plugin → Bridge | Tokens, steps and finished turns, over fire-and-forget UDP |
| Bridge → Hermes socket | Group chat calls, which only same-user local clients can make |
| Bridge → APNs | Push notifications |
| Bridge → gog | Sends mail cards and meeting invitations from the Mac's signed-in Google account |
| Bridge → Tidings bot | Runs `hermes chat --oneshot` on the material the owner allows, and keeps the cards |

**Sending a message.** The app posts to `/v1/runs` with the Bot Chat session ID, and the gateway queues
the turn in that chat's own FIFO. Bot Chat turns only report a final event through the API, so the plugin
forwards live tokens and steps through the bridge. If the bridge is unavailable, the app falls back to
polling the transcript, and the Connection screen shows Hermit plugin as Unreachable.

**The invisible marker.** Bot Chat turns drop per-request instructions, so the app ends each message with
U+2063, an invisible separator. The plugin's `pre_llm_call` hook adds phone guidance only to turns
carrying it, so other surfaces aren't affected.

**Sending a mail card.** The app posts the card's final text to the bridge, which runs `gog gmail send`.
It goes out as plain text and as HTML with the same words, plus the Gmail signature saved for the address it's sent
from, if there is one. If that signature can't be read, nothing is sent.
Once Gmail accepts it, the app sends the agent a short note saying the email already went out, with the
details hidden from the chat. The agent never handles the send, so it can't change the text.

**Sending invitations.** A Calendar card with guests works the same way: the app posts the event to the
bridge, which runs `gog calendar create` with `--send-updates=all`, and the agent is told afterwards.

**Tidings.** The bridge gathers the allowed chats, plus the Calendar and Reminders lines each device sends,
puts them in one question, and runs the Tidings profile as a one-off outside the gateway. The answer is
JSON, which the bridge checks before anything reaches the feed: kinds that are off, bots that aren't
allowed, links that weren't in the material and subjects already closed are all dropped.

**Attachments.** Hermes refuses image uploads into Bot Chat, so files go to the bridge first. The message
then gives the agent their paths, which it opens with its normal tools. The app hides those lines.

### HTTP on a private network

HTTPS remains the default. To connect to a server already using HTTP, enter its explicit `http://` address
under **Other ways to connect** and enable **Allow HTTP for this server** before connecting. This works
with a setup code that advertises that HTTP endpoint, or with an API key under manual entry. Pasting an
HTTP setup reply opens the same choice rather than connecting automatically.

Supported HTTP destinations are Tailscale names (`*.ts.net`), Tailscale IPv4 addresses (`100.64.0.0/10`),
private IPv4/IPv6 addresses, loopback, `.local` names and single-label local names. Public HTTP destinations
are rejected. HTTPS URLs are never silently downgraded, and HTTP approval is limited to the selected host
and port. Settings shows the saved address and its HTTP status.

HTTP itself does not encrypt the connection. Use it only with an encrypted private network such as
Tailscale running on both endpoints, or a network whose security you accept. Hermit cannot verify the route.
**Sign In with Hermes Dashboard** also supports private HTTP after explicit approval. The warning covers
sending your dashboard password over that connection. Its setup chat uses the matching WebSocket transport.
If setup returns a different HTTP host or port, Hermit asks for separate approval before sending the pairing
code there. Dashboard sign-in does not follow redirects; enter the final dashboard address.
While your bot sets Hermit up, each command Hermes wants approved is shown in full, and Allow is for that once. Anything else a bot
asks for there, such as scheduling jobs or controlling the screen, is denied, since setup needs none of it. Closing the screen stops setup.
If your bot reports an address that isn't the dashboard's own host, or a name in the same tailnet, Hermit shows it and waits
for you before sending the pairing code there.
Proxy-based code-free pairing still requires HTTPS. App authentication is required for both transports.
No bridge update is needed.

### Apple Watch

Hermit has a watch app, which comes with the iPhone one. It opens on what needs you, then which bots are working, and
says when it last checked. It never says you're caught up after a check that failed or missed a bot. Opening an approval
shows the whole request, and with **Approve from Apple Watch** on in Settings, **Allow** and **Deny** under it.

- The switch is off until you turn it on, and shows once a paired watch has Hermit on it.
- To approve, the watch needs a passcode and Wrist Detection, and checks that it's unlocked on your wrist for every answer.
- Everything goes through the iPhone, which has to be in reach. The watch holds no key and no address, and never keeps an
  answer to send later.
- Lists of jobs, changes to files, very long requests and anything in a private project are answered on the iPhone.
- With Hermit's Face ID lock on, the watch shows only that it's locked.
- A watch face can show how many things need you, or the first of them. After 15 minutes without a check it shows a dash.

**Chat from Apple Watch** is on from the start, beside that switch. Pick a bot to see its last few messages, and what it's doing
while it works. **Say something** opens the watch's own screen for dictating, writing or typing, and the words go when you accept them
there. The suggested next message and, under a yes-or-no question, **Yes** and **No** send with a tap.

- A question card with plain choices is answered on the watch. One that sends mail, invites, runs something or has a field to fill in
  is answered on the iPhone.
- Your computer checks every word for private projects before any reaches the watch. A chat that names one stays on the iPhone, and
  so does every chat if the check can't be made. It needs Hermit's plugin 0.75.76 or later.
- A message is sent once. If no answer comes back, the watch says it may not have gone through and keeps your words while the chat is open.
- Long messages are cut short, with the rest on the iPhone. Lowering your wrist puts the chat away, and the watch never saves it.
- A second watch face button, **Ask a Bot**, opens the bot you last talked to.

## Requirements

**Linux:** the bridge and setup also run on a Linux machine or VPS with systemd, where the bridge is a
service of your own user (`hermit-bridge.service`) and needs no root. Install `ffmpeg`, `librsvg2-bin` and
Node from your package manager for voices and faces. Reading Messages and Notes is Mac-only. Mini app
servers run without the Mac's sandbox there, so allow only ones you'd trust with the account Hermes runs
as. Paired with a Linux machine, the app says "your server" where it would say "your Mac", and leaves out
the Messages and Notes switches.

**Mac:** Hermes Agent with multi-profile gateway, Tailscale, the Hermes Python venv, Node and
`rsvg-convert` (`brew install librsvg`). The bridge expects Hermes at `~/.hermes`. Sending mail cards and
meeting invitations also needs `gog` at `/opt/homebrew/bin/gog`, signed in to a Google account with Gmail
and Calendar, and `~/.hermes/scripts/gog_env.sh` to unlock its keyring.

**Reading Messages and Notes:** `imsg` and `memo` from Homebrew, and Full Disk Access for
`/usr/bin/osascript`, which runs Hermes' gateway.

**iPhone and iPad:** iOS 18 or later and Tailscale. Streaming status lines need Apple Intelligence, and voice
needs microphone and speech access. Calls carried by the device itself need iOS 26 and Apple Intelligence.

**Apple Watch:** watchOS 11 or later, with a passcode and Wrist Detection on to answer approvals.

**Calls on the Mac:** Hermes's speech-to-text and text-to-speech set up and working, and an
OpenAI-compatible provider in Hermes's `custom_providers` that lists its models, such as oMLX or Ollama.
ffmpeg turns a voice that makes Ogg into something the phone plays.

**Mac app:** macOS on Apple silicon or Intel, and Tailscale.

**Development:** Xcode 27 and an Apple Developer team. Mac releases also need a Developer ID certificate,
which Xcode creates in the cloud on first export, and TestFlight uploads need an App Store Connect key in
`~/.appstoreconnect/hermit.env`. The watch app needs Xcode's watchOS platform (`xcodebuild -downloadPlatform watchOS`).
Without it `scripts/dev.sh` and the tests leave the watch app out, and a TestFlight release stops.

## Setup

### 1. Run setup

You need Hermes Agent in `~/.hermes` on a Mac, and Tailscale signed in on the Mac and the phone. The
plugin and bridge are published together in the public `ellingtonsp/hermit-bridge` repo, so on the Mac:

```bash
hermes plugins install ellingtonsp/hermit-bridge --enable
hermes hermit setup --check   # reports what's ready and changes nothing
hermes hermit setup           # asks before each change
```

Or tap **I Have Hermes** on Hermit's first screen, then **Copy Setup Prompt**, and send it to a bot, which runs the same steps. From
a clone of this repo, `bridge/install.sh` runs the same setup.

On Linux, turn on lingering once so the bridge keeps running after you log out
(`loginctl enable-linger <you>`, as an administrator), and pass `--url` unless Tailscale is installed there.

Setup checks your Hermes version, adds an API key to any profile without one, enables the plugin in every
profile, installs the bridge as a launchd service reachable only on your tailnet, and prints an address and
a short code. The code holds no keys, works once, expires in 10 minutes, and is spent after five wrong
guesses. `hermes hermit setup --url https://your.address` uses your own HTTPS address in place of
Tailscale. `install.sh` lists how to undo it.

Profiles with `gateway.standalone: true` aren't on the shared listener. Give each its own loopback port
with `API_SERVER_ENABLED`, `API_SERVER_HOST` and `API_SERVER_PORT` in its `.env`, then map it:

```bash
tailscale serve --bg --https=8444 --set-path=/p/<profile> http://127.0.0.1:<port>
```

### 2. Set up push

Create an APNs key at developer.apple.com (Keys → + → Apple Push Notifications service, Sandbox &
Production, Team Scoped). Save the `.p8` in `~/.hermes/app-bridge/` with mode 600, then create
`~/.hermes/app-bridge/apns.json`:

```json
{"key_path": "~/.hermes/app-bridge/AuthKey_XXXXXXXXXX.p8", "key_id": "XXXXXXXXXX",
 "team_id": "<team>", "topic": "com.ellington.hermit"}
```

Apple only lets you download a key once, so keep a backup in a password manager.

### 3. Add your own link rules

Create `~/.hermes/app-bridge/links.json` so identifiers from your tools become links. For Linear, list your
team keys and workspace. The app picks up changes the next time it refreshes.

```json
{"rules": [{"pattern": "\\b(?:ENG|OPS)-\\d+\\b", "url": "https://linear.app/<workspace>/issue/$0"}]}
```

### 4. Build and pair

Run `scripts/fetch-webrtc.sh` once to download the voice framework. Then open `Hermit.xcodeproj`, set your
team, and run on your iPhone. On the first screen, enter the address and the short code from setup.

New to Hermes? Tap **I'm New Here** on the first screen. It goes one step at a time, from picking a computer to
the code that connects Hermit, with a way to send each command to that computer, and it keeps your place.

After pairing for the first time, Hermit takes a few minutes to show the loop with your own bot: say what
matters (kept in the watch guide), let a bot look for one thing and bring it as a card, set the morning brief,
and choose what may be watched. The look is an ordinary message in that bot's chat, which tells it to contact no
one and change nothing. Any step can be skipped, and Home offers to carry on. **Settings → Get more from
Hermit** lists everything else, with what's on, what's ready to try and what needs a step on the computer.

The same screen has three other ways in: **Sign In with Hermes Dashboard**, which asks the bot there to
install the plugin and then pairs, **Enter an API key instead** for one profile's address and key, and
**Try a Demo**. If none of those work, the long pairing code is for recovery, under manual entry:

```bash
scripts/pairing-code.py https://your-mac.your-tailnet.ts.net:8444 | pbcopy
```

That code holds every API key, so clear your clipboard afterwards with `pbcopy < /dev/null`.

#### Behind a sign-in proxy

If your server sits behind a reverse proxy with its own sign-in, such as Authelia, Authentik, oauth2-proxy,
Pomerium or Cloudflare Access in front of an OIDC provider, Hermit notices when the proxy's login page
answers instead of the server and opens it in a sheet. Sign in once and Hermit keeps the proxy's session
cookie in the Keychain, sending it with every request until the proxy asks again. **Settings → Connection →
Proxy Sign-In** signs in or out, and takes extra headers,
one `Name: value` per line, for proxies that use a service token instead, like Cloudflare Access's
`CF-Access-Client-Id` and `CF-Access-Client-Secret`.

To pair through one, run setup with your own address (`hermes hermit setup --url https://hermes.example.com`),
then on the pairing screen open **Other ways to connect → Behind a sign-in proxy?**, enter that same address
(the one the proxy guards, not your identity provider's), and sign in. Hermit comes back with the address
filled in, ready for the code.

The sign-in can be enough on its own. Tell setup who may pair and how your proxy says who signed in, and
Hermit pairs straight after the sign-in, with no code:

```bash
# A token your proxy or provider signs (Cloudflare Access, Pomerium, or an ID token your proxy passes on)
hermes hermit setup --url https://hermes.example.com --proxy-allow you@example.com \
  --proxy-jwks https://your-team.cloudflareaccess.com/cdn-cgi/access/certs \
  --proxy-jwt-header Cf-Access-Jwt-Assertion --proxy-audience <your app's AUD tag>

# Or a plain header such as oauth2-proxy's X-Forwarded-Email, with a secret only your proxy adds
hermes hermit setup --url https://hermes.example.com --proxy-allow '*@example.com' --proxy-email-header X-Forwarded-Email
```

A plain header can be written by anyone who reaches the bridge some other way, so it only counts alongside
`X-Hermit-Proxy-Secret`. Setup keeps that secret in `~/.hermes/app-bridge/proxy-trust.json` rather than
printing it; have your proxy add it to every request and drop any copy a request arrives with. A signed token
is checked against the published keys, its expiry, and the issuer and audience you give. `--proxy-off` turns
it off; codes keep working either way.

## The hermes-cards plugin

`plugin/hermes-cards` is a standard Hermes plugin with no dependencies. It's published, with the bridge, as
`ellingtonsp/hermit-bridge`, and its `version` in `plugin.yaml` is what Hermit's update offer compares.

### The `hermes_card` tool

The card is the tool's JSON result, so it stays in the transcript and survives reloads.

| Field | Type | Notes |
|---|---|---|
| `app` | string, required | Shown with its icon: Mail, Calendar, Notion, Slack, Linear, GitHub and others |
| `title` | string, required | |
| `subtitle` | string | |
| `fields` | array | Up to 12 `{label, value}` rows, such as From or When |
| `body` | string | Markdown |
| `status` | string | Short state, such as "Needs approval" |
| `url` | string | `https://` only. Anything else is dropped |
| `actions` | array | Up to 8 buttons, with labels of up to 22 characters |
| `mail` | object | Mail drafts only, never shown: `from` (real address) and `reply_to_message_id` |
| `event` | object | Calendar cards: `title`, `start`, `end`, `all_day`, `location`, `notes`, `calendar`. `guests` (up to 30 addresses, or names when the address isn't known) makes it an invitation card, and `meet` asks for a Meet link |
| `reminders`, `reminder_list` | array, string | Reminders cards: the items, and a list name only if you asked for one |
| `message`, `thread` | object | Messages cards: a text to send, or a conversation the bot read |
| `info` | boolean | A card that tells rather than asks. Its buttons are offers, so it never waits on you. Ignored on a question, a draft addressed to someone, a text to send and a browser entry |

Each action has a `label`, a `style` and a target: a `message` sent as the user's reply, an `https://`
`url` to open, or `copy`, exact text for the clipboard. The last `primary` action is the filled button, and `option` shows as a lettered choice.

```json
{
  "app": "Mail",
  "title": "Re: Rescheduling today's call",
  "fields": [{"label": "To", "value": "sam@example.com"}],
  "body": "Hi Sam, could you send a couple of times that work next week?",
  "status": "Needs approval",
  "actions": [
    {"label": "Discard", "style": "secondary", "message": "Discard the draft."},
    {"label": "Send", "style": "primary", "message": "Send the draft."}
  ]
}
```

A `copy` button is for words you paste somewhere yourself, such as a LinkedIn message. The text has to be shown on the
card, in its body or a text block, and can be up to 4,000 characters. Copying doesn't answer the card or reach the bot, and
the button stays after the card is answered. Mail and Messages cards don't take one. Bots can use it once a
copy of Hermit that gets your notifications is new enough. Until then they're told to use a code block. In an older copy the
button does nothing.

![A card with a Copy button: before, just after copying, and still there once the card is answered](docs/images/copy-button-light.png)

To ask a question, use app `Question`, the question as the title, and one `option` action per choice.
Hermes's own `clarify` tool can't reach the phone from Bot Chat.

### Watch guide suggestions: `hermit_watch`

A bot reads the owner's watch guide with `hermit_watch` (no arguments), suggests a line with
`action: "propose"` (`text`, `reason`, optional `until` as YYYY-MM-DD and `scope`, `everywhere` or `bot`), and
takes one of its own back with `action: "withdraw"`. A suggestion is a file in the bot's own
`hermit/watch-requests/`, which the bridge takes within 30 seconds. It waits for the owner, and the bot is
told so. A bot has at most ten waiting at once.

### Blocks and card kinds

Beyond fields and a body, a card can carry `blocks`, drawn natively in the app: `text` (body, caption or
headline), `fields`, `chips`, `metrics` (up to four, with a delta and trend), `progress`, `list` (with SF
Symbols or done checks), `table`, `sparkline`, `image` (https) and `divider`. Tints are green, red, orange,
yellow, blue, purple, teal, pink, indigo and gray. A block this app doesn't know is skipped, never the whole card.

Some blocks are drawings: `chart` (bars, a line or a filled line, up to three series, with a target), `bars` (a
ranking), `donut`, `rings` (up to three goals), `timeline`, `heatmap` (a number a day) and `callout`. An older app shows
each as the plain block nearest to it.

A card can also have a look of its own: `icon` (an SF Symbol, an emoji, a bot's face or a site's logo), `tint`, and
`cover` (a drawn pattern named `waves`, `rings`, `dots`, `grid`, `peaks` or `glow`, or an https picture). **Settings →
Cards → Card covers and colors** turns these off on a device. The `card-designs` skill teaches bots when to use them.

A **card kind** is a saved layout, so cards of one sort always look the same and a bot sends only data.
`hermit_card_kind` saves one from a template whose strings read data with `{{name}}` or `{{a.b}}`. A string that
is only a binding keeps a list or number as it is, and `{"each": "tasks", "item": {...}}` repeats an item for
every entry. It answers with a preview filled from `sample`. Afterwards `hermes_card(kind: "meeting-brief",
data: {...})` shows the real thing. Kinds live in the bot's folder under `hermit/cards/`, or under
`~/.hermes/hermit/shared-cards/` for every bot with `shared`. The plugin fills them in, so the chat keeps the finished
card and older apps show it too.

**Settings → Cards → Card designs** lists every design, grouped by bot, with a preview of each. Turning one off makes
the bot send a plain card instead, and a long press deletes it.
Each message from the app tells the bot which designs it has, with their data keys, so it uses them
without being reminded.

Anyone can have a bot make one: ask in plain words ("make me a card for my pipeline"), or use **New Design** in
Settings → Cards → Card designs, which opens the chosen bot's chat with the request written out. The plugin's
`card-designs` skill teaches the bot the blocks, bindings, buttons, inputs and in-place updates, and
`hermit_card_kind(name, read: true)` gives a saved design back so the bot changes it rather than starting over.
A card stays current with an `id` and a Refresh button that asks the bot to send it again.

### Information cards

Bots are asked to answer with a card whenever the answer is something to look at: numbers, a status, a
schedule, a comparison, a list, a person, or work they just did. They build it from blocks with the real
details, give it a button for each likely next step, and mark it `info`. A choice you have to make comes as a
Question card with two to four options, the bot's pick first and its reason in a sentence. A short answer
stays a plain reply. **Settings → Cards → Information cards** turns the request off (on by default, and the
plugin on the Mac leaves it out while it's off); bots then use cards for drafts and questions only.

A routine's result gets the same treatment. When Hermes hands a routine's output to a bot's chat, the bot is
asked to do what's safe and quietly undone first (look something up, save a draft, file something, update a
record, and never send, accept, spend or delete), then show what was found and done as one information card,
add a Question card only when the output itself needs your go-ahead or choice, and reply in one sentence,
which is also the notification. A run with nothing for you stays one plain line. The same switch turns this
off. The morning brief is still posted as written.

`scripts/card-reach-check.py` asks Sonnet (or Hermes's default model) a set of made-up questions with and
without the request and counts cards, blocks, buttons and decisions asked as options. `--routines` does the
same for made-up routine results, and `--replay <bot>` for that bot's latest real ones, printing counts only.

### Buttons that run a connector

An action can `call` one of the bot's connector tools directly, by its exact name (`mcp__notion__...`), with
`with` as its arguments, instead of sending a message. The user sees exactly what will run and confirms
it, every time, and the card shows `done` afterwards:

```json
{"label": "Mark Done", "style": "primary", "call": "mcp__notion__notion_update_page",
 "with": {"page_id": "…", "properties": {"Status": "Done"}}, "done": "Marked done"}
```

The phone only says which button on which card was tapped. The plugin finds that card in the bot's own
conversation and runs what the bot put there, inside the bot's turn, with no model call, so nothing else can
be asked for. Only connector tools can be called, the connector's own trust and spend rules still apply, and
**Settings → Cards → Card actions** turns it on (off until then, and enforced on the Mac).

### Inputs on a card

An `input` block is a field the user fills in on the card: `text`, `toggle`, `choice` (with `options`), `date`
or `number`, each with an `id`, a `label` and an optional starting `value`. A button reads them as
`{{input.<id>}}`, in its `message` or in a call's `with`, and the confirmation shows the values before
anything runs. `show: true` on a calling button puts what the connector returned into the chat.

### Cards that update in place

A card with an `id`, such as `deploy-142`, can be updated: another card with the same `id` in that chat takes the
earlier one's place, so a deploy card goes from Running to Passed where it sits instead of piling up new cards.
Send the whole new state each time. Identical repeats reuse the existing revision. For a new occurrence
of a request that was already closed, use a new ID.

When a card that asks something changes, the bot adds `change`, one short sentence on what changed and why, which shows
on the card. It's kept beside the card, so it doesn't make a new version by itself.

Bots can use **`hermit_decision`** to list outstanding decisions, retrieve their full saved cards, clear one
with a reason, or supersede it with another open decision. These operations never perform the proposed
action. A short inventory survives context compaction; card actions resolve against saved revisions.
Dismissed or replaced versions cannot be accepted again. If an action's outcome is uncertain, check what
happened before creating a new request. See [Durable decisions](docs/DECISION-CARDS.md) for storage and
compatibility details. This requires the updated app and plugin 0.75.20.

### A pinned status line: `hermit_status`

A bot can keep one line under its chat's header, for something you want to see at a glance: a few live
numbers, a build's state, what it's watching. It calls `hermit_status` with `set`, a few named values such as
`{"car": "🚗 88%", "garage": "closed"}`. Each call changes only the names it gives, so a bot can update or
remove one value and leave the rest, and they show in the order they were first set. `text` sets a single
sentence in their place, and `clear` removes the status. An https `url`, or the name of one of the bot's mini
apps as `app`, is what a tap opens.

A mini app can have a small server of its own, for live data, credentials and actions. The bot passes
`server` to `hermit_mini_app`, with a `command` (`python3` or `node`, run in the app's folder) and the names of
the `secrets` it needs. Then:

- **Nothing runs until the owner allows it** in the app, and they're asked again if the command, the secrets or
  the program's own files change. Its data files can change freely. The app shows what runs, which secrets it gets, and its log, and can stop it.
- **The Mac runs it**, on loopback only, restarts it if it stops, and rests it if it keeps failing. The page
  reaches it at `api/...` under its own address, so there's no public address or tunnel.
- **Secrets come from the owner's own Hermes setup**: the bot's secrets manager (1Password, Bitwarden) first,
  then its `.env`. A missing one can be typed into the app, which saves it to that `.env`. The server gets
  only the names it asked for, and never Hermes's own keys or a model provider's.
- **It's fenced in on a Mac.** The server runs in macOS's sandbox: it can read and write its own folder and a
  temporary folder of its own, use the internet and talk to the bridge, but can't read the owner's home folder,
  Hermes's folder in it (where every bot's keys live) or the shared temporary folders, or reach other programs on the
  Mac, Docker and background jobs among them. It can read other places on the Mac, such as external drives and
  `/Users/Shared`. On Linux, or a Mac without `sandbox-exec`, nothing fences it in, and the app says so before you allow
  it. The app doesn't show the program itself, so allowing a server means trusting that bot with those secrets.
- **The OK is for what was on screen.** The app sends back a mark of the command, secrets and code it showed, and the
  Mac refuses if they changed in the meantime. A secret typed into the app can't replace one that's already saved.
- **It can feed the status bar** by POSTing to `HERMIT_STATUS_URL` with `HERMIT_STATUS_TOKEN`.

The plugin ships a `mini-apps` skill that walks a bot through building one safely: which shape to pick, the
page's rules, a server to start from, and how to handle secrets and actions.

Three things can fill a bot's status bar, and each bot has its own setup:

- **The bot**, with `hermit_status`, for things only it knows.
- **A live feed**: the bot calls `hermit_status_config` with a public https JSON address, a pace in seconds and a
  template per value, such as `{"temp": "{current.temperature_2m|round}°"}`. The Mac reads the address on that
  schedule and fills the values with no turn from the bot. Feeds can only reach the open internet, never the Mac,
  the home network or the tailnet. The address is checked and then connected to directly, and redirects aren't
  followed.
- **A mini app**, with `window.hermit.setStatus({door: "open"})` while it's open.

The same tool lets the bot order and hide values. In the app, long-press the status bar or pick Status Bar from
the chat's menu to show or hide it, switch any of the three sources off, reorder and hide values, and change or
remove the feed. Switches are enforced on the Mac, so a source that's off can't put anything on the bar. The line is a file, `hermit/status.json` in the bot's own folder, so a routine or a script
can update it too. The app picks up a change within a few seconds.

### Mini apps: `hermit_mini_app`

A mini app is a small web page a bot keeps in its own folder, opened from a button in its chat. Call
`hermit_mini_app` with a `name` (lowercase letters, digits and dashes), and optionally a `title` and an SF
Symbol `icon` for the button. It returns the folder, `hermit/apps/<name>/`. Put an `index.html` there with
any css, js, images or json it needs, and the button appears.

- **Everything is local.** The Mac serves only what's in that folder, and the page can't load or send
  anything anywhere else. For live numbers, have the bot write a `data.json` beside the page and fetch it.
- **`window.hermit`** gives the page `close()`, `send(text)` to send a message to the bot as you,
  `openLink(url)` for an https link, `haptic()`, and `colorScheme`.
  Any link that leaves the page asks you before it opens.
- **Colours** arrive as CSS variables that follow light and dark: `--hermit-bg`, `--hermit-surface`,
  `--hermit-text`, `--hermit-secondary`, `--hermit-accent` and `--hermit-separator`. The page gets a
  `hermit:theme` event when they change.

Long-press a mini app's button under the header to hide it from that row, or use Settings → Cards → Status
bars and mini apps. A hidden app stays in the chat's ⋯ menu. Hiding is kept on each device.

There's a working example in `docs/examples/mini-app/`.

### Editable mail drafts

A card is an editable draft when its `app` is Mail, Email or Gmail and its primary button has a `message`.

- **Send:** a primary button labeled Send, Send it, Send now, Send email, Send mail or Send reply goes
  straight to Gmail through the bridge, with exactly what's on the card. Any other primary button, such as
  Save draft or Send later, goes to the agent with a hidden final draft to use word for word.
- **From:** a menu of the verified addresses `gog` can send from. The card uses `mail.from` if it matches,
  then a From field that matches, then the account's default. The address shown is the one used.
- **Once only:** each card has a key in `mail-sent.json`. A repeat returns the first result instead of
  sending again. A timeout stays recorded as pending, and the card says to check Sent, because the email may
  have gone out. A clear failure clears the key so you can retry.
- **Plain text:** mail goes out as plain text. Markdown links become `text (url)`.
- **The agent's part:** it hears "Sent the email", with a hidden note not to send it again.

Your tap is the approval, so Send skips the bot's own rules. Check From first.

**What belongs on a card:** a draft shows the exact text that would be sent, with only recipient-facing
fields. The plugin drops bookkeeping fields such as Draft, Status and CRM, refuses long button labels, and
refuses cards mixing options with buttons, so the agent corrects itself.

**Safety:** showing a card performs nothing. A tap sends a message, and the agent then acts on it as a
normal turn. The tool description and the phone guidance both tell agents to wait for that message. Send on
a mail draft is the exception, as described above.

### Phone guidance

The `pre_llm_call` hook adds guidance when a message ends with the app's marker: say briefly what you're
doing, avoid tool language, lead with the answer, link what you mention with real URLs, use `hermes_card`
for drafts and questions, never send a mail card's email themselves, and ask before anything risky. It also steers agents away from the Redde and
Conduit card tools, which this app can't display. With Information cards on, it adds the request described
under [Information cards](#information-cards). A routine's output, which carries no marker, gets the
routine request described there.

### Live events

| Hook | Event sent to the bridge |
|---|---|
| `on_stream_delta` | `delta`: visible text only, never reasoning |
| `on_stream_end` | `stream_end` |
| `pre_tool_call` | `tool`: the name and up to 240 characters of arguments |
| `post_llm_call` | `turn`: the reply, used for push. Routine turns are skipped |
| `pre_llm_call` | `app_turn`: asks the bridge to watch a phone-started turn |

Events go over loopback UDP and are fire-and-forget, so a missing bridge can't slow or break the agent.

Run the tests with `python3 -I plugin/hermes-cards/test_cards.py`.

## The Mac bridge

`bridge/hermes_app_bridge.py` serves what the Hermes API doesn't. It binds to `127.0.0.1:8650` and listens
for plugin events on UDP `8651`. It runs on the Hermes venv and needs no extra packages. launchd runs the
copy inside the installed plugin, not this working tree, so a change here is live only after
`scripts/publish-bridge.sh` and an update from Settings in Hermit.

| Route | Auth | Purpose |
|---|---|---|
| `GET /health` | None | Liveness |
| `GET /status` | Any key | Whether push is configured |
| `GET /bots` | Any key | Names, pins and avatar timestamps |
| `GET /bots/<profile>` | That profile's key | Allow-listed profile details |
| `POST /bots` | The default bot's key, or a device's own | Make a bot with a profile of its own |
| `POST /bots/<profile>` | That profile's key | Save title or description |
| `POST /bots/<profile>/face` | That profile's key | Save a generated face |
| `POST /bots/<profile>/avatar` | That profile's key | Save a PNG or JPEG under 2 MB |
| `POST /bots/<profile>/model` | That profile's key | Change a bot's model |
| `GET /models/configured` | Any key | Models set on bots and in fallbacks |
| `POST /models/default` | The default profile's key | Change the default model, optionally for all bots |
| `GET /avatars/<profile>.png` | Any key | A bot's face |
| `POST /pair/new` | The default profile's key | Make a short pairing code, used by setup |
| `POST /pair/claim` | The code | Swap a pairing code, once, for a key of the device's own, or for every profile's key by an older app |
| `POST /pair/proxy` | The sign-in proxy's word | Pair with no code once a trusted proxy vouches for an allowed email (off unless setup turns it on) |
| `GET /cards/kinds` | Any key | Every saved card design, each bot's and the shared ones, with previews |
| `POST /cards/kinds` | Any key | Turn a card design off or on, or delete it |
| `ANY /hermes/<profile>/...` | A device key, or that profile's key | Passed to that profile's own API with its real key put in: any read, and only the changes the app makes. An approval's "always" takes a device with Computer on |
| `GET /hermes-health` | Any key | Whether each bot answers and is paused, and the sign-ins that are over. A device's own key sees every bot, and a bot's key only that bot |
| `GET /hermes-restart`, `POST /hermes-restart`, `/hermes-restart/cancel` | A device with Computer on | Whether Hermes can be restarted from here and how a restart is going, restart it once nothing is running, or cancel while it waits |
| `GET /hermes-people`, `POST /hermes-people` | A device with Computer on | Who is waiting to message each bot from another app and who may, without any pairing code. Approve one request, or remove one person |
| `GET /access/devices` | Any key | The devices that hold a key of their own, and whether only those are accepted |
| `POST /access/enroll` | Any key | Give a device its own key |
| `POST /access/revoke` | Any device's own key | Take a device's key away |
| `POST /access/settings` | A device key. To accept profile keys again, one with Computer on | Stop accepting profile keys, or accept them again |
| `POST /access/terminal`, `/access/computer`, `/access/mail` | A device key already allowed it | Allow another device the terminal, or the screen, bot browser, saved logins and Watching, or sending mail and invites |
| `GET /updates/bridge` | Any key | The installed and published plugin versions, and how an update that was asked for is going. What it's waiting for only goes to a device with Computer on |
| `POST /updates/bridge`, `/updates/bridge/cancel` | A device with Computer on | Update the plugin once nothing is running, or cancel while it waits |
| `GET /updates/mac`, `/updates/mac/download` | Any key | A Mac build hosted on this Mac, from an older setup. The app reads `mac.json` on `hermit-bridge` first |
| `GET /bots/<profile>/files`, `GET` and `POST /bots/<profile>/file` | That profile's key | A bot's soul, memory and skills: the list, one file, and saving one |
| `GET /files?profile=&path=` | That profile's key | A document or image a bot named, from its folder |
| `GET /bots/<profile>/bar`, `POST /bots/<profile>/bar[/values]` | That profile's key | A bot's status bar and its setup |
| `GET /bots/<profile>/apps`, `POST .../apps/<name>/open`, `/server`, `/secret` | That profile's key. Allowing a server takes a device key | Mini apps: the list, opening one, and allowing or stopping its server |
| `GET /apps/<token>/...` | The token in the address | A mini app's own pages and its server's `api/` |
| `GET /calls?profile=&session=`, `POST /calls` | That profile's key | Call transcripts for a chat, or save one |
| `GET /search?q=` | Any key | Find messages across every bot's Bot Chat |
| `GET /connectors?profile=` | That profile's key | A bot's connectors and their status |
| `POST /connectors/add`, `/remove`, `/test`, `/signin`, `/finish` | That profile's key | Manage a connector, or start and finish a sign-in |
| `GET /connectors/catalog?profile=` | That profile's key | Hermes' built-in connectors, and which this bot has |
| `GET /connectors/poll?profile=&name=&session=` | That profile's key | Whether a sign-in finished |
| `GET /bots/<profile>/jobs[/<id>]` | That profile's key | Helper jobs from the last day, or one job's timeline |
| `GET /bots/<profile>/memory` | That profile's key | What the bot remembers, read-only |
| `GET /achievements` | Any key | Hermes' achievements, rescanned in the background |
| `GET /bots/<profile>/growth` | That profile's key | Skills learned and used, and memory use, over 30 days |
| `GET /faces?profile=&seed=` | That profile's key | Ten silhouettes for one seed |
| `GET /events?profile=&session=` | That profile's key | Live turn events over SSE |
| `GET /voice/status` | Any key | Which voice services are ready |
| `POST /voice/key` | Any key | Save or clear the OpenAI key. It's never returned |
| `POST /voice/session` | Any key | Exchange a WebRTC offer for a voice call |
| `POST /voice/local/start` | Any key, for the bot named | Start a call heard and spoken on the Mac. Refused while Calls on the Mac or the bot's calls are off |
| `POST /voice/local/turn?call=` | A key that opens the call's bot | A finished utterance as WAV, or `{"call", "text"}`: what was heard, the reply, any request for the bot, and the reply as sound |
| `POST /voice/local/say` | A key that opens the call's bot | Progress or a result for the call's model to put into words, as sound |
| `POST /voice/local/end` | A key that opens the call's bot | Forget the call |
| `POST /dictation` | Any key | One stretch of dictation as 16 kHz WAV, a minute at most, written out by Hermes's speech-to-text. Nothing is kept. Refused while Dictation on the Mac is off |
| `POST /dictation/tidy` | Any key | JSON `{"text"}`: what was dictated, tidied by the model calls use (punctuation, numbers, spoken corrections), or handed back as it was when the answer strays from the words. Refused while Tidy dictation is off |
| `GET /dictation/status` | Any key | Whether the Mac can write out dictation. `?check=1` also wakes its hearing and says how the last stretch went |
| `GET /controls?profile=&session=` | That profile's key | What a turn is waiting on |
| `POST /controls/respond` | That profile's key. "always" takes a device with Computer on | Answer an approval or question. `include` is the numbers of the jobs to keep, for an approval that lists several |
| `POST /controls/stop` | That profile's key | Interrupt the running turn |
| `POST /controls/correct` | That profile's key | Steer or redirect the running turn with new text |
| `POST /controls/session` | That profile's key | The chat's own controls: context breakdown, the command list, helpers, and running a slash command. Commands that can change a safety setting, run a program or spend money take a device with Computer on, and `/pause` a device key |
| `GET /mail/accounts` | Any key | Addresses `gog` can send from, cached for 10 minutes |
| `POST /mail/send` | A device key allowed to send | Send a mail card once. `dry_run: true` checks without sending |
| `GET /calendar/accounts` | Any key | Google accounts `gog` can make events with |
| `POST /calendar/invite` | A device key allowed to send | Create an event with guests once, and have Google email them. `dry_run: true` checks without sending |
| `GET /recap?profile=&session=` | That profile's key | Where a chat was left, written once for each state of the chat |
| `GET /next-message?profile=&session=` | That profile's key | What the owner might send next, written once for each reply by the chat's own model, or `null` |
| `GET /next-message/settings`, `POST` | Any key | The model that writes suggestions for every bot, or `null` for each bot's own, and the models to choose from |
| `GET /overview` | Any key | The inbox's summary and what it reads. Asking also has a new one written when one is due |
| `POST /overview/settings`, `/overview/refresh` | Any key | Switch it, choose its chats, or ask for a new one now |
| `GET /speech` | Any key | Which voices the Mac can speak with |
| `POST /speech` | Any key | Up to 1,500 characters as sound, by Hermes's voice (`mac`) or OpenAI's (`openai`) |
| `GET /tidings` | Any key | The feed, its settings and when it last looked |
| `POST /tidings/settings` | Any key | Switches, sources, kinds, guidance, limits, hours and model |
| `POST /tidings/refresh` | Any key | Look now |
| `POST /tidings/context` | Any key | A device's Calendar and Reminders lines, for sources that are on |
| `POST /tidings/rate`, `/tidings/close` | Any key | A thumb with an optional note, and marking a card done or dismissed |
| `GET /projects`, `POST /projects` | Any key | Every project with its counts; shape one by name: `state` (focus, active, quiet, archived), `order`, `rename`, `merge_into`, `forget`. `finder` (`on`, `bots`, `look`) sets whose chats are read to find projects. `new_project` (`text`, `area`, `anyway`) makes one from a brief and answers `made`, or `match` for one that exists. Empty or refused while Projects is off |
| `GET /subject?name=` | Any key | Everything about one subject: cards naming it in any bot's chats, whether each still waits, and Tidings cards. Empty while Subjects is off |
| `POST /presence` | Any key | Say a chat is on screen, so its pushes are skipped |
| `POST /integrations` | Any key | Save which Mac integrations bots may use. Turning on Terminal, Computer screen, Android phone, Bot browser or Saved logins takes a device allowed them |
| `GET /android`, `/android/frame` | An allowed device | How the Android phone is, and its picture |
| `POST /android/setup`, `/start`, `/stop`, `/input`, `/bots` | An allowed device | Set it up, turn it on or off, touch it, and choose which bots may use it |
| `GET /links` | Any key | Rules that turn identifiers into links |
| `POST /live/register` | That profile's key | Register a Live Activity's push token |
| `POST /inbox/state` | Any key | Unread counts, working status and what needs you, for a list of chats |
| `POST /inbox/read` | Any key | Mark a chat read or unread |
| `POST /inbox/close` | Any key | Mark a waiting card answered or not needed, with an optional `why` |
| `GET /inbox/answers` | Any key | What was chosen on a chat's cards, and why cards changed or closed |
| `POST /devices` | Any key | Register a device token, muted bots and what that version of the app can do (`can`) |
| `POST /uploads?name=` | Any key | Store a file of up to 25 MB |
| `GET /file?path=` | Any key | Read back a stored upload only |
| `GET /groups`, `POST /groups` | Any key | List or create rooms |
| `GET /groups/<id>/log?since=` | Any key | Room events |
| `POST /groups/<id>/send`, `/stop`, `/disband` | Any key | Room actions |

State lives in `~/.hermes/app-bridge/`: `devices.json`, `apns.json`, the APNs key, `openai.key`,
`mail-sent.json`, `invites-sent.json`, `inbox.json`, `links.json`, `integrations.json`, `voice-prefs.json`,
`pair-code.json` while a code is live, `access.json` for device keys (hashes only), `bars.json` and `bar-values/`, `app-servers.json` and `app-logs/`,
`calls/`, `file-history/`, `uploads/`, and for Tidings `tidings.json`, `tidings-context.json`,
`tidings-evals.jsonl` and `tidings-runs/`, and `recaps.json` and `overview.json` for summaries. Uploads older than 30 days are deleted daily. Logs are at
`~/.hermes/logs/app-bridge.log`, with plugin updates in `hermit-update.log`, and
`launchctl kickstart -k gui/$(id -u)/ai.hermes.app-bridge` restarts the service.

The bridge's tests run with `~/.hermes/hermes-agent/venv/bin/python3 bridge/test_bridge.py`.

## Project layout

```
Hermit/Core/            Models, API client, chat, stores, voice, haptics
Hermit/Views/           SwiftUI screens and components
HermitNotifications/    Puts the bot's face on pushes
HermitShare/            Share sheet extension
HermitLive/             Live Activity and inbox widget extension
HermitWatch/            Apple Watch app
HermitWatchWidget/      What it puts on a watch face
WatchShared/            What the iPhone and the watch say to each other, and the faces' shapes
Shared/                 Code used by the app and extensions
Config/                 Extension plists and entitlements
bridge/                 Mac bridge, face renderer, launchd service, installer
plugin/hermes-cards/    Hermes plugin, its skills (mini-apps, card-designs, area-design, project-design, workspace-setup) and tests
HermitTests/            Unit tests for the app
scripts/linux-box.sh    A Linux machine in Docker, to try the bridge and setup as a server would run them
scripts/fake-oidc-proxy.py  A test OIDC provider and sign-in proxy in front of the server
scripts/                Preflight, tests, secret and plugin-scan checks, Hermit Dev, releases, bridge
                        publishing, the Tidings eval, pairing code, WebRTC fetch, cleanup
design/                 Hermit icon sources: light, dark and tinted SVGs
docs/                   Voice, engineering notes and status
```

Colors are tokens in `Hermit/Core/Theme.swift`, each with dark and light values. Use the tokens and not
literal colors. Text sizes go through `scaled(_:)`, so they follow the app's Text size setting.

## Security and privacy

- **Reachability:** every service binds to loopback and is reached through `tailscale serve`, which is
  tailnet-only.
- **Keys are powerful.** An API key can run agent work with that profile's tools, including its terminal
  and files if it has them. Treat keys and pairing codes like passwords.
- **Per-profile keys:** each profile has its own key, and one bot's key can't read another's stream or
  details. Keys live in a device-only iOS Keychain group, shared only with the share extension.
- **Shared bridge routes:** the "Any key" routes accept any paired key, which suits a single owner. Group
  routes in particular aren't limited to the key's own profile.
- **Sending as you:** `/mail/send`, `/calendar/invite` and Send on a project's page email people and make events from your
  Google account with no agent involved, so they take a device you've allowed. A bot's own key is refused, and so is a
  device key made with one. A bot with terminal access can still run `gog` itself, so a bot told not to email isn't
  technically stopped from doing so.
- **Device keys:** a device can hold a key of its own in place of the profile keys, which are the same on
  every device ever paired. The bridge keeps only its hash, passes that device's requests on to Hermes with
  the real key, and can take one device's key away without touching the rest. Pairing by code gives out nothing
  else. A device still on profile keys trades them for its own when Hermit opens. Once every device has one, turn on
  **Only these devices**: until then any bot's key opens the "Any key" routes and can be traded for a device key.
  Hermes itself still takes profile keys at its own address, so put new `API_SERVER_KEY`s in place if one has leaked.
- **A device key isn't enough for the computer.** The terminal, the screen, the bot browser, saved logins, their
  switches, and turning on what Hermit watches take a device that's been allowed, since a pairing code or a
  bot's key is all it takes to get a device key. The first is allowed on the Mac, by someone typing there.
- **Nor for a bot's safety settings.** Through the bridge, a bot's own key can't turn approvals off, allow a command for
  good, lift a pause, let its own mini app run a program or remove a device. It can still answer an approval once, and use Hermes's own API at its own address,
  where Hermit has no say. A bot with a terminal runs as you: it can edit its own settings and the bridge's files. Run
  a bot you don't trust that far without a terminal, or as another user.
- **Wrong keys:** twenty from one address in five minutes shut that address out for ten, right key or not.
  The address is the one the proxy in front of the bridge reports.
- **Pairing codes:** the short code holds no keys. It's stored hashed, works once, expires in 10 minutes
  and burns after five wrong guesses. The long code from `scripts/pairing-code.py` holds every key.
- **Tidings:** it reads only the chats and sources switched on, and the bridge gathers them, so the bot
  can't reach anything else. Its profile has no connectors, plugins, skills or memory. What it reads is sent
  to the model provider you chose for it, and web search, when on, can include details from that material.
  Ratings and saved run material stay on the Mac, for as long as "Keep run data" says.
- **Inbox summary:** it reads only the chats switched on for it, from the last day and a half, and that
  text goes to the model chosen for Tidings. With no chats chosen it reads none. Switching it off deletes what it wrote.
- **Suggested messages:** the end of the chat, up to eight messages, goes to the model that chat already uses, or to
  the one you chose under Suggestions written by. Nothing is sent until you tap Send, and the suggestion isn't saved.
- **Where we left off:** the summary is written by the Tidings bot, which has no tools, connectors or
  memory, from the one chat you opened, and that chat's recent text goes to the model chosen for Tidings.
  The Mac refuses to write one while the setting is off. Hermes's own voice may be a local model or a
  service, depending on how it's set up, and the OpenAI voice sends the summary to OpenAI.
- **Links:** only web, mail, phone, text and VNC links in bot text open. Every other scheme is dropped.
- **Bot files:** the Mac hands over documents and images only, from the bot's own folder.
- **Mac updates:** downloads come only from this project's releases, and are checked against the published
  fingerprint and the developer's signature before they're installed.
- **Inbox:** `/inbox/state` lets any paired key see every chat's counts, status and waiting card titles.
- **Bot details:** the details route is an allow-list, because config files also hold secrets.
- **Third parties:** Apple sees push content, and push text is the first 180 characters of a reply. Link
  icons are fetched directly from the linked site. Google receives mail you send from a card.
- **gog's keyring:** its password comes from 1Password through `gog_env.sh` in a short-lived subprocess, so
  the bridge never holds it.
- **On-device:** status lines use Apple's on-device model. Speech recognition stays on-device when the
  phone supports it.
- **Face ID:** the optional lock hides chats in the app switcher, and on iPhone and iPad covers every screen,
  sheets included. While it's on, widgets and Live Activities show no names, requests or cards, and the copy they read
  holds none.
- **Apple Watch:** it asks the iPhone and holds no key. Between looks it keeps the bots' names and what kind of thing each
  needs, never a request's words or a chat's. With the Face ID lock on, the iPhone replaces that copy with a lock.
- **This repo:** never commit `.env` files, `.p8` keys or pairing codes. `.gitignore` covers `.env` and
  `.p8`.

## Known limits

- **Approvals with the bridge off:** Hermes can only deliver a prompt to a watched turn, so turns started
  from the phone need the bridge running.
- **Created bots:** **New Bot** makes a Hermes profile with its own settings, memory and model. It starts
  with the default bot's model, and only the keys that model and its voice use. Add any other on the computer,
  with `hermes -p <bot> config set LINEAR_API_KEY <key>`. **New Side Chat** is a separate conversation with an existing bot.
- **Foreign sessions:** the API can't continue chats owned by Telegram or Desktop, other than Bot Chat.
  They're readable in All Conversations.
- **Group chats:** text only, and updates arrive by polling rather than streaming.
- **Skills list:** `/v1/skills` errored on the test install, so Connect apps may only show toolsets.
- **Mail accounts:** only accounts signed in to `gog` can send. `/mail/accounts` shows the addresses it found.
- **Mail attachments:** cards send text and your Gmail signature, with no attachments.
- **Face colors:** Hermes ties a face's color to its seed, so shuffle is how you change color.
- **Installing on the iPhone:** releases go through TestFlight. Hermit Dev, the work-in-progress copy,
  installs over USB or the same Wi-Fi only, since Tailscale doesn't carry Xcode's device discovery.
- **Meeting invitations:** they go through `gog`'s Google account only, and a sent invitation can't yet be
  rescheduled or cancelled from the card.
- **Tidings:** Calendar and Reminders come from whichever device sent them last, and are ignored after
  three days without one. Open Calendar shows the event itself only on a device that has it.
- **Where we left off:** "unopened" is counted on each device by itself, and a chat's first visit on a
  device only starts the clock. The Mac's voice needs `ffmpeg` when Hermes makes Ogg, which iOS can't play.
- **Text size:** the heights of pills and tiles don't grow with the text, and segmented pickers keep the
  system's size.
- **Connector sign-in:** the gateway only accepts a loopback return address, so sign-in runs in an in-app
  web view. Google refuses sign-in there, so Google connectors still need the Mac.
- **Mac updates:** if the app can't be replaced where it is, the update is one drag into Applications.
- **Mac:** no Live Activities and no text-message compose sheet.
- **Search:** covers Bot Chats only, not side chats, groups or other surfaces.
- **Achievements:** they come from Hermes' plugin scan, which can take minutes on a large history, and they
  cover all your Hermes use, not one bot.

## Development

`main` is protected, so all changes go through a pull request with passing checks. The usual loop is: branch,
change, `scripts/preflight.sh`, push, `gh pr create`, then `gh pr merge --auto --squash --delete-branch`, so it
merges itself when CI passes. After it merges, switch to `main`, pull and delete the branch.

Three things ship separately, each from a clean `main`:

- **Hermit Dev** is work in progress on your own iPhone: `scripts/dev.sh` builds, installs and opens it in
  about half a minute. It has its own ID, icon and pairing, so it never replaces the TestFlight copy.
  `scripts/dev.sh stats` prints the scrolling stats it logged, and `scripts/dev.sh logs` follows its output.
  `scripts/dev.sh voice` includes local stage timings for chat loading, text layout, dictation and calls.
  Saved transcripts refresh from the newest rows when they overlap, and shortcut calls can start from saved
  context while the chat refreshes. Streaming catches up sooner after a burst and skips pacing offscreen.
- **The bridge and plugin**: raise `version` in `plugin/hermes-cards/plugin.yaml`, merge, then
  `scripts/publish-bridge.sh` copies both into the public `hermit-bridge` repo and pushes, after the secret
  check and Hermes's own install scan. Each Mac then updates from Settings in Hermit. To try a bridge change
  first, serve this tree's `Handler` on a spare port and launch a debug build with `HERMES_BRIDGE` pointing
  at it, with the `TIDINGS_*` paths aimed at scratch files.
- **How an update reaches someone**: merging changes nothing for anyone. Publishing puts it in the public
  repo, the raised `version` is what makes an update offer appear, and each computer updates only when its
  owner taps **Update**, on the inbox's notice or in Settings. Publish before a TestFlight build that
  depends on the change, or testers get an app ahead of their plugin.
- **The app**: raise `CURRENT_PROJECT_VERSION` in a PR, then `scripts/release.sh "What changed"` sends
  iPhone and iPad to TestFlight and publishes the Mac app, from the same main and build number.

```bash
git config core.hooksPath .githooks   # once per clone: quick preflight before each push
scripts/preflight.sh                  # run before opening a PR
scripts/preflight.sh --quick          # same, without the iOS build
```

| Check | Runs in | Covers |
|---|---|---|
| `scripts/check-secrets.sh` | Preflight, pre-push, CI | Credential files and secret-shaped text in tracked files |
| `plugin/hermes-cards/test_cards.py` | Preflight, pre-push, CI | Card rules |
| `scripts/check-plugin-scan.sh` | Preflight, publishing | Hermes's install scan over the plugin as published, which would block updates on a "caution" |
| `bridge/test_decisions.py` | Preflight, pre-push, CI | Durable identity, revisions, claims, lifecycle and profile/session isolation |
| `bridge/test_bridge.py` | Preflight, pre-push, CI | Mail, invitations, chat and inbox summaries and speech, inbox and waiting cards, Live Activities, pushes, connectors, search, calls, growth, helpers, updates, pairing, status bars, mini apps, bot files and Tidings |
| `HermitTests/` through `scripts/run-ios-tests.sh` | Preflight, CI | App build, card rules, invitation cards, hidden message text, message rendering, Markdown documents, link names, streaming pace, when a summary is due, push environment |

CI runs pull requests on GitHub-hosted Linux and macOS runners. Manual runs use hosted runners too,
unless the repository owner explicitly selects **private_runner**. Both the original actor and the person
rerunning a private job must be the owner. The Mac's installed job-started hook checks this before checkout
and rejects PRs, pushes, schedules and missing identity. Keep approval required for all outside contributors.

`scripts/install-ci-runner.sh` sets up the private runner under the isolated `ci` user. After changing the
hook, run `scripts/install-ci-runner.sh --update-job-check` locally and enter the administrator password;
merging the source does not update the installed policy. This refresh needs no registration or restart.
The hook is a second check outside contributor-controlled YAML, not a sandbox for untrusted code. Only
explicitly dispatch code you trust onto the private Mac. No test talks to Gmail, Hermes or a real phone.

The iOS test script streams results as they arrive and keeps `build/tests/xcodebuild.log`. CI uploads that
log, the summary and the Xcode result bundle for seven days, even when tests fail.

Build for the simulator with ad-hoc signing, or Keychain writes will fail:

```bash
xcodebuild -project Hermit.xcodeproj -scheme Hermit \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/tests \
  CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
```

Build for a device with `-allowProvisioningUpdates` so Xcode can manage capabilities.

**Releasing:** `scripts/release.sh "What changed"` runs both halves, and either runs alone.
`scripts/release-ios.sh` archives main and uploads it to TestFlight, where the internal group gets it as
soon as Apple finishes processing. `scripts/release-mac.sh "What changed"` archives, has Apple notarize it
through Xcode's signed-in account, makes the disk image, publishes it as a release on `hermit-bridge` and
updates `mac.json` there. The build number is what makes an update newer.

**Tidings prompt work:** `scripts/tidings-eval.py`, run with Hermes's Python, scores each prompt version
and model from the thumbs kept on the Mac. `--replay` asks the current prompt again of saved runs and
counts how many disliked and liked cards come back, and `--replay --holdout` does the same on the one run
in five kept aside. Raise `TIDINGS_PROMPT` in the bridge whenever the ask or the soul changes.

**Project brief prompt work:** `scripts/brief-eval.py`, run with Hermes's Python, asks the model Hermit uses for briefs
about made-up projects and counts what was raised wrongly and what was missed. `--against origin/main` compares with an
older prompt, and `--show` prints every action. `--repeats` writes one project's briefs in a row and counts how often a
bot would be asked again for something it was already asked for.

**Area and project design skills:** `scripts/design-check.py`, run with Hermes's Python, gives the model made-up work with
and without the skill and checks the design it sends.

**Tidying up:** `scripts/clean.sh` removes stale build folders, leftover `hermit-*` simulators and idle
`idb` helpers. Builds go in `build/dev`, `build/tests` and `build/release`.

**Pairing when setup can't:** `scripts/pairing-code.py <tailnet URL>` prints a code holding every bot's key. A bridge set to
**Only these devices** refuses those keys, so use a code from `hermes hermit setup` where you can.
Copy it with `| pbcopy`, or send it to another Mac with `tailscale file cp`, and never paste it into a chat.

Debug builds accept launch settings through `SIMCTL_CHILD_*`, so keys never enter the repo:

| Variable | Effect |
|---|---|
| `HERMES_DEMO=1` | Fictional bots, chats and cards, with no server |
| `HERMES_URL`, `HERMES_KEY`, `HERMES_PROFILE` | Seed a live connection |
| `HERMES_OPEN="Bot Name"` | Open that chat |
| `HERMES_SCREEN` | `settings`, `create`, `routines`, `profile`, `models`, `voices`, `hub`, `waiting`, `tidings` or `tidings-settings` |
| `HERMES_AUTOSEND="text"` | Send a message on open |
| `HERMES_BRIDGE=http://127.0.0.1:8660` | Use a bridge run by hand in place of the paired one |
| `HERMES_CARD='{"card": {...}}'` | Show that card at the end of the opened chat |
| `HERMES_APPROVAL=jobs` | With the demo, DevOps asks to schedule three jobs at once |
| `HERMES_FILE=<full path>` | Open that file over whatever screen is up |
| `HERMES_RECAP=30` | Treat the opened chat as last seen that many hours ago |
| `HERMES_WINDOW=900x700`, `HERMES_CALL=1`, `HERMES_UPDATE_FROM=15` | Mac only: hold the window size, start a call on opening a chat, pretend to be an older build |

**Swift 6 note:** closures that iOS calls on background queues must be written outside `@MainActor`
types. Inside one, they inherit its isolation and crash at runtime. `VoiceSession.swift` shows the pattern.

## Troubleshooting

| Symptom | Check |
|---|---|
| Answers arrive all at once | Settings → Connection → Hermit plugin. If Unreachable, check the bridge with `curl 127.0.0.1:8650/health` |
| 401 on a named profile | That profile needs its own `API_SERVER_KEY` |
| 404 on a standalone profile | It needs its own port and a `tailscale serve --set-path` mapping |
| Can't reach Hermes | Tailscale must be on for the iPhone |
| Push shows Needs Apple key | `apns.json` is missing |
| Push shows the app icon | Check the extension and iOS's permission for message-style alerts |
| Agent shows a card in another app | The chat didn't get phone guidance. Check that hermes-cards is enabled |
| Faces missing in the share sheet | Open the app once so it can copy them over |
| New bot name not appearing | Pull to refresh on Home |
| Counts or "Working" don't appear | The bridge must be running. Without it, rows fall back to a phone-only unread dot |
| Brief 502s across the app | The gateway is restarting. It's back in about 20 seconds |
| Mail card shows no From menu | Fewer than two addresses, or the bridge can't run `gog`. Check `/mail/accounts` |
| "Gmail didn't send that" | Nothing went out. Check `app-bridge.log` for the exit code, then `gog auth list` |
| "Check Sent" on a mail card | The send timed out. Look in Sent, since retrying is blocked for that card |
| Linux: setup says systemd is MISSING | Your user has no systemd session. Log in over SSH, or turn on lingering, then run setup again |
| Linux: the bridge stops when you log out | Lingering is off. An administrator runs `loginctl enable-linger <you>` |
| A bridge change isn't live | launchd runs the installed plugin's copy. Publish, then update from Settings in Hermit |
| An update keeps waiting | Settings says what for. An open terminal or live view holds it, as does a bot at work. A Hermes that can't say what's running ends the wait after a minute, with the command to run instead |
| Settings offers no plugin update | The Mac compares its `plugin.yaml` with the published one. A plugin copied in by hand has to be updated on the Mac |
| Tidings shows nothing new | Check its switch, its sources and run times in Settings → Tidings, then `tidings-evals.jsonl` for the run's `problem` |
| Tidings settings show only switches | The Mac's bridge is older than the app. Update the plugin |
| A closed Tidings card came back | Look at that run's `repeats` in `tidings-evals.jsonl`. Titles must share three quarters of their words to match |
| Send invites isn't offered | A guest has no address yet, Meeting invitations is off, or `gog` has no Google account. Check `/calendar/accounts` |
| No summary strip on Home | Inbox summary is off in Settings → Summaries, or the Mac's bridge is older than 0.31.0 |
| The inbox summary looks out of date | It's rewritten when the chats it reads have moved on, at most every half hour. The arrow on the strip asks now |
| No suggested message | It only shows when there's a clear next step, for six hours after a reply, with the box empty and nothing waiting on you. Check Settings → Features → Suggested messages, the switch on the bot's page, and that the plugin is up to date |
| No "Where we left off" card | It's off until a time is chosen in Settings, the chat needs at least four messages, and a first visit only starts the clock |
| The summary is read by the device's voice, not the chosen one | The Mac's voice or OpenAI didn't answer. Check `app-bridge.log` for `speech:` lines, and that `ffmpeg` is installed |
| A file name in a reply isn't a link | Files is off in Integrations, the type isn't a document or image, or the screen doesn't know which bot it's from |
| "Voice calls are off for this bot" when they're on | The phone holds its own device key and the bridge is older than 0.33.3. Update the plugin |
| Siri says Hermit "cannot be used for this action" | Siri took "call" for a phone call of its own. Say "Talk to Family in Hermit", or run a Call Bot shortcut by the name you gave it |
| A feature a tester should have is missing | Their plugin is older than their app. The inbox shows "Plugin update" from build 21, and Settings has the same Update |
| Scrolling feels rough | Settings → Show scrolling stats, then compare late frames before and after, and check the Mac's load |

## Contributing and license

Hermit is open source under the [Apache License 2.0](LICENSE), with third-party notices in [NOTICE](NOTICE).
See [CONTRIBUTING.md](CONTRIBUTING.md) to send a change, and [SECURITY.md](SECURITY.md) to report a security
problem privately.
