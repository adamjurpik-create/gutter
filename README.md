# Gutter

An offline comic reader for phones (Android and iOS, built with Flutter) that reads
**panel by panel** as well as **whole page**.

## Features

- **Panel mode:** zooms smoothly from panel to panel in reading order, dims everything
  around the current panel, and continues onto the next page.
- **Page mode:** whole pages, swipe or tap to turn, pinch to zoom.
- Switch modes at any time from the toolbar (tap the middle of the screen to show it).
- **Automatic panel detection** runs on the device and caches results, so each page is
  analysed once.
- **Panel editor** (⋮ → Edit panels on this page) for pages that detection gets wrong:
  drag to draw a panel, tap to select, drag a panel or its corners to adjust, re-order,
  or go back to automatic detection.
- **Manga / right-to-left** reading, an optional "show the whole page before its panels",
  and a choice of which mode comics open in.
- Imports `.cbz` / `.zip` comics, or a set of page images as one comic. Everything is
  stored in the app's private storage, and the app works with no network connection.
- Remembers your page in every comic. Long-press a comic on the shelf to rename it,
  start over, re-detect panels, or delete it.

### Controls

| Where you tap or swipe | Action |
|---|---|
| Right side of the screen, or swipe left | Next panel or page |
| Left side of the screen, or swipe right | Previous panel or page |
| Middle of the screen | Show or hide the toolbar |

In right-to-left mode the sides are swapped.

## How panel detection works

`lib/services/panel_detector.dart`. Each page is shrunk to 480 px wide. The detector
takes the page's background colour from its border, then recursively cuts the page
along gutters: full-length rows or columns of background. It cuts rows first (tiers,
top to bottom), then columns within a tier (left to right, or right to left), then
rows again. That order is the reading order of most comics. Tiny pieces such as page
numbers are dropped. A page with no structure (a splash page) is shown whole.

Detection works on white or black gutters. It struggles when art or speech balloons
cross the gutters, or with slanted panels. The panel editor is for those pages.

## Build and install

You need the [Flutter SDK](https://docs.flutter.dev/get-started/install) (3.50 or newer).

```sh
flutter pub get
flutter test              # panel-detection tests
```

**Android:** with the Android SDK installed:

```sh
flutter build apk --release
# then install build/app/outputs/flutter-apk/app-release.apk on your phone,
# or plug the phone in (USB debugging on) and run:
flutter install
```

**iPhone, with a Mac:** install Xcode and Flutter, open `ios/Runner.xcworkspace`, and
under Runner → Signing & Capabilities sign in with your Apple ID as the team. Plug in
the iPhone, turn on Developer Mode on it (Settings → Privacy & Security), and run
`flutter run --release`.

**iPhone, without a Mac:** push this project to a GitHub repository. The workflow in
`.github/workflows/ios.yml` builds an unsigned `Gutter.ipa` on GitHub's Mac machines.
Download it from the run's Artifacts, then install it with a sideloading tool such as
Sideloadly or AltStore, which signs it with your Apple ID.

With a free Apple ID, iOS lets a self-installed app run for 7 days before it must be
re-signed (AltStore can do this automatically). A paid Apple Developer account
($99/year) extends that to a year and allows TestFlight.

## Project layout

```
lib/
  main.dart                      app entry
  services/panel_detector.dart   panel detection and reading-order sort (pure Dart)
  services/panel_service.dart    decodes a page, runs detection in a background isolate, caches
  services/library.dart          import (CBZ/ZIP/images), storage, settings
  screens/library_screen.dart    the shelf
  screens/reader_screen.dart     reader: panel mode, page mode, toolbar, settings
  screens/panel_editor_screen.dart
  widgets/panel_stage.dart       animated zoom from panel to panel
assets/sample/                   bundled sample comic (made by tool/make_sample.py)
test/                            detector tests, on synthetic pages and on the sample comic
```

## Not supported yet

- CBR (RAR) and PDF comics. Convert CBR to CBZ for now.
- Opening comics straight from the Files app or the share sheet. Use **Add comics**.
