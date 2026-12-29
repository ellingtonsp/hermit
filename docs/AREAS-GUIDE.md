# Areas and projects: a user guide

Hermit's Projects tab answers three questions for the work you care about: **what's true now**, **what's
waiting on you**, and **what happens next**. It's built from what your bots already do (their cards, your mail,
your calendar) and, where you have one, the system you keep records in, such as a CRM or a ticket tracker.

This guide covers setting it up, connecting a source of truth, and working through what's waiting.
The same guide is in the app: tap **ⓘ** beside a heading on Projects, an area or project page, the
Waiting on you deck or the area editor, for what that part is and an example. Keep the two in step
(`Hermit/Views/HelpTip.swift`).

## The shape of it

- **Areas** are the big parts of your work or life: *Sales*, *Fundraising*, *Family*. Each has its own
  rules: what a project is there, its stages, which bots work on it, and where its truth is kept.
- **Projects** live in an area. A project is one ongoing thing worth following: a deal, a grant, a trip, a
  release. Not every project has a record somewhere: a recovery, a grant or this year's taxes is one too. Each
  project has its own page.
- **Pulse** is everything in an area that isn't a project: one-off cards, notices, small asks. It's listed on
  the area's page, newest first, and any of it can be made into a project.

An area with nothing in it yet is listed last on Projects, dimmed, and opens as soon as you make it.

## Setting up an area

Projects → **New area**, or the **⚙︎** on an area's page to change one.

| Setting | What it does |
| --- | --- |
| **Name** and **What it's about** | How bots and you refer to it. Bots read the description when deciding where a card belongs. |
| **A project here is** | One line, such as "a deal with one customer". Bots use it to tell a project from a one-off. |
| **Stages** | The order your pipeline runs in, separated by commas. They label and order the stage strip. With a source of truth, the stages come from it (see below). |
| **Finished stages** | The stages that mean a project is over, such as *Shipped* or *Enrolled*. Pick from the area's stages and any others its records use. Until you pick, Hermit judges from the project's stage and what the area is about. Turn it on and pick none if no stage means that. |
| **What's worth raising** | A few lines in your own words, up to 500 characters, such as "Once a release has shipped, only raise bugs people reported and follow-ups with a date." It comes before the usual advice on what to list. You can ask a bot in the area to change it; the editor says which bot did, with **Undo**. From any other bot it waits for your yes. |
| **Source of truth** | Where this area's records are kept, by name, such as *Notion CRM*, *HubSpot* or *Jira*. Leave it empty if there isn't one. |
| **Read by** | The bot that reads and changes those records. It needs a connection to that system (see below). Leave it on the area's first bot, or choose any bot. With no bot at all nothing is read, and the area's page says so. |
| **Where it lives** | The apps this area's work happens in. Their links lead a project's Sources, and bots working on its projects are told to look there. |
| **Connectors** | Connectors your bots have, such as *Wispr Flow* for meeting transcripts. A bot in the area searches the ones you choose for each live project a few times a day, and what it finds joins the project's Sources and brief. |
| **Bots** | The bots that work in this area. Their cards are sorted into it. |
| **Prepare drafts and updates** | Bots get your side of each project ready to approve: reply drafts, record changes, invites. Nothing is sent or changed until you tap. |
| **Bots add projects without asking** | Off: a bot suggests a new project and you choose. On: it makes it. |
| **Show its dates in Next up** | With a source of truth: its projects' next dates show at the top of Projects. |
| **Quiet after** | A project with nothing new for this many days moves to Quiet by itself. |
| **Quiet counts from** | With a source of truth: *Cards and dates* counts from the newest card or the next date, whichever is later, so nothing due is hidden. *Cards only* ignores the dates. |
| **Sort projects by** | How its page lists projects: next date (with a source of truth), stage or recent activity. |
| **Colour** and **Symbol** | How it looks on Projects and across its pages. |

**When a project is finished**, its record's next date is hidden and archiving is offered. What's still owed, and a follow-up
with its own date, still come up, unless your words under **What's worth raising** say otherwise. A project with a
follow-up ahead isn't offered for archiving until that day. Changing either setting has the area's pages written again:
by day for Focus and Active projects, and for a quiet one when you open it or something in it comes due.

## Projects

**Making one.** Any of these:
- Write it yourself. **New project**, on Projects or under **+**, takes two words or a whole brief. If it's one you
  have, in any area or archived, that one is offered first. Then its page fills in: your chosen chats are read, and a
  bot looks through the mail, calendar, files and connectors it can reach. It only reads. **Decide** asks up to
  three things it couldn't find: **Answer**, or **Doesn't matter** to drop one for good.
- Let Hermit find them. **Find projects in your chats**, on Projects, asks which bots' chats it may read. Once a day
  it looks for what keeps coming up, across bots and areas, and suggests it with where it was said. It compares every
  project you have first, archived ones too, so it adds to one you have rather than offering a second. When two of
  yours look like the same thing, it offers to merge them. It doesn't offer again what you turned down.
- Accept a bot's suggestion on Projects ("Acme Corp: 3 cards in 14 days").
- Hold a pulse item on an area's page and choose **Make a project**.
- Ask a bot, or let one offer. Bots can suggest areas and projects fully set up, such as "Get our hiring organized in
  Hermit". Each suggestion shows every line of its setup and waits for your yes.

**What bots do by themselves.** An area's bots fill in what's blank on its projects: what done looks like, its day, its
dashboard. They can also correct what a bot filled in. Anything you set or took off, anything from another area's bot, and anything about an area, shows on Projects as **Change** with
what it says now, and nothing changes until you tap. Which bots work in an area, whether they add projects and whether
they prepare work are only yours to set. If a bot sends a new version while you're reading a suggestion, your yes doesn't
count for it: Hermit asks you to look again. A private project's goal, stage and sources are kept from bots that don't
work in its area; they see only its name.

**Asking a bot.** The bar at the bottom of a project's page, or the speech-bubble button on an area's, asks a bot about it: pick the bot, type what
you want ("What did they say about pricing?", "Draft my next step") or tap a suggestion. The bot answers in its
chat, told which page you asked from and where that work lives, and any card it makes for you comes back to the
page. Nothing is sent until you tap.

**Changing one.** Hold a project row to move it to Quiet, archive it or take it out of the area. On its page,
the menu at the top moves it to another area, and **•••** puts it on hold or archives it.

**A project's page**, top to bottom. **Update** at the top (or pulling down) reads its record, connectors and mail
again right then, and says when that was last done. Under the name, one sentence says where it stands, and then its
**next step**: the one thing to do now, why, and a button that does it, with up to three other ways to go. It can be an
email to send, a question to settle, something for a bot to prepare, a change to the record, a day to check back, on hold,
or archive when it's over. A bot's work comes back as a card, and nothing is sent until you approve it. **Not now** shows
the next idea, **Something else** asks a bot in your own words, and **Undo** takes back archiving, holding and waiting. A
project with a card waiting or a day ahead is never offered for archiving. Turn it off in **Settings → Features → Next
steps**. Below it:
1. **Its dashboard**, whichever fits: a checklist with days to go, a trend toward a goal, a trip's itinerary and budget,
   or a few figures. Tap a ring when a part is done, **Log today** to add today's number, or a part's words to see what
   it came from. Every number is one its mail, cards, chats or your own words hold. **•••** → **Dashboard** picks another
   kind or none. With a source of truth, **its record** is here: what it's worth, its status and how far along that is,
   its key fields, and when it was last read. Tap a field to change it, or **Open** to go to the row itself.
2. **Decide**: what only you can settle, one at a time, with a suggested answer when something points to one. Your answer
   stands: it goes into where the project stands and into the drafts, and what you turned down isn't asked again.
3. **Ready for your OK**: emails and calendar time prepared for what's open on your side. Nothing goes out until you tap.
   In an area that prepares drafts and updates, its bots do this and theirs arrive as cards.
4. **"<Source> is behind"**: what newer mail or cards show that the record doesn't, old value → new value.
   **Update** makes the change, **Edit** lets you change the words first, and **Not this** drops it.
5. **Waiting on you**: the real cards, to act on right there.
6. **Still open**: yours first with a solid ring, then what you're waiting on, dashed. Tap a ring when it's done, or
   hold one to say **This is wrong**.
7. **Where it stands**: a few facts that are true now, when there's no dashboard to show. Chips show what each rests
   on; a mail chip opens Gmail, a card chip opens its chat.
8. **Everything behind this**: one row that unfolds to the facts, **Sources**, **In your chats** and **Cards**.

## Sources of truth

Some things should never be guessed, such as a deal's pipeline stage. With a source of truth set:

- **Stage, dates and next step are copied from the record, never inferred.** The page shows the record's own
  values and when they were read. Changing a field on the page changes the
  record itself, through its bot, which then reads the row back.
- **The bot named in Read by reads the rows**, out of sight, without posting in any chat. It does this every six
  hours during the day, and whenever you open an area or project page whose row is older than that. It's told
  to copy values as they are and change nothing.
- **A project with no row** says "No row in <source> for this project". Create the row in your system, or ask
  the bot to, and it's picked up on the next read.
- **When the record falls behind**, for example mail shows a demo was booked but the row still says
  *Contacted*, the page shows the change. With **Prepare drafts and updates** on, the record's bot makes it a
  card to approve: the field, its current value and the new one. After you approve, the bot makes the change
  and reads the row again, so the page only changes once the record has.

### Connecting your system

Any system works if one of your bots can read and write it. Hermit itself never connects to it; the bot does,
with its own tools.

1. **Give a bot access.** Connect the system to the bot in Hermes, usually as an MCP connector (Settings →
   the bot → Connectors), or with a skill that can call its API. Check the bot can read a record by asking it
   in chat, for example "What's the stage of the Acme deal in HubSpot?"
2. **Name it in the area.** Set **Source of truth** to the name you'd use, such as *HubSpot*, and pick that
   bot under **Read by**.
3. **One row per project.** The bot links each project to one record: a deal, an opportunity, an epic, a
   Jira project. Projects are matched to rows by name, so keep the names close. The first read links them;
   after that the bot reuses each project's link.
4. **Teach it where to look, if needed.** If your records are spread out (several databases, several
   pipelines), write a short skill or note for the bot saying where each kind of record lives. A bot that's
   unsure leaves a project unlinked rather than guessing.

**The stage** is taken from the record's own status field, whatever it's called: Status, Stage, Deal Stage,
Lifecycle Stage, Pipeline. Its values are your system's own, such as *Contract Sent* or *In Review*. The area's
**Stages** list only orders the strip; stages the record uses that aren't in the list still show.

Examples:

| System | Source of truth | A project is | Stage comes from |
| --- | --- | --- | --- |
| Notion database | *Notion CRM* | a row | Status |
| HubSpot | *HubSpot* | a deal | Deal Stage |
| Salesforce | *Salesforce* | an opportunity | Stage |
| Pipedrive or Attio | *Pipedrive*, *Attio* | a deal | Stage |
| Jira | *Jira* | an epic or a Jira project | Status |
| Linear | *Linear* | a Linear project | Status |
| Airtable | *Airtable* | a record | your status field |

## Working through what's waiting

The **Waiting on you** deck on area and project pages shows each card full size. Swipe sideways to move between
them.

- **Answer right there.** Buttons work as they do in the chat. A tap never waits on a busy bot: it runs in a
  helper alongside other taps, or is queued in the bot's chat. The card leaves the deck at once.
- **The strip under the deck** shows what you started: *Working in <bot>*, *Done*, *Sent*, *Didn't work*, or
  **Needs you** with **Finish**, which opens the card. If a helper ends needing you, or fails, your phone gets
  a notification. A card whose action didn't work comes back to the deck to try again.
- **Mail notices** ("Sam wrote back") show the email itself: who, the subject, a one-sentence summary, and
  **Show the whole email**. Under it is **Your reply, ready**: a draft in your voice with **Edit** and **Send**,
  sent from your Mac as a reply in the thread. Or **No reply needed** and why, for surveys, bulk mail and
  confirmations. Send stays off while a draft has a gap for you, such as *[date]*.
- **× dismisses** any card as not needed.
- Whatever you choose shows on the card in its own chat too, so nothing is left looking unanswered.

## Settings

- **Settings → Features → Projects** turns the whole feature on or off.
- **Settings → Features → Find projects** chooses whose chats are read to find projects, or turns that off.
- **Settings → Features → Prepared work** stops all prepared drafts and record changes, whatever each area says, and the
  drafts on project pages.
- **Settings → Cards → Card helpers** stops taps running apart; they go to the bot's chat instead.

## Limits today

- **Mail is Gmail**, read on your Mac through its Google sign-in. Outlook and other mail aren't read yet.
- **One record per project.** A project that spans several records (many tickets, say) links to the one that
  sums it up, such as the epic.
- **Reads are as good as the bot's access.** If the bot can't open a record, the project shows when it was last
  read, or that it has no row; nothing is filled in by guessing.
- **Pages refresh by themselves, 7 AM to 9 PM**: Focus and Active projects each morning, and two hours or more after the
  last time when a card, answer or record changed. New mail alone is picked up the next morning, or when you open the page.
- **A private project** keeps its details off the Lock Screen. Hermit recognizes a notification by the project's name, or
  by the cards just sent about it, so one that has neither still shows its words. It isn't hidden inside the app.
- **Prepared work runs 7 AM to 9 PM**, at most ten items a day per area, and each open item is prepared once.

## When something looks wrong

- **An open item belongs to another project, or no longer matters**: hold it and choose **This is wrong**. If it keeps
  happening, pick the area's **Finished stages** and say what you want under **What's worth raising**.
- **A fact is wrong**: hold it and choose **This is wrong**. It's removed, the brief is rewritten, and the
  mistake is kept so it can be measured and fixed.
- **The stage is wrong**: it's the record's, so check the record (tap the record card). If the record is right
  and the page isn't, the read is old: the card says when it was read, and opening the page reads it again
  after six hours.
- **A project has the wrong row**: tell its bot in chat ("Acme deal's CRM row is the Acme Health opportunity"); it
  relinks it.
- **A card is in the wrong area**: open it, and change its project or area from the menu.
