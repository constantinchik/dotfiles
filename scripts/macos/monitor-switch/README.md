# monitor-switch (Mac, not in use)

> **Not intended to run with the current desk setup.** The Windows PC does the switching:
> [scripts/windows/monitor-switch](../../windows/monitor-switch/README.md). This version is kept
> for reference, `install-macos.sh` does not offer it, and its `install.sh` needs `--force`.

Switches both LG monitors between the Mac and the Windows PC when the USB switch
moves the small USB hub (Glove80). Runs on the Mac only; nothing is needed on Windows.

    ./scripts/macos/monitor-switch/install.sh --force     # build, start, start at login
    ~/Library/Application\ Support/monitor-switch/monitor-switch status|away|here

Log: `~/Library/Application Support/monitor-switch/log.txt`.
After editing `monitor-switch.swift`, run `install.sh --force` again.

| Monitor | Mac | Windows |
|---|---|---|
| LG ULTRAGEAR+ (OLED, main) | HDMI 1 | DisplayPort |
| LG ULTRAGEAR (portrait) | HDMI 1 | HDMI 2 |

The USB-C to HDMI cable must pass DDC commands. A cable that shows up in `ioreg` as
`BranchDeviceID` "SYNAq" (VMM7100) did not; "cHDMIb" did. A blank `status` reading means
the monitor cannot be reached. The portrait codes are untested until its cable is replaced.
Tests from Windows suggest it won't work anyway: the portrait (27GN800) ignored every DDC
input command (see the Windows README).

## Manual setup on a new Mac

BetterDisplay (Pro), started at login:

1. For each LG: enable flexible scaling, 2560x1440 HiDPI, 144Hz, 8-bit RGB Full.
2. Turn on protection for resolution, refresh rate, rotation, color mode and color profile.
3. Make the OLED the main display and protect it. Arrange the displays, then turn on layout
   protection for the display group.
4. Do not reuse an EDID override from another monitor: it breaks color and identity.

Proxy Audio Device Settings (gives MiniFuse 2 a working volume slider):

1. Output device: MiniFuse 2. Name: MiniFuse (volume). Hide when unavailable: on.
2. Select "MiniFuse (volume)" as the sound output.
