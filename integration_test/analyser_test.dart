// Checks every bar of the spectrum analyser against the audio that actually
// leaves the mixer.
//
//     flutter drive --driver=test_driver/integration_test.dart \
//       --target=integration_test/analyser_test.dart -d macos
//
// The test writes a file with one tone burst per bar, each at the centre of
// that bar's frequency range, and plays it through the real engine. While it
// plays, two things are recorded on the same clock:
//
// - the PCM the mixer sends to the output device (the engine's output tap);
// - the bar levels the analyser widget is given.
//
// The PCM says when each tone really starts and stops and which frequency it
// is. The bars are then judged against that: the right bar must be the
// tallest, the others must stay low, and it must rise and fall promptly.

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:felix_deck/src/player_window.dart';
import 'package:felix_deck/src/spectrum.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

const int _sampleRate = 44100;
const double _toneSeconds = 0.7;
const double _gapSeconds = 0.5;
const double _amplitude = 0.5;

/// A bar counts as lit above this level and as dark below [_darkLevel].
const double _litLevel = 0.3;
const double _darkLevel = 0.1;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  const bins = spectrumWindow ~/ 2;
  final tones = [
    for (var bar = 0; bar < spectrumBars; bar++)
      barCenterHz(bins, spectrumBars, bar),
  ];
  late PlayerRuntime rt;
  late String sweepPath;

  setUpAll(() async {
    rt = await runPlayerWindow();
    sweepPath = '${Platform.environment['HOME']}/demo/bar_sweep.wav';
    File(sweepPath)
      ..createSync(recursive: true)
      ..writeAsBytesSync(_sweepWav(tones));
  });

  testWidgets(
    'each bar lights for its own tone, only for it, and in real time',
    (tester) async {
      final watch = Stopwatch();
      final pcm = <({double t, Float32List mono})>[];
      final bars = <({double t, List<double> levels})>[];
      double now() => watch.elapsedMicroseconds / 1e6;

      void sampleBars() => bars.add((
        t: now(),
        levels: barLevels(rt.engine.spectrum.value, spectrumBars),
      ));

      await rt.engine.clearTracks();
      rt.engine.addTracks([sweepPath]);
      final tap = rt.engine.debugStartOutputTap().listen(
        (chunk) => pcm.add((t: now(), mono: _toMono(chunk))),
      );
      rt.engine.spectrum.addListener(sampleBars);
      watch.start();
      await rt.engine.playIndex(0);

      final total =
          _gapSeconds + spectrumBars * (_toneSeconds + _gapSeconds) + 0.5;
      await Future<void>.delayed(
        Duration(milliseconds: (total * 1000).round()),
      );
      rt.engine.spectrum.removeListener(sampleBars);
      rt.engine.debugStopOutputTap();
      await tap.cancel();
      await rt.engine.stop();

      // ---- what the output device was sent: one burst per bar, in order.
      final bursts = _findBursts(pcm);
      expect(
        bursts,
        hasLength(spectrumBars),
        reason: 'expected one tone burst per bar in the output',
      );

      final report = StringBuffer()
        ..writeln(
          'bar   tone Hz  heard Hz   own  next-tallest (bar)  rise ms  fall ms',
        );
      final failures = <String>[];

      for (var bar = 0; bar < spectrumBars; bar++) {
        final burst = bursts[bar];
        final heardHz = _dominantFrequency(burst.samples);

        // Steady part of the tone, away from its edges.
        final steady = bars.where(
          (s) => s.t >= burst.start + 0.25 && s.t <= burst.end - 0.1,
        );
        final mean = List<double>.filled(spectrumBars, 0);
        for (final sample in steady) {
          for (var i = 0; i < spectrumBars; i++) {
            mean[i] += sample.levels[i] / steady.length;
          }
        }
        var rival = bar == 0 ? 1 : 0;
        for (var i = 0; i < spectrumBars; i++) {
          if (i != bar && mean[i] > mean[rival]) rival = i;
        }

        final rise = bars
            .where((s) => s.t >= burst.start - 0.05)
            .firstWhere(
              (s) => s.levels[bar] >= _litLevel,
              orElse: () => (t: double.infinity, levels: const []),
            )
            .t;
        final fall = bars
            .where((s) => s.t >= burst.end)
            .firstWhere(
              (s) => s.levels[bar] <= _darkLevel,
              orElse: () => (t: double.infinity, levels: const []),
            )
            .t;
        final riseMs = (rise - burst.start) * 1000;
        final fallMs = (fall - burst.end) * 1000;

        report.writeln(
          '${bar.toString().padLeft(3)}  '
          '${tones[bar].toStringAsFixed(0).padLeft(8)}  '
          '${heardHz.toStringAsFixed(0).padLeft(8)}  '
          '${mean[bar].toStringAsFixed(2).padLeft(4)}  '
          '${mean[rival].toStringAsFixed(2).padLeft(12)} '
          '(${rival.toString().padLeft(2)})  '
          '${riseMs.toStringAsFixed(0).padLeft(7)}  '
          '${fallMs.toStringAsFixed(0).padLeft(7)}',
        );

        void check(bool ok, String message) {
          if (!ok) failures.add('bar $bar: $message');
        }

        check(
          (heardHz - tones[bar]).abs() <= math.max(3, tones[bar] * 0.01),
          'output carried ${heardHz.toStringAsFixed(1)} Hz, '
          'expected ${tones[bar].toStringAsFixed(1)} Hz',
        );
        check(steady.length >= 5, 'too few analyser updates during the tone');
        check(mean[bar] >= 0.6, 'own level only ${mean[bar]}');
        check(
          mean[bar] > mean[rival],
          'bar $rival was taller (${mean[rival]} vs ${mean[bar]})',
        );
        // Bars two or more away must stay essentially dark.
        for (var i = 0; i < spectrumBars; i++) {
          if ((i - bar).abs() >= 2) {
            check(
              mean[i] <= _darkLevel,
              'distant bar $i lit to ${mean[i].toStringAsFixed(2)}',
            );
          }
        }
        check(riseMs <= 150, 'took ${riseMs.toStringAsFixed(0)} ms to light');
        check(fallMs <= 200, 'took ${fallMs.toStringAsFixed(0)} ms to go dark');
      }

      final rate = bars.length / (bars.last.t - bars.first.t);
      // ignore: avoid_print
      print('ANALYSER updates per second: ${rate.toStringAsFixed(1)}\n$report');
      expect(rate, greaterThan(20), reason: 'analyser updates too rarely');
      expect(failures, isEmpty, reason: failures.join('\n'));
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}

/// Interleaved stereo 32-bit float PCM to mono.
Float32List _toMono(Uint8List chunk) {
  final data = ByteData.sublistView(chunk);
  final frames = chunk.lengthInBytes ~/ 8;
  final mono = Float32List(frames);
  for (var i = 0; i < frames; i++) {
    mono[i] =
        (data.getFloat32(i * 8, Endian.little) +
            data.getFloat32(i * 8 + 4, Endian.little)) /
        2;
  }
  return mono;
}

/// Splits the captured output into its tone bursts, by loudness.
///
/// A chunk's timestamp is when it arrived, so a burst starts at the arrival
/// of its first loud chunk and ends at the arrival of the first quiet chunk
/// after it.
List<({double start, double end, Float32List samples})> _findBursts(
  List<({double t, Float32List mono})> pcm,
) {
  final bursts = <({double start, double end, Float32List samples})>[];
  double? start;
  var samples = <double>[];
  for (final chunk in pcm) {
    var sum = 0.0;
    for (final v in chunk.mono) {
      sum += v * v;
    }
    final loud =
        chunk.mono.isNotEmpty && math.sqrt(sum / chunk.mono.length) > 0.02;
    if (loud) {
      start ??= chunk.t;
      samples.addAll(chunk.mono);
    } else if (start != null) {
      bursts.add((
        start: start,
        end: chunk.t,
        samples: Float32List.fromList(samples),
      ));
      start = null;
      samples = <double>[];
    }
  }
  return bursts;
}

/// The strongest frequency in [samples], found independently of the engine's
/// own FFT: a coarse scan with the Goertzel algorithm, then a fine one.
double _dominantFrequency(Float32List samples) {
  // The middle of the burst, away from the fades.
  final from = samples.length ~/ 4;
  final segment = Float32List.sublistView(
    samples,
    from,
    math.min(samples.length, from + _sampleRate ~/ 2),
  );

  double power(double hz) {
    final w = 2 * math.pi * hz / _sampleRate;
    final coefficient = 2 * math.cos(w);
    var s1 = 0.0;
    var s2 = 0.0;
    for (final v in segment) {
      final s0 = v + coefficient * s1 - s2;
      s2 = s1;
      s1 = s0;
    }
    return s1 * s1 + s2 * s2 - coefficient * s1 * s2;
  }

  var best = 20.0;
  var bestPower = 0.0;
  // Coarse: 1% steps across the audible range.
  for (var hz = 20.0; hz < 20000; hz *= 1.01) {
    final p = power(hz);
    if (p > bestPower) {
      bestPower = p;
      best = hz;
    }
  }
  // Fine: 0.25 Hz steps around the coarse peak.
  final centre = best;
  for (var hz = centre * 0.98; hz <= centre * 1.02; hz += 0.25) {
    final p = power(hz);
    if (p > bestPower) {
      bestPower = p;
      best = hz;
    }
  }
  return best;
}

/// A 16-bit stereo WAV with one faded tone burst per entry of [tones].
Uint8List _sweepWav(List<double> tones) {
  final samples = <int>[];
  void silence(double seconds) =>
      samples.addAll(List<int>.filled((seconds * _sampleRate).round(), 0));

  silence(_gapSeconds);
  for (final hz in tones) {
    final count = (_toneSeconds * _sampleRate).round();
    const fade = 441; // 10 ms
    for (var n = 0; n < count; n++) {
      final envelope = math.min(1, math.min(n, count - n) / fade);
      final value =
          _amplitude * envelope * math.sin(2 * math.pi * hz * n / _sampleRate);
      samples.add((value * 32767).round());
    }
    silence(_gapSeconds);
  }

  final dataBytes = samples.length * 4;
  final wav = ByteData(44 + dataBytes);
  void ascii(int offset, String text) {
    for (var i = 0; i < text.length; i++) {
      wav.setUint8(offset + i, text.codeUnitAt(i));
    }
  }

  ascii(0, 'RIFF');
  wav.setUint32(4, 36 + dataBytes, Endian.little);
  ascii(8, 'WAVEfmt ');
  wav.setUint32(16, 16, Endian.little);
  wav.setUint16(20, 1, Endian.little); // PCM
  wav.setUint16(22, 2, Endian.little); // stereo
  wav.setUint32(24, _sampleRate, Endian.little);
  wav.setUint32(28, _sampleRate * 4, Endian.little);
  wav.setUint16(32, 4, Endian.little);
  wav.setUint16(34, 16, Endian.little);
  ascii(36, 'data');
  wav.setUint32(40, dataBytes, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    wav.setInt16(44 + i * 4, samples[i], Endian.little);
    wav.setInt16(46 + i * 4, samples[i], Endian.little);
  }
  return wav.buffer.asUint8List();
}
