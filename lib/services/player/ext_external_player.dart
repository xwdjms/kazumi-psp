import 'package:flutter/services.dart';
import 'package:kazumi/services/logging/logger.dart';

/// A player installed on the device that can handle {@code video/*} intents.
class ExtPlayerTarget {
  const ExtPlayerTarget({required this.packageName, required this.label});

  final String packageName;
  final String label;
}

/// Preferences owned by the external-player bridge. They are persisted on the
/// Android side in {@code ext_player_prefs}.
///
/// An empty [targetPackage] without [userPicked] selects the PICO system
/// video player. [userPicked] with an empty package asks the system to show
/// its chooser on every launch.
class ExtPlayerPrefs {
  const ExtPlayerPrefs({
    this.autoLaunch = false,
    this.targetPackage = '',
    this.targetLabel = '',
    this.userPicked = false,
  });

  final bool autoLaunch;
  final String targetPackage;
  final String targetLabel;

  /// When no explicit package is stored, {@code false} means "use PICO's
  /// system player" and {@code true} means "show the system chooser".
  final bool userPicked;

  factory ExtPlayerPrefs.fromMap(Object? raw) {
    final map = raw is Map ? raw : const <Object?, Object?>{};
    return ExtPlayerPrefs(
      autoLaunch: map['autoLaunch'] == true,
      targetPackage: (map['targetPackage'] ?? '').toString(),
      targetLabel: (map['targetLabel'] ?? '').toString(),
      userPicked: map['userPicked'] == true,
    );
  }
}

class ExtLaunchResult {
  const ExtLaunchResult({
    required this.ok,
    this.error = '',
    this.targetPackage = '',
    this.targetLabel = '',
  });

  final bool ok;
  final String error;
  final String targetPackage;
  final String targetLabel;

  factory ExtLaunchResult.fromMap(Object? raw) {
    final map = raw is Map ? raw : const <Object?, Object?>{};
    return ExtLaunchResult(
      ok: map['ok'] == true,
      error: (map['error'] ?? '').toString(),
      targetPackage: (map['targetPackage'] ?? '').toString(),
      targetLabel: (map['targetLabel'] ?? '').toString(),
    );
  }
}

/// Dart half of the ExtPlayer bridge implemented in MainActivity.kt.
class ExtExternalPlayer {
  ExtExternalPlayer._();

  static const MethodChannel _channel = MethodChannel(
    'com.predidit.kazumi/intent',
  );

  static Future<ExtPlayerPrefs> getPrefs() async {
    final raw = await _channel.invokeMethod<Object?>('getPrefs');
    return ExtPlayerPrefs.fromMap(raw);
  }

  static Future<void> savePrefs(ExtPlayerPrefs prefs) async {
    await _channel.invokeMethod<void>('setPrefs', <String, Object?>{
      'autoLaunch': prefs.autoLaunch,
      'targetPackage': prefs.targetPackage,
      'targetLabel': prefs.targetLabel,
      'userPicked': prefs.userPicked,
    });
  }

  static Future<List<ExtPlayerTarget>> listPlayers() async {
    try {
      final raw = await _channel.invokeMethod<Object?>('listExternalPlayers');
      if (raw is! List) return const <ExtPlayerTarget>[];
      return raw
          .whereType<Map>()
          .map(
            (entry) => ExtPlayerTarget(
              packageName: (entry['packageName'] ?? '').toString(),
              label: (entry['label'] ?? '').toString(),
            ),
          )
          .where((entry) => entry.packageName.isNotEmpty)
          .toList(growable: false);
    } on PlatformException catch (e) {
      KazumiLogger().w('ExtExternalPlayer: failed to list players', error: e);
      return const <ExtPlayerTarget>[];
    } on MissingPluginException catch (e) {
      KazumiLogger().w(
        'ExtExternalPlayer: listExternalPlayers unavailable',
        error: e,
      );
      return const <ExtPlayerTarget>[];
    }
  }

  static Future<ExtLaunchResult> launch({
    required String videoUrl,
    required String title,
    required List<String> headers,
    String targetPackage = '',
    bool forceChooser = false,
    int positionMs = 0,
  }) async {
    try {
      final raw = await _channel
          .invokeMethod<Object?>('launchExternalPlayer', <String, Object?>{
            'videoUrl': videoUrl,
            'title': title,
            'positionMs': positionMs,
            'headers': headers,
            'forceChooser': forceChooser,
            'targetPackage': targetPackage,
          });
      return ExtLaunchResult.fromMap(raw);
    } on PlatformException catch (e) {
      KazumiLogger().w('ExtExternalPlayer: launch failed', error: e);
      return ExtLaunchResult(ok: false, error: e.message ?? e.code);
    } on MissingPluginException catch (e) {
      KazumiLogger().w('ExtExternalPlayer: bridge unavailable', error: e);
      return const ExtLaunchResult(ok: false, error: '当前安装包不包含外播桥接');
    }
  }
}
