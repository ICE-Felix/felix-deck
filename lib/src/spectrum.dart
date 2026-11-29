import 'dart:math' as math;
import 'dart:typed_data';

/// FFT window the analyser asks the audio engine for. At 44.1 kHz it gives
/// bins 10.8 Hz wide, enough to give each bass bar two bins of its own, and
/// spans 93 ms of audio.
const int spectrumWindow = 4096;

/// Sample rate the audio engine runs at.
const double spectrumSampleRate = 44100;

/// Number of bars in the analyser.
const int spectrumBars = 18;

/// Frequency range the bars cover, spaced logarithmically.
const double spectrumLowHz = 40;
const double spectrumHighHz = 16000;

/// Decibel range mapped to 0..1. Calibrated on real music so that loud
/// passages reach the top of the bars and quiet ones stay in the lower half.
const double spectrumMinDb = -70;
const double spectrumMaxDb = -30;

/// Every bar spans at least this many bins. The engine's Blackman window
/// leaks a tone into the two bins on each side of it (about 4 dB and 20 dB
/// down); with two bins per bar that leak stays within the adjacent bar.
const int spectrumMinBinsPerBar = 2;

/// Width of one FFT bin in Hz for a spectrum of [bins] magnitudes.
double binWidthHz(int bins) => spectrumSampleRate / (bins * 2);

/// The FFT bins each bar reads, as half-open ranges `[start, end)`.
///
/// Bars are spaced logarithmically between [spectrumLowHz] and
/// [spectrumHighHz]. Bins are never shared and every bar gets at least
/// [spectrumMinBinsPerBar] of them, so at the low end, where a log-spaced bar
/// would be narrower than that, the bars shift up slightly. Bin 0 (DC) is
/// never used.
List<({int start, int end})> barBinRanges(int bins, int bars) {
  final ranges = <({int start, int end})>[];
  final binHz = binWidthHz(bins);
  final ratio = spectrumHighHz / spectrumLowHz;
  var previousEnd = 1;
  for (var i = 0; i < bars; i++) {
    final lowHz = spectrumLowHz * math.pow(ratio, i / bars);
    final highHz = spectrumLowHz * math.pow(ratio, (i + 1) / bars);
    final start = math.min(
      math.max((lowHz / binHz).round(), previousEnd),
      bins - 1,
    );
    final end = math.min(
      math.max((highHz / binHz).round(), start + spectrumMinBinsPerBar),
      bins,
    );
    ranges.add((start: start, end: end));
    previousEnd = end;
  }
  return ranges;
}

/// The frequency at the middle of bar [bar]'s bins.
double barCenterHz(int bins, int bars, int bar) {
  final range = barBinRanges(bins, bars)[bar];
  return (range.start + range.end - 1) / 2 * binWidthHz(bins);
}

/// Turns FFT magnitudes (already 0..1 over the engine's decibel range) into
/// [bars] levels: the strongest bin of each bar.
List<double> barLevels(Float32List fft, int bars) {
  final levels = List<double>.filled(bars, 0);
  if (fft.isEmpty) return levels;
  final ranges = barBinRanges(fft.length, bars);
  for (var i = 0; i < bars; i++) {
    var peak = 0.0;
    for (var bin = ranges[i].start; bin < ranges[i].end; bin++) {
      peak = math.max(peak, fft[bin]);
    }
    levels[i] = peak.clamp(0.0, 1.0);
  }
  return levels;
}

/// Turns raw bar levels into what the analyser draws: bars that jump up at
/// once and fall at a fixed speed, plus peak markers that hold briefly and
/// then fall more slowly.
///
/// Time-based, so the bars move at the same speed whatever the update rate.
class BarMeter {
  BarMeter(this.bars)
    : levels = List<double>.filled(bars, 0),
      peaks = List<double>.filled(bars, 0),
      _peakAge = List<double>.filled(bars, 0);

  /// How fast a bar falls, in full heights per second.
  static const double fallPerSecond = 5;

  /// How long a peak marker stays put before it starts to fall.
  static const double peakHoldSeconds = 0.35;

  /// How fast a peak marker falls once it lets go.
  static const double peakFallPerSecond = 1.5;

  final int bars;
  final List<double> levels;
  final List<double> peaks;
  final List<double> _peakAge;
  double? _lastSeconds;

  /// Feeds the raw levels measured at [seconds] (any monotonic clock).
  void update(List<double> raw, double seconds) {
    final last = _lastSeconds;
    final dt = last == null ? 0.0 : math.max(0.0, seconds - last);
    _lastSeconds = seconds;
    for (var i = 0; i < bars; i++) {
      final value = i < raw.length ? raw[i] : 0.0;
      levels[i] = math.max(value, levels[i] - fallPerSecond * dt);
      if (levels[i] >= peaks[i]) {
        peaks[i] = levels[i];
        _peakAge[i] = 0;
      } else {
        _peakAge[i] += dt;
        if (_peakAge[i] > peakHoldSeconds) {
          peaks[i] = math.max(levels[i], peaks[i] - peakFallPerSecond * dt);
        }
      }
    }
  }
}
