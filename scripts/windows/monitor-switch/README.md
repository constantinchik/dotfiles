# monitor-switch (Windows)

Switches the LG OLED between the Windows PC and the Mac when the USB switch moves the small
USB hub (Glove80). Runs on Windows only; nothing is needed on the Mac.

    powershell -ExecutionPolicy Bypass -File scripts\windows\monitor-switch\install.ps1    # build, start, start at login
    %USERPROFILE%\monitor-switch\monitor-switch.exe status|windows|mac
    powershell -ExecutionPolicy Bypass -File %USERPROFILE%\monitor-switch\uninstall.ps1      # stop, remove from login, delete

Log: `%USERPROFILE%\monitor-switch\log.txt`. After editing `src\*.cs`, run `install.ps1` again.

It is built with the C# compiler that ships with Windows (.NET Framework 4), so nothing is
installed and no admin rights are needed. It starts from a shortcut in the Startup folder.

| Monitor | Windows | Mac |
|---|---|---|
| LG ULTRAGEAR+ (OLED, main) | DisplayPort: send 0xD0, reads 7 | HDMI 1: send 0x90, reads 6 |
| LG ULTRAGEAR (portrait, 27GN800) | HDMI 2 | HDMI 1: switch by hand |

## How it works

- **Trigger:** "at this PC" while the Glove80 (`USB\VID_16C0&PID_27DB`) or its small hub
  (`USB\VID_1A40&PID_0101`) is present, so one unplugged device can't trigger a switch.
  The MiniFuse is ignored because it sometimes freezes.
- **Only real clicks:** changes are ignored for 30 s after start and from sleep until 20 s
  after wake; the USB state is just re-read then.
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
