import 'dart:math';

bool needUpdate(String localVersion, String remoteVersion) {
  final localVersionList = localVersion.split('.');
  final remoteVersionList = remoteVersion.split('.');
  final maxLength = max(localVersionList.length, remoteVersionList.length);
  for (var i = 0; i < maxLength; i++) {
    final localSegment =
        i < localVersionList.length ? int.parse(localVersionList[i]) : 0;
    final remoteSegment =
        i < remoteVersionList.length ? int.parse(remoteVersionList[i]) : 0;
    if (remoteSegment > localSegment) {
      return true;
    } else if (remoteSegment < localSegment) {
      return false;
    }
  }
  return false;
}

/// Compares the app's upstream numeric version and PSP fork revision with a
/// release tag published by this repository, such as `v2.5.1-psp.2`.
///
/// Plugin updates keep using [needUpdate]; their versions are plain numbers.
bool needAppUpdate(String localVersion, String remoteTag,
    {required int localForkRevision}) {
  final match = RegExp(r'^v?(\d+(?:\.\d+)*)(?:-psp\.(\d+))?$')
      .firstMatch(remoteTag.trim());
  if (match == null) return false;

  final localParts = localVersion
      .split('+')
      .first
      .split('.')
      .map(int.parse)
      .toList(growable: false);
  final remoteParts = match
      .group(1)!
      .split('.')
      .map(int.parse)
      .toList(growable: false);
  final length = max(localParts.length, remoteParts.length);
  for (var i = 0; i < length; i++) {
    final local = i < localParts.length ? localParts[i] : 0;
    final remote = i < remoteParts.length ? remoteParts[i] : 0;
    if (remote != local) return remote > local;
  }

  final remoteForkRevision = int.parse(match.group(2) ?? '0');
  return remoteForkRevision > localForkRevision;
}
