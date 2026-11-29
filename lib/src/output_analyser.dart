import 'dart:math' as math;
import 'dart:typed_data';

import 'spectrum.dart';

/// Spectrum of the audio leaving the mixer, computed in Dart.
///
/// The audio engine's own analyser only produces a frame once a whole new
/// window of audio has arrived: with the window needed to separate the bass
/// bars, that is about 11 frames a second. This one keeps the last
/// [spectrumWindow] samples and recomputes the spectrum every time a chunk
/// arrives, so consecutive windows overlap and the rate follows the chunk
/// size instead.
///
/// The output follows the engine's convention (and the Web Audio
/// AnalyserNode's): a Blackman window, magnitudes normalised by the window
/// length, converted to decibels and mapped from [spectrumMinDb]..
/// [spectrumMaxDb] onto 0..1.
class OutputAnalyser {
  OutputAnalyser({this.windowSize = spectrumWindow})
    : assert(windowSize > 0 && (windowSize & (windowSize - 1)) == 0),
      _ring = Float32List(windowSize),
      _window = _blackman(windowSize),
      _re = Float64List(windowSize),
      _im = Float64List(windowSize),
      _cos = Float64List(windowSize ~/ 2),
      _sin = Float64List(windowSize ~/ 2),
      _bitReverse = Int32List(windowSize) {
    for (var i = 0; i < windowSize ~/ 2; i++) {
      _cos[i] = math.cos(2 * math.pi * i / windowSize);
      _sin[i] = -math.sin(2 * math.pi * i / windowSize);
    }
    final bits = windowSize.bitLength - 1;
    for (var i = 0; i < windowSize; i++) {
      var r = 0;
      for (var b = 0; b < bits; b++) {
        if (i & (1 << b) != 0) r |= 1 << (bits - 1 - b);
      }
      _bitReverse[i] = r;
    }
  }

  final int windowSize;
  final Float32List _ring;
  final Float64List _window;
  final Float64List _re;
  final Float64List _im;
  final Float64List _cos;
  final Float64List _sin;
  final Int32List _bitReverse;
  int _write = 0;

  /// Appends mono samples, oldest first.
  void add(Float32List samples) {
    for (final v in samples) {
      _ring[_write] = v;
      _write = (_write + 1) & (windowSize - 1);
    }
  }

  /// Magnitudes (0..1) of the latest [windowSize] samples, one per bin from
  /// DC up to just below Nyquist.
  Float32List spectrum() {
    for (var i = 0; i < windowSize; i++) {
      final sample = _ring[(_write + i) & (windowSize - 1)];
      final j = _bitReverse[i];
      _re[j] = sample * _window[i];
      _im[j] = 0;
    }
    _fft();

    final bins = windowSize ~/ 2;
    final out = Float32List(bins);
    final minMag = math.pow(10, spectrumMinDb / 20);
    const range = spectrumMaxDb - spectrumMinDb;
    for (var k = 0; k < bins; k++) {
      final magnitude =
          math.sqrt(_re[k] * _re[k] + _im[k] * _im[k]) / windowSize;
      if (magnitude <= minMag) continue;
      final db = 20 * math.log(magnitude) / math.ln10;
      out[k] = ((db - spectrumMinDb) / range).clamp(0.0, 1.0);
    }
    return out;
  }

  /// In-place iterative radix-2 FFT over [_re]/[_im] (input bit-reversed).
  void _fft() {
    for (var size = 2; size <= windowSize; size <<= 1) {
      final half = size >> 1;
      final step = windowSize ~/ size;
      for (var start = 0; start < windowSize; start += size) {
        for (var k = 0; k < half; k++) {
          final wr = _cos[k * step];
          final wi = _sin[k * step];
          final a = start + k;
          final b = a + half;
          final tr = _re[b] * wr - _im[b] * wi;
          final ti = _re[b] * wi + _im[b] * wr;
          _re[b] = _re[a] - tr;
          _im[b] = _im[a] - ti;
          _re[a] += tr;
          _im[a] += ti;
        }
      }
    }
  }

  static Float64List _blackman(int n) {
    final w = Float64List(n);
    for (var i = 0; i < n; i++) {
      final x = 2 * math.pi * i / (n - 1);
      w[i] = 0.42 - 0.5 * math.cos(x) + 0.08 * math.cos(2 * x);
    }
    return w;
  }
}

/// Interleaved 32-bit float PCM with [channels] channels to mono.
Float32List interleavedToMono(Uint8List chunk, int channels) {
  final data = ByteData.sublistView(chunk);
  final frameBytes = 4 * channels;
  final frames = chunk.lengthInBytes ~/ frameBytes;
  final mono = Float32List(frames);
  for (var i = 0; i < frames; i++) {
    var sum = 0.0;
    for (var c = 0; c < channels; c++) {
      sum += data.getFloat32(i * frameBytes + c * 4, Endian.little);
    }
    mono[i] = sum / channels;
  }
  return mono;
}
