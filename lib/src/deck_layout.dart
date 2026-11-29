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
    this.scale = 1,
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

  /// Classic skins are drawn at twice their 275-pixel width by default, so
  /// their pixel art stays sharp on high-density screens; the "D" button of
  /// the main window switches between 1x and 2x.
  static const double skinScale = 2;

  /// A classic skin at the default scale.
  static DeckLayout get skinned => forSkin(skinScale);

  /// A classic skin at [scale]: main and equalizer 275x116, shaded windows
  /// 275x14, and a playlist that grows in 29-pixel rows (four by default).
  static DeckLayout forSkin(double scale) => DeckLayout(
    width: 275 * scale,
    playerHeight: 116 * scale,
    shadeHeight: 14 * scale,
    equalizerHeight: 116 * scale,
    playlistHeight: playlistHeightForRows(4) * scale,
    playlistMinHeight: playlistHeightForRows(2) * scale,
    playlistMaxHeight: playlistHeightForRows(24) * scale,
    scale: scale,
  );

  /// Height in skin pixels of a playlist with [rows] middle tiles.
  static double playlistHeightForRows(int rows) => 20 + 29.0 * rows + 38;

  final double width;
  final double playerHeight;
  final double shadeHeight;
  final double equalizerHeight;
  final double playlistHeight;
  final double playlistMinHeight;
  final double playlistMaxHeight;

  /// Skin pixels to logical pixels; 1 for the built-in look.
  final double scale;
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
