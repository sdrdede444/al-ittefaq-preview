import "dart:io";
import "dart:ui" show Rect;

import "package:flutter/foundation.dart";
import "package:flutter/services.dart";
import "package:path_provider/path_provider.dart";
import "package:share_plus/share_plus.dart";

/// Browser preview link, shared as text where no APK file exists
/// (web / Windows / iOS, or if reading the installed APK fails).
const String previewLink = "https://sdrdede444.github.io/al-ittefaq-preview/";

const MethodChannel _apkChannel = MethodChannel("al_ittefaq/apk");

/// fix66: installed APK details, shown before sharing so Shan can
/// see the full file size (MB) that will be sent.
class InstalledApkInfo {
  const InstalledApkInfo(this.path, this.sizeBytes);
  final String path;
  final int sizeBytes;
  String get sizeLabel {
    final mb = sizeBytes / (1024 * 1024);
    return "${mb.toStringAsFixed(1)} MB";
  }
}

bool get _isAndroid =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

/// Read the installed APK path (native getApkPath -> sourceDir) and
/// its real size. Null on non-Android or if it cannot be read.
Future<InstalledApkInfo?> installedApkInfo() async {
  if (!_isAndroid) return null;
  try {
    final sourceDir = await _apkChannel.invokeMethod<String>("getApkPath");
    if (sourceDir == null || sourceDir.isEmpty) return null;
    final source = File(sourceDir);
    if (!await source.exists()) return null;
    final len = await source.length();
    if (len < 1024 * 1024) return null;
    return InstalledApkInfo(sourceDir, len);
  } catch (_) {
    return null;
  }
}

/// A server latest-link is usable only if it is a real http(s) link
/// and not the unpublished placeholder from the server constant.
bool isUsableLatestLink(String? url) {
  final u = (url ?? "").trim();
  return (u.startsWith("https://") || u.startsWith("http://")) &&
      !u.contains("REPLACE_WITH_NEW_APK_ID");
}

/// Share the latest app download link (Drive link held on the
/// server, same link auto-update uses) as text, e.g. WhatsApp.
Future<void> shareLatestAppLink(String message, String url,
    {String versionName = "", Rect? sharePositionOrigin}) async {
  final v = versionName.trim().isEmpty ? "" : " (v${versionName.trim()})";
  await Share.share("$message$v\n${url.trim()}",
      subject: "Al Ittefaq Rice Mill",
      sharePositionOrigin: sharePositionOrigin);
}

/// Share the app itself.
///
/// On Android this sends the actual installed APK file (copied to a
/// temp file named Al-Ittefaq-Pro-<version>.apk) so the receiver can
/// install it directly. The copy lives in the app cache dir, which
/// the Android FileProvider (cache-path in file_paths.xml, patched
/// in by the build workflow) exposes to the share sheet with a
/// grantUriPermissions URI; share_plus sends it as
/// application/vnd.android.package-archive.
/// Everywhere else — or if the APK cannot be read — it shares a
/// message with the browser preview link instead.
/// Returns true if the APK file was shared, false for the fallback.
Future<bool> shareAppApk(String message,
    {String versionName = "", Rect? sharePositionOrigin}) async {
  if (_isAndroid) {
    try {
      final info = await installedApkInfo();
      if (info != null) {
        final source = File(info.path);
        final dir = await getTemporaryDirectory();
        final name = versionName.trim().isEmpty
            ? "Al-Ittefaq-Pro.apk"
            : "Al-Ittefaq-Pro-${versionName.trim()}.apk";
        final copy = File("${dir.path}/$name");
        if (await copy.exists()) await copy.delete();
        await source.copy(copy.path);
        // Whole APK file (full MB), never just name/text: verify the
        // copy is complete before sharing; otherwise fall back.
        final copyLen = await copy.length();
        if (copyLen != info.sizeBytes || copyLen < 1024 * 1024) {
          throw StateError("APK copy incomplete");
        }
        await Share.shareXFiles(
          [
            XFile(copy.path,
                name: name,
                mimeType: "application/vnd.android.package-archive"),
          ],
          text: "$message\n${info.sizeLabel}",
          subject: "Al Ittefaq Rice Mill",
          sharePositionOrigin: sharePositionOrigin,
        );
        return true;
      }
    } catch (_) {
      // Fall through to sharing the preview link.
    }
  }
  await Share.share("$message\n$previewLink",
      subject: "Al Ittefaq Rice Mill",
      sharePositionOrigin: sharePositionOrigin);
  return false;
}
