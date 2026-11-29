import 'dart:io';
import 'dart:typed_data';

/// Technical facts about an audio file, read from its header.
class AudioInfo {
  const AudioInfo({
    required this.format,
    this.channels,
    this.sampleRate,
    this.bitrateKbps,
  });

  /// 'WAV', 'FLAC', 'MP3', 'OGG' or 'unknown'.
  final String format;

  /// 1 for mono, 2 for stereo; null when the header does not say.
  final int? channels;

  /// Samples per second, e.g. 44100.
  final int? sampleRate;

  /// Bit rate from the header (MP3 frame or WAV PCM); null when it varies or
  /// is not stated.
  final int? bitrateKbps;

  bool get isMono => channels == 1;
  bool get isStereo => channels != null && channels! >= 2;
}

/// Reads [AudioInfo] from the first 64 KB of the file at [path]. Never
/// throws: an unreadable or unknown file gives format 'unknown'.
AudioInfo readAudioInfo(String path) {
  try {
    final file = File(path).openSync();
    try {
      final head = file.readSync(64 * 1024);
      return parseAudioInfo(head);
    } finally {
      file.closeSync();
    }
  } on FileSystemException {
    return const AudioInfo(format: 'unknown');
  }
}

/// Parses [AudioInfo] from the start of an audio file.
AudioInfo parseAudioInfo(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  bool tag(int offset, String text) {
    if (offset + text.length > bytes.length) return false;
    for (var i = 0; i < text.length; i++) {
      if (bytes[offset + i] != text.codeUnitAt(i)) return false;
    }
    return true;
  }

  // WAV: RIFF....WAVE, then chunks; "fmt " holds channels and rate.
  if (tag(0, 'RIFF') && tag(8, 'WAVE')) {
    var offset = 12;
    while (offset + 8 <= bytes.length) {
      final size = data.getUint32(offset + 4, Endian.little);
      if (tag(offset, 'fmt ') && offset + 24 <= bytes.length) {
        final channels = data.getUint16(offset + 10, Endian.little);
        final rate = data.getUint32(offset + 12, Endian.little);
        final byteRate = data.getUint32(offset + 16, Endian.little);
        return AudioInfo(
          format: 'WAV',
          channels: channels,
          sampleRate: rate,
          bitrateKbps: (byteRate * 8 / 1000).round(),
        );
      }
      offset += 8 + size + (size & 1);
    }
    return const AudioInfo(format: 'WAV');
  }

  // FLAC: "fLaC", then the STREAMINFO block.
  if (tag(0, 'fLaC') && bytes.length >= 4 + 4 + 18) {
    const info = 8; // after the marker and the block header
    final rate =
        (bytes[info + 10] << 12) |
        (bytes[info + 11] << 4) |
        (bytes[info + 12] >> 4);
    final channels = ((bytes[info + 12] >> 1) & 0x7) + 1;
    return AudioInfo(format: 'FLAC', channels: channels, sampleRate: rate);
  }

  // Ogg Vorbis: the identification header in the first page.
  if (tag(0, 'OggS')) {
    for (var i = 0; i + 16 < bytes.length && i < 512; i++) {
      if (bytes[i] == 1 && tag(i + 1, 'vorbis')) {
        return AudioInfo(
          format: 'OGG',
          channels: bytes[i + 11],
          sampleRate: data.getUint32(i + 12, Endian.little),
        );
      }
    }
    return const AudioInfo(format: 'OGG');
  }

  // MP3: skip an ID3v2 tag, then find the first valid frame header.
  var start = 0;
  if (tag(0, 'ID3') && bytes.length >= 10) {
    start =
        10 +
        ((bytes[6] & 0x7f) << 21 |
            (bytes[7] & 0x7f) << 14 |
            (bytes[8] & 0x7f) << 7 |
            (bytes[9] & 0x7f));
  }
  for (var i = start; i + 4 <= bytes.length; i++) {
    if (bytes[i] != 0xFF || (bytes[i + 1] & 0xE0) != 0xE0) continue;
    final info = _mp3Frame(bytes[i + 1], bytes[i + 2], bytes[i + 3]);
    if (info != null) return info;
  }
  return const AudioInfo(format: 'unknown');
}

AudioInfo? _mp3Frame(int b1, int b2, int b3) {
  final version = (b1 >> 3) & 0x3; // 3 = MPEG1, 2 = MPEG2, 0 = MPEG2.5
  final layer = (b1 >> 1) & 0x3; // 1 = Layer III
  final bitrateIndex = b2 >> 4;
  final rateIndex = (b2 >> 2) & 0x3;
  if (version == 1 || layer != 1 || bitrateIndex == 0 || bitrateIndex == 15) {
    return null;
  }
  if (rateIndex == 3) return null;
  const mpeg1Rates = [44100, 48000, 32000];
  const mpeg1Kbps = [
    0,
    32,
    40,
    48,
    56,
    64,
    80,
    96,
    112,
    128,
    160,
    192,
    224,
    256,
    320,
  ];
  const mpeg2Kbps = [
    0,
    8,
    16,
    24,
    32,
    40,
    48,
    56,
    64,
    80,
    96,
    112,
    128,
    144,
    160,
  ];
  final divisor = version == 3 ? 1 : (version == 2 ? 2 : 4);
  final mode = b3 >> 6; // 3 = single channel
  return AudioInfo(
    format: 'MP3',
    channels: mode == 3 ? 1 : 2,
    sampleRate: mpeg1Rates[rateIndex] ~/ divisor,
    bitrateKbps: (version == 3 ? mpeg1Kbps : mpeg2Kbps)[bitrateIndex],
  );
}
