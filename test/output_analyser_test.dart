import 'dart:math' as math;
import 'dart:typed_data';

import 'package:felix_deck/src/output_analyser.dart';
import 'package:felix_deck/src/spectrum.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List _tone(double hz, double amplitude, int count) =>
    Float32List.fromList([
      for (var n = 0; n < count; n++)
        amplitude * math.sin(2 * math.pi * hz * n / spectrumSampleRate),
    ]);

void main() {
  const bins = spectrumWindow ~/ 2;
  final binHz = binWidthHz(bins);

  test('silence gives an empty spectrum', () {
    final analyser = OutputAnalyser()..add(Float32List(spectrumWindow));
    expect(analyser.spectrum(), everyElement(0));
  });

  test('a tone lands in its bin at the level the decibel scale predicts', () {
    const k = 40;
    // A Blackman-windowed sine of amplitude A peaks at about A * 0.21 after
    // normalisation: 0.05 -> -39.6 dB -> (−39.6 + 70) / 40 = 0.76.
    final analyser = OutputAnalyser()
      ..add(_tone(k * binHz, 0.05, spectrumWindow));
    final spectrum = analyser.spectrum();
    expect(spectrum[k], closeTo(0.76, 0.02));
    expect(spectrum[k + 3], 0);
    expect(spectrum[k - 3], 0);
  });

  test('only the latest window counts', () {
    final analyser = OutputAnalyser()
      ..add(_tone(20 * binHz, 0.5, spectrumWindow))
      ..add(Float32List(spectrumWindow));
    expect(analyser.spectrum(), everyElement(0));
  });

  test('interleavedToMono averages the channels', () {
    final bytes = ByteData(16)
      ..setFloat32(0, 0.2, Endian.little)
      ..setFloat32(4, 0.4, Endian.little)
      ..setFloat32(8, -1, Endian.little)
      ..setFloat32(12, 1, Endian.little);
    final mono = interleavedToMono(bytes.buffer.asUint8List(), 2);
    expect(mono[0], closeTo(0.3, 1e-6));
    expect(mono[1], 0);
  });
}
