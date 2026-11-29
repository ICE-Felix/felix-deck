import 'src/panel_windows.dart';
import 'src/player_window.dart';

/// The player window. It owns audio, the playlist and the equalizer.
Future<void> main() async {
  await runPlayerWindow();
}

// Each panel is a separate native window with its own Flutter engine. Their
// entrypoints have to live in this file: macOS looks an entrypoint up only in
// the library that holds `main`.

@pragma('vm:entry-point')
void equalizerMain() => runEqualizerWindow();

@pragma('vm:entry-point')
void playlistMain() => runPlaylistWindow();
