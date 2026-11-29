# Felix Deck

A small desktop audio player whose player, equalizer and playlist are three
separate native windows that dock together and move as one unit. It is a case
study for [`icefelix_window_manager`](https://pub.dev/packages/icefelix_window_manager):
everything window-related goes through that package.

macOS only for now, because the package's multi-window support is macOS only.

## What it shows

| Feature | Package API |
|---|---|
| Frameless windows with a custom title bar you drag | `setFrameless`, `startDrag` |
| Roll the player up into its title bar | `setSize`, `setMinSize`, `setMaxSize` |
| Equalizer and playlist as their own windows | `windows.create` |
| Panels dock magnetically and travel with the player | `windows.attach`, `windows.detach`, move events |
| Panels send commands, the player sends state | `windows.send`, `windows.messages` |
| The player learns when a panel closes | `windows.changes` |
| Resizable playlist with a custom grip | `startResize` |
| Always on top | `setAlwaysOnTop` |

## How it is put together

Each window runs its own Flutter engine, so the windows share no memory.

- **The player window owns everything**: audio, playlist, equalizer settings.
  `PlayerEngine` wraps [`flutter_soloud`](https://pub.dev/packages/flutter_soloud).
- **Panels are thin**. They ask the player for its state, render it, and send
  commands back (`lib/src/protocol.dart`).
- **Docking is decided in one place**. A panel reports where it stopped moving;
  the player works out whether that is close enough to snap
  (`lib/src/docking.dart`) and docks or undocks it.

The three entrypoints live in `lib/main.dart`, because macOS only resolves a
window's entrypoint in the file that holds `main`.

## Run it

```bash
flutter run -d macos
```

Press the eject button (or ADD in the playlist) to pick audio files: MP3, WAV,
OGG or FLAC.

Development switches (`--dart-define`), all off by default:

- `FELIX_DECK_AUTOPLAY=/a.wav:/b.wav` — load and play at start-up. The app is
  sandboxed, so the files must be inside its container.
- `FELIX_DECK_OPEN_PANELS=true` — open the equalizer and playlist at start-up.
- `FELIX_DECK_SKIN=/path/skin.wsz` — apply that skin at start-up.
- `FELIX_DECK_CAPTURE_DIR=/dir` — each window saves a PNG of itself (debug
  builds only).

## Skins

Besides its own look, Felix Deck draws all three windows from classic skins:
the `.wsz` files (a zip of bitmaps in the classic 275-pixel layout) made for
classic desktop players. Choose one from the options menu: the `SKIN` button
in the built-in look, or the small button at the top left of a skinned
player. The choice is kept for the next start.

No skin ships with the app. Skins are artwork by their authors; use ones you
have the right to use. Skins are treated as untrusted files: only the known
bitmaps and text files are read, sizes are capped, and nothing is written out
of the archive.

Every control of a skinned window works:

- **Main window:** transport, eject, seek, volume, balance (double-click
  centres it), shuffle, repeat, EQ and PL, the clock (click cycles elapsed,
  remaining and playlist remaining), the visualizer (click cycles analyser,
  oscilloscope and off), mono/stereo, kbps and kHz read from the file header,
  the title bar (options, minimise, roll up, close) and the clutter bar:
  O options, A always on top, I track info, D double size, V visualizer mode.
  Rolled up, it keeps a small analyser, clock, transport and seek bar.
- **Equalizer:** ten bands and the preamp (double-click centres a slider),
  ON, AUTO (each track remembers its own settings), presets, and rolling up
  to a bar with volume and balance when the skin includes `eq_ex.bmp`.
- **Playlist:** click, Shift-click and Command-click selection, Delete,
  Enter, Command-A, double-click to play, mouse-wheel and thumb scrolling,
  height in whole rows from the bottom-right corner, rolling up, and the five
  menus: ADD (address, folder, files), REM (all, crop, selected, missing
  files), SEL (invert, none, all), MISC (sort, track info, shuffle the list),
  LIST (new, save and load `.m3u`), plus the small transport buttons.

Loading an `.m3u` whose songs the app has not been allowed to read asks for
access to their folder once; macOS does not let a sandboxed app open them
otherwise. Internet addresses play when the server serves a plain audio file.

## Tests

```bash
flutter test                      # docking maths, spectrum bars, formatting
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/analyser_test.dart -d macos   # every analyser bar
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/skin_test.dart -d macos       # needs demo/skin_under_test.wsz
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/verify_test.dart -d macos
```

The last command runs the real app: it plays files from `demo/` in the
app's sandbox container, measures the equalizer and volume on the live output
spectrum, and exercises docking, undocking, magnetic snapping and roll-up
with real windows. Tests whose audio file is missing are skipped; the file
names are at the top of `integration_test/verify_test.dart`.

## Status

Early. The chosen skin and the equalizer AUTO settings are kept between runs;
the playlist is not. There is no drag and drop yet.

## Credits

The sprite positions used to draw classic skins follow the layout documented
by [Webamp](https://github.com/captbaritone/webamp) (MIT licence). No skin is
included in this repository; load your own `.wsz`.

## Licence

BSD 3-Clause, see [LICENSE](LICENSE).
