import 'deck_ui.dart';

/// What the player's big clock shows. Clicking the clock cycles through them.
enum ClockMode {
  /// Time played of the current track.
  elapsed('ELAPSED'),

  /// Time left of the current track.
  remaining('REMAINING'),

  /// Time left until the end of the playlist.
  playlistRemaining('LIST LEFT');

  const ClockMode(this.label);

  /// Short caption shown under the clock.
  final String label;

  ClockMode get next => values[(index + 1) % values.length];
}

/// Text of the big clock in [mode]. Remaining times carry a leading minus.
///
/// [playlistRemaining] is null while the length of a track still to come is
/// unknown; the clock then shows dashes rather than a wrong total.
String clockText(
  ClockMode mode, {
  required Duration position,
  required Duration duration,
  required Duration? playlistRemaining,
}) {
  switch (mode) {
    case ClockMode.elapsed:
      return formatClock(position);
    case ClockMode.remaining:
      final left = duration - position;
      return '-${formatClock(left.isNegative ? Duration.zero : left)}';
    case ClockMode.playlistRemaining:
      if (playlistRemaining == null) return '-:--';
      return '-${formatClock(playlistRemaining)}';
  }
}
