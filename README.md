# Lidless for Windows

[![Build check](https://github.com/jatsrahul/lidless-windows/actions/workflows/build.yml/badge.svg)](https://github.com/jatsrahul/lidless-windows/actions/workflows/build.yml)

Keep your Windows laptop awake, even with the lid closed, from a small switch
in the system tray.

Made for long-running work such as Claude Code sessions, downloads, builds and
servers: close the lid, walk away, and the work keeps going. Free and open
source. Nothing to compile and nothing extra to download.

Looking for the Mac version? See [lidless](https://github.com/jatsrahul/lidless).

## Install

Open **Terminal** or **PowerShell** from the Start menu, paste this one line,
and press Enter:

```powershell
git clone https://github.com/jatsrahul/lidless-windows.git; cd lidless-windows; .\install.cmd
```

Using the old Command Prompt (cmd) instead? Paste this one:

```bat
git clone https://github.com/jatsrahul/lidless-windows.git && cd lidless-windows && install.cmd
```

The installer checks your PC first, then installs and starts Lidless. No
administrator password is needed.

If `git` is not recognised, install it once with `winget install Git.Git`,
close and reopen the terminal, and paste the line again.

## How to use it

Look at the system tray, bottom right of the screen, next to the clock. If the
icon is not there, click the small arrow and drag the **L** icon onto the
taskbar so it stays visible.

| Icon | It means |
| --- | --- |
| Green L | Always On. The PC is being held awake. Hover to see for how long. |
| Grey L | Lidless is off. The PC sleeps normally. |
| Orange L | Paused for low battery, or setup is needed. Hover to see which. |

Click the icon (left or right click) to open the menu:

- **Always On**: ticked by default. Click to untick and let the PC sleep
  normally. Click again to turn it back on. Your choice is remembered.
- **Awake for ...**: how long Lidless has kept the PC awake this stretch.
- **Windows running since restart**: how long Windows itself has been up.
- **Quit Lidless**: closes it and puts normal sleep back.

Lidless starts by itself every time you sign in. There is nothing else to set up.

## Using it with Claude Code and the Claude app

With Always On ticked, closing the lid only turns the screen off. The PC, its
Wi-Fi and every open app keep running, so Claude Code keeps working and the
Claude desktop app stays reachable from your phone.

For that to hold:

- Leave the Claude app (or your terminal running Claude Code) open before you
  close the lid. Lidless keeps the PC awake; it does not open apps for you.
- Stay on a network that does not need a new sign-in after a while.
- Keep the laptop plugged in for long stretches, so the low battery pause
  never kicks in.

## Built-in protection

A closed laptop that stays awake gets warm and drains its battery, so:

- **Low battery**: at 15% or below while unplugged, Lidless steps back and
  lets the PC sleep. It resumes when you plug in.
- Do not put an awake laptop in a closed bag. Leave it somewhere with airflow,
  ideally plugged in.

## Commands

Run these from inside the `lidless-windows` folder. In PowerShell, put `.\` in
front (for example `.\install.cmd`).

| Task | Command |
| --- | --- |
| Install or reinstall | `install.cmd` |
| Only check this PC, change nothing | `install.cmd -CheckOnly` |
| Update to the latest version | `git pull` then `install.cmd` |
| Start it again after quitting | open the Start menu, type `shell:startup`, double-click Lidless |
| See the current lid setting | `powercfg /query SCHEME_CURRENT SUB_BUTTONS LIDACTION` |
| Remove completely | `uninstall.cmd` |

## Uninstall

```powershell
cd lidless-windows; .\uninstall.cmd
```

This stops Lidless, puts your original lid setting back, and removes
everything the installer added.

## How it works

- Windows has a setting for what happens when the lid closes. While Always On
  is ticked, Lidless sets it to "Do nothing" (plugged in and on battery) and
  asks Windows not to sleep when idle.
- Before changing anything it saves your original lid setting. Unticking
  Always On, quitting or uninstalling puts that exact setting back.
- It is a single PowerShell script using tools that ship with Windows, so
  there is nothing to compile and no extra software.
- A shortcut in your Startup folder starts it when you sign in.
- The screen still turns off as usual. Only the PC itself stays awake.

What gets installed:

| Path | What it is |
| --- | --- |
| `%LOCALAPPDATA%\Lidless\Lidless.ps1` | The tray app |
| `%LOCALAPPDATA%\Lidless\state.json` | Your Always On choice and saved lid setting |
| `%LOCALAPPDATA%\Lidless\lidless.log` | A small log, useful if something goes wrong |
| Startup folder, `Lidless` shortcut | Starts it at sign-in |

## What the installer checks first

- Windows 10 (version 1809) or later, or Windows 11
- Windows PowerShell 5.1 (built into Windows)
- `powercfg` is available, and whether this PC has a lid close setting (on a
  desktop without one, Lidless still stops idle sleep)
- The app script has no errors

If any check fails, it stops and tells you why without changing anything.

## Troubleshooting

**No icon in the tray.** Click the small arrow next to the clock; new icons
start hidden there. Drag the L onto the taskbar.

**The PC still sleeps with the lid closed.** Hover over the icon: it may be
paused for low battery. Some work laptops have power settings locked by the
company; Lidless cannot override those.

**The lid setting is stuck on "Do nothing" after a crash.** Start Lidless and
choose Quit from its menu, or run `uninstall.cmd`. Either puts it back.

**Something else.** Open `%LOCALAPPDATA%\Lidless\lidless.log` to see what
Lidless last did.

## Is the code checked?

Yes. Every change is run on a real Windows machine by the build check at the
top of this page: it runs the checks, installs Lidless, confirms it is running
and holding the PC awake, uninstalls it, and confirms everything is put back.

## License

MIT. See [LICENSE](LICENSE).
