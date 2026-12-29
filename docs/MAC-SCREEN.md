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
  five seconds for a newer picture. `POST /screen/input` takes a click, a right-click, a drag, scrolling,
  typed text and a named key (with modifiers), placed by fractions of the picture. Nothing else can be asked
  for: there is no command, no file and no clipboard in it.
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

- **The full view** (`MacScreenView`): a finger moves the pointer, a tap clicks under it, two fingers scroll,
  two fingers tapped right-click, and touching and holding then moving drags. **Touch** clicks where you tap
  instead. The picture has no pointer in it (macOS leaves it out), so the app draws its own.
- **Zoom.** A desktop is wide and a phone is tall. 1×, 2× and 3× make the picture wider than the view, and it
  slides to keep the pointer in sight (`MacScreen.origin`).
- **Keys.** Typed text goes as the characters themselves, so it doesn't depend on the Mac's keyboard layout.
  The keys menu has Escape, Tab, Space, the arrows and a few Command shortcuts.
- **The small picture.** The shrink button floats the screen in a corner, the same tile the bot browser uses
  (`BrowserPiP`, with `BrowserTile.macScreen` standing in for a tab), and it can go on to the system's picture
  in picture. With **Show the screen as a bot uses the Mac** on, it comes up by itself when a bot in an open
  chat takes a `computer_use` step, with that bot's face, and goes a few seconds after the turn ends.

## Limits

- The main display only.
- A Mac only. On Linux the bridge says it can't, and the setting doesn't show.
- A drag is sent when the finger lifts, not as it moves.
- macOS tells a running program only the Screen Recording answer from when it started. So the bridge asks a
  new program of its own, and when that one is allowed and it isn't, a bridge launchd runs stops and comes
  back with the permission; Screen permissions follows along and shows "Starting" meanwhile. A bridge run by
  hand stays up and needs restarting by hand. macOS may ask again from time to time.
- A sleeping display is woken when the view opens. A Mac at its login window shows that window, and typing
  the password there works like any other typing.

## Testing

`HERMES_SCREEN=mac-screen` opens the full view and `HERMES_SCREEN=mac-pip` the small picture, both without the
switch on. A bridge run from a terminal has that terminal's permissions, not the ones
launchd's copy has, so it says nothing about what the installed bridge is allowed.
