# The computer's screen

A live view of the Mac that runs Hermes: its own screen, watched and used from the app. It's for the moments
a bot is using the computer itself (Hermes's `computer_use`), or something on the desktop needs a person: a
dialog, a login, an app that has stopped. A preview, off until **Settings → Integrations →
Computer screen** is turned on.

The **Remote desktop** setting is a different thing: it opens a VNC address in a viewer app you already have.
This needs no viewer, no VNC and no password.

## How it works

- **The bridge takes the pictures.** `bridge/hermit_screen.py` reads the main display with CoreGraphics, through
  `ctypes`, so nothing is installed for it. It scales the picture to at most 1920 pixels on a side (640 for
  the small picture), and makes a JPEG only when the screen has changed. A thread looks about six times a
  second while someone is watching and stops twelve seconds after the last request.
- **The app asks for them** the way it asks for a bot browser tab: `GET /screen/frame?after=&size=` waits up to
  five seconds for a newer picture. `POST /screen/input` takes the pointer (moved, pressed, let go, scrolled),
  typed text, a named key (with modifiers), and copy, cut and paste, placed by fractions of the picture.
  Nothing else can be asked for: there is no command and no file in it.
- **The clipboard goes across only when asked.** Copy presses Command-C there and hands back what that put on
  the clipboard, and only if the clipboard changed, so what was on it before is never sent. Paste puts the words
  on that Mac's clipboard and presses Command-V. Nothing is watched or kept in step in between. Words only.
- **Why not VNC.** macOS Screen Sharing only takes the Mac's own account login unless a VNC password is set, so
  the bridge would have had to keep one or the other. Capturing needs no secret at all.

## What guards it

- The switch, kept on the Mac (`macScreen`), off until turned on. The bridge refuses every screen request
  while it's off, and only a device that's allowed can turn it on.
- The device has to be allowed the computer, in **Settings → Devices**, as the bot browser needs too. A bot's API
  key is refused, and so is a device that was only paired. Choose the first at the Mac with
  `hermes hermit setup --computer`; it can allow the others. A device allowed the terminal has it already.
- macOS itself. The program that runs the bridge needs **Screen Recording** for the pictures and
  **Accessibility** for the pointer and keys. Only a person at the Mac can grant them, in System Settings →
  Privacy & Security. **Settings → Integrations → Screen permissions** shows both, and **Ask on the Mac** has
  macOS put up its own request. Without Screen Recording the system hands back a desktop with no windows on
  it, so the bridge refuses a picture instead of showing that.
- The app's lock. The small picture hides while Hermit is locked, as the bot browser's does.

Anyone who can use this can do what the Mac's owner can do at its keyboard. That's why it has its own switch
rather than coming with the bot browser.

## In the app

- **A mouse and a keyboard** work as if they were plugged into that Mac, in the Mac app and with ones connected to an
  iPad or iPhone: hover, click, double-click, drag as it happens, right-click, a wheel or a trackpad either way,
  and every key with its modifiers. In the Mac app the picture has the keyboard from the moment it opens, so Escape,
  Tab, Command-W and Command-comma go to the screen and not to Hermit. The X closes it. Command-Q, Command-H and
  Command-M stay Hermit's, and macOS keeps Command-Tab and Command-Space, so those are under **More keys**.
- **Fingers.** A finger moves the pointer, a tap clicks under it, two fingers scroll, two fingers tapped
  right-click, and touching and holding then moving drags. **Touch** clicks where you tap instead. The picture has
  no pointer in it (macOS leaves it out), so the app draws its own unless a mouse is on it.
- **Typing on a phone.** The keyboard button brings up the keyboard, and what you type goes straight there: there's no
  field to fill first. Above it are Escape, Tab, the arrows, copy and paste, and Control, Option, Command and Shift,
  which hold for the next key.
- **On its side.** An iPhone can turn while a live view is open (`LiveRotation`), and only then. The picture takes the
  height and the buttons go beside it.
- **Zoom.** At 1× the whole screen fits. The button goes to 2× and 3×, and a pinch anywhere up to 5×. The picture
  slides to keep a finger's pointer in sight (`MacScreen.origin`), or the other way as a mouse crosses the view.
- **Keys.** Typed text goes as the characters themselves, so it doesn't depend on the Mac's keyboard layout.
- **One at a time, in order.** `LiveControl` sends one request at a time. While it waits, pointer moves replace each
  other, scrolling adds up and letters join (`LiveQueue`), so a slow connection never falls far behind. A button held
  down says where it is every two seconds, and the bridge lets it go after eight of silence.
- **On the Mac itself** the app only shows the screen: a pointer that moved itself would chase its own tail. `boot` in
  `GET /screen` tells it that it's the same Mac.
- **The small picture.** The shrink button floats the screen in a corner, the same tile the bot browser uses
  (`BrowserPiP`, with `BrowserTile.macScreen` standing in for a tab), and it can go on to the system's picture
  in picture. With **Show the screen as a bot uses the Mac** on, it comes up by itself when a bot in an open
  chat takes a `computer_use` step, with that bot's face, and goes a few seconds after the turn ends.

## Limits

- The main display only.
- A Mac only. On Linux the bridge says it can't, and the setting doesn't show.
- A bridge older than 0.75.53 gets whole clicks and drags, as before, and no clipboard.
- Scrolling stops when the fingers lift: a trackpad's glide isn't sent.
- Pictures and files don't go across by copy and paste.
- macOS tells a running program only the Screen Recording answer from when it started. So the bridge asks a
  new program of its own, and when that one is allowed and it isn't, a bridge launchd runs stops and comes
  back with the permission; Screen permissions follows along and shows "Starting" meanwhile. A bridge run by
  hand stays up and needs restarting by hand. macOS may ask again from time to time.
- A sleeping display is woken when the view opens. A Mac at its login window shows that window, and typing
  the password there works like any other typing.

## Testing

`HERMES_SCREEN=mac-screen` opens the full view and `HERMES_SCREEN=mac-pip` the small picture, both without the
switch on. `HERMES_SIDEWAYS=1` turns an iPhone simulator on its side as a live view opens. A bridge run from a terminal has that terminal's permissions, not the ones
launchd's copy has, so it says nothing about what the installed bridge is allowed.
