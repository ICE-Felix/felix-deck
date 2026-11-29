import 'dart:async';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// A skin is rejected rather than shown half-drawn.
class SkinException implements Exception {
  const SkinException(this.message);

  final String message;

  @override
  String toString() => 'SkinException: $message';
}

/// Colours of the playlist, from `pledit.txt`.
@immutable
class PlaylistColors {
  const PlaylistColors({
    this.normal = const Color(0xFF00FF00),
    this.current = const Color(0xFFFFFFFF),
    this.normalBackground = const Color(0xFF000000),
    this.selectedBackground = const Color(0xFF0000C6),
  });

  final Color normal;
  final Color current;
  final Color normalBackground;
  final Color selectedBackground;
}

/// A classic skin (`.wsz`: a zip of bitmaps in the classic 275-pixel-wide
/// layout), decoded and ready to draw.
///
/// Skins are untrusted files from the internet: the loader reads only the
/// bitmaps and text files it knows by name, caps sizes, and never writes
/// anything from the archive to disk.
class WszSkin {
  WszSkin._(this._sheets, this.visColors, this.playlistColors);

  /// Bitmaps a skin must have; without them a window cannot be drawn.
  static const List<String> requiredSheets = [
    'main',
    'titlebar',
    'cbuttons',
    'posbar',
    'volume',
    'text',
    'playpaus',
    'shufrep',
    'eqmain',
    'pledit',
  ];

  /// Bitmaps used when present.
  static const List<String> optionalSheets = [
    'numbers',
    'nums_ex',
    'balance',
    'monoster',
    'eq_ex',
  ];

  /// Largest archive accepted, compressed and in total uncompressed.
  static const int maxArchiveBytes = 8 * 1024 * 1024;
  static const int maxUncompressedBytes = 24 * 1024 * 1024;

  /// Largest single file read from the archive.
  static const int maxFileBytes = 4 * 1024 * 1024;

  final Map<String, ui.Image> _sheets;

  /// The 24 colours of `viscolor.txt`: 0 background, 1 grid dots, 2..17 the
  /// analyser from top to bottom, 18..22 oscilloscope, 23 peak dots.
  final List<Color> visColors;

  final PlaylistColors playlistColors;

  /// The bitmap called [name] (lowercase, without extension), or null.
  ui.Image? sheet(String name) => _sheets[name];

  /// Decodes a `.wsz` archive. Throws [SkinException] when it is not a
  /// usable classic skin.
  static Future<WszSkin> decode(Uint8List bytes) async {
    if (bytes.length > maxArchiveBytes) {
      throw const SkinException('The skin file is too large.');
    }
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const SkinException('The file is not a valid .wsz (zip) archive.');
    }
    if (archive.files.isEmpty) {
      throw const SkinException('The file is not a valid .wsz (zip) archive.');
    }

    // Files are matched by base name, case-insensitively, wherever they sit
    // in the archive: skins are inconsistent about both.
    final wanted = {...requiredSheets, ...optionalSheets};
    final bitmaps = <String, Uint8List>{};
    final texts = <String, String>{};
    var total = 0;
    for (final file in archive.files) {
      if (!file.isFile) continue;
      final base = file.name.split(RegExp(r'[\\/]')).last.toLowerCase();
      final dot = base.lastIndexOf('.');
      if (dot <= 0) continue;
      final stem = base.substring(0, dot);
      final ext = base.substring(dot + 1);
      final isBitmap = ext == 'bmp' && wanted.contains(stem);
      final isText = ext == 'txt' && (stem == 'viscolor' || stem == 'pledit');
      if (!isBitmap && !isText) continue;
      if (file.size > maxFileBytes) {
        throw SkinException('$base is too large.');
      }
      final content = file.readBytes();
      if (content == null || content.length > maxFileBytes) {
        throw SkinException('$base could not be read.');
      }
      total += content.length;
      if (total > maxUncompressedBytes) {
        throw const SkinException('The skin unpacks to too much data.');
      }
      if (isBitmap) {
        bitmaps[stem] = content;
      } else {
        texts[stem] = String.fromCharCodes(content);
      }
    }

    final missing = requiredSheets.where((s) => !bitmaps.containsKey(s));
    if (missing.isNotEmpty) {
      throw SkinException(
        'The skin is incomplete; missing: ${missing.join(', ')}.',
      );
    }
    if (!bitmaps.containsKey('numbers') && !bitmaps.containsKey('nums_ex')) {
      throw const SkinException('The skin has no digits (numbers.bmp).');
    }

    final sheets = <String, ui.Image>{};
    try {
      for (final entry in bitmaps.entries) {
        sheets[entry.key] = await _decodeImage(entry.value);
      }
    } on Object {
      for (final image in sheets.values) {
        image.dispose();
      }
      throw const SkinException('A bitmap in the skin could not be decoded.');
    }
    final main = sheets['main']!;
    if (main.width < 275 || main.height < 116) {
      for (final image in sheets.values) {
        image.dispose();
      }
      throw const SkinException('main.bmp is smaller than 275x116.');
    }

    return WszSkin._(
      sheets,
      parseVisColors(texts['viscolor']),
      parsePlaylistColors(texts['pledit']),
    );
  }

  static Future<ui.Image> _decodeImage(Uint8List bytes) async {
    final codec = await ui.instantiateImageCodec(bytes);
    try {
      final frame = await codec.getNextFrame();
      return frame.image;
    } finally {
      codec.dispose();
    }
  }

  void dispose() {
    for (final image in _sheets.values) {
      image.dispose();
    }
  }
}

/// The classic default analyser palette, used when a skin has none.
const List<Color> defaultVisColors = [
  Color(0xFF000000), Color(0xFF181818), Color(0xFFEF3110), //
  Color(0xFFCE2921), Color(0xFFD65A00), Color(0xFFD66600),
  Color(0xFFD67300), Color(0xFFC67B08), Color(0xFFDEA518),
  Color(0xFFD6B521), Color(0xFFBDDE29), Color(0xFF94DE21),
  Color(0xFF29CE10), Color(0xFF32BE10), Color(0xFF39B510),
  Color(0xFF319C08), Color(0xFF298C00), Color(0xFF187B08),
  Color(0xFFFFFFFF), Color(0xFFD6D6DE), Color(0xFFADADC6),
  Color(0xFF8C8CA5), Color(0xFF6B6B8C), Color(0xFF9696A0),
];

/// Reads `viscolor.txt`: one `r,g,b` triple per line, comments allowed.
List<Color> parseVisColors(String? text) {
  if (text == null) return defaultVisColors;
  final colors = <Color>[];
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final match = RegExp(r'^\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)').firstMatch(line);
    if (match == null) continue;
    int channel(int group) => int.parse(match.group(group)!).clamp(0, 255);
    colors.add(Color.fromARGB(255, channel(1), channel(2), channel(3)));
    if (colors.length == 24) break;
  }
  if (colors.length < 24) {
    colors.addAll(defaultVisColors.skip(colors.length));
  }
  return List<Color>.unmodifiable(colors);
}

/// Reads the `[Text]` section of `pledit.txt` (`Normal=#00FF00` and so on).
PlaylistColors parsePlaylistColors(String? text) {
  if (text == null) return const PlaylistColors();
  final values = <String, Color>{};
  for (final line in text.split(RegExp(r'\r?\n'))) {
    final match = RegExp(r'^\s*(\w+)\s*=\s*#?([0-9a-fA-F]{6})')
        .firstMatch(line);
    if (match == null) continue;
    values[match.group(1)!.toLowerCase()] = Color(
      0xFF000000 | int.parse(match.group(2)!, radix: 16),
    );
  }
  const defaults = PlaylistColors();
  return PlaylistColors(
    normal: values['normal'] ?? defaults.normal,
    current: values['current'] ?? defaults.current,
    normalBackground: values['normalbg'] ?? defaults.normalBackground,
    selectedBackground: values['selectedbg'] ?? defaults.selectedBackground,
  );
}
