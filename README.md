<img src="docs/icon.png" width="128" alt="">

# Afterglow

A band of light that runs around the edge of your Mac's screen, and its notch, in time with Spotify.

Try it in your browser at [afterglow.slop.cryo.wtf](https://afterglow.slop.cryo.wtf).

![The glow moving around a MacBook screen](docs/glow.gif)

- Listens to Spotify's own audio output, so notifications and videos don't set it off.
- Stretches and thickens with the bass, and jumps forward on every beat.
- Takes its colours from the album cover, or from a palette you pick.
- Shows on your main display, lets clicks through, and disappears when the music stops.

![Ember, Ice, Neon, Aurora, Rainbow and Moonlight](docs/palettes.png)

*Both images are drawn by the app's own shader on a plain backdrop, with a made-up 120 BPM beat.*

## Install

You need macOS 15 or later and a Mac with Apple silicon.

1. [Download Afterglow.dmg](https://github.com/CryogenicPlanet/afterglow/releases/latest/download/Afterglow.dmg) and drag the app into Applications.
2. Open it. Apple hasn't notarized it, so macOS blocks the first launch. To allow it, open System Settings, then
   Privacy & Security, and choose **Open Anyway**.

Or build it from source with Xcode:

```sh
git clone https://github.com/CryogenicPlanet/afterglow
cd afterglow
scripts/build.sh
open dist/Afterglow.app
```

Play something in Spotify. The first time, macOS may ask to let Afterglow capture audio (for the beat)
and control Spotify (to look up the album cover). Audio is analysed in memory and never saved.

## Settings

<img src="docs/settings.png" width="326" alt="The settings panel, with colour swatches and sliders">

Click the notched-screen icon in the menu bar. If your menu bar is full, or an app like Bartender hides
the icon, open Afterglow again and the panel appears. With nothing playing, the panel runs a preview
beat so you can see your changes.

If the light runs ahead of Bluetooth headphones or speakers, raise **Delay**.

Spotify has to be playing on this Mac: when it's
casting to another device there is no audio here to follow.

## How it works

- `AppAudio.swift` taps Spotify with a Core Audio process tap, only while Spotify is playing.
- `BeatAnalyzer.swift` turns the last 2048 samples into bass, mid and treble levels, and measures how
  strongly new sounds are starting.
- `BeatTracker.swift` finds the tempo from the last few seconds of those, then predicts the next beats.
  It needs about 3 seconds to lock on, and can sit on the off-beat in songs with an unusual rhythm.
- `AlbumColors.swift` picks the strongest distinct hues from the cover.
- `GlowRenderer.swift` draws the light with a Metal shader in a transparent, click-through window.

## Development

```sh
swift test                                             # beat detection and colour picking
open -n dist/Afterglow.app --args --demo               # a made-up beat, no audio needed
open -n dist/Afterglow.app --args --app com.apple.Music  # follow another app's audio
swift scripts/icon.swift AppIcon.iconset               # redraw the icon (then iconutil -c icns)
scripts/release.sh                                     # build dist/Afterglow.dmg for a GitHub release
scripts/screenshots.sh                                 # redraw the glow images (needs ffmpeg)
log stream --level debug --predicate 'subsystem == "wtf.cryo.afterglow"'
```

The website is in `site/`, with its own copy of the shader and beat tracker. To work on it, run `pnpm install` and
`pnpm dev` there, and `vercel deploy --prod` to publish. The music, `site/public/mix/mix.mp3`, isn't in git:
it's the mini mix from the Booth website, and a deploy without it has no sound.
