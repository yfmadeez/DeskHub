# DeskHub

**Tools for working on your office PC remotely, with the free version of AnyDesk or any other remote-desktop app.**

- **Screen privacy:** black out the office monitor while you work, with no paid "privacy mode" needed.
- **[Block the keyboard and mouse](#block-the-keyboard-and-mouse) (optional):** stop anyone at the desk from typing or clicking while you work, in the same click.
- **[Remote mic](#remote-mic) (optional):** let Slack, Zoom and other apps on the office PC hear you, with nothing to install where you sit.
- **[Printing](#printing) (optional):** print from any program and pick the computer by name, the office PC or the one you are sitting at.

Only want the screen part? It's also available by itself as [Screen Privacy](https://github.com/yfmadeez/screen-privacy).

## Screen privacy

Remote-desktop apps such as the free version of AnyDesk have no privacy mode. While you work from home, anyone walking past your office desk can watch your screen. DeskHub fixes that. One hotkey turns the *physical* monitor fully black while your remote session keeps showing the screen normally. When you lock the PC, the monitor turns back on by itself.

It works by talking to the monitor itself over **DDC/CI**, the same channel the monitor's own buttons use, with NirSoft's free [ControlMyMonitor](https://www.nirsoft.net/utils/control_my_monitor.html). Windows keeps drawing the screen as usual, so AnyDesk, TeamViewer, Chrome Remote Desktop, screen sharing in Slack or Teams, and so on all keep working.

## Features

- **Full blackout:** puts the monitor panel in standby. You can choose dim-only instead.
- **Hotkeys you choose:** the installer asks for your own key combinations (the defaults are `Ctrl+Alt+F` for dark and `Ctrl+Alt+O` for on).
- **Automatic restore:** the screen comes back on when the PC is locked, unlocked or signed in to.
- **Keep dark:** if someone wakes the monitor with its buttons, it goes dark again within a few seconds, with an optional pop-up alert and log.
- **Block the keyboard and mouse at the PC (optional):** going dark can also stop anyone at the desk from typing or clicking, in the same click. It works with Chrome Remote Desktop too, which has no such option. See [Block the keyboard and mouse](#block-the-keyboard-and-mouse).
- **On-screen badge:** a small "● SCREEN DARK" badge shows *you* (through the remote session) that the monitor is really off. You can drag it, close it with ✕, and it remembers where you put it.
- **Tray icon:** a green dot when the screen is on, red when it's dark, with a menu (Go dark, Screen on, Show badge, Reset badge position).
- **Nothing extra to install:** everything runs on what comes with Windows. AutoHotkey is supported but optional.
- **Taskbar button:** a one-click "Go Dark" shortcut to pin.
- **Fast restore:** brightness comes back the moment the monitor has woken up, with no fixed wait.
- **Everything in one settings file:** `config.ini`.

## Requirements

- Windows 10 or 11.
- A monitor with **DDC/CI** support, which most monitors made in the last 10+ years have. On some monitors it's off by default, so look for "DDC/CI" in the monitor's on-screen menu and turn it on.
- Nothing else. [AutoHotkey v2](https://www.autohotkey.com) is supported as an alternative, but not needed.

## Install

1. Download this repo (**Code → Download ZIP**) and unzip it somewhere permanent, for example `Documents\DeskHub`.
2. Double-click **`install.bat`**. It:
   - downloads ControlMyMonitor from nirsoft.net, if it isn't there yet
   - checks that your monitor answers DDC/CI
   - starts the built-in companion (hotkeys, tray icon, badge), or falls back to Windows hotkeys on PCs where PowerShell is restricted
   - asks you to **pick your own hotkeys**. Press Enter to keep the defaults, but choosing your own is recommended: the defaults are public (they're in this README), so anyone who knows them could turn your screen back on.
   - asks whether going dark should also [block the keyboard and mouse](#block-the-keyboard-and-mouse) at the PC
   - creates the hotkeys, the desktop shortcuts and the automatic-restore task
   - adds **Go Dark** and **Screen ON** to the Start menu
   - offers to set up the [remote mic](#remote-mic) and [printing](#printing)
   - offers to open the folder with **Go Dark** selected, so you can right-click it → **Pin to taskbar** (on Windows 11 this may be under *Show more options*). Windows doesn't let installers pin to the taskbar themselves.

If you set `Hotkeys=autohotkey` but AutoHotkey can't be downloaded or installed (no internet, blocked site, no permission), the installer carries on with the built-in mode.

If Windows warns you that the files came from the internet, click **More info → Run anyway**.

If you already use Screen Privacy on this PC, DeskHub takes its place: the installer removes its hotkeys, task and Start menu entries. Your old settings aren't copied, so pick your hotkeys again. You can then delete the old folder.

You can run `install.bat` again at any time, for example after changing settings. It updates everything in place.

## Use

| What | How |
|---|---|
| Go dark | `Ctrl+Alt+F` (or your own key combination), the **Go Dark** taskbar button, **Go Dark** in the Start menu, or the **Screen OFF** desktop shortcut |
| Screen back on | `Ctrl+Alt+O` (or your own key combination) or the **Screen ON** desktop shortcut |
| Automatic | Locking, unlocking or signing in turns the screen back on |
| Badge | Drag to move · ✕ to hide until the next dark period · tray menu → *Show badge* / *Reset badge position* |
| Tray icon | Green dot = screen on, red = dark. Right-click for the menu. |

**Typical remote session:** connect, press `Ctrl+Alt+F`, work, then lock the PC (for example with AnyDesk's lock action) and disconnect. The office monitor comes back on, showing the Windows lock screen.

**At the office with the screen still dark?** Press `Ctrl+Alt+O`; you don't need to see the screen. Or press `Win+L` and sign in, or use the monitor's own buttons.

## Remote mic

AnyDesk lets you hear the office PC, but doesn't send your microphone to it. Remote Mic does, for any app on that PC (Slack, Zoom, Teams, browsers), not just Chrome.

**Set up once, on the office PC only:** double-click **`install-mic.bat`** (or answer **Y** when `install.bat` asks). It adds a small tray app and offers to install [VB-CABLE](https://vb-audio.com/Cable/), a free virtual cable. Restart the PC afterwards. Then choose **CABLE Output** as the microphone in Slack or any other app.

**Each time:**

1. Connect to the office PC and open **Remote Mic** (Start menu or tray icon).
2. Click **Copy mic link** and paste the link into a browser where you are sitting. Or scan the QR code with your phone and use the phone as the mic.
3. Click **Start mic** and allow the microphone.

Where you sit, nothing is installed and there's no sign-in, so this also works on a shared computer that is wiped after each use. Close the page to turn the mic off.

- **The link is a key.** Anyone who has it can connect, so keep it private. Locking the office PC ends the connection and makes a new link. For your own phone or home computer, tick **Keep the same link** and bookmark it.
- **Use headphones** if people hear an echo.
- **Privacy:** the sound goes directly between the two computers, encrypted, and is never stored. To find each other they swap a few encrypted messages through [ntfy.sh](https://ntfy.sh), which can't read them, and ask Google's STUN server for their internet address.
- **Strict networks:** some company or public networks block direct connections. The page tells you if that happens; your phone on mobile data usually still works.
- **Tray icon:** green = connected, grey = waiting, orange = connecting, red = needs attention.

### How it works, in simple terms

Think of it as a private phone call from the web page to the office PC, which then feeds the call into Slack as if a microphone were plugged in there.

1. **The link is the phone number and the key.** Remote Mic on the office PC makes a link with a long random code in it. Only someone with that link can connect.
2. **The page asks to connect.** When you click **Start mic**, the page and the office PC find each other by swapping a few locked notes through a public message board (ntfy.sh). Only the two of them have the key.
3. **Your voice goes straight across.** Once they've found each other, the sound travels directly between the two, encrypted. It doesn't pass through the message board, and AnyDesk isn't involved.
4. **A virtual cable makes it a microphone.** The office PC plays your voice into VB-CABLE, which works like a cable from a speaker to a microphone socket. Whatever goes in at *CABLE Input* comes out at *CABLE Output*, and Slack listens there.

```mermaid
flowchart LR
  subgraph you["Where you sit"]
    M[Microphone] --> P[Web page]
  end
  subgraph office["Office PC"]
    R[Remote Mic app] --> C["VB-CABLE"] --> S["Slack, Zoom, Teams..."]
  end
  P == "your voice, direct and encrypted" ==> R
  P <-. "a few encrypted messages to find each other" .-> N[ntfy.sh]
  N <-.-> R
```

You hear the other people through AnyDesk, as you do now. Remote Mic only carries your voice to the office PC.

### How it works, technically

- **The two sides:** the sender is a static page (`mic/index.html`) on GitHub Pages. The receiver (`mic/receive.html`) runs in a WebView2 window hosted by `remote-mic.ps1`, a PowerShell tray app.
- **The code:** 26 random characters (130 bits), placed after the `#` in the link. Browsers don't send that part to the web server, so GitHub never receives it. HKDF-SHA-256 turns the code into two things: the ntfy topic name and an AES-256-GCM key.
- **Finding each other (signaling):** both sides listen to the topic over server-sent events. The receiver announces `ready`, the page sends a WebRTC `offer`, the receiver returns an `answer`, and either side can end with `bye`. Each message is compressed, encrypted with the key and sent with caching off. Messages more than 5 minutes old are ignored.
- **The sound:** a one-way WebRTC audio track, encrypted with DTLS-SRTP. The certificate fingerprints travel inside the encrypted messages, so ntfy can't put itself in the middle. The browser does the noise suppression, echo cancellation and volume control.
- **Getting through routers:** each side asks a STUN server for its public address, then they try to connect directly (ICE). There is no TURN relay, so a network that blocks direct connections stops it.
- **Into the apps:** the receiver plays the track to *CABLE Input* with `setSinkId`. If no cable is found, it stays muted instead of playing your voice through the office speakers.
- **Staying connected:** if the connection drops, the page calls again, waiting 5 seconds at first and up to 10 minutes later on. A receiver that restarts with the same link announces itself, so an open page reconnects right away.
- **Ending:** locking Windows sends `bye` and makes a new code, so the old link stops working (unless **Keep the same link** is ticked). The page then turns the mic off.
- **What outside services can see:** ntfy sees both internet addresses, a random topic name and encrypted messages. The STUN server sees both internet addresses. Neither receives the sound.

## Printing

Print from any program on the office PC and choose, by computer name, where the paper comes out: at the office PC, or where you are sitting. It works with AnyDesk, Chrome Remote Desktop, Windows Remote Desktop and others.

**Set up once, on the office PC only:** double-click **`install-print.bat`** (or answer **Y** when `install.bat` asks). It adds a printer called **DeskHub**, for which Windows asks an administrator's permission.

**Each time:** choose **Print** in any program and pick the **DeskHub** printer. A window opens with a preview and two choices, each showing the computer's name:

- **Remote · the computer you control:** pick any printer installed on the office PC. You can set copies, pages, color, sides, paper size and tray, direction, several pages on one side, size, quality and order, or open the printer's own settings.
- **Local · where you are sitting:** there are two ways.
  - **Through the browser**, which works with any remote-desktop app. Click **Copy print link** and open it in a browser where you are sitting. Nothing is installed and there's no sign-in, so a shared computer that is wiped after each use is fine. The document goes there directly, and that browser's own print window opens with the printers and options of that computer. The page stays connected for the next document.
  - **Through AnyDesk or Windows Remote Desktop**, if its printer is installed on the office PC (*AnyDesk Printer*, or a printer marked *redirected*). These are listed under the local computer, because that is where they print.

You can also open a PDF from **DeskHub Print** in the Start menu, or save any document as a PDF.

- **The local computer's name:** a web page can't read it. Windows Remote Desktop and AnyDesk pass a name on, and DeskHub shows that. Otherwise type it once, in the window or on the page. For AnyDesk it is the name set in AnyDesk there, which may be a person's name; if you change it, DeskHub remembers yours for that AnyDesk address.
- **The link is a key,** as with the remote mic: keep it private. Locking the office PC ends the connection and makes a new link, unless you tick **Keep the same link**.
- **Privacy:** documents go directly between the two computers, encrypted. The office PC deletes its copy when the window closes. Click **Remove** or close the page to discard it where you sit.
- **Strict networks** can block the direct connection, as with the remote mic. The page tells you if that happens.
- **One Windows user per PC:** the DeskHub printer belongs to the user who ran the installer.

## With or without AutoHotkey

You don't need AutoHotkey. The default **built-in** mode uses only what comes with Windows (PowerShell) and has every feature. The installer picks the best mode that works on your PC:

| Feature | `builtin` (default) | `autohotkey` | `windows` (fallback) |
|---|:-:|:-:|:-:|
| Go dark / screen on (shortcuts, taskbar, Start menu) | ✅ | ✅ | ✅ |
| Automatic restore on lock / unlock / sign-in | ✅ | ✅ | ✅ |
| Keep dark + wake alert pop-up + wake log | ✅ | ✅ | ✅ |
| Block the keyboard and mouse here | ✅ | ✅ | ⚠️ needs PowerShell |
| Your own hotkeys | ✅ instant | ✅ instant | ⚠️ can lag 1–2 s, no `Win` key |
| "SCREEN DARK" badge (drag, close, remembered spot) | ✅ | ✅ | ❌ |
| Tray icon with menu | ✅ green/red dot | ✅ | ❌ |
| Needs extra software | No | AutoHotkey v2 | No |

- **builtin:** recommended for everyone.
- **autohotkey:** the same features, if you already use AutoHotkey and prefer it (it uses a little less memory).
- **windows:** used automatically only on PCs where PowerShell is restricted (some company or public PCs). Everything still works except the badge and tray icon, and the hotkeys may be a bit slower. See *Locked-down PCs*.

## Block the keyboard and mouse

With `BlockInput=1`, going dark also blocks the real keyboard and mouse at the PC, while yours keep working through the remote session. So one click does both. The installer asks about it, and you can change it at any time in the tray menu under **Going dark also**. To block without going dark, use **Block keyboard and mouse here** in the same menu. The badge adds **INPUT BLOCKED** while it is active.

It works with any remote-desktop app that sends input the standard Windows way, as Chrome Remote Desktop does. If an app's input can't be recognised, nothing is blocked and the badge doesn't say it is.

**You can't get locked out:**

- Remote input always keeps working. Blocking only starts once some has arrived.
- **At the desk:** press your "screen on" hotkey, or press `Ctrl+Alt+Del` and choose *Lock*. Either one unblocks everything.
- **If the connection drops:** blocking stops after 10 minutes without remote input (`BlockInputTimeout`), and resumes when remote input comes back.
- **If the tool stops or crashes:** Windows removes the block immediately.

**Limits:**

- While a program running *as administrator* is the active window, Windows doesn't let normal programs block input, so the desk keyboard and mouse can work there.
- Touchscreens may not be blocked. The power button and `Ctrl+Alt+Del` never are.
- It keeps passers-by off your session. For real security, lock the PC.

## Locked-down PCs (company or public computers)

Some PCs block extra software or restrict PowerShell. DeskHub notices this and switches to the next best mode by itself. You don't need to do anything:

| What's blocked | What happens |
|---|---|
| AutoHotkey (only matters with `Hotkeys=autohotkey`) | Uses the built-in mode instead. |
| PowerShell restricted (it runs, but can't start the built-in mode) | The installer switches to Windows hotkeys (`Hotkeys=windows`). |
| PowerShell blocked completely | `install.bat` runs a basic installer that needs no PowerShell, and sets up Windows hotkeys, the shortcuts and the automatic restore. |
| The main installer stops with an error | `install.bat` runs the basic installer instead. |
| The built-in mode stops working later (for example after a policy change) | At the next sign-in, the hotkeys move to Windows hotkeys automatically, and a message says so once. If the built-in mode works again later, it takes the hotkeys back by itself. |

In every case you keep going dark, turning the screen back on, automatic restore, keep-dark, the wake alert and the wake log. Only the badge and tray icon need the built-in or AutoHotkey mode. The optional [remote mic](#remote-mic) and [printing](#printing) do need PowerShell on the office PC. `uninstall.bat` has the same fallback.

## Settings (`config.ini`)

Open `config.ini` in Notepad. Use the format `Name=Value` with no spaces around `=`. Settings marked **re-run install** need `install.bat` run again; the rest take effect the next time they're used. For the hotkey and badge settings, run `install.bat` again (or, in built-in mode, right-click the tray icon → *Exit*, then double-click `companion.vbs`; with AutoHotkey, double-click `hotkeys.ahk`).

### Monitor

| Setting | Default | Meaning |
|---|---|---|
| `Monitor` | `Primary` | Which monitor to control. Use a ControlMyMonitor monitor name (e.g. `\\.\DISPLAY1\Monitor0`) for a specific one. |
| `Standby` | `1` | `1` = full blackout (panel standby). `0` = dim only (faster wake, not fully black). |
| `StandbyValue` | `4` | Power value sent for standby (VCP D6): `4` = standby, `5` = off. Some monitors only accept one of them. |
| `DarkBrightness` / `DarkContrast` | `0` / `0` | Brightness and contrast while dark. |
| `DefaultBrightness` / `DefaultContrast` | `70` / `50` | Restored if no saved value exists yet. |
| `WakeAttempts` | `30` | How many times to retry restoring brightness while the monitor wakes (each try takes about 0.3 s). |

### Hotkeys

| Setting | Default | Meaning |
|---|---|---|
| `Hotkeys` | `builtin` | `builtin` (instant hotkeys, badge and tray icon with nothing extra), `autohotkey` (the same via AutoHotkey v2), `windows` (Windows shortcut hotkeys only, can lag, no badge), or `none`. See *With or without AutoHotkey*. **Re-run install.** |
| `HotkeyDark` | `Ctrl+Alt+F` | Key combination for going dark, for example `Ctrl+Alt+K` or `Ctrl+Shift+F9`. Must include `Ctrl`, `Alt` or `Win` (`Win` doesn't work with `Hotkeys=windows`). The installer asks for it. |
| `HotkeyOn` | `Ctrl+Alt+O` | Key combination for turning the screen back on. |

### Block the keyboard and mouse

| Setting | Default | Meaning |
|---|---|---|
| `BlockInput` | `0` | `1` = going dark also blocks the real keyboard and mouse at this PC. |
| `BlockInputTimeout` | `10` | Stop blocking after this many minutes without remote input. `0` = never. |

### Automatic restore (re-run install)

| Setting | Default | Meaning |
|---|---|---|
| `RestoreOnLock` | `1` | Turn the screen on when the PC is locked. |
| `RestoreOnUnlock` | `1` | …when it's unlocked. |
| `RestoreOnSignIn` | `1` | …when you sign in. |

### Keep dark

| Setting | Default | Meaning |
|---|---|---|
| `KeepDark` | `1` | While dark, re-darken the monitor if someone wakes it. |
| `KeepDarkSeconds` | `3` | How often to check, in seconds. |
| `WakeAlert` | `1` | Show a pop-up when that happens, so you see it through your remote session. |
| `WakeLog` | `1` | Add a line to `wake-log.txt` each time. |

### On-screen badge and tray icon (`builtin` or `autohotkey` mode)

| Setting | Default | Meaning |
|---|---|---|
| `Indicator` | `1` | Show the badge while dark mode is on and the monitor confirms it's off. Windows' own display sleep doesn't trigger it. |
| `IndicatorText` | `SCREEN DARK` | The badge text. |
| `IndicatorPosition` | `bottom-left` | Default spot: `bottom-left`, `bottom-center`, `bottom-right`, `top-left`, `top-center` or `top-right`. A position you set by dragging overrides it. |
| `CheckSeconds` | `5` | How often to check whether the monitor is really off. |

### Remote mic (takes effect the next time Remote Mic starts)

| Setting | Default | Meaning |
|---|---|---|
| `MicPage` | this project's GitHub page | The web page the mic link opens. Change it if you host your own copy of the `mic` folder (it must be `https`). |
| `MicServer` | `https://ntfy.sh` | The [ntfy](https://ntfy.sh) server that passes the encrypted connection messages. |
| `MicStun` | `stun:stun.l.google.com:19302` | The server that tells each side its internet address. |

### Printing (takes effect the next time DeskHub Print starts)

| Setting | Default | Meaning |
|---|---|---|
| `PrintPage` | this project's GitHub page | The web page the print link opens. Change it if you host your own copy of the `print` and `mic` folders (it must be `https`). |

It also uses `MicServer` and `MicStun` above.

### Diagnostics

| Setting | Default | Meaning |
|---|---|---|
| `TimingLog` | `0` | `1` = write the timing of every restore to `on-timing.log`. |

## Good to know

- **Who sees the badge?** It's drawn on the real screen. Nobody at the desk sees it, because the monitor is off whenever it shows. If someone wakes the monitor, they'd see it for a few seconds, along with your screen, until *Keep dark* blacks it out again.
- **Darkening isn't locking.** Someone at the desk can still press the monitor's power button, and can use the keyboard and mouse unless you [block them](#block-the-keyboard-and-mouse). DeskHub hides your screen from people walking past; it can't stop someone who sits down at your desk on purpose.
- **Waking takes about 1.5 seconds.** That's the monitor powering its panel up, and no software can skip it. With `Hotkeys=windows`, Windows itself can add a second or two before the script even starts, which is why the built-in mode is the default.
- **Monitor ignores it?** Turn on DDC/CI in the monitor's menu. Try `StandbyValue=5`, or `Standby=0` for dim-only.
- **Remote view goes black too?** A few monitors make Windows think they were unplugged when in standby. Set `Standby=0`, or use an HDMI dummy plug.
- **Several monitors?** Set `Monitor` to the one you want. Run `ControlMyMonitor.exe` to see the names.
- **VBScript:** the shortcuts use small VBScript helpers (`.vbs`) to run without flashing a window. VBScript is part of Windows today, but Microsoft plans to turn it off by default in a future Windows version. If that happens on your PC, it can be turned back on under *Settings → System → Optional features → VBScript*.

## Uninstall

Double-click **`uninstall.bat`**. It turns the screen back on, then removes the scheduled task, the hotkeys, the shortcuts, the remote mic and the DeskHub printer. VB-CABLE stays; remove it under Windows Settings → Apps if you don't need it. Then delete the folder. If you pinned **Go Dark** to the taskbar, unpin it yourself.

## Files

| File | What it does |
|---|---|
| `install.bat` / `install.ps1` | Installer (safe to re-run) |
| `install-fallback.vbs` | Basic installer, used automatically when PowerShell is blocked |
| `uninstall.bat` / `uninstall.ps1` / `uninstall-fallback.vbs` | Uninstaller, with the same fallback |
| `install-mic.bat` / `install-mic.ps1` | Remote mic installer (safe to re-run) |
| `config.ini` | All settings |
| `Screen OFF.bat` | Goes dark |
| `Screen ON.bat` | Turns the screen back on |
| `keep-dark.bat` | Re-darkens the monitor while dark mode is on |
| `block-input.ps1` / `block-input.bat` | Blocks the real keyboard and mouse while `block.flag` exists |
| `companion.ps1` / `companion.vbs` | Built-in mode: hotkeys, badge and tray icon (no extra software) |
| `hotkeys.ahk` | The same for `Hotkeys=autohotkey` |
| `remote-mic.ps1` / `remote-mic.vbs` | The remote mic tray app and its launcher |
| `mic/` | The remote mic pages: `index.html` opens where you sit, `receive.html` runs in the tray app |
| `install-print.bat` / `install-print.ps1` | Printing installer (safe to re-run) |
| `print.ps1` / `print.vbs` | The print window and its launcher |
| `print-pdf.ps1` / `print-lib.ps1` | Does the printing, and what it shares with the window |
| `print/` | The print pages: `index.html` opens where you sit, `dialog.html` is the print window |
| `install-common.ps1` | What the remote mic and printing installers share |
| `load-config.bat`, `run-hidden.vbs`, `notify.vbs` | Helpers |

## Credits

- Created by [yfmadeez](https://github.com/yfmadeez): the idea and most of the design. That includes everything driven by one settings file, the choice between AutoHotkey and Windows hotkeys, the on-screen badge you can drag and close, private hotkeys chosen at install, making every feature work without AutoHotkey, the logging switch, the push for fast restore with clear feedback, and all the testing on a real office PC over AnyDesk.
- Built with [Claude](https://claude.ai) by Anthropic. Claude wrote the code, the installer and this README, and contributed the DDC/CI approach with ControlMyMonitor, the automatic restore on lock/unlock, the keep-dark watcher and the timing diagnostics.
- [ControlMyMonitor](https://www.nirsoft.net/utils/control_my_monitor.html) by NirSoft (freeware; downloaded by the installer, not included here)
- [AutoHotkey](https://www.autohotkey.com) (optional alternative)
- Remote mic: [VB-CABLE](https://vb-audio.com/Cable/) by VB-Audio (donationware) and [WebView2](https://developer.microsoft.com/microsoft-edge/webview2/) by Microsoft, both downloaded by the installer; [ntfy](https://ntfy.sh); [qrcode-generator](https://github.com/kazuhikoarase/qrcode-generator) by Kazuhiko Arase (MIT, included)

## License

MIT, see [LICENSE](LICENSE).
