import 'package:felix_deck/src/clock.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const position = Duration(seconds: 75);
  const duration = Duration(minutes: 3, seconds: 20);

  String text(ClockMode mode, {Duration? left}) => clockText(
    mode,
    position: position,
    duration: duration,
    playlistRemaining: left,
  );

  test('elapsed shows the time played', () {
    expect(text(ClockMode.elapsed), '1:15');
  });

  test('remaining shows the time left of the track with a minus', () {
    expect(text(ClockMode.remaining), '-2:05');
  });

  test('remaining never goes below zero', () {
    expect(
      clockText(
        ClockMode.remaining,
        position: const Duration(seconds: 90),
        duration: const Duration(seconds: 60),
        playlistRemaining: null,
      ),
      '-0:00',
    );
  });

  test('list left shows the time to the end of the playlist', () {
    expect(
      text(
        ClockMode.playlistRemaining,
        left: const Duration(minutes: 12, seconds: 3),
      ),
      '-12:03',
    );
  });

  test('list left shows dashes while a length is still unknown', () {
    expect(text(ClockMode.playlistRemaining), '-:--');
  });

  test('a click cycles elapsed, remaining, list left, then back', () {
    expect(ClockMode.elapsed.next, ClockMode.remaining);
    expect(ClockMode.remaining.next, ClockMode.playlistRemaining);
    expect(ClockMode.playlistRemaining.next, ClockMode.elapsed);
  });
}
