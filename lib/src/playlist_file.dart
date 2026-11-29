import 'dart:io';

import 'package:file_selector/file_selector.dart';

const XTypeGroup m3uFiles = XTypeGroup(
  label: 'Playlist',
  extensions: <String>['m3u', 'm3u8'],
);

/// File extensions the player can play.
const Set<String> audioExtensions = {'mp3', 'wav', 'ogg', 'flac'};

/// An extended M3U playlist of [paths], with titles and lengths when known.
String writeM3u(
  List<String> paths,
  List<String> titles,
  List<int> durationsMs,
) {
  final out = StringBuffer('#EXTM3U\n');
  for (var i = 0; i < paths.length; i++) {
    final ms = i < durationsMs.length ? durationsMs[i] : -1;
    final seconds = ms < 0 ? -1 : (ms / 1000).round();
    final title = i < titles.length ? titles[i] : paths[i];
    out
      ..writeln('#EXTINF:$seconds,$title')
      ..writeln(paths[i]);
  }
  return out.toString();
}

/// The entries of an M3U playlist. Relative paths are resolved against
/// [baseDir]; comments and blank lines are skipped.
List<String> parseM3u(String text, {required String baseDir}) {
  final paths = <String>[];
  for (final raw in text.split(RegExp(r'\r?\n'))) {
    var line = raw.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('file://')) line = Uri.parse(line).toFilePath();
    if (line.startsWith('http://') || line.startsWith('https://')) {
      paths.add(line);
    } else if (line.startsWith('/')) {
      paths.add(line);
    } else {
      paths.add(File('$baseDir/$line').absolute.path);
    }
  }
  return paths;
}

/// Audio files under [directory], recursively, sorted by path.
List<String> audioFilesIn(Directory directory) {
  final found = <String>[];
  try {
    for (final entity in directory.listSync(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is! File) continue;
      final dot = entity.path.lastIndexOf('.');
      if (dot < 0) continue;
      if (audioExtensions.contains(
        entity.path.substring(dot + 1).toLowerCase(),
      )) {
        found.add(entity.path);
      }
    }
  } on FileSystemException {
    // Unreadable folders are skipped.
  }
  return found..sort();
}

/// Whether the app may open [path] for reading.
bool canOpen(String path) {
  try {
    File(path).openSync().closeSync();
    return true;
  } on FileSystemException {
    return false;
  }
}

/// The deepest folder that contains every path in [paths].
String commonFolder(Iterable<String> paths) {
  List<String>? common;
  for (final path in paths) {
    final parts = File(path).parent.path.split('/');
    if (common == null) {
      common = parts;
      continue;
    }
    var i = 0;
    while (i < common.length && i < parts.length && common[i] == parts[i]) {
      i++;
    }
    common = common.sublist(0, i);
  }
  final joined = (common ?? const ['']).join('/');
  return joined.isEmpty ? '/' : joined;
}
