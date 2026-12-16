<p align="center"><img src="docs/images/icon.png" width="128" height="128" alt="Spotties icon"></p>

<h1 align="center">Spotties</h1>

<p align="center">A free Mac app that lets your brightness keys go darker than the minimum and brighter than the maximum.</p>

<p align="center"><a href="../../releases/latest"><b>Download, it's free</b></a> · Apple Silicon MacBook Pro with an XDR display · macOS 26 or later</p>

<p align="center">
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/popup-dark.png"><img src="docs/images/popup-light.png" width="368" alt="Brightness popup"></picture>
  <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/menu-dark.png"><img src="docs/images/menu-light.png" width="280" alt="Menu bar panel"></picture>
</p>

I wanted my MacBook Pro's brightness keys to go darker at night and brighter in the sun. That's it. So F1 and F2
now just keep going. Below the stock minimum the screen dims further, and above it the XDR panel's extra headroom
kicks in. Same keys, same little popup, and a small menu with a couple of switches. No settings window to dig
through.

It's free. There's no trial or paid version, and you don't need an account.

Spotties are the spotlights Aussies bolt to a 4WD's bull bar. You flick them on when the regular headlights
aren't enough.

## The scale

Your eye judges brightness by ratios. Going from 2 to 4 nits looks about as big a jump as 200 to 400. So the steps
are spaced evenly in log luminance. Inside each zone every press is the same ratio, so it looks like the same change.

There are 29 steps in three zones:

| Zone | Steps | Range |
|---|---|---|
| Extra dark | 5 | 0.3 to 2.4 nits, below the stock minimum |
| Normal | 19 | 4 to 500 nits, the same range macOS gives you |
| Boost | 5 | 574 to 1000 nits, using the XDR headroom |

The stock minimum and maximum both land exactly on a step, so the normal range lines up with what you're used to.
The maths, if you care: nits = start × (end / start)^(position in zone).

## Install

Grab the DMG from [Releases](../../releases/latest), open it and drag Spotties to Applications. It checks for
updates once a day, and there's Check for Updates… in the menu if you're impatient.

First run:

1. Turn off "Automatically adjust brightness" in System Settings > Displays. Spotties doesn't fight macOS. If
   something else moves the backlight, it just follows.
2. Allow Spotties in System Settings > Privacy & Security > Accessibility. That's how it hears the brightness
   keys. Until then the menu shows "Allow in Accessibility" and only the slider works.
3. If you run another brightness app, quit it first.

## How it works

Below the stock minimum the backlight sits at its floor and Spotties scales the gamma table down. In the normal
range it's just the backlight. For boost it uses BrightIntosh's trick: a tiny EDR window puts the panel into HDR
mode, then the gamma table gets pushed past 1.0.

The backlight goes through DisplayServices, a private macOS framework. That's why this isn't on the App Store, and
a macOS update could break it. If that happens the menu says "Brightness control unavailable" and the keys go back
to normal. Quit Spotties (or if it crashes) and macOS puts the gamma back by itself.

Building it yourself is in [BUILDING.md](BUILDING.md).

## Credits

The boost technique is ported from [BrightIntosh](https://github.com/niklasr22/BrightIntosh) (GPL-3.0). The key
tap comes from [MonitorControl's MediaKeyTap](https://github.com/MonitorControl/MediaKeyTap) (MIT), and updates
use [Sparkle](https://sparkle-project.org) (MIT). The details are in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Licence

GPL-3.0, because of the BrightIntosh code. See [LICENSE](LICENSE).
