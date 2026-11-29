import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_soloud/flutter_soloud.dart';

import 'output_analyser.dart';
import 'protocol.dart';

/// One playlist entry.
@immutable
class Track {
  const Track(this.path);

  final String path;

  /// File name without directory and extension.
  String get title {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot > 0 ? name.substring(0, dot) : name;
  }
}

/// Converts a band gain in decibels to the linear gain the equalizer expects.
double dbToLinearGain(double db) => math.pow(10, db / 20).toDouble();

/// Audio playback, playlist and equalizer. Lives only in the player window.
class PlayerEngine extends ChangeNotifier {
  PlayerEngine({SoLoud? soloud}) : _soloud = soloud ?? SoLoud.instance;

  final SoLoud _soloud;

  final List<Track> _tracks = <Track>[];
  AudioSource? _source;
  SoundHandle? _handle;
  StreamSubscription<void>? _finishedSub;
  StreamSubscription<Uint8List>? _tapSub;
  Timer? _positionTimer;

  /// Guards against a slow load finishing after a newer one was requested.
  int _loadGeneration = 0;

  int _currentIndex = -1;
  bool _isPlaying = false;
  double _volume = 0.8;
  bool _eqEnabled = true;
  final List<double> _eqGainsDb = List<double>.filled(eqFrequencies.length, 0);
  String? _lastError;

  /// Playback position, updated a few times per second while playing.
  final ValueNotifier<Duration> position = ValueNotifier<Duration>(
    Duration.zero,
  );

  /// Latest FFT magnitudes (0..1) of the mixed output; empty when silent.
  final ValueNotifier<Float32List> spectrum = ValueNotifier<Float32List>(
    Float32List(0),
  );

  Duration _duration = Duration.zero;

  List<Track> get tracks => List<Track>.unmodifiable(_tracks);
  int get currentIndex => _currentIndex;
  Track? get currentTrack =>
      _currentIndex >= 0 && _currentIndex < _tracks.length
      ? _tracks[_currentIndex]
      : null;
  bool get isPlaying => _isPlaying;
  double get volume => _volume;
  Duration get duration => _duration;
  bool get eqEnabled => _eqEnabled;
  List<double> get eqGainsDb => List<double>.unmodifiable(_eqGainsDb);

  /// Message of the last playback failure, cleared when a track starts.
  String? get lastError => _lastError;

  DeckState get deckState => DeckState(
    titles: _tracks.map((track) => track.title).toList(growable: false),
    currentIndex: _currentIndex,
    isPlaying: _isPlaying,
    eqEnabled: _eqEnabled,
    eqGainsDb: List<double>.of(_eqGainsDb),
    durationsMs: [
      for (final track in _tracks) _durations[track.path]?.inMilliseconds ?? -1,
    ],
  );

  /// Starts the audio engine on the system default output, or on the first
  /// output whose name contains [outputDevice] when one is given and found.
  Future<void> init({String outputDevice = ''}) async {
    // The mixer hands audio to the output tap once per mix quantum; 1024
    // frames (23 ms) gives the analyser about 43 updates a second, where the
    // default 2048 gives 21 and the bars visibly step.
    await _soloud.init(bufferSize: 1024);
    if (outputDevice.isNotEmpty) {
      final devices = _soloud.listPlaybackDevices();
      final match = devices.where((d) => d.name.contains(outputDevice));
      if (match.isNotEmpty) {
        await _soloud.changeDevice(newDevice: match.first);
      }
    }
    _soloud.setGlobalVolume(_volume);
    _startOutputTap();
    _applyEqualizer();
    _positionTimer = Timer.periodic(
      const Duration(milliseconds: 200),
      (_) => _pollPosition(),
    );
  }

  /// Frames per chunk the output tap delivers; each chunk triggers one
  /// analyser update, so about 43 a second at 44.1 kHz.
  static const int _tapFrames = 1024;

  final OutputAnalyser _analyser = OutputAnalyser();
  final StreamController<Float32List> _outputMono =
      StreamController<Float32List>.broadcast(sync: true);

  /// Taps the audio leaving the mixer (after the equalizer and the volume,
  /// i.e. what the output device receives) and feeds the spectrum analyser.
  void _startOutputTap() {
    const channels = 2;
    _tapSub = _soloud
        .startMixerOutputStream(
          channels: channels,
          notificationThresholdBytes: _tapFrames * 4 * channels,
        )
        .listen((chunk) {
          final mono = interleavedToMono(chunk, channels);
          _outputMono.add(mono);
          _analyser.add(mono);
          spectrum.value = _analyser.spectrum();
        });
  }

  /// The mono signal sent to the output device, chunk by chunk as it is
  /// mixed. Tests use it to compare the analyser with the real output.
  @visibleForTesting
  Stream<Float32List> get debugOutput => _outputMono.stream;

  // ---------------------------------------------------------------- playlist

  void addTracks(Iterable<String> paths) {
    final wasEmpty = _tracks.isEmpty;
    _tracks.addAll(paths.map(Track.new));
    if (wasEmpty && _tracks.isNotEmpty) _currentIndex = 0;
    notifyListeners();
    unawaited(_probeDurations());
  }

  /// Lengths of the files seen so far, by path.
  final Map<String, Duration> _durations = <String, Duration>{};
  bool _probing = false;

  /// Time left until the end of the playlist, from [position] in the current
  /// track. Null while the length of a track still to come is unknown.
  Duration? playlistRemaining(Duration position) {
    final current = currentTrack;
    if (current == null) return Duration.zero;
    final currentLength = _durations[current.path] ?? _duration;
    var left = currentLength - position;
    if (left.isNegative) left = Duration.zero;
    for (var i = _currentIndex + 1; i < _tracks.length; i++) {
      final length = _durations[_tracks[i].path];
      if (length == null) return null;
      left += length;
    }
    return left;
  }

  /// Reads the length of every track whose length is not known yet, one at a
  /// time, by opening the file without decoding it.
  Future<void> _probeDurations() async {
    if (_probing) return;
    _probing = true;
    try {
      while (true) {
        final pending = _tracks
            .map((track) => track.path)
            .where((path) => !_durations.containsKey(path))
            .toSet();
        if (pending.isEmpty) break;
        for (final path in pending) {
          try {
            final source = await _soloud.loadFile(path, mode: LoadMode.disk);
            _durations[path] = _soloud.getLength(source);
            await _soloud.disposeSource(source);
          } on Object {
            // Unreadable: count it as empty rather than block the total.
            _durations[path] = Duration.zero;
          }
        }
        notifyListeners();
      }
    } finally {
      _probing = false;
    }
  }

  Future<void> removeTrack(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final removingCurrent = index == _currentIndex;
    _tracks.removeAt(index);
    if (removingCurrent) {
      await _unload();
      _currentIndex = _tracks.isEmpty
          ? -1
          : math.min(index, _tracks.length - 1);
    } else if (index < _currentIndex) {
      _currentIndex--;
    }
    notifyListeners();
  }

  Future<void> clearTracks() async {
    await _unload();
    _tracks.clear();
    _currentIndex = -1;
    notifyListeners();
  }

  // --------------------------------------------------------------- transport

  /// Starts [index] from the beginning.
  Future<void> playIndex(int index) async {
    if (index < 0 || index >= _tracks.length) return;
    final generation = ++_loadGeneration;
    await _unload(bumpGeneration: false);
    _currentIndex = index;
    _lastError = null;
    notifyListeners();

    final AudioSource source;
    try {
      source = await _soloud.loadFile(_tracks[index].path, mode: LoadMode.disk);
    } on Object catch (error) {
      if (generation != _loadGeneration) return;
      _lastError = 'Cannot play ${_tracks[index].title}: $error';
      notifyListeners();
      return;
    }
    if (generation != _loadGeneration) {
      // A newer request superseded this one while the file was loading.
      await _soloud.disposeSource(source);
      return;
    }

    _source = source;
    _duration = _soloud.getLength(source);
    _durations[_tracks[index].path] = _duration;
    _handle = _soloud.play(source);
    _isPlaying = true;
    _finishedSub = source.allInstancesFinished.listen((_) {
      if (generation == _loadGeneration) unawaited(_onTrackFinished());
    });
    notifyListeners();
  }

  Future<void> togglePlay() async {
    final handle = _handle;
    if (handle == null || !_soloud.getIsValidVoiceHandle(handle)) {
      if (_tracks.isEmpty) return;
      await playIndex(_currentIndex < 0 ? 0 : _currentIndex);
      return;
    }
    _isPlaying = !_isPlaying;
    _soloud.setPause(handle, !_isPlaying);
    notifyListeners();
  }

  Future<void> stop() async {
    await _unload();
    notifyListeners();
  }

  Future<void> next() async {
    if (_tracks.isEmpty) return;
    await playIndex(_nextIndex());
  }

  /// Whether the playlist starts over after its last track.
  bool get repeat => _repeat;
  bool _repeat = false;
  set repeat(bool value) {
    _repeat = value;
    notifyListeners();
  }

  /// Whether the next track is picked at random.
  bool get shuffle => _shuffle;
  bool _shuffle = false;
  set shuffle(bool value) {
    _shuffle = value;
    notifyListeners();
  }

  final math.Random _random = math.Random();

  int _nextIndex() {
    if (_shuffle && _tracks.length > 1) {
      final pick = _random.nextInt(_tracks.length - 1);
      return pick >= _currentIndex ? pick + 1 : pick;
    }
    return (_currentIndex + 1) % _tracks.length;
  }

  Future<void> previous() async {
    if (_tracks.isEmpty) return;
    // Like a tape deck: restart the track unless it has only just begun.
    if (position.value > const Duration(seconds: 3)) {
      seek(Duration.zero);
      return;
    }
    await playIndex((_currentIndex - 1 + _tracks.length) % _tracks.length);
  }

  void seek(Duration target) {
    final handle = _handle;
    if (handle == null || !_soloud.getIsValidVoiceHandle(handle)) return;
    final clamped = target < Duration.zero
        ? Duration.zero
        : (target > _duration ? _duration : target);
    _soloud.seek(handle, clamped);
    position.value = clamped;
  }

  void setVolume(double value) {
    _volume = value.clamp(0.0, 1.0);
    _soloud.setGlobalVolume(_volume);
    notifyListeners();
  }

  // --------------------------------------------------------------- equalizer

  void setEqualizer({required bool enabled, required List<double> gainsDb}) {
    _eqEnabled = enabled;
    for (var i = 0; i < _eqGainsDb.length && i < gainsDb.length; i++) {
      _eqGainsDb[i] = gainsDb[i].clamp(-eqRangeDb, eqRangeDb);
    }
    _applyEqualizer();
    notifyListeners();
  }

  void _applyEqualizer() {
    final eq = _soloud.filters.parametricEqFilter;
    if (!_eqEnabled) {
      if (eq.isActive) eq.deactivate();
      return;
    }
    if (!eq.isActive) {
      eq.activate();
      eq.numBands.value = eqFrequencies.length.toDouble();
      for (var i = 0; i < eqFrequencies.length; i++) {
        eq.bandFreq(i).value = eqFrequencies[i].toDouble();
      }
    }
    for (var i = 0; i < _eqGainsDb.length; i++) {
      eq.bandGain(i).value = dbToLinearGain(_eqGainsDb[i]);
    }
  }

  // ---------------------------------------------------------------- internal

  Future<void> _onTrackFinished() async {
    final atEnd = _tracks.length <= 1 || _currentIndex == _tracks.length - 1;
    if (atEnd && !_repeat && !_shuffle) {
      // End of the playlist: stop instead of looping forever.
      await _unload();
      notifyListeners();
      return;
    }
    await next();
  }

  void _pollPosition() {
    final handle = _handle;
    if (handle == null || !_isPlaying) return;
    if (!_soloud.getIsValidVoiceHandle(handle)) return;
    position.value = _soloud.getPosition(handle);
  }

  Future<void> _unload({bool bumpGeneration = true}) async {
    if (bumpGeneration) _loadGeneration++;
    await _finishedSub?.cancel();
    _finishedSub = null;
    final source = _source;
    _source = null;
    _handle = null;
    _isPlaying = false;
    _duration = Duration.zero;
    position.value = Duration.zero;
    spectrum.value = Float32List(0);
    if (source != null) await _soloud.disposeSource(source);
  }

  @override
  void dispose() {
    _positionTimer?.cancel();
    unawaited(_tapSub?.cancel());
    _soloud.stopMixerOutputStream();
    unawaited(_outputMono.close());
    unawaited(_finishedSub?.cancel());
    position.dispose();
    spectrum.dispose();
    _soloud.deinit();
    super.dispose();
  }
}
