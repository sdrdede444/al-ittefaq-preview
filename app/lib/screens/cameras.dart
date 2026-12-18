import "package:flutter/foundation.dart";
import "package:flutter/material.dart";
import "package:video_player/video_player.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";

/// Factory cameras (DVR/NVR): admin attaches each camera (name,
/// location, RTSP/HLS/MJPEG/ONVIF address, username/password kept
/// encrypted on the server and never shown). Admin gives the
/// 'cameras' tick to whoever may watch. HLS/MJPEG play live inside
/// the app/web grid; RTSP/ONVIF open in a player app (VLC etc.) —
/// phones/browsers cannot play RTSP directly.
class CamerasScreen extends StatefulWidget {
  const CamerasScreen({super.key});
  @override
  State<CamerasScreen> createState() => _CamerasScreenState();
}

class _CamerasScreenState extends State<CamerasScreen> {
  late Future<List<Json>> _load = Api.instance.cameras();

  void _reload() => setState(() => _load = Api.instance.cameras());

  Future<void> _edit([Json? cam]) async {
    final s = AppScope.of(context).s;
    final name = TextEditingController(text: strOf(cam ?? const {}, ["name"]));
    final location =
        TextEditingController(text: strOf(cam ?? const {}, ["location"]));
    final url = TextEditingController(text: strOf(cam ?? const {}, ["url"]));
    final username =
        TextEditingController(text: strOf(cam ?? const {}, ["username"]));
    final password = TextEditingController();
    var type = strOf(cam ?? const {}, ["type"], "hls");
    var enabled = (cam ?? const {})["enabled"] != false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: Text(cam == null ? s.t("addCamera") : s.t("editCamera")),
          content: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                  controller: name,
                  decoration: InputDecoration(labelText: s.t("cameraName"))),
              const SizedBox(height: 10),
              TextField(
                  controller: location,
                  decoration:
                      InputDecoration(labelText: s.t("cameraLocation"))),
              const SizedBox(height: 10),
              TextField(
                  controller: url,
                  decoration: InputDecoration(
                      labelText: s.t("cameraUrl"),
                      hintText: "rtsp://… / https://….m3u8")),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                value: const ["hls", "mjpeg", "rtsp", "onvif", "other"]
                        .contains(type)
                    ? type
                    : "other",
                decoration: InputDecoration(labelText: s.t("cameraType")),
                items: const [
                  DropdownMenuItem(value: "hls", child: Text("HLS (.m3u8)")),
                  DropdownMenuItem(value: "mjpeg", child: Text("MJPEG")),
                  DropdownMenuItem(value: "rtsp", child: Text("RTSP")),
                  DropdownMenuItem(value: "onvif", child: Text("ONVIF")),
                  DropdownMenuItem(value: "other", child: Text("Other")),
                ],
                onChanged: (v) => setLocal(() => type = v ?? "other"),
              ),
              const SizedBox(height: 10),
              TextField(
                  controller: username,
                  decoration:
                      InputDecoration(labelText: s.t("cameraUsername"))),
              const SizedBox(height: 10),
              TextField(
                controller: password,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: s.t("cameraPassword"),
                  hintText: cam != null && cam["hasPassword"] == true
                      ? s.t("cameraPasswordKeep")
                      : null,
                ),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t("cameraEnabled")),
                value: enabled,
                onChanged: (v) => setLocal(() => enabled = v),
              ),
              Text(s.t("cameraHint"),
                  style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: Text(s.t("cancel"))),
            FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(s.t("save"))),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    final data = <String, dynamic>{
      "name": name.text.trim(),
      "location": location.text.trim(),
      "url": url.text.trim(),
      "type": type,
      "username": username.text.trim(),
      "enabled": enabled,
      if (password.text.isNotEmpty) "password": password.text,
    };
    try {
      if (cam == null) {
        await Api.instance.createCamera(data);
      } else {
        await Api.instance.updateCamera("${cam["id"]}", data);
      }
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _delete(Json cam) async {
    final s = AppScope.of(context).s;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text("${s.t("deleteCamera")} — ${strOf(cam, ["name"])}"),
        content: Text(s.t("deleteCameraConfirm")),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t("delete"))),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await Api.instance.deleteCamera("${cam["id"]}");
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final user = AppScope.of(context).user!;
    return FutureBuilder<List<Json>>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final cams = snap.data ?? const <Json>[];
        final width = MediaQuery.of(context).size.width;
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(child: Text(s.t("cameras"), style: urduHeading(22))),
              if (user.isAdmin)
                NewEntryButton(
                    label: "+ ${s.t("addCamera")}",
                    onPressed: () => _edit()),
            ]),
            const SizedBox(height: 4),
            Text(s.t("cameraHint"),
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 14),
            if (cams.isEmpty)
              const EmptyState()
            else
              GridView.count(
                crossAxisCount: width > 1100 ? 3 : (width > 700 ? 2 : 1),
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 1.45,
                children: [
                  for (final cam in cams)
                    _CameraTile(
                      cam: cam,
                      isAdmin: user.isAdmin,
                      onEdit: () => _edit(cam),
                      onDelete: () => _delete(cam),
                    ),
                ],
              ),
          ]),
        );
      },
    );
  }
}

class _CameraTile extends StatelessWidget {
  const _CameraTile({
    required this.cam,
    required this.isAdmin,
    required this.onEdit,
    required this.onDelete,
  });
  final Json cam;
  final bool isAdmin;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final type = strOf(cam, ["type"]);
    final playUrl = strOf(cam, ["playUrl"], strOf(cam, ["url"]));
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Container(
            width: double.infinity,
            color: Colors.black,
            child: type == "mjpeg"
                ? Image.network(playUrl,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => _placeholder(context))
                : type == "hls"
                    ? _HlsView(url: playUrl)
                    : _placeholder(context),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(children: [
            const Icon(Icons.videocam_outlined,
                color: AppColors.green, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(strOf(cam, ["name"]),
                        style: const TextStyle(fontWeight: FontWeight.w900)),
                    Text(
                      [
                        strOf(cam, ["location"]),
                        type.toUpperCase(),
                        if (cam["enabled"] == false) s.t("cameraDisabled"),
                      ].where((e) => e.isNotEmpty).join("  •  "),
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12.5),
                    ),
                  ]),
            ),
            IconButton(
              tooltip: s.t("openInPlayer"),
              icon: const Icon(Icons.open_in_new, size: 19),
              onPressed: () => launchExternalUrl(playUrl),
            ),
            if (isAdmin) ...[
              IconButton(
                tooltip: s.t("editCamera"),
                icon: const Icon(Icons.edit_outlined, size: 19),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: s.t("deleteCamera"),
                icon: const Icon(Icons.delete_outline,
                    size: 19, color: AppColors.red),
                onPressed: onDelete,
              ),
            ],
          ]),
        ),
      ]),
    );
  }

  Widget _placeholder(BuildContext context) {
    final s = AppScope.of(context).s;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.videocam_off_outlined,
              color: Colors.white70, size: 36),
          const SizedBox(height: 8),
          Text(s.t("cameraRtspNote"),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70)),
        ]),
      ),
    );
  }
}

/// HLS live view. Android/iOS/web play inside; Windows desktop has no
/// bundled HLS player, so there the tile offers the player link.
class _HlsView extends StatefulWidget {
  const _HlsView({required this.url});
  final String url;
  @override
  State<_HlsView> createState() => _HlsViewState();
}

class _HlsViewState extends State<_HlsView> {
  VideoPlayerController? _controller;
  bool _failed = false;

  bool get _supported =>
      kIsWeb ||
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    final c = VideoPlayerController.networkUrl(Uri.parse(widget.url));
    _controller = c;
    c.initialize().then((_) {
      if (!mounted) return;
      c.setVolume(0);
      c.play();
      setState(() {});
    }).catchError((_) {
      if (mounted) setState(() => _failed = true);
    });
  }

  @override
  void dispose() {
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final c = _controller;
    if (!_supported || _failed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.live_tv_outlined,
                color: Colors.white70, size: 36),
            const SizedBox(height: 8),
            Text(s.t("cameraOpenPlayerNote"),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70)),
          ]),
        ),
      );
    }
    if (c == null || !c.value.isInitialized) {
      return const Center(
          child: CircularProgressIndicator(color: Colors.white70));
    }
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: c.value.size.width,
        height: c.value.size.height,
        child: VideoPlayer(c),
      ),
    );
  }
}
