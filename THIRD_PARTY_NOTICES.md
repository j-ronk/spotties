# Third-party notices

Spotties contains code ported from BrightIntosh and MonitorControl's MediaKeyTap, and ships the Sparkle framework.

## BrightIntosh (GPL-3.0)

https://github.com/niklasr22/BrightIntosh, commit bab8f8f (2026-12-11). Copyright Niklas Rousset and contributors.

- `Sources/SpottiesKit/Core/HDRLifecycle.swift`: `BoostGamma.factor` is `GammaTechnique.gammaFactor` with the
  MacBook Pro XDR values from `Utils.getScreenRefGamma` (reference EDR 3.2, bonus 0.59, maximum EDR 16).
  `HDRLifecycle` is a port of `GammaTechnique.updateHDRAvailability`, `beginHDREngagement`,
  `stabilizedHDRRecoveryAvailability`, `beginHDRRecovery` and their timings. `Glide` is the gamma fade
  (smoothstep, 0.2 s).
- `Sources/SpottiesKit/Devices/EDRBooster.swift`: `HDRTriggerWindow` is `OverlayWindow`/`OverlayWindowController` in
  their 1×1 trigger form, `HDRTriggerView` is `Overlay` (MTKView, extended linear sRGB, clear 1.6, 5 fps). The
  booster's fade, upward deferral, poll intervals and drift repair follow `GammaTechnique`.
- `Sources/SpottiesKit/Devices/DisplayGamma.swift`: 256-entry table capture, multiplying the table by the factor,
  the faded-out baseline guard (`GammaTable.fadedOutEndpointThreshold`) and the drift check
  (`reapplyIfLastValuesDrifted`, tolerance 0.003).

## MonitorControl MediaKeyTap (MIT)

https://github.com/MonitorControl/MediaKeyTap, commit 22293b6, as used by
https://github.com/MonitorControl/MonitorControl. Copyright Nicholas Hurden, MonitorControl contributors.

- `Sources/SpottiesKit/Devices/BrightnessKeyTap.swift`: the event tap setup (session tap, head insert, filtering
  tap on NX key-down and NX system-defined) and catching brightness keys both as system-defined keys 2/3 and as
  key-downs with keycodes 144/145.

```
Copyright (c) 2016 Nicholas Hurden

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Lunar (GPL-3.0)

https://github.com/alin23/Lunar, commit 06950e2. Read for reference only: its XDR and sub-zero code isn't in the
public repository, and no Lunar code is in Spotties.

## Sparkle

Spotties updates itself with Sparkle 2.10.1, <https://sparkle-project.org>, under the MIT License. Sparkle also
includes code under the licences listed in its LICENSE file (bsdiff, sais-lite and others), shipped with its source at
<https://github.com/sparkle-project/Sparkle/blob/2.10.1/LICENSE>.

```
Copyright (c) 2006-2013 Andy Matuschak.
Copyright (c) 2009-2013 Elgato Systems GmbH.
Copyright (c) 2011-2014 Kornel Lesiński.
Copyright (c) 2015-2017 Mayur Pawashe.
Copyright (c) 2014 C.W. Betts.
Copyright (c) 2014 Petroules Corporation.
Copyright (c) 2014 Big Nerd Ranch.
All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```
