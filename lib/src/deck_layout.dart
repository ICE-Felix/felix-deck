import 'dart:io';
import 'dart:typed_data';

/// Window sizes of a theme, in logical pixels.
class DeckLayout {
  const DeckLayout({
    required this.width,
    required this.playerHeight,
    required this.shadeHeight,
    required this.equalizerHeight,
    required this.playlistHeight,
    required this.playlistMinHeight,
    required this.playlistMaxHeight,
  });

  /// The built-in Felix Deck look.
  static const DeckLayout builtIn = DeckLayout(
    width: 400,
    playerHeight: 164,
    shadeHeight: 22,
    equalizerHeight: 164,
    playlistHeight: 260,
    playlistMinHeight: 120,
    playlistMaxHeight: 720,
  );

  /// Classic skins are drawn at twice their 275-pixel width, so their pixel
  /// art stays sharp on high-density screens.
  static const double skinScale = 2;

  /// A classic skin: main and equalizer 275x116, shaded main 275x14, and a
  /// playlist with four rows of the 29-pixel middle tile.
  static const DeckLayout skinned = DeckLayout(
    width: 275 * skinScale,
    playerHeight: 116 * skinScale,
    shadeHeight: 14 * skinScale,
    equalizerHeight: 116 * skinScale,
    playlistHeight: (20 + 29 * 4 + 38) * skinScale,
    playlistMinHeight: (20 + 29 * 4 + 38) * skinScale,
    playlistMaxHeight: (20 + 29 * 4 + 38) * skinScale,
  );

  final double width;
  final double playerHeight;
  final double shadeHeight;
  final double equalizerHeight;
  final double playlistHeight;
  final double playlistMinHeight;
  final double playlistMaxHeight;
}

/// The skin chosen by the user, kept as a copy inside the app's container so
/// it survives restarts and every window can read it.
abstract final class ThemeStore {
  static String get path => '${Platform.environment['HOME']}/skin.wsz';

  static Uint8List? read() {
    final file = File(path);
    return file.existsSync() ? file.readAsBytesSync() : null;
  }

  static void save(Uint8List bytes) => File(path).writeAsBytesSync(bytes);

  static void clear() {
    final file = File(path);
    if (file.existsSync()) file.deleteSync();
  }
}
