import 'dart:math' as math;
import 'dart:typed_data';

/// FFT window the analyser asks the audio engine for. At 44.1 kHz it gives
/// bins 21.5 Hz wide, narrow enough to tell the lowest bars apart, and spans
/// 46 ms of audio, short enough to follow the beat.
const int spectrumWindow = 2048;

/// Sample rate the audio engine runs at.
const double spectrumSampleRate = 44100;

/// Number of bars in the analyser.
const int spectrumBars = 18;

/// Frequency range the bars cover, spaced logarithmically.
const double spectrumLowHz = 40;
const double spectrumHighHz = 16000;

/// Magnitude shown as an empty bar. Magnitudes are logarithmic: 1.0 is full
/// scale and 12 dB is about 0.16, so 0.5 is roughly 36 dB down. Showing only
/// the top half keeps ordinary music in the middle of the bars instead of
/// pinned near the top.
const double spectrumFloor = 0.5;

/// Width of one FFT bin in Hz for a spectrum of [bins] magnitudes.
double binWidthHz(int bins) => spectrumSampleRate / (bins * 2);

/// The FFT bins each bar reads, as half-open ranges `[start, end)`.
///
/// Bars are spaced logarithmically between [spectrumLowHz] and
/// [spectrumHighHz]. Every bar gets at least one bin of its own and bins are
/// never shared, so at the low end, where a bar is narrower than a bin, the
/// bars shift up slightly rather than read the same bin twice. Bin 0 (DC) is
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
    final end = math.min(math.max((highHz / binHz).round(), start + 1), bins);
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

/// Turns FFT magnitudes into [bars] levels between 0 and 1: the strongest
/// bin of each bar, rescaled so [spectrumFloor] is empty and 1.0 is full.
List<double> barLevels(Float32List fft, int bars) {
  final levels = List<double>.filled(bars, 0);
  if (fft.isEmpty) return levels;
  final ranges = barBinRanges(fft.length, bars);
  for (var i = 0; i < bars; i++) {
    var peak = 0.0;
    for (var bin = ranges[i].start; bin < ranges[i].end; bin++) {
      peak = math.max(peak, fft[bin]);
    }
    levels[i] = ((peak - spectrumFloor) / (1 - spectrumFloor)).clamp(0.0, 1.0);
  }
  return levels;
}
