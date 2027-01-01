import Foundation
import SwiftUI

/// What each build added, shown once after an update. `scripts/release-ios.sh` won't ship a build without one.
enum WhatsNew {
    struct Item: Identifiable {
        let symbol: String
        let tint: Color
        let title: String
        let text: String
        /// Only the Mac app shows it.
        var macOnly = false
        var id: String { title }
    }

    struct Release {
        let build: Int
        let items: [Item]
    }

    static let releases: [Release] = [
        Release(build: 23, items: [
            Item(symbol: "apple.terminal.fill", tint: .green, title: "Terminal",
                 text: "A shell on your Mac, or SSH and Mosh to your servers, kept running while you're away. Turn it on in Settings, under Integrations."),
            Item(symbol: "square.split.2x2.fill", tint: .orange, title: "herdr, images and all",
                 text: "Open your herdr session with its tabs, agents and pictures, and see who's working at a glance."),
            Item(symbol: "photo.badge.plus.fill", tint: .pink, title: "Pictures into Claude Code",
                 text: "Send a photo or a screenshot into a session, as if you'd pasted it at the Mac."),
            Item(symbol: "lock.shield.fill", tint: .red, title: "A terminal you allow",
                 text: "Allow it device by device, hear when a session opens, and ask for Face ID if you like."),
            Item(symbol: "rectangle.stack.fill", tint: .teal, title: "Sessions in the chat",
                 text: "Turn on Sessions in a chat's menu for your recent sessions, New and More, under the status bar."),
            Item(symbol: "magnifyingglass", tint: .blue, title: "Search every session",
                 text: "Results say where they were said, and open right at the message, however far back it is."),
            Item(symbol: "archivebox.fill", tint: .indigo, title: "Archive with Hermes",
                 text: "A session you archive stays archived in Desktop and on your other devices."),
            Item(symbol: "lightbulb.max.fill", tint: .yellow, title: "Tidings, on from the start",
                 text: "Tips about what you haven't tried yet, until you choose the bots it reads. Dismiss one for good, or for later."),
        ]),
        Release(build: 24, items: [
            Item(symbol: "person.badge.key.fill", tint: .purple, title: "Behind your own sign-in",
                 text: "Hermit signs in through Authelia, Authentik, oauth2-proxy or Cloudflare Access in front of your server, and stays signed in."),
            Item(symbol: "checkmark.shield.fill", tint: .green, title: "Pair by signing in",
                 text: "When your server trusts your sign-in, that's all it takes to pair. No code."),
            Item(symbol: "sparkles", tint: .yellow, title: "New to Hermes?",
                 text: "A guide on the first screen and in Settings, from a first chore to a team of agents."),
            Item(symbol: "ladybug.fill", tint: .red, title: "Report a Problem",
                 text: "Tell us what went wrong from Settings, with diagnostics you can read before they go."),
            Item(symbol: "sidebar.left", tint: .blue, title: "Room to read",
                 text: "On iPad and Mac, hide the inbox for a full-width chat, and see which conversation is open."),
        ]),
        Release(build: 25, items: [
            Item(symbol: "rectangle.3.group.fill", tint: .indigo, title: "Richer cards",
                 text: "Bots can show numbers, trends, checklists, tables and progress, drawn right in the chat."),
            Item(symbol: "wand.and.stars", tint: .purple, title: "Design your own cards",
                 text: "Ask a bot for a card, or tap New Design in Settings, and it keeps using it. See them all under Card designs."),
            Item(symbol: "bolt.circle.fill", tint: .orange, title: "Buttons that act",
                 text: "A card's button can update Notion and more directly, once you've seen exactly what it will do. Turn on Card actions in Settings, under Cards."),
            Item(symbol: "slider.horizontal.3", tint: .teal, title: "Fill in a card",
                 text: "Pick a stage, type a note or set a date right on the card before you send it."),
            Item(symbol: "arrow.triangle.2.circlepath", tint: .blue, title: "Cards that keep up",
                 text: "A card can update in place as things change, instead of piling up new ones."),
        ]),
        Release(build: 26, items: [
            Item(symbol: "square.stack.3d.down.forward.fill", tint: .orange, title: "Tap through a stack",
                 text: "Card buttons a bot marks to run on their own work in the background, so you can tap the next card right away. Each result lands on its card. Needs the latest Hermit on your Mac."),
            Item(symbol: "phone.fill", tint: .green, title: "Calls that follow you",
                 text: "A call keeps going while you move around the app."),
            Item(symbol: "person.crop.square.fill", tint: .purple, title: "Your bots' faces",
                 text: "Bot icons sit on a round or square tile, photos fill the frame, and cards can show a bot's face."),
        ]),
        Release(build: 27, items: [
            Item(symbol: "eye.fill", tint: .teal, title: "Watching",
                 text: "Choose what Hermit may keep an eye on for you, source by source and connector by connector. Everything starts off. Settings, under Features."),
            Item(symbol: "text.badge.star", tint: .orange, title: "A watch guide",
                 text: "Tell Hermit what to look out for in your own words. Your bots can suggest lines, and nothing is added until you accept it."),
        ]),
        Release(build: 28, items: [
            Item(symbol: "person.2.badge.gearshape.fill", tint: .blue, title: "Meeting prep",
                 text: "A card before a meeting with guests: who it's with and what your recent mail with them was about, with a button to join. Turn it on in Tidings' settings."),
        ]),
        Release(build: 29, items: [
            Item(symbol: "sun.horizon.fill", tint: .orange, title: "Morning brief",
                 text: "A bot writes your day at the time you choose. Tap Call on its notification to talk it through. Settings, under Features."),
        ]),
        Release(build: 30, items: [
            Item(symbol: "bolt.badge.clock.fill", tint: .yellow, title: "Notice as it happens",
                 text: "New mail and calendar changes are checked every few minutes against your watch guide. Only what matters becomes a card, and only what can't wait taps you. Turn it on in Tidings' settings."),
        ]),
        Release(build: 31, items: [
            Item(symbol: "sun.horizon.fill", tint: .orange, title: "Morning brief, delivered",
                 text: "The brief now lands in its bot's chat and notifies you with Call. If you set it up before, open Settings, Morning brief once to mend it."),
        ]),
        Release(build: 32, items: [
            Item(symbol: "sun.horizon.fill", tint: .orange, title: "The brief, every time",
                 text: "Your morning brief arrives as written, even on a quiet day. Open Settings, Morning brief once so your routine picks this up."),
        ]),
        Release(build: 33, items: [
            Item(symbol: "phone.arrow.down.left.fill", tint: .green, title: "Bots can call you",
                 text: "A routine you choose, or a bot that decides something needs a talk, rings you like a phone call. Turn it on in Settings, Notifications, and try a call there."),
        ]),
        Release(build: 34, items: [
            Item(symbol: "phone.connection.fill", tint: .green, title: "Answered calls connect sooner",
                 text: "A call a bot started connects the moment you answer, and the bot speaks first to say why it called."),
        ]),
        Release(build: 35, items: [
            Item(symbol: "rectangle.stack.fill", tint: .teal, title: "Switch sessions while one works",
                 text: "Open another session while a bot is still answering. The reply lands in its own session when it's done."),
            Item(symbol: "archivebox.fill", tint: .brown, title: "Routines that tidy up",
                 text: "Turn on Archive when done in a routine, and each run's sessions are archived once it finishes."),
            Item(symbol: "eye.slash.fill", tint: .indigo, title: "Hide a mini app",
                 text: "Long-press a mini app under a chat's header to hide it. It stays in the chat's menu."),
        ]),
        Release(build: 36, items: [
            Item(symbol: "checkmark.seal.fill", tint: .green, title: "Steadier sessions and calls",
                 text: "Switching sessions just as a reply finishes no longer stops the next one, and a bot's call that rings during another call no longer gets in its way."),
            Item(symbol: "heart.fill", tint: .red, title: "Health, for the bots you choose",
                 text: "Share a daily summary from Apple Health with Tidings, and with bots you pick, like Fitness. Turn it on under Integrations, then Watching."),
            Item(symbol: "mappin.and.ellipse", tint: .blue, title: "Places",
                 text: "Save places like Home or the gym, and Hermit notices when you arrive or leave. Never a trail of where you go."),
            Item(symbol: "phone.arrow.down.left.fill", tint: .green, title: "A brief that calls ready",
                 text: "When your morning brief rings, the call already has it and tells you straight away, instead of starting to look things up."),
        ]),
        Release(build: 37, items: [
            Item(symbol: "waveform", tint: .red, title: "Dictation that keeps every word",
                 text: "Your first and last words stay, soft voices are heard, and it carries on when you switch to AirPods. A waveform shows it's listening."),
            Item(symbol: "text.magnifyingglass", tint: .blue, title: "Read over as a whole",
                 text: "After a pause and when you stop, what you said is written out again together, so sentences come out the way you meant them."),
            Item(symbol: "sparkles", tint: .purple, title: "Tidied when you stop",
                 text: "Punctuation, numbers and the corrections you say out loud are fixed for you, with Undo. Turn it off in Settings, under Voice."),
            Item(symbol: "arrow.up.circle.fill", tint: .green, title: "Send while dictating",
                 text: "Tap Send without stopping first. The words are finished, then sent."),
        ]),
        Release(build: 38, items: [
            Item(symbol: "text.word.spacing", tint: .orange, title: "Code that fits",
                 text: "Long lines in code wrap to fit, and the copy button no longer covers them."),
            Item(symbol: "doc.on.doc", tint: .teal, title: "Tap to copy",
                 text: "Tap a command or name shown as code in a reply to copy it."),
        ]),
        Release(build: 39, items: [
            Item(symbol: "circle.hexagongrid.fill", tint: .purple, title: "Projects",
                 text: "Cards about the same thing gather into areas and projects, each with where it stands and what's next. A preview: turn it on in Settings, under Features."),
            Item(symbol: "bolt.horizontal.fill", tint: .orange, title: "Cards never wait",
                 text: "Tap a card while its bot is busy and the work runs alongside. You're told when one needs you."),
            Item(symbol: "envelope.open.fill", tint: .blue, title: "Replies, ready",
                 text: "A notice that someone wrote shows the email itself, with a reply drafted in your voice, ready to send."),
            Item(symbol: "mic.fill", tint: .red, title: "Hold to talk",
                 text: "Hold the mic and speak. Let go and it's tidied and sent."),
            Item(symbol: "gearshape.fill", tint: .gray, title: "Settings, tidied",
                 text: "Grouped by what each part is about: bots, cards, features and voice. Integrations is now your apps and your Mac."),
        ]),
        Release(build: 40, items: [
            Item(symbol: "rectangle.split.3x1.fill", tint: .blue, title: "Made for big screens",
                 text: "On Mac and iPad, your places sit on the left, their list in the middle, and the chat or page on the right. ⌘1 to ⌘5 switch places."),
            Item(symbol: "bubble.left.and.text.bubble.right.fill", tint: .teal, title: "Ask a bot from a page",
                 text: "On a project or an area, ask any bot to look into it. It answers in its chat, and cards come back to the page."),
            Item(symbol: "waveform", tint: .purple, title: "Meeting notes as sources",
                 text: "An area can draw on its bots' connectors, such as meeting transcripts, and attach what's relevant to its projects."),
        ]),
        Release(build: 41, items: [
            Item(symbol: "rectangle.fill", tint: .blue, title: "Room for Tidings",
                 text: "On Mac and iPad, Waiting on You, Tidings and Routines take the whole width beside your places."),
            Item(symbol: "sidebar.left", tint: .teal, title: "Places, always in reach",
                 text: "Fold the places away and the page's title takes you anywhere, with a button to bring them back."),
            Item(symbol: "cursorarrow.click.2", tint: .gray, title: "Right-click a chat",
                 text: "On the Mac, right-click a chat to pin, mute or hide it."),
        ]),
        Release(build: 42, items: [
            Item(symbol: "photo.fill", tint: .pink, title: "Pictures in the chat",
                 text: "A screenshot, chart or GIF a bot sends shows right in its message. Tap one to zoom, save or share it."),
            Item(symbol: "lock.shield.fill", tint: .red, title: "A safer terminal",
                 text: "The first device allowed to use the terminal is now chosen at your Mac, and an allowed device is never dropped."),
            Item(symbol: "doc.on.doc.fill", tint: .orange, title: "Copies aren't bots",
                 text: "A copy of a bot's folder on your Mac no longer turns up as a bot, with \"not found\" over your chats."),
        ]),
        Release(build: 43, items: [
            Item(symbol: "photo.stack.fill", tint: .pink, title: "Pictures, full screen",
                 text: "Tap a picture and it opens out of the chat. Swipe through the rest of the message's pictures, and pull down to close."),
            Item(symbol: "plus.magnifyingglass", tint: .blue, title: "Zoom where you tap",
                 text: "Pinch or double-tap to zoom. A long screenshot opens as wide as the screen, so you can read it straight away."),
            Item(symbol: "square.and.arrow.down.fill", tint: .green, title: "Save a picture",
                 text: "Share hands over the picture as it came, and Save Image puts it in your photos."),
        ]),
        Release(build: 44, items: [
            Item(symbol: "mic.fill", tint: .orange, title: "Dictation sends at once",
                 text: "Your message shows the moment you tap Send, and tidies itself up on the way."),
            Item(symbol: "rectangle.on.rectangle.angled.fill", tint: .blue, title: "Answers you can see",
                 text: "Bots answer with a card when there's something to look at, and a card that's only for reading never waits on you."),
            Item(symbol: "clock.badge.checkmark.fill", tint: .green, title: "Routines report back",
                 text: "A routine's result comes back as a card, and asks you something only when it needs your go-ahead."),
        ]),
        Release(build: 45, items: [
            Item(symbol: "chevron.left.forwardslash.chevron.right", tint: .purple, title: "Hermit is open source",
                 text: "The code is on GitHub at ellingtonsp/hermit, under the Apache 2.0 license. Read it, build it, or send a fix."),
            Item(symbol: "bubble.left.fill", tint: .teal, title: "Something else",
                 text: "When none of a card's choices fits, tap Something else and answer in your own words, with the card quoted."),
            Item(symbol: "pin.fill", tint: .orange, title: "Cards that stay put",
                 text: "A decision from a long chat still shows in Waiting on You, and its buttons still work."),
        ]),
        Release(build: 46, items: [
            Item(symbol: "mic.badge.xmark", tint: .orange, title: "Dictation keeps moving",
                 text: "If cleaning up your dictated words takes too long, your message goes through as you said it."),
        ]),
        Release(build: 47, items: [
            Item(symbol: "bubble.left.and.text.bubble.right.fill", tint: .blue, title: "Chats catch up sooner",
                 text: "Saved chats refresh with just the newest messages, and replies spend less time waiting to appear."),
            Item(symbol: "phone.fill", tint: .green, title: "A quicker way into calls",
                 text: "A call started from a shortcut can use your saved conversation while the chat refreshes."),
        ]),
        Release(build: 48, items: [
            Item(symbol: "list.bullet", tint: .blue, title: "Room for every choice",
                 text: "Long choices open in a readable list, and you can collapse a request without clearing it."),
            Item(symbol: "magnifyingglass", tint: .orange, title: "Clearer search",
                 text: "See when messages are still loading, and retry if a search couldn't finish."),
        ]),
        Release(build: 49, items: [
            Item(symbol: "network", tint: .blue, title: "Connect over your private network",
                 text: "Choose HTTP for a Tailscale or local server when your private network provides encryption."),
        ]),
        Release(build: 50, items: [
            Item(symbol: "network", tint: .blue, title: "Dashboard sign-in on your private network",
                 text: "Connect to an HTTP dashboard with your approval, including its setup chat and returned server address."),
        ]),
        Release(build: 51, items: [
            Item(symbol: "bell.slash.fill", tint: .indigo, title: "Quiet replies stay quiet",
                 text: "When a bot has nothing to say after a scheduled job, nothing shows in the chat or the inbox."),
        ]),
        Release(build: 52, items: [
            Item(symbol: "hand.tap.fill", tint: .orange, title: "Livelier to the touch",
                 text: "Buttons give under your finger, Send and Stop trade places smoothly, and chats glide to the top when a bot writes."),
            Item(symbol: "chevron.down.circle.fill", tint: .blue, title: "Know when a reply lands",
                 text: "Reading further up a chat, the arrow back down gets a dot when a new reply is waiting below."),
            Item(symbol: "checkmark.seal.fill", tint: .green, title: "A clear desk",
                 text: "Clear the last thing in Waiting on You and the hermit is pleased."),
            Item(symbol: "sparkles", tint: .indigo, title: "Tidings, tidied",
                 text: "To-dos come first, the rest folds away, and cards leave once their meeting or event is over."),
            Item(symbol: "calendar.badge.clock", tint: .purple, title: "What's next, first",
                 text: "Projects opens with what's late, due today and coming up, from your area's source of truth."),
            Item(symbol: "text.magnifyingglass", tint: .teal, title: "Projects, found for you",
                 text: "Choose the chats Hermit may read, and it suggests projects from what keeps coming up across your bots."),
            Item(symbol: "wand.and.stars", tint: .pink, title: "Projects that set themselves up",
                 text: "Write a few words or a whole brief, and a bot fills the page from your chats, mail, calendar and files."),
            Item(symbol: "arrow.clockwise", tint: .blue, title: "Projects, brought up to date",
                 text: "Update reads a project's record and mail again, and you can change the record's fields right on the page."),
            Item(symbol: "chart.line.uptrend.xyaxis", tint: .green, title: "A dashboard that fits",
                 text: "A project opens on what suits it: a countdown and checklist, a trend toward a goal, a trip in order, or the figures that matter."),
            Item(symbol: "checkmark.seal.fill", tint: .orange, title: "Decide, then tap",
                 text: "A project asks what only you can settle, with a suggested answer, and has replies and calendar time ready. Nothing goes out until you tap."),
            Item(symbol: "sunrise.fill", tint: .yellow, title: "Ready each morning",
                 text: "Project pages are read again before you open them. Ones about your health or money keep their details off the Lock Screen."),
            Item(symbol: "clock.fill", tint: .teal, title: "Cards that wait their turn",
                 text: "A card for next month sits under Upcoming until that morning. Tap the clock on any card to pick another day."),
        ]),
        Release(build: 53, items: [
            Item(symbol: "globe", tint: .blue, title: "A browser your bots share",
                 text: "Watch a bot's page live, step in for a sign-in or a captcha, and keep it as a small picture while you chat. Turn on Bot browser in Settings, under Integrations."),
            Item(symbol: "display", tint: .teal, title: "Your Mac's screen",
                 text: "See and use the Mac that runs Hermes, full size or in a corner while a bot works on it. Turn on Computer screen in Settings, and allow it on the Mac."),
            Item(symbol: "arrow.forward.circle.fill", tint: .indigo, title: "A next step for every project",
                 text: "Each project's page opens with what to do next, even if that's to archive it. One tap does it, or pick another way."),
        ]),
        Release(build: 54, items: [
            Item(symbol: "mic.fill", tint: .red, title: "Dictation that keeps up",
                 text: "Words flow in as you speak, a pause no longer holds them up, and you can type part of a message and say the rest."),
            Item(symbol: "hand.raised.fill", tint: .orange, title: "Allow or deny from the Lock Screen",
                 text: "On iPhone, a Live Activity shows what a bot wants to run, with Allow and Deny right there, and starts by itself when a bot gets to work."),
            Item(symbol: "dock.rectangle", tint: .purple, title: "Everything a tap away",
                 text: "On iPhone, Chats, Projects, Waiting on You, Tidings and Search sit in a bar at the bottom."),
            Item(symbol: "square.grid.2x2.fill", tint: .blue, title: "Bots on your Home Screen",
                 text: "Widgets for your bots and for any card you pin, and controls that ask or call a bot from Control Center."),
            Item(symbol: "key.fill", tint: .yellow, title: "Saved logins in the bot browser",
                 text: "Pick a login from your password manager by name, and it's filled in without the bot seeing it."),
            Item(symbol: "app.connected.to.app.below.fill", tint: .teal, title: "See what a bot is using",
                 text: "Each step shows the icon of the connector it calls or the site it opens."),
            Item(symbol: "square.stack.3d.up.fill", tint: .indigo, title: "Bots that set up their workspace",
                 text: "They fill in what's blank in your areas and projects, and ask before changing anything you set."),
            Item(symbol: "lock.shield.fill", tint: .green, title: "Safer, and your words are kept",
                 text: "Links and web pictures that could carry your information wait for a tap, and a message stays in the chat until it's delivered."),
        ]),
        Release(build: 55, items: [
            Item(symbol: "arrow.down.circle.fill", tint: .blue, title: "Updates find you on the Mac",
                 text: "The Mac app looks for a new version while it's open, and Check for Updates is in the Hermit menu.", macOnly: true),
            Item(symbol: "key.fill", tint: .yellow, title: "Signing in from the Mac",
                 text: "The key in the bot browser opens your logins on the Mac, where it used to close the app.", macOnly: true),
        ]),
        Release(build: 56, items: [
            Item(symbol: "phone.fill", tint: .green, title: "Calls on your own OpenAI key",
                 text: "A call on an API key hears you out, hands the work to your bot and tells you what it found, with OpenAI's newest voice. Needs the latest Hermit on your computer."),
            Item(symbol: "square.grid.2x2.fill", tint: .teal, title: "Numbers that line up",
                 text: "Number tiles on a card are the same height, with their figures on one line."),
        ]),
        Release(build: 57, items: [
            Item(symbol: "text.cursor", tint: .indigo, title: "Your next message, suggested",
                 text: "After a reply, the empty box may offer what to send next. Press space to use it, or type over it. Needs the latest Hermit on your computer."),
            Item(symbol: "bubble.left.and.exclamationmark.bubble.right", tint: .orange, title: "Send feedback from Hermit",
                 text: "Send a problem, an idea or a question from Settings, with no email needed. After a crash, Hermit offers to send the report."),
        ]),
        Release(build: 58, items: [
            Item(symbol: "candybarphone", tint: .green, title: "An Android phone for your bots (beta)",
                 text: "A phone that runs on your Mac, for what only an app can do. Bots you choose use it while you watch in a small picture. Set it up in Settings, under Integrations. Needs a Mac with Apple silicon and the latest Hermit on it."),
            Item(symbol: "checklist", tint: .indigo, title: "Set up my workspace",
                 text: "A bot looks over your bots, projects and connections, suggests what to set up or fix, and does only what you leave on. It's in Get more from Hermit."),
            Item(symbol: "person.crop.circle.badge.plus", tint: .purple, title: "New Bot makes a full bot",
                 text: "Each one gets its own settings, memory and model. For another chat with a bot you have, choose New Side Chat."),
            Item(symbol: "paperclip", tint: .blue, title: "Drop files on a chat",
                 text: "Drag pictures and files from Finder or another app onto a chat to attach them.", macOnly: true),
            Item(symbol: "waveform.badge.mic", tint: .red, title: "Dictation hears soft speech",
                 text: "Quiet words and trailing ends of sentences are kept. When your computer does the listening, words now show as you speak."),
            Item(symbol: "text.badge.checkmark", tint: .teal, title: "Quicker, better tidying",
                 text: "Sentences split by a pause are joined again, and the first tidy of the day waits less. Needs the latest Hermit on your computer."),
        ]),
        Release(build: 59, items: [
            Item(symbol: "computermouse.fill", tint: .orange, title: "Mouse wheel fix",
                 text: "Scrolling with a mouse wheel could close the app on macOS 27, and no longer should.", macOnly: true),
        ]),
        Release(build: 60, items: [
            Item(symbol: "bell.slash.fill", tint: .gray, title: "Quieter routines",
                 text: "Routines that keep running now post to their chat without a notification, unless they ask you to choose. Turn any back on in Settings, under Notifications. Needs the latest Hermit on your computer."),
            Item(symbol: "paintpalette.fill", tint: .purple, title: "Cards with more personality",
                 text: "Bots can give a card its own icon, color and cover, and draw charts, goals and timelines. Needs the latest Hermit on your computer."),
            Item(symbol: "doc.on.doc.fill", tint: .blue, title: "Copy from a card",
                 text: "A message you'll paste somewhere yourself can come with a Copy button. Needs the latest Hermit on your computer."),
            Item(symbol: "clock.arrow.circlepath", tint: .indigo, title: "Why a card changed",
                 text: "A card says what changed or why it closed, and you can say why when you dismiss one. Needs the latest Hermit on your computer."),
            Item(symbol: "rectangle.landscape.rotate", tint: .teal, title: "Live views, more like being there",
                 text: "Type straight into your Mac, the bot browser or the Android phone, copy and paste, and turn your iPhone on its side. On a Mac, the mouse works directly too."),
            Item(symbol: "lock.shield.fill", tint: .red, title: "Choose which devices can send",
                 text: "Email and invites go out only from devices you allow, in Settings under Devices. Ones you've already paired keep it. Needs the latest Hermit on your computer."),
            Item(symbol: "key.fill", tint: .orange, title: "A key for each device",
                 text: "Older pairings move to a key of their own by themselves, and removing a lost device now ends its notifications too. Needs the latest Hermit on your computer."),
            Item(symbol: "arrow.triangle.2.circlepath", tint: .green, title: "Your computer can update itself",
                 text: "Turn on Update automatically in Settings, and new versions install while your bots are quiet. Needs the latest Hermit on your computer."),
        ]),
        Release(build: 61, items: [
            Item(symbol: "waveform", tint: .purple, title: "Ask Siri what's waiting",
                 text: "Say “What's waiting in Hermit” or “Brief me in Hermit”, and Siri answers without opening the app."),
            Item(symbol: "stethoscope", tint: .green, title: "See how Hermes is doing",
                 text: "Settings has a Hermes page: whether each bot answers, which sign-ins are over, and what to run to fix it. Needs the latest Hermit on your computer."),
            Item(symbol: "arrow.clockwise.circle.fill", tint: .blue, title: "Restart when idle",
                 text: "Restart Hermes from that page. It waits until nothing is running, and you can cancel while it waits. Needs Computer on for this device, and the latest Hermit on your computer."),
            Item(symbol: "person.fill.checkmark", tint: .teal, title: "Approve people who message a bot",
                 text: "See who is waiting to message a bot from another app, such as Telegram. Approve them, or remove someone. Needs Computer on for this device, and the latest Hermit on your computer."),
            Item(symbol: "calendar.badge.checkmark", tint: .orange, title: "Routines that report back",
                 text: "A new routine posts its results in the bot's chat. When a bot asks to schedule several jobs at once, choose which to keep. Needs the latest Hermit on your computer."),
            Item(symbol: "gearshape.fill", tint: .gray, title: "Clearer Settings",
                 text: "A new order, and every switch says what it does. Project pages now read email only while Mail is on in Watching. Needs the latest Hermit on your computer."),
            Item(symbol: "hand.raised.fill", tint: .red, title: "Buttons that ask first",
                 text: "Card buttons that use a connector always ask first, and widgets hide names and requests while Hermit's lock is on. Needs the latest Hermit on your computer."),
            Item(symbol: "arrow.triangle.2.circlepath", tint: .indigo, title: "Updates wait their turn",
                 text: "Updating the plugin waits for your bots to finish instead of cutting them off. Needs Computer on for this device, and the latest Hermit on your computer."),
        ]),
    ]

    private static let seenKey = "whatsNew.seenBuild"

    static var currentBuild: Int { Int(Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "0") ?? 0 }

    /// What's new since the build last opened, newest first, or nothing. A fresh install sees nothing; an
    /// update from before these notes existed counts from the build just before this one.
    static func pending(paired: Bool) -> [Release] {
        let defaults = UserDefaults.standard
        let current = currentBuild
        #if DEBUG
        if ProcessInfo.processInfo.environment["HERMES_WHATSNEW"] == "1" { return Array(releases.suffix(1)) }
        #endif
        guard let seen = defaults.object(forKey: seenKey) as? Int ?? (paired ? current - 1 : nil) else {
            defaults.set(current, forKey: seenKey)
            return []
        }
        let due = due(after: seen, upTo: current, onMac: Device.isMac)
        if due.isEmpty { defaults.set(current, forKey: seenKey) }
        return due
    }

    /// Newest first, without what this device can't have, or a build left with nothing to say.
    static func due(after seen: Int, upTo current: Int, onMac: Bool) -> [Release] {
        releases.filter { $0.build > seen && $0.build <= current }
            .map { Release(build: $0.build, items: $0.items.filter { onMac || !$0.macOnly }) }
            .filter { !$0.items.isEmpty }
            .sorted { $0.build > $1.build }
    }

    static func markSeen() {
        UserDefaults.standard.set(currentBuild, forKey: seenKey)
    }
}
