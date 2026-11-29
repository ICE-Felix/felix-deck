import 'dart:typed_data';
import 'dart:ui';

import 'package:felix_deck/src/deck_ui.dart';
import 'package:felix_deck/src/docking.dart';
import 'package:felix_deck/src/player_engine.dart';
import 'package:felix_deck/src/spectrum.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const player = Rect.fromLTWH(100, 100, 400, 164);

  group('snapToAnchors', () {
    test('docks under the anchor and aligns the left edge', () {
      final snap = snapToAnchors(
        const Rect.fromLTWH(106, 270, 400, 160),
        const [player],
      );
      expect(snap!.position, const Offset(100, 264));
      expect(snap.anchor, 0);
    });

    test('docks above, to the right and to the left of the anchor', () {
      expect(
        snapToAnchors(const Rect.fromLTWH(100, -66, 400, 160), const [
          player,
        ])!.position,
        const Offset(100, -60),
      );
      expect(
        snapToAnchors(const Rect.fromLTWH(507, 100, 400, 160), const [
          player,
        ])!.position,
        const Offset(500, 100),
      );
      expect(
        snapToAnchors(const Rect.fromLTWH(-292, 100, 400, 160), const [
          player,
        ])!.position,
        const Offset(-300, 100),
      );
    });

    test('keeps the free axis where it is when not near an edge', () {
      final snap = snapToAnchors(
        const Rect.fromLTWH(180, 268, 200, 100),
        const [player],
      );
      expect(snap!.position, const Offset(180, 264));
    });

    test('does not dock beyond the threshold', () {
      expect(
        snapToAnchors(const Rect.fromLTWH(100, 280, 400, 160), const [player]),
        isNull,
      );
    });

    test('does not dock when the windows do not line up on the other axis', () {
      expect(
        snapToAnchors(const Rect.fromLTWH(900, 264, 400, 160), const [player]),
        isNull,
      );
    });

    test('picks the closest of several anchors', () {
      const equalizer = Rect.fromLTWH(100, 264, 400, 164);
      final snap = snapToAnchors(
        const Rect.fromLTWH(100, 431, 400, 200),
        const [player, equalizer],
      );
      expect(snap!.anchor, 1);
      expect(snap.position, const Offset(100, 428));
    });

    test('an already docked window stays put', () {
      final snap = snapToAnchors(
        const Rect.fromLTWH(100, 264, 400, 160),
        const [player],
      );
      expect(snap!.position, const Offset(100, 264));
    });
  });

  group('dbToLinearGain', () {
    test('0 dB is unity, 6 dB roughly doubles, -6 dB roughly halves', () {
      expect(dbToLinearGain(0), 1);
      expect(dbToLinearGain(6), closeTo(1.995, 0.001));
      expect(dbToLinearGain(-6), closeTo(0.501, 0.001));
    });

    test('the +12 dB limit stays inside the equalizer gain range of 0..4', () {
      expect(dbToLinearGain(12), lessThan(4));
      expect(dbToLinearGain(-12), greaterThan(0));
    });
  });

  group('barBinRanges', () {
    final ranges = barBinRanges(spectrumWindow ~/ 2, spectrumBars);

    test('gives every bar its own bins, in order, without gaps or overlap', () {
      expect(ranges, hasLength(spectrumBars));
      for (var i = 0; i < ranges.length; i++) {
        expect(ranges[i].end, greaterThan(ranges[i].start));
        if (i > 0) expect(ranges[i].start, ranges[i - 1].end);
      }
    });

    test('skips the DC bin and ends near the top of the audible range', () {
      expect(ranges.first.start, greaterThanOrEqualTo(1));
      final topHz = ranges.last.end * binWidthHz(spectrumWindow ~/ 2);
      expect(topHz, closeTo(spectrumHighHz, 50));
    });

    test('bar centres rise from bass to treble', () {
      final centres = [
        for (var i = 0; i < spectrumBars; i++)
          barCenterHz(spectrumWindow ~/ 2, spectrumBars, i),
      ];
      expect(centres.first, inInclusiveRange(30, 60));
      expect(centres.last, inInclusiveRange(12000, 16000));
      for (var i = 1; i < centres.length; i++) {
        expect(centres[i], greaterThan(centres[i - 1]));
      }
    });
  });

  group('barLevels', () {
    const bins = spectrumWindow ~/ 2;

    test('silence and missing data give empty bars', () {
      expect(barLevels(Float32List(0), 4), [0, 0, 0, 0]);
      expect(barLevels(Float32List(bins), 4), [0, 0, 0, 0]);
    });

    test('a bar shows the strongest of its bins', () {
      final ranges = barBinRanges(bins, spectrumBars);
      final fft = Float32List(bins)
        ..[ranges[5].start] = 0.2
        ..[ranges[5].end - 1] = 0.6;
      expect(barLevels(fft, spectrumBars)[5], closeTo(0.6, 1e-6));
    });

    test('bass bars span at least two bins', () {
      for (final range in barBinRanges(bins, spectrumBars)) {
        expect(range.end - range.start, greaterThanOrEqualTo(2));
      }
    });

    test('a peak in one bar lights that bar only', () {
      final ranges = barBinRanges(bins, spectrumBars);
      for (var bar = 0; bar < spectrumBars; bar++) {
        final fft = Float32List(bins)..[ranges[bar].start] = 1;
        final levels = barLevels(fft, spectrumBars);
        expect(levels[bar], 1, reason: 'bar $bar');
        expect(
          [
            for (var i = 0; i < spectrumBars; i++)
              if (i != bar) levels[i],
          ],
          everyElement(0),
          reason: 'bar $bar',
        );
      }
    });

    test('the DC bin is ignored', () {
      final fft = Float32List(bins)..[0] = 1;
      expect(barLevels(fft, spectrumBars), everyElement(0));
    });

    test('levels never leave 0..1 even for out-of-range magnitudes', () {
      final fft = Float32List(bins)..fillRange(0, bins, 7);
      expect(barLevels(fft, spectrumBars), everyElement(1));
    });
  });

  group('BarMeter', () {
    test('jumps up at once', () {
      final meter = BarMeter(2)..update([0, 0], 0);
      meter.update([0.8, 0.3], 0.01);
      expect(meter.levels, [0.8, 0.3]);
    });

    test('falls at a fixed speed, whatever the update rate', () {
      final coarse = BarMeter(1)
        ..update([1], 0)
        ..update([0], 0.1);
      final fine = BarMeter(1)..update([1], 0);
      for (var t = 0.01; t <= 0.1001; t += 0.01) {
        fine.update([0], t);
      }
      expect(
        coarse.levels.single,
        closeTo(1 - BarMeter.fallPerSecond * 0.1, 1e-9),
      );
      expect(fine.levels.single, closeTo(coarse.levels.single, 1e-6));
    });

    test('goes dark within a quarter of a second of silence', () {
      final meter = BarMeter(1)
        ..update([1], 0)
        ..update([0], 0.2);
      expect(meter.levels.single, 0);
    });

    test('the peak holds, then falls, and never sits below the bar', () {
      final meter = BarMeter(1)
        ..update([1], 0)
        ..update([0], 0.3);
      expect(meter.peaks.single, 1);
      meter.update([0], 0.6);
      expect(meter.peaks.single, lessThan(1));
      meter.update([0.9], 0.61);
      expect(meter.peaks.single, greaterThanOrEqualTo(0.9));
    });
  });

  group('Track.title', () {
    test('drops directory and extension', () {
      expect(const Track('/music/Blue Monday.mp3').title, 'Blue Monday');
      expect(const Track('/music/no_extension').title, 'no_extension');
      expect(const Track('/music/.hidden').title, '.hidden');
    });
  });

  group('formatClock', () {
    test('formats minutes, seconds and hours', () {
      expect(formatClock(Duration.zero), '0:00');
      expect(formatClock(const Duration(seconds: 75)), '1:15');
      expect(formatClock(const Duration(hours: 1, seconds: 5)), '1:00:05');
    });
  });
}
