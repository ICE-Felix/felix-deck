import 'dart:io';

import 'package:felix_deck/src/playlist_file.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('an M3U round trip keeps paths, titles and lengths', () {
    final text = writeM3u(
      ['/music/a.mp3', 'https://example.com/b.mp3'],
      ['A', 'B'],
      [61500, -1],
    );
    expect(text, startsWith('#EXTM3U\n'));
    expect(text, contains('#EXTINF:62,A\n/music/a.mp3\n'));
    expect(text, contains('#EXTINF:-1,B\nhttps://example.com/b.mp3\n'));
    expect(parseM3u(text, baseDir: '/lists'), [
      '/music/a.mp3',
      'https://example.com/b.mp3',
    ]);
  });

  test('relative entries resolve against the list folder; file URLs work', () {
    expect(
      parseM3u(
        'song.mp3\r\nsub/other.flac\r\nfile:///x/y.wav\r\n',
        baseDir: '/lists',
      ),
      ['/lists/song.mp3', '/lists/sub/other.flac', '/x/y.wav'],
    );
  });

  test('the common folder of several files', () {
    expect(commonFolder(['/a/b/c/1.mp3', '/a/b/d/2.mp3']), '/a/b');
    expect(commonFolder(['/a/1.mp3']), '/a');
    expect(commonFolder(['/x/1.mp3', '/y/2.mp3']), '/');
  });

  test('audio files in a folder, recursively and sorted', () {
    final dir = Directory.systemTemp.createTempSync('felix_deck_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/b.MP3').createSync();
    File('${dir.path}/notes.txt').createSync();
    Directory('${dir.path}/sub').createSync();
    File('${dir.path}/sub/a.flac').createSync();
    expect(audioFilesIn(dir).map((p) => p.substring(dir.path.length)), [
      '/b.MP3',
      '/sub/a.flac',
    ]);
  });

  test('canOpen tells readable files from missing ones', () {
    final file = File('${Directory.systemTemp.path}/felix_deck_open.txt')
      ..writeAsStringSync('x');
    addTearDown(file.deleteSync);
    expect(canOpen(file.path), isTrue);
    expect(canOpen('/no/such/file.mp3'), isFalse);
  });
}
