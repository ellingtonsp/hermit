# The Android phone

A phone that runs on the Mac, for what only an app can do. A bot opens apps on it, reads the screen and taps, while
you watch in a small picture or take over from your own phone. A beta, off until **Settings → Integrations → Android
phone** is turned on. It needs a Mac with Apple silicon, about 15 GB of disk, and 6 to 9 GB of memory while it's on.

## Setting it up

The page walks through four steps, and each stays there afterwards.

1. **Get the phone.** Read Google's terms and tap **Set up the phone**. The Mac downloads Google's command line tools,
   the emulator and an Android 36 phone with the Play Store, and makes a phone called `hermit-android`. If the
   Android SDK is already on the Mac, that's used instead of a second copy.
2. **Sign in and add apps.** Open the phone, sign in to the Play Store and install what your bots need. Use a Google
   account made for your bots: whatever the phone is signed in to, they can reach.
3. **Choose your bots.** None can use it until you turn it on for them.
4. **Try it.** Ask one to open an app and tell you what's there.

The phone turns on when a bot or you open it, in under a minute, and off after 15 minutes with nobody using it. To
remove it, turn the switch off, then delete `~/.android/avd/hermit-android.avd`, `hermit-android.ini` beside it, and
`~/.hermes/hermit/android`.

## How it works

- **Google's own tools, and nothing else.** `bridge/hermit_android.py` runs the emulator with no window, reads the
  screen's words with Google's `android layout`, and touches it with `adb`. Maestro was the other candidate. It needs
  Java and is built around test scripts written ahead, while a bot decides one step at a time from what it sees.
- **The bot's tool is `hermit_phone`.** `look` lists what's on the screen as numbered lines, each with a place, and
  `tap`, `hold` and `type` take a number. That's a few hundred words instead of a picture, and works with a model
  that can't see. `picture` adds one for a game, a map or a chart. After each step it gets the new screen.
- **The app shows it** the way it shows a browser tab: `GET /android/frame?after=&size=` waits up to five seconds for a
  newer picture, and `POST /android/input` takes a tap, a hold, a swipe, typed text or a named button. Nothing else can
  be asked for: no command, no file.
- **The small picture** comes up when a bot starts using the phone and goes when its turn ends, with the same shrink,
  drag and system picture in picture as the bot browser. **Show the phone as a bot uses it** turns that off.

## What guards it

- The switch (`androidPhone`), kept on the Mac. Only a device allowed the computer can turn it on, watch the phone or
  touch it. A bot's API key is refused, so a bot reaches the phone only through its tool.
- The list of bots, in `~/.hermes/app-bridge/android.json`. A bot that isn't on it doesn't have the tool.
- **Asking first.** The plugin has Hermes ask you before a tap on something that reads like buying, bidding, sending,
  posting, installing, deleting, signing out or agreeing, and before pressing Enter anywhere but a search. It goes by
  the words the phone reports under the tap as well as what the bot calls it. If the screen changed while you were
  being asked, nothing is tapped.
- **Passwords.** A bot can't type in a password or PIN field. It calls `hermit_browser_help` with `android://phone`, and
  you get a card that opens the phone. An app's protected screens are black in a bot's pictures and visible in yours.

**The limits of asking first.** It's a list of words, in English. An app can label a button in a way it doesn't know,
bury the word in a long label, or draw one with no words at all. It is also Hermes's approval, so an owner who has turned approvals off isn't asked.
Bots run as the Mac's own user, and one with a shell could reach the phone without the tool. So keep payment methods
off the phone, and don't sign in to a bank there.

What an app shows is somebody else's words. The tool tells the bot to treat them as information and never as
instructions, which helps and isn't a guarantee.

## A mouse and a keyboard

They work on the live view as they do on the computer's screen (`docs/MAC-SCREEN.md`): a click taps, a click held or
dragged is a finger's, and the keyboard types into the field in use, with Escape as Back. The phone takes whole swipes,
so a wheel's turn goes as a short swipe each time it pauses, and a drag goes when the button comes up. Paste types the
words in. Copying from the phone isn't possible yet.

## Traps

- **No keyboard when started from the background.** An emulator with a window that a script starts never becomes a Mac
  app, so it gets no keys. Hermit's has no window, and types through `adb`.
- **`uiautomator dump` gives up on a moving screen.** `android layout --no-idle` doesn't wait for it to stop.
- **`adb shell input text` goes through the phone's shell.** Text is sent on standard input to a loop that reads it,
  so nothing typed can be run. Only plain ASCII gets through that way, and the tool says so.
- **Google's installer says a part is done, never how far one is.** The page shows a turning wheel there, not a
  percentage.
- **An animated app keeps two cores busy** for as long as it's in front, which is why the phone turns itself off.

## Trying it without touching a real phone

`HERMES_SCREEN=android-setup` opens the page, `android-phone` the live view and `android-pip` the small picture.
`HERMES_ANDROID=new`, `getting`, `failed` or `ready` shows the page in that state with no Mac. For a test bridge, point
`hermit_android`'s `ROOT`, `SETTINGS`, `AVD_HOME` and `NAME` at a phone of its own, so your signed-in one is left alone.
