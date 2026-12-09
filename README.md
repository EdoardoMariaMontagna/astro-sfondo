<img src="app/AppIcon-1024.png" alt="Astro Sfondo icon: a stylised solar system" width="128" align="right">

# Astro Sfondo

A live desktop wallpaper for macOS that shows the Earth, the Moon and the seasons **as they are at
this very moment**, together with the state of the climate as measured by the EU's Copernicus
programme: an astronomical perpetual calendar, and a climate dashboard, behind your desktop icons.

![Astro Sfondo on 9 December 2026: the Earth coloured by the Copernicus ERA5 near-surface air temperature anomaly, the Moon at new moon, the almanac panel on the left and the Copernicus climate panel on the right](docs/anteprima.jpg)

*9 December 2026, with the ERA5 temperature anomaly layer from the Copernicus Climate Change
Service and the default location, Greenwich. The app's interface is in Italian.*

## What it shows

- **The Earth in real time.** It turns with sidereal time, the night side shows city lights,
  the axis is tilted by 23.44° and leans towards or away from the Sun as the seasons change, and
  a dot marks the chosen location. Daytime imagery comes from the **Copernicus Sentinel-2**
  satellites of the European Space Agency.
- **The Moon** at its true position along its orbit, always showing the Earth the same face.
- **An almanac panel** with the time and date, day of the year and ISO week; the astronomical
  season, its progress and the next equinox or solstice; sunrise, solar noon, sunset and day
  length for your location; the Moon's phase, illumination and age, and the next phases.
- **An orrery** seen from above the ecliptic north pole: the Earth's orbit with months, equinoxes,
  solstices, the axis and the Moon.
- **A climate panel** based on Copernicus data:
  - global warming today: the daily global mean near-surface air temperature relative to
    pre-industrial times (1850-1900) and to 1991-2020;
  - the daily profile of the current year against the previous one and the 1.5 °C threshold of
    the Paris Agreement;
  - the "warming stripes", one per year from 1940.
- **An optional data layer on the globe**, chosen from the menu bar:
  - **temperature anomaly**: the most recent daily ERA5 map, in a blue–white–red scale from
    −10 °C to +10 °C relative to the 1991-2020 average for that day, with the value at your
    location;
  - **total column ozone**: the latest 3-hourly CAMS field in Dobson units, with the value at
    your location and the area of the Antarctic ozone hole (below 220 DU).
- **Light ambient animation**: twinkling stars and slowly drifting clouds.

## Copernicus and ESA data

| What | Source | How it reaches the app |
|---|---|---|
| Daytime Earth | Sentinel-2 cloudless 2016 by EOX, made from Copernicus Sentinel-2 data (ESA) | included in the repository (CC BY 4.0) |
| Global mean temperature, 1940 to date | ERA5 reanalysis, Copernicus Climate Change Service (C3S), via [Climate Pulse](https://pulse.climate.copernicus.eu) | downloaded daily |
| Daily temperature anomaly map | ERA5, C3S, via Climate Pulse | downloaded daily, when the layer is on |
| Total column ozone | Copernicus Atmosphere Monitoring Service (CAMS), via the ECMWF public WMS | downloaded every 3 hours, when the layer is on |

Data are fetched every 3 hours and on wake, and only what has changed is downloaded. Everything is
kept in `~/Library/Application Support/AstroSfondo/copernicus/`, so the wallpaper keeps working
offline with the last data it received. No account or API key is needed.

Downloads are made by `/usr/bin/curl`, the command-line tool that ships with macOS, rather than by
the app itself. Outgoing-connection firewalls such as LuLu usually allow Apple's own tools, so
they will not ask for a new permission every time the app is rebuilt.

Pre-industrial warming is the ERA5 anomaly relative to 1991-2020 plus 0.88 °C, the offset C3S uses
in its *Global Climate Highlights*. Sources, licences and credits are listed in
[THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).

## Accuracy

`web/astro.js` uses low-precision ephemerides, checked against PyEphem on several dates:

| Quantity | Largest error |
|---|---|
| Position of the Sun | 0.003° |
| Position of the Moon | 0.04° |
| Earth's rotation (sidereal time) | 1.2 s |
| Moon phases | 9 min |
| Equinoxes and solstices | 7 min |
| Sunrise and sunset | 2 s |

The temperature anomaly map is decoded exactly as Climate Pulse encodes it: its area-weighted
global mean reproduces the official daily value to within 0.02 °C (+0.933 °C against +0.919 °C
for 7 December 2026). Ozone values are shown as the 20-25 DU classes of the CAMS colour scale.

Decorative rather than real: the clouds are generated procedurally, not today's clouds, and the
Moon's distance is reduced so that it fits on screen.

## Installation

You need macOS 14 or later, on an Apple silicon or Intel Mac.

### From the .dmg (recommended)

1. Download `AstroSfondo-V.yyyy-mm-dd.dmg` from the
   [Releases](https://github.com/EdoardoMariaMontagna/astro-sfondo/releases) page.
2. Open it and drag **Astro Sfondo** to **Applications**.
3. Open Astro Sfondo from Applications. The first time, macOS blocks it, because the app is not
   signed with a paid Apple certificate: go to **System Settings → Privacy & Security**, scroll to
   the message about Astro Sfondo and choose **Open Anyway**. You only need to do this once.
4. The wallpaper starts and from then on opens at every login (this can be turned off from the
   menu).

To uninstall: in the globe menu, untick **Apri all'accesso** (open at login), choose **Esci da
Astro Sfondo** (quit, which restores your previous wallpaper) and move the app to the Bin.

### From source

You also need Apple's Command Line Tools (`xcode-select --install`).

```bash
git clone https://github.com/EdoardoMariaMontagna/astro-sfondo.git
cd astro-sfondo
./install.sh
```

`install.sh` builds the app into `/Applications/Astro Sfondo.app` (an administrator account is
required) and sets up two login agents: the app itself, which launchd restarts if it ever
crashes, and a daily health check that makes sure everything works and repairs the app by
rebuilding it from source. Built on your own Mac, the app carries no quarantine flag and
Gatekeeper asks nothing.

To uninstall and restore your previous wallpaper: `./uninstall.sh`.

## Using and customising it

The globe icon in the menu bar holds every option. Its labels are in Italian:

| Menu item | What it does |
|---|---|
| **Ricarica lo sfondo** | reloads the wallpaper |
| **Metti in pausa le animazioni** | pauses the ambient animation; Earth, Moon and clock stay exact |
| **Personalizza luogo e impostazioni…** | opens your personal settings file (see below) |
| **Dati Copernicus** | chooses the layer on the globe (*Vista naturale*, natural view; temperature anomaly; ozone), refreshes the data now and shows when they were last updated |
| **Apri all'accesso** | opens the wallpaper at login (`.dmg` installs only) |
| **Esci da Astro Sfondo** | quits and restores your previous wallpaper |

Installed from source, the menu also shows the result of the last health check.

Opening **Astro Sfondo** from Applications or Launchpad while it is running opens this menu: two
wallpapers never run at once.

**Personal settings.** The location (Greenwich by default), the frames per second of the ambient
animation and the Moon's distance are set in `web/config.js`. To change them, put only the values
you want in a personal file:

```js
export const CONFIG = { location: { name: 'Paris', lat: 48.8566, lon: 2.3522 } };
```

then choose **Ricarica lo sfondo**. The file is `web/config.local.js` (ignored by git) for source
installs and `~/Library/Application Support/AstroSfondo/config.local.js` for `.dmg` installs.
Times are shown in your Mac's time zone.

**Other dates.** To see any moment, with any layer:

```bash
"/Applications/Astro Sfondo.app/Contents/MacOS/AstroSfondo" --query "?t=2027-06-21T12:00:00Z&speed=3600&layer=o3"
```

## How it works

```
app/main.swift         desktop-level window (below the icons, on every Space) with a WKWebView;
                       serves web/ through the astro:// scheme, since WebGL needs textures from the
                       same origin, and the Copernicus data as astro://app/dati/; downloads the data
                       with curl; every 3 minutes, and on every change of Space, sets a snapshot of
                       the scene as the system wallpaper, which macOS shows while widgets are moved,
                       in Mission Control and on the lock screen
app/icona.swift        draws the icon (swift app/icona.swift regenerates app/AppIcon.icns)
web/astro.js           ephemerides: Sun, Moon, phases, seasons, sunrise and sunset
web/main.js            three.js scene: ecliptic plane horizontal, scene turning with the Sun (light
                       always from the left), tilted axis, sidereal rotation, data layer
web/clima.js           Copernicus data: ERA5 series, "rg16" anomaly map, CAMS ozone classes,
                       ozone hole area, colour scales and textures
web/clima-pannello.js  climate panel: warming, daily profile, warming stripes, legend
web/nuvole.js          clouds generated at start-up from 3D fractal noise, distributed by latitude
web/panel.js           almanac panel
web/orrery.js          2D orrery
build.sh               builds and installs the app for source installs
release.sh             builds the universal .dmg (Apple silicon and Intel) for the Releases page
verifica.sh            daily health check: app running, code signature, Gatekeeper refusals, scene
                       actually drawn (brightness of the globe in a snapshot), system wallpaper;
                       repairs by restarting or rebuilding from local source; reports new versions
                       of three.js without installing them
```

Measured on an M1 Pro: about 12-13% of one CPU core and about 430 MB of memory across the app and
its WebKit processes, with automatic pausing when the screen is off or the desktop is covered. See
[Energy saving](#energy-saving-risparmio-energetico) for where this cost comes from and how to
lower it.

## Energy saving (Risparmio energetico)

The published code favours image quality. These measurements were made to find out where the
wallpaper's cost actually comes from, and are offered as a starting point for anyone who wants to
rebuild it with different parameters. **None of these changes is applied to the published code.**

**How it was measured.** MacBook Pro 16-inch with M1 Pro (MacBookPro18,1), macOS 27.2.1, built-in
Liquid Retina XDR display with ProMotion (120 Hz), scaled to 1,312 × 848 points (2,624 × 1,696
pixels), natural view. Each variant ran for 45-60 seconds after a restart and was sampled with
`top` every 3 seconds, adding up the app and its three WebKit processes (page, graphics, network).
"Energy" is macOS's energy impact. Repeated runs differ by about half a point.

| Variant | Total CPU (one core = 100%) | Energy | Page memory |
|---|---|---|---|
| Published code (15 fps, Retina 2×, antialiasing) | 12.5% | 13.1 | 361-378 MB |
| 8 fps instead of 15 | 12.7% | 13.0 | 360 MB |
| Scene almost still (one frame every 30 s) | 9.2% | 9.8 | 355 MB |
| Timer instead of `requestAnimationFrame` | 10.5% | 11.7 | 361 MB |
| Timer and no antialiasing | **9.6%** | **10.2** | **242 MB** |
| Timer and 1.5× resolution (with antialiasing) | 10.2% | 10.9 | 281 MB |

**What helps.**

- **A timer instead of `requestAnimationFrame` (about −2 points).** The frame loop in
  `web/main.js` asks to be called back on every screen refresh and then skips the frames it does
  not need. On a ProMotion display that is up to 120 wake-ups a second, for both the page and the
  app, even though only 15 frames are drawn. This is also why lowering `fps` in `web/config.js`
  changes nothing on its own. To use a timer:

  ```js
  // web/main.js: schedule the next frame first, at the chosen rate
  function frame() {
    setTimeout(frame, paused ? 30000 : 1000 / CONFIG.fps);
    const ts = performance.now();
    lastFrame = ts;
    // …the rest of the function is unchanged
  }

  // at the end of the file, instead of requestAnimationFrame(frame):
  frame();
  ```

  If you adopt it, also restart the timer in `window.astroPause`. Otherwise, when the animations
  resume after a pause, the next frame can take up to 30 seconds to arrive.

- **No antialiasing (about −120 MB of memory, −33%).** In the options of `THREE.WebGLRenderer` in
  `web/main.js`, set `antialias: false`. Antialiasing multiplies the scene's drawing buffers by four,
  which for a canvas the size of a Retina screen means more than 100 MB. On a 2× display,
  screenshots of the same moment with and without it could not be told apart. On a 1× display,
  edges such as the globe's outline and the Moon's orbit would look jagged, so keep it there.

**What does not help.**

- **Fewer frames per second** (`fps` in `web/config.js`): no measurable gain while the loop still
  follows the screen's refresh rate (see above).
- **A lower resolution** (`renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.5))`):
  smaller savings than turning antialiasing off, and a visibly softer scene.
- **Releasing the images after they reach the graphics card** (setting the textures' source data
  to `null`): memory does not go down, because WebKit keeps the decoded images in its own cache.

**The floor.** Even with the scene almost still, about 9 points of CPU remain. Sampling shows the
app and the page mostly waiting, so this is the overhead of using WebKit as a wallpaper: its
separate processes, its link to the screen's refresh and the compositing of a full-screen layer.
Only a native renderer (Metal or SceneKit) could remove it. This has not been tried or measured.

**Already built in.** The animations pause on their own when the screen is off, the session is
locked or the desktop is covered, and they can be paused from the menu. Copernicus data are
decoded again only when new data arrive.

## Versions

Releases are named after the date they were pushed, in the form **V.yyyy-mm-dd** (for example
`V.2026-12-09`), and `./release.sh` builds the `.dmg` for today's date unless another is given.
Inside the app, where macOS only accepts numbers separated by dots, the same date becomes the
version number: `2026.12.9` for `V.2026-12-09`.

## Contributing

Ideas and pull requests are welcome, for example:

- an English (or any other) translation of the interface;
- real stars and constellations from a catalogue;
- more Copernicus layers, such as sea surface temperature or sea ice, which Climate Pulse also
  publishes;
- real clouds from a public-domain source;
- an update to a newer version of three.js.

## Licence

Copyright (C) 2026 Edoardo Maria Montagna

This program is free software: you can redistribute it and/or modify it under the terms of the
GNU Affero General Public License, version 3 only, as published by the Free Software Foundation.
It is distributed in the hope that it will be useful, but WITHOUT ANY WARRANTY. The full text is in
[LICENSE](LICENSE).

SPDX-License-Identifier: `AGPL-3.0-only`
