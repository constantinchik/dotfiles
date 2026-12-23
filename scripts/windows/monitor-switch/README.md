# monitor-switch (Windows)

Switches the LG OLED between the Windows PC and the Mac when the USB switch moves the small
USB hub (Glove80). Runs on Windows only; nothing is needed on the Mac.

    powershell -ExecutionPolicy Bypass -File scripts\windows\monitor-switch\install.ps1    # build, start, start at login, power-up task
    %USERPROFILE%\monitor-switch\monitor-switch.exe status|windows|mac
    powershell -ExecutionPolicy Bypass -File %USERPROFILE%\monitor-switch\uninstall.ps1      # remove everything

After editing `src\*.cs`, run `install.ps1` again. It is built with the C# compiler that ships
with Windows (.NET Framework 4); nothing is downloaded. Two pieces start it:

| Piece | Starts | Runs as | Does | Log |
|---|---|---|---|---|
| Watcher | at login, Startup-folder shortcut | you | follows USB clicks; after **wake**, takes the OLED once the Glove80/hub is back (within 60 s); on **shutdown** (not restart or logoff) sends the OLED to the Mac | `%USERPROFILE%\monitor-switch\log.txt` |
| Power-up task `monitor-switch boot` | at boot, before login (Task Scheduler) | SYSTEM | if the Glove80/hub is at this PC, OLED to Windows; otherwise leaves it | `C:\Program Files\monitor-switch\log.txt` |

The power-up task needs one admin prompt during install. It runs a copy in Program Files so
that only admins can change the program SYSTEM runs. Restart vs shutdown is read from the
System log (event 1074, "restart" / "power off"). Fast Startup must stay off, or the boot
task won't run on power-up (it was off when this was set up).

A USB switch click can't wake this PC from sleep: no USB hub or controller here is wake
programmable, and devices re-plugged during sleep lose their wake permission, so the keyboard
won't wake it either. Wake it with the power button; the OLED follows once USB is back (~15 s).
install.ps1 only shows the admin prompt when the source changed since the last install.

| Monitor | Windows | Mac |
|---|---|---|
| LG ULTRAGEAR+ (OLED, main) | DisplayPort: send 0xD0, reads 7 | HDMI 1: send 0x90, reads 6 |
| LG ULTRAGEAR (portrait, 27GN800) | HDMI 2 | HDMI 1: switch by hand |

## How it works

- **Trigger:** "at this PC" while the Glove80 (`USB\VID_16C0&PID_27DB`) or its small hub
  (`USB\VID_1A40&PID_0101`) is present, so one unplugged device can't trigger a switch.
  The MiniFuse is ignored because it sometimes freezes.
- **Only real clicks:** USB changes are ignored for 30 s after start, from sleep until 20 s
  after wake, and during shutdown; the USB state is just re-read then. Power-up and shutdown
  are handled separately (table above).
- **Command:** the OLED ignores the standard input command. It needs LG's VCP 0xF4 sent from
  source address 0x50. Windows' monitor API (dxva2) always sends 0x51, so this talks DDC/CI
  over the NVIDIA driver's I2C (NvAPI) instead: **NVIDIA GPU required.**
- **Reachable while away:** over DisplayPort the OLED stays "connected" while it shows the Mac,
  so the PC can bring it back and Windows doesn't rearrange the displays.
- Every switch is read back (0xF4) and retried up to 8 times; a newer click cancels an older one.

## Why the portrait isn't switched

Tested Dec 2026: the 27GN800 ignores input changes over DDC/CI with VCP 0xF4 and 0x60, sent from
both 0x50 and 0x51, over HDMI and DisplayPort, with Auto Input Switch on and off. It
blips and stays put. While it shows another input it doesn't answer DDC/CI at all, so the PC
couldn't bring it back anyway. Brightness writes do work, and its 0xF4/0x60 readings never change.
