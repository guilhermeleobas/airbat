# airbat

A small macOS app that shows the battery of your AirPods: left, right and case, with a charging indicator.

![airbat screenshot](docs/screenshot.png)

## Features

- Left, right and case battery levels (single gauge for AirPods Max / Beats headphones)
- ⚡ badge on whatever is charging
- Colour-coded gauges: red ≤ 20%, orange ≤ 40%, green above
- Shows last known levels when AirPods aren't connected
- Refreshes every 30 seconds, or on demand

## Requirements

- macOS 14 or later
- Swift toolchain (Xcode or Command Line Tools)

## Build

```sh
./build.sh
open airbat.app
```

Drag `airbat.app` into `/Applications` to keep it.

## How it works

- Battery levels come from `system_profiler SPBluetoothDataType`.
- Charging state comes from `pmset -g accps`. It doesn't say which bud is left or right, so if only one is charging the app guesses by battery level.

## Icon

The icon is drawn by `Icon/make_icon.swift`. To regenerate it:

```sh
cd Icon
swift make_icon.swift icon.png
mkdir airbat.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s icon.png --out airbat.iconset/icon_${s}x${s}.png
  sips -z $((s*2)) $((s*2)) icon.png --out airbat.iconset/icon_${s}x${s}@2x.png
done
iconutil -c icns airbat.iconset -o airbat.icns && rm -rf airbat.iconset
```
