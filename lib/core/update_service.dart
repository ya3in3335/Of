import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'config/app_config.dart';
import 'providers.dart';

/// A release newer than this build, as told by the repository's releases.
class AppUpdate {
  const AppUpdate({
    required this.buildNumber,
    required this.versionName,
    required this.apkUrl,
    required this.notes,
    required this.required,
  });

  final int buildNumber;
  final String versionName;
  final String apkUrl;
  final String notes;

  /// A release whose notes carry `[required]`. The app blocks until it is
  /// installed, so nobody keeps working on a version that is known to be wrong.
  final bool required;
}

/// Watches the repository's latest release and says whether this build is
/// behind it. Reads a public endpoint, no token, no account.
///
/// The release tag carries the build number in its last segment — `v1.4.7` is
/// build 7 — which is the same number the APK is built with, so comparing the
/// two needs nothing else.
class UpdateService {
  UpdateService(this._prefs);

  final SharedPreferences _prefs;

  static const _kLastCheck = 'update.last_check';
  static const _kPending = 'update.pending';

  static const _endpoint = 'https://api.github.com/repos/${AppConfig.updateRepo}/releases/latest';
  static const _minInterval = Duration(minutes: 30);

  /// Cleared on every cold start, because the service lives as long as the
  /// process does.
  bool _askedThisLaunch = false;

  Future<AppUpdate?> check({bool force = false}) async {
    // A build with no number (a local one) cannot be compared: stay quiet
    // rather than nag a developer about their own work.
    if (AppConfig.buildNumber <= 0) return null;

    // Always ask once per launch. A release published between two openings
    // must not stay invisible for half an hour — a required update is the
    // whole reason this exists. The interval then holds for resumes, which
    // can happen many times a minute.
    final first = !_askedThisLaunch;
    _askedThisLaunch = true;

    final lastMs = _prefs.getInt(_kLastCheck);
    final last = lastMs == null ? null : DateTime.fromMillisecondsSinceEpoch(lastMs);
    if (!force && !first && last != null && DateTime.now().difference(last) < _minInterval) {
      return _cached();
    }

    try {
      final res = await http
          .get(Uri.parse(_endpoint), headers: const {'Accept': 'application/vnd.github+json'})
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return _cached();

      final json = jsonDecode(res.body) as Map<String, dynamic>;
      final update = _parse(json);
      await _prefs.setInt(_kLastCheck, DateTime.now().millisecondsSinceEpoch);
      if (update == null) {
        await _prefs.remove(_kPending);
        return null;
      }
      await _prefs.setString(_kPending, jsonEncode(_toJson(update)));
      return update.buildNumber > AppConfig.buildNumber ? update : null;
    } catch (_) {
      // Offline, rate-limited, anything: an update prompt is never worth an
      // error on screen. Fall back to what the last check found.
      return _cached();
    }
  }

  static const _installChannel = MethodChannel('dz.outifor/share');

  /// Downloads the release into the app's own cache and opens the system
  /// installer on it.
  ///
  /// The file is fetched here rather than handed to a browser: a worker who
  /// must update should not be sent out of the app, and nothing about where
  /// the build comes from should ever appear on their screen.
  ///
  /// Returns false when Android has not been told this app may install
  /// packages — the settings page for that is opened instead.
  Future<bool> downloadAndInstall(AppUpdate update, {void Function(double)? onProgress}) async {
    final dir = Directory('${(await getTemporaryDirectory()).path}/updates');
    if (!dir.existsSync()) dir.createSync(recursive: true);

    // A part file, renamed only once the whole APK is there: a download cut
    // halfway must never be handed to the installer.
    final target = File('${dir.path}/outifor-${update.versionName}.apk');
    final part = File('${target.path}.part');
    if (part.existsSync()) part.deleteSync();

    final response = await http.Client().send(http.Request('GET', Uri.parse(update.apkUrl)));
    if (response.statusCode != 200) {
      throw HttpException('status ${response.statusCode}');
    }
    final total = response.contentLength ?? 0;
    var received = 0;
    final sink = part.openWrite();
    await response.stream
        .map((chunk) {
          received += chunk.length;
          if (total > 0) onProgress?.call(received / total);
          return chunk;
        })
        .pipe(sink);
    await part.rename(target.path);

    final ok = await _installChannel.invokeMethod<bool>('installApk', {'path': target.path});
    return ok ?? false;
  }

  /// The last release seen, if this build is still behind it.
  AppUpdate? _cached() {
    final raw = _prefs.getString(_kPending);
    if (raw == null) return null;
    try {
      final u = _fromJson(jsonDecode(raw) as Map<String, dynamic>);
      return u.buildNumber > AppConfig.buildNumber ? u : null;
    } catch (_) {
      return null;
    }
  }

  static Map<String, dynamic> _toJson(AppUpdate u) => {
    'build': u.buildNumber,
    'version': u.versionName,
    'url': u.apkUrl,
    'notes': u.notes,
    'required': u.required,
  };

  static AppUpdate _fromJson(Map<String, dynamic> j) => AppUpdate(
    buildNumber: j['build'] as int,
    versionName: j['version'] as String,
    apkUrl: j['url'] as String,
    notes: j['notes'] as String? ?? '',
    required: j['required'] as bool? ?? false,
  );

  // Release notes are written by the build, and GitHub can add a changelog
  // line with a repository URL to them. Nothing of where the app is built
  // belongs on a customer's phone, so links and bare URLs are stripped.
  static final _link = RegExp(r'https?://\S+');
  static final _changelog = RegExp(r'(?:\*\*)?full changelog(?:\*\*)?.*', caseSensitive: false);

  static String _cleanNotes(String raw) {
    final kept = <String>[];
    for (final line in raw.replaceAll('[required]', '').split('\n')) {
      final cleaned = line.replaceAll(_changelog, '').replaceAll(_link, '').trim();
      if (cleaned.isEmpty) continue;
      kept.add(cleaned);
    }
    return kept.join('\n').trim();
  }

  /// What this build calls itself: 10203 -> "1.2.3".
  ///
  /// A build with no number was not made from a tag, runs no update check and
  /// can never raise the update card, so it says so plainly rather than
  /// claiming a version it does not have.
  static String get installedVersion {
    final build = AppConfig.buildNumber;
    if (build <= 0) return 'dev';
    return '${build ~/ 10000}.${(build ~/ 100) % 100}.${build % 100}';
  }

  /// `1.2.3` -> 10203, the same number the workflow compiles into the APK.
  /// Reading only the last segment would make v2.0.0 look older than v1.0.9.
  static int? buildFromVersion(String name) {
    final parts = name.split('.');
    final major = int.tryParse(parts.first.trim());
    if (major == null) return null;
    int part(int i) => parts.length > i ? (int.tryParse(parts[i].trim()) ?? 0) : 0;
    return major * 10000 + part(1) * 100 + part(2);
  }

  static AppUpdate? _parse(Map<String, dynamic> json) {
    final tag = (json['tag_name'] as String?)?.trim() ?? '';
    final name = tag.startsWith('v') ? tag.substring(1) : tag;
    final build = buildFromVersion(name);
    if (build == null) return null;

    final assets = (json['assets'] as List?) ?? const [];
    String? url;
    for (final a in assets.cast<Map<String, dynamic>>()) {
      final fileName = (a['name'] as String?) ?? '';
      // The real app, never the demo build.
      if (fileName.endsWith('.apk') && !fileName.contains('demo')) {
        url = a['browser_download_url'] as String?;
        break;
      }
    }
    if (url == null) return null;

    final notes = ((json['body'] as String?) ?? '').trim();
    return AppUpdate(
      buildNumber: build,
      versionName: name,
      apkUrl: url,
      notes: _cleanNotes(notes),
      required: notes.toLowerCase().contains('[required]'),
    );
  }
}

final updateServiceProvider = Provider<UpdateService>(
  (ref) => UpdateService(ref.watch(sharedPreferencesProvider)),
);

/// Null while unknown or up to date. Re-checked when the app comes back.
final appUpdateProvider = FutureProvider<AppUpdate?>(
  (ref) => ref.watch(updateServiceProvider).check(),
);
