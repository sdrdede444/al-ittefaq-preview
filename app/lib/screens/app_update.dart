import "dart:io";

import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:flutter/services.dart";
import "package:http/http.dart" as http;
import "package:path_provider/path_provider.dart";
import "package:url_launcher/url_launcher.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Keep in sync with pubspec.yaml `version: 1.6.8+36`.
/// Every new APK MUST raise the +code, otherwise Android will not
/// install it over the old app.
const String currentVersionName = "1.6.8";
const int currentVersionCode = 36;

const MethodChannel _apkChannel = MethodChannel("al_ittefaq/apk");

/// In-app update (Shan): tap App Update, the app asks the server for
/// the latest version the admin set, downloads the APK and installs
/// it OVER the old app — same signing key, higher versionCode, so
/// data, login and settings stay. Nobody deletes the old app.
/// fix65: called on app open. Asks the server quietly; if a newer
/// version exists, shows the update dialog with one OK button.
/// No typing anywhere — version + link live on the server.
Future<void> checkAppUpdateOnOpen(BuildContext context, AppUser user) async {
  try {
    final r = await Api.instance.appVersion(currentVersionCode);
    if (r["updateAvailable"] == true && context.mounted) {
      await showAppUpdate(context, user);
    }
  } catch (_) {
    // Offline / old server: stay quiet, manual check still works.
  }
}

Future<void> showAppUpdate(BuildContext context, AppUser user) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _AppUpdateDialog(user: user),
  );
}

class _AppUpdateDialog extends StatefulWidget {
  const _AppUpdateDialog({required this.user});
  final AppUser user;
  @override
  State<_AppUpdateDialog> createState() => _AppUpdateDialogState();
}

class _AppUpdateDialogState extends State<_AppUpdateDialog> {
  bool _loading = true;
  bool _busy = false;
  double? _progress;
  Json? _latest;
  bool _available = false;
  String? _error;


  @override
  void initState() {
    super.initState();
    _check();
  }


  Future<void> _check() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await Api.instance.appVersion(currentVersionCode);
      final latest = (r["latest"] as Map?)?.cast<String, dynamic>() ?? {};
      if (!mounted) return;
      setState(() {
        _latest = latest;
        _available = r["updateAvailable"] == true;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = "$e";
      });
    }
  }

  String get _apkUrl {
    // fix85: Windows gets the Windows installer, Android the APK.
    final isWindows =
        !kIsWeb && defaultTargetPlatform == TargetPlatform.windows;
    var url = (isWindows
            ? "${_latest?["windowsUrl"] ?? ""}"
            : "${_latest?["apkUrl"] ?? ""}")
        .trim();
    if (url.isEmpty && isWindows) url = "/api/windows-download";
    if (url.startsWith("/")) url = "${Api.instance.baseUrl}$url";
    return url;
  }

  Future<void> _downloadAndInstall() async {
    final s = AppScope.of(context).s;
    final url = _apkUrl;
    if (url.isEmpty) return;
    // Web: open the download link in the browser.
    if (kIsWeb) {
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      return;
    }
    final isWindows = defaultTargetPlatform == TargetPlatform.windows;
    setState(() {
      _busy = true;
      _progress = 0;
      _error = null;
    });
    try {
      final client = http.Client();
      final resp = await client.send(http.Request("GET", Uri.parse(url)));
      if (resp.statusCode != 200) {
        throw ApiException("HTTP ${resp.statusCode}");
      }
      final total = resp.contentLength ?? 0;
      final dir = await getTemporaryDirectory();
      final file = File(
          "${dir.path}/${isWindows ? "Al-Ittefaq-Pro-Setup.exe" : "Al-Ittefaq-update.apk"}");
      final sink = file.openWrite();
      var received = 0;
      await for (final chunk in resp.stream) {
        sink.add(chunk);
        received += chunk.length;
        if (mounted && total > 0) {
          setState(() => _progress = received / total);
        }
      }
      await sink.close();
      client.close();
      if (await file.length() < 1024 * 1024) {
        throw ApiException(s.t("updateFailed"));
      }
      if (isWindows) {
        // fix85: run the installer; it closes this app, installs
        // over the old one (data/login stay), then reopens it.
        await Process.start(file.path, const [],
            mode: ProcessStartMode.detached);
        if (!mounted) return;
        setState(() {
          _busy = false;
          _progress = null;
        });
        return;
      }
      // Native side opens the Android installer over the old app;
      // returns "permission" first time so the user can allow
      // installs from this app, then taps again.
      final result =
          await _apkChannel.invokeMethod<String>("installApk", file.path);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        if (result == "permission") _error = s.t("allowInstall");
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _progress = null;
        _error = "$e";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final latestName = "${_latest?["versionName"] ?? ""}";
    final notes = s.isUrdu
        ? "${_latest?["notesUr"] ?? ""}"
        : "${_latest?["notesEn"] ?? ""}";
    return AlertDialog(
      title: Text(s.t("appUpdate"), style: const TextStyle(fontSize: 17)),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                    "${s.t("currentVersion")}: $currentVersionName ($currentVersionCode)",
                    style: const TextStyle(fontSize: 14)),
                const SizedBox(height: 6),
                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 16),
                    child: Center(child: CircularProgressIndicator()),
                  )
                else if (_available) ...[
                  Text("${s.t("latestVersion")}: $latestName",
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(s.t("updateAvailable"),
                      style: const TextStyle(
                          fontSize: 14, color: AppColors.green)),
                  if (notes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(notes, style: const TextStyle(fontSize: 14)),
                  ],
                  const SizedBox(height: 8),
                  Text(s.t("installOverOld"),
                      style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 12),
                  if (_progress != null) ...[
                    LinearProgressIndicator(value: _progress),
                    const SizedBox(height: 6),
                    Text(
                        "${s.t("downloadingUpdate")} ${((_progress ?? 0) * 100).round()}%",
                        style: const TextStyle(fontSize: 13)),
                    const SizedBox(height: 8),
                  ],
                  FilledButton.icon(
                    onPressed: _busy ? null : _downloadAndInstall,
                    icon: const Icon(Icons.system_update_alt, size: 19),
                    label: Text(s.t("downloadInstall")),
                  ),
                ] else
                  Text(s.t("appUpToDate"),
                      style: const TextStyle(
                          fontSize: 14, color: AppColors.green)),
                if (_error != null) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.red)),
                ],
              ]),
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: _busy ? null : _check,
          icon: const Icon(Icons.refresh, size: 18),
          label: Text(s.t("checkUpdate")),
        ),
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(s.t("close"))),
      ],
    );
  }
}
