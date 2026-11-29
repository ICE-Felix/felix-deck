import 'dart:ui';

/// Messages exchanged between the player window and its panel windows.
///
/// All audio and playlist state lives in the player window. Panels send it
/// commands and render the state it sends back. Payloads are plain maps so
/// they cross the window boundary through the standard message codec.
abstract final class Msg {
  static const String type = 'type';

  // Panel -> player.
  static const String hello = 'hello';
  static const String moved = 'moved';
  static const String addTracks = 'addTracks';
  static const String selectTrack = 'selectTrack';
  static const String removeTrack = 'removeTrack';
  static const String clearTracks = 'clearTracks';
  static const String setEq = 'setEq';
  static const String removeTracks = 'removeTracks';
  static const String cropTracks = 'cropTracks';
  static const String sortTracks = 'sortTracks';
  static const String removeMissing = 'removeMissing';
  static const String transport = 'transport';
  static const String setVolume = 'setVolume';
  static const String setBalance = 'setBalance';
  static const String setPreamp = 'setPreamp';
  static const String setEqAuto = 'setEqAuto';
  static const String replaceTracks = 'replaceTracks';

  // Player -> panel.
  static const String state = 'state';
  static const String snapTo = 'snapTo';
  static const String theme = 'theme';
  static const String position = 'position';
}

/// Launch arguments that tell a panel window which panel it is.
abstract final class PanelKind {
  static const String equalizer = 'equalizer';
  static const String playlist = 'playlist';
}

/// Centre frequencies of the equalizer bands, in Hz.
const List<int> eqFrequencies = <int>[
  60,
  170,
  310,
  600,
  1000,
  3000,
  6000,
  12000,
  14000,
  16000,
];

/// Equalizer band range in decibels.
const double eqRangeDb = 12;

/// The part of the player state the panels render.
class DeckState {
  const DeckState({
    this.titles = const <String>[],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.eqEnabled = true,
    this.eqGainsDb = const <double>[0, 0, 0, 0, 0, 0, 0, 0, 0, 0],
    this.durationsMs = const <int>[],
    this.paths = const <String>[],
    this.volume = 0.8,
    this.balance = 0,
    this.preampDb = 0,
    this.eqAuto = false,
  });

  factory DeckState.fromMessage(Map<Object?, Object?> map) => DeckState(
    titles: (map['titles']! as List<Object?>).cast<String>(),
    currentIndex: map['currentIndex']! as int,
    isPlaying: map['isPlaying']! as bool,
    eqEnabled: map['eqEnabled']! as bool,
    eqGainsDb: (map['eqGainsDb']! as List<Object?>)
        .map((value) => (value! as num).toDouble())
        .toList(growable: false),
    durationsMs: ((map['durationsMs'] as List<Object?>?) ?? const [])
        .cast<int>(),
    paths: ((map['paths'] as List<Object?>?) ?? const []).cast<String>(),
    volume: (map['volume'] as num?)?.toDouble() ?? 0.8,
    balance: (map['balance'] as num?)?.toDouble() ?? 0,
    preampDb: (map['preampDb'] as num?)?.toDouble() ?? 0,
    eqAuto: map['eqAuto'] as bool? ?? false,
  );

  final List<String> titles;
  final int currentIndex;
  final bool isPlaying;
  final bool eqEnabled;
  final List<double> eqGainsDb;

  /// Length of each track in milliseconds, or -1 while unknown.
  final List<int> durationsMs;

  /// File path or address of each track.
  final List<String> paths;

  final double volume;
  final double balance;
  final double preampDb;
  final bool eqAuto;

  Map<String, Object?> toMessage() => <String, Object?>{
    Msg.type: Msg.state,
    'titles': titles,
    'currentIndex': currentIndex,
    'isPlaying': isPlaying,
    'eqEnabled': eqEnabled,
    'eqGainsDb': eqGainsDb,
    'durationsMs': durationsMs,
    'paths': paths,
    'volume': volume,
    'balance': balance,
    'preampDb': preampDb,
    'eqAuto': eqAuto,
  };
}

Map<String, Object?> rectToMessage(String type, Rect rect) => <String, Object?>{
  Msg.type: type,
  'x': rect.left,
  'y': rect.top,
  'width': rect.width,
  'height': rect.height,
};

Rect rectFromMessage(Map<Object?, Object?> map) => Rect.fromLTWH(
  (map['x']! as num).toDouble(),
  (map['y']! as num).toDouble(),
  (map['width']! as num).toDouble(),
  (map['height']! as num).toDouble(),
);
