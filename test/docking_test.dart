import 'dart:typed_data';
import 'dart:ui';

import 'package:felix_deck/src/deck_ui.dart';
import 'package:felix_deck/src/docking.dart';
import 'package:felix_deck/src/player_engine.dart';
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

  group('barLevels', () {
    test('silence and missing data give empty bars', () {
      expect(barLevels(Float32List(0), 4), [0, 0, 0, 0]);
      expect(barLevels(Float32List(128), 4), [0, 0, 0, 0]);
    });

    test('magnitudes at or below the display floor show as empty', () {
      final fft = Float32List(128)..fillRange(0, 128, 0.5);
      expect(barLevels(fft, 8), everyElement(0));
    });

    test('a magnitude halfway between floor and full scale is a half bar', () {
      final fft = Float32List(128)..fillRange(0, 128, 0.75);
      expect(barLevels(fft, 8), everyElement(0.5));
    });

    test('a low-frequency peak lights the first bar only', () {
      final fft = Float32List(128)..[0] = 1;
      final levels = barLevels(fft, 8);
      expect(levels.first, 1);
      expect(levels.skip(1), everyElement(0));
    });

    test('levels never leave 0..1 even for out-of-range magnitudes', () {
      final fft = Float32List(128)..fillRange(0, 128, 7);
      expect(barLevels(fft, 8), everyElement(1));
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
