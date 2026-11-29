import 'dart:io';
import 'dart:typed_data';

import 'package:felix_deck/src/audio_info.dart';
import 'package:flutter_test/flutter_test.dart';

// The fixtures are the first 4 KB of files made with ffmpeg.
AudioInfo info(String name) =>
    parseAudioInfo(File('test/fixtures/$name.head').readAsBytesSync());

void main() {
  test('MP3: mono 22.05 kHz at 64 kbps', () {
    final i = info('mono22.mp3');
    expect(i.format, 'MP3');
    expect(i.channels, 1);
    expect(i.sampleRate, 22050);
    expect(i.bitrateKbps, 64);
  });

  test('MP3 behind an ID3 tag: stereo 48 kHz at 192 kbps', () {
    final i = info('stereo192.mp3');
    expect(i.isStereo, isTrue);
    expect(i.sampleRate, 48000);
    expect(i.bitrateKbps, 192);
  });

  test('WAV: mono 48 kHz, PCM bit rate from the byte rate', () {
    final i = info('mono48.wav');
    expect(i.format, 'WAV');
    expect(i.isMono, isTrue);
    expect(i.sampleRate, 48000);
    expect(i.bitrateKbps, 768);
  });

  test('FLAC: stereo 32 kHz', () {
    final i = info('st32.flac');
    expect(i.format, 'FLAC');
    expect(i.channels, 2);
    expect(i.sampleRate, 32000);
  });

  test('Ogg Vorbis: stereo 44.1 kHz', () {
    final i = info('st44.ogg');
    expect(i.format, 'OGG');
    expect(i.channels, 2);
    expect(i.sampleRate, 44100);
  });

  test('anything else is unknown, and a missing file does not throw', () {
    expect(parseAudioInfo(Uint8List.fromList([1, 2, 3])).format, 'unknown');
    expect(readAudioInfo('/no/such/file.mp3').format, 'unknown');
  });
}
