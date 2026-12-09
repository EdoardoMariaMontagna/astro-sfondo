# Third-party notices

## three.js 0.170.0 (`web/vendor/three.module.min.js`)

MIT licence, compatible with the AGPL-3.0. The file is distributed unmodified, with its original
header.

```
The MIT License

Copyright © 2010-2024 three.js authors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

## Earth and Moon imagery (`web/textures/`)

All files have been resized and, where stated, composited or processed.

| File | Source | Licence and credit |
|---|---|---|
| `terra_giorno.jpg` | *Sentinel-2 cloudless 2016*, WMS layer `s2cloudless` of [EOX Maps](https://s2maps.eu); south of about 55°S, where the mosaic is a flat white, the Antarctic ice sheet is taken from *Blue Marble 2002* (below) | **CC BY 4.0**. Sentinel-2 cloudless – https://s2maps.eu by EOX IT Services GmbH (Contains modified Copernicus Sentinel data 2016). Sentinel-2 is a mission of the European Space Agency (ESA) within the EU Copernicus programme. |
| `terra_oceani.jpg` | Ocean mask derived from `terra_giorno.jpg` | as above |
| `terra_notte.jpg` | *Earth at Night 2012* (Black Marble), [NASA SVS 30028](https://svs.gsfc.nasa.gov/30028); city lights only, separated from the background | Public domain. NASA Earth Observatory and NASA's Scientific Visualization Studio, visualisation by Robert Simmon; Suomi NPP VIIRS data |
| `luna.jpg` | *CGI Moon Kit*, [NASA SVS 4720](https://svs.gsfc.nasa.gov/4720) (`lroc_color_poles_2k.tif`) | Public domain. NASA's Scientific Visualization Studio, Ernie Wright; scientist Noah Petro; Lunar Reconnaissance Orbiter (LROC) data |
| Antarctica in `terra_giorno.jpg` | *Blue Marble 2002*, [Wikimedia Commons](https://commons.wikimedia.org/wiki/File:Blue_Marble_2002.jpg) (from NASA Visible Earth) | Public domain. NASA Goddard Space Flight Center, image by Reto Stöckli; enhancements by Robert Simmon; MODIS Land Group data |

Newer Sentinel-2 cloudless editions (2018 onwards) are released under CC BY-NC-SA 4.0, which is
not compatible with the AGPL; only the 2016 edition, under CC BY 4.0, is used here.

Clouds are not imagery: `web/nuvole.js` generates them at start-up.

## Copernicus data downloaded at run time (not included in this repository)

The app downloads these files with `/usr/bin/curl` into
`~/Library/Application Support/AstroSfondo/copernicus/` and shows their source on screen.

| Data | Source | Licence and credit |
|---|---|---|
| Daily global mean near-surface air temperature, 1940 to date, and its anomaly relative to 1991-2020 | [Climate Pulse](https://pulse.climate.copernicus.eu), Copernicus Climate Change Service (C3S) at ECMWF, from ERA5 | Copernicus licence: free and open use with attribution. Generated using Copernicus Climate Change Service information. |
| Daily map of the near-surface air temperature anomaly (ERA5, 0.25°, "rg16" encoding) | Climate Pulse, C3S at ECMWF | as above |
| Total column ozone (CAMS global forecast, 3-hourly) | ECMWF public WMS, layer `composition_o3_totalcolumn`, Copernicus Atmosphere Monitoring Service (CAMS) | Copernicus licence: free and open use with attribution. Generated using Copernicus Atmosphere Monitoring Service information. |

Warming relative to pre-industrial times is the ERA5 anomaly relative to 1991-2020 plus 0.88 °C,
the difference between 1991-2020 and 1850-1900 that C3S uses in its *Global Climate Highlights*
(for 2024: +0.72 °C relative to 1991-2020, +1.60 °C relative to 1850-1900).

## Astronomical algorithms

The formulae in `web/astro.js` follow *How to compute planetary positions* by Paul Schlyter,
including the main lunar perturbations. The code is original: only methods and numerical
constants are taken from that work.
