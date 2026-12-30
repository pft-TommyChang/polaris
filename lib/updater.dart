import 'dart:io';

import 'github_issues.dart';

/// Why an in-app update couldn't be installed; [message] says what to do.
class UpdateFailure implements Exception {
  const UpdateFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// The Polaris.app bundle this process runs from, or null when it isn't
/// running from one (`flutter run`, tests).
String? runningAppPath([String? executable]) {
  final path = executable ?? Platform.resolvedExecutable;
  final end = path.indexOf('.app/Contents/MacOS/');
  return end < 0 ? null : path.substring(0, end + 4);
}

/// Setting → About → Install update: downloads [release]'s zip with gh,
/// checks it against its .sha256, and swaps it in for the running app
/// (the old one is restored if that fails). Files fetched by gh carry no
/// quarantine mark, so the new version opens without Gatekeeper's warning.
///
/// [appPath] replaces a different Polaris.app (tests).
Future<void> installPolarisRelease(
  GitHubIssues github,
  GitHubRelease release, {
  String? appPath,
}) async {
  final app = appPath ?? runningAppPath();
  if (app == null) {
    throw const UpdateFailure('Polaris isn\'t running from Polaris.app.');
  }
  // Opened straight from Downloads, macOS runs a read-only copy.
  if (app.contains('/AppTranslocation/')) {
    throw const UpdateFailure(
      'Move Polaris.app to Applications, open it from there, then try again.',
    );
  }
  if (!await _writable(File(app).parent.path)) {
    throw UpdateFailure(
      'Polaris can\'t write to ${File(app).parent.path}. Install this '
      'version from its release page instead.',
    );
  }

  final work = await Directory.systemTemp.createTemp('polaris-update-');
  try {
    await github.downloadRelease(polarisRepository, release, work.path);
    final files = work.listSync().whereType<File>().toList();
    final zip = files.where((file) => file.path.endsWith('.zip')).firstOrNull;
    final sum = files
        .where((file) => file.path.endsWith('.sha256'))
        .firstOrNull;
    if (zip == null) {
      throw const UpdateFailure('The release has no Polaris zip to install.');
    }
    if (sum != null) {
      final expected = (await sum.readAsString()).trim().split(RegExp(r'\s+'));
      final actual = await _run('/usr/bin/shasum', ['-a', '256', zip.path]);
      if (expected.first != actual.trim().split(RegExp(r'\s+')).first) {
        throw const UpdateFailure(
          'The download is damaged (checksum mismatch). Please try again.',
        );
      }
    }

    final unpacked = '${work.path}/unpacked';
    await _run('/usr/bin/ditto', ['-x', '-k', zip.path, unpacked]);
    final fresh = '$unpacked/Polaris.app';
    if (!await Directory(fresh).exists()) {
      throw const UpdateFailure('The zip doesn\'t contain Polaris.app.');
    }

    // Swap: keep the old app aside until the new one is fully in place.
    final old = Directory('$app.old');
    if (await old.exists()) await old.delete(recursive: true);
    await Directory(app).rename(old.path);
    try {
      await _run('/usr/bin/ditto', [fresh, app]);
    } on Object {
      if (await Directory(app).exists()) {
        await Directory(app).delete(recursive: true);
      }
      await old.rename(app);
      rethrow;
    }
    // Belt and braces: gh downloads aren't quarantined anyway.
    await Process.run('/usr/bin/xattr', [
      '-dr',
      'com.apple.quarantine',
      app,
    ]).catchError((Object _) => ProcessResult(0, 0, '', ''));
    await old.delete(recursive: true);
  } finally {
    await work.delete(recursive: true).catchError((Object _) => work);
  }
}

/// Quits and opens Polaris.app again (the new version, after an update).
Future<void> relaunchPolaris() async {
  final app = runningAppPath();
  if (app == null) return;
  // A detached shell waits for this process to quit, then opens the app.
  await Process.start('/bin/sh', [
    '-c',
    'sleep 1; /usr/bin/open "\$0"',
    app,
  ], mode: ProcessStartMode.detached);
  exit(0);
}

Future<bool> _writable(String directory) async {
  final probe = File('$directory/.polaris-update-$pid');
  try {
    await probe.writeAsString('');
    await probe.delete();
    return true;
  } on FileSystemException {
    return false;
  }
}

/// Runs [executable]; its output, or an [UpdateFailure] if it fails.
Future<String> _run(String executable, List<String> arguments) async {
  final result = await Process.run(executable, arguments);
  if (result.exitCode != 0) {
    throw UpdateFailure(
      'Installing failed: ${(result.stderr as String).trim()}',
    );
  }
  return result.stdout as String;
}
