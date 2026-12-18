import "dart:convert";
import "dart:io";

import "package:flutter/material.dart";
import "package:path_provider/path_provider.dart";
import "package:audioplayers/audioplayers.dart";
import "package:record/record.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Text, photo and/or voice note to a chosen recipient. Sending is
/// restricted to main admin / owner / storekeeper; everyone else sees
/// received messages only. Voice notes stay for allowed senders.
/// Admin: all messages, direct messages, and announcements.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});
  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  final _text = TextEditingController();
  final _title = TextEditingController();
  final _recorder = AudioRecorder();
  final _player = AudioPlayer();
  String? _playingId;
  String? _image;
  String? _audio; // base64 data URI
  bool _recording = false;
  bool _busy = false;
  bool _approval = false;
  String _audience = "owners";
  String? _recipient; // username; null = announcement (admin) / admin
  List<Json> _recipients = const [];
  late Future<List<Json>> _future = Api.instance.messages();

  @override
  void initState() {
    super.initState();
    _loadRecipients();
  }

  Future<void> _loadRecipients() async {
    try {
      final list = await Api.instance.messageRecipients();
      if (mounted) setState(() => _recipients = list);
    } catch (_) {
      // Picker stays empty; sending defaults to the main admin.
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _title.dispose();
    _recorder.dispose();
    _player.dispose();
    super.dispose();
  }

  void _reload() => setState(() => _future = Api.instance.messages());

  Future<void> _toggleRecord() async {
    final s = AppScope.of(context).s;
    if (_recording) {
      final path = await _recorder.stop();
      setState(() => _recording = false);
      if (path != null) {
        final bytes = await File(path).readAsBytes();
        setState(
            () => _audio = "data:audio/m4a;base64,${base64Encode(bytes)}");
      }
      return;
    }
    if (!await _recorder.hasPermission()) {
      if (mounted) showSnack(context, s.t("micDenied"));
      return;
    }
    final dir = await getTemporaryDirectory();
    final path =
        "${dir.path}/voice_${DateTime.now().millisecondsSinceEpoch}.m4a";
    await _recorder.start(const RecordConfig(), path: path);
    setState(() => _recording = true);
  }

  Future<void> _togglePlay(Json m) async {
    final id = "${m["id"]}";
    if (_playingId == id) {
      await _player.stop();
      setState(() => _playingId = null);
      return;
    }
    final uri = strOf(m, ["voice", "audio"]);
    final b64 = uri.contains(",") ? uri.split(",").last : uri;
    final dir = await getTemporaryDirectory();
    final file = File("${dir.path}/voice_play_$id.m4a");
    await file.writeAsBytes(base64Decode(b64));
    await _player.play(DeviceFileSource(file.path));
    setState(() => _playingId = id);
    _player.onPlayerComplete.first.then((_) {
      if (mounted) setState(() => _playingId = null);
    });
  }

  Future<void> _send() async {
    final s = AppScope.of(context).s;
    if (_text.text.trim().isEmpty && _image == null && _audio == null) {
      showSnack(context, s.t("messageEmpty"));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.sendMessage({
        if (_recipient != null) "to": _recipient,
        "text": _text.text.trim(),
        if (_image != null) "image": _image,
        if (_audio != null) "audio": _audio,
        if (_approval) "approval": true,
      });
      if (mounted) {
        showSnack(context, s.t("messageSent"));
        setState(() {
          _text.clear();
          _image = null;
          _audio = null;
          _approval = false;
        });
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _announce() async {
    final s = AppScope.of(context).s;
    if (_title.text.trim().isEmpty && _text.text.trim().isEmpty) {
      showSnack(context, s.t("required"));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.announce({
        "title": _title.text.trim(),
        "text": _text.text.trim(),
        "audience": _audience,
      });
      if (mounted) {
        showSnack(context, s.t("updateSent"));
        setState(() {
          _title.clear();
          _text.clear();
        });
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _messageCard(Json m) {
    final s = AppScope.of(context).s;
    final sender = strOf(m, ["senderName", "fromName", "name", "username"]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (sender.isNotEmpty)
              Text(sender,
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w800)),
            if (strOf(m, ["title"]).isNotEmpty)
              Text(strOf(m, ["title"]),
                  style: const TextStyle(fontWeight: FontWeight.w700)),
            if (strOf(m, ["text", "body", "message"]).isNotEmpty)
              Text(strOf(m, ["text", "body", "message"]),
                  style: const TextStyle(height: 1.8)),
            if (strOf(m, ["image", "photo"]).isNotEmpty) ...[
              const SizedBox(height: 10),
              dataUriImage(strOf(m, ["image", "photo"])),
            ],
            if (strOf(m, ["toName"]).isNotEmpty)
              Text("${s.t("recipient")}: ${strOf(m, ["toName"])}",
                  style: const TextStyle(color: AppColors.muted)),
            if (strOf(m, ["audio", "voice"]).isNotEmpty)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.mic_outlined, color: AppColors.green),
                title: Text(s.t("voiceNote")),
                subtitle: Text(strOf(m, ["createdAt", "date"])),
                trailing: FilledButton.icon(
                  icon: Icon(_playingId == "${m["id"]}"
                      ? Icons.stop
                      : Icons.play_arrow),
                  label: Text(_playingId == "${m["id"]}"
                      ? s.t("stopVoice")
                      : s.t("playVoice")),
                  onPressed: () => _togglePlay(m),
                ),
              ),
            if (strOf(m, ["kind"]) == "approval") ...[
              const SizedBox(height: 8),
              Builder(builder: (context) {
                final status = strOf(m, ["approvalStatus"], "pending");
                final isAdmin =
                    AppScope.of(context).user?.isAdmin ?? false;
                if (status != "pending") {
                  return Text(
                      status == "approved"
                          ? "✅ منظور ہو گیا"
                          : "❌ منظور نہیں ہوا",
                      style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: status == "approved"
                              ? AppColors.green
                              : AppColors.red));
                }
                if (!isAdmin)
                  return const Text("⏳ منظوری باقی ہے",
                      style: TextStyle(fontWeight: FontWeight.w800));
                return Row(children: [
                  Expanded(
                      child: FilledButton.icon(
                    icon: const Icon(Icons.check),
                    label: const Text("منظور کریں"),
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            try {
                              await Api.instance
                                  .decideApproval(m["id"], "approved");
                              _reload();
                            } catch (e) {
                              if (mounted) showSnack(context, "$e");
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  )),
                  const SizedBox(width: 8),
                  Expanded(
                      child: OutlinedButton.icon(
                    icon: const Icon(Icons.close, color: AppColors.red),
                    label: const Text("منظور نہیں"),
                    onPressed: _busy
                        ? null
                        : () async {
                            setState(() => _busy = true);
                            try {
                              await Api.instance
                                  .decideApproval(m["id"], "rejected");
                              _reload();
                            } catch (e) {
                              if (mounted) showSnack(context, "$e");
                            } finally {
                              if (mounted) setState(() => _busy = false);
                            }
                          },
                  )),
                ]);
              }),
            ],
            Text(strOf(m, ["createdAt", "date"]),
                style: const TextStyle(color: AppColors.muted, fontSize: 13)),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final isAdmin = state.user?.isAdmin ?? false;
    final canSend = isAdmin ||
        const {"owner", "storekeeper"}.contains(state.user?.role);
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        final all = snap.data ?? const <Json>[];
        final myUsername = state.user?.username ?? "";
        bool mine(Json m) => strOf(m, ["from"]) == myUsername;
        final received = all.where((m) => !mine(m)).toList();
        final sent = all.where(mine).toList();
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (!canSend)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Row(children: [
                    const Icon(Icons.lock_outline, color: AppColors.gold),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.t("messageSendRestricted"))),
                  ]),
                ),
              ),
            if (canSend)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.t("sendMessage"), style: urduHeading(21)),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        value: _recipient,
                        decoration:
                            InputDecoration(labelText: s.t("recipient")),
                        items: [
                          if (isAdmin)
                            DropdownMenuItem<String?>(
                                value: null,
                                child: Text(s.t("announcement"))),
                          for (final r in _recipients)
                            DropdownMenuItem<String?>(
                              value: strOf(r, ["username"]),
                              child: Text(
                                  "${strOf(r, ["name"])} (${s.role(strOf(r, ["role"]))})"),
                            ),
                        ],
                        onChanged: (v) => setState(() => _recipient = v),
                      ),
                      if (isAdmin && _recipient == null) ...[
                        const SizedBox(height: 6),
                        Text(s.t("announcementHint"),
                            style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _title,
                          decoration: InputDecoration(labelText: s.t("title")),
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          value: _audience,
                          decoration:
                              InputDecoration(labelText: s.t("audience")),
                          items: [
                            DropdownMenuItem(
                                value: "owners", child: Text(s.t("owners"))),
                            DropdownMenuItem(
                                value: "all", child: Text(s.t("allUsers"))),
                          ],
                          onChanged: (v) =>
                              setState(() => _audience = v ?? "owners"),
                        ),
                      ],
                      const SizedBox(height: 12),
                      TextField(
                        controller: _text,
                        maxLines: 4,
                        decoration:
                            InputDecoration(hintText: s.t("messageHint")),
                      ),
                      if (!isAdmin || _recipient != null) ...[
                        const SizedBox(height: 12),
                        if (_image != null) ...[
                          dataUriImage(_image),
                          const SizedBox(height: 8),
                        ],
                        Wrap(spacing: 10, runSpacing: 10, children: [
                          OutlinedButton.icon(
                            icon: const Icon(Icons.add_a_photo_outlined),
                            label: Text(s.t("attachPhoto")),
                            onPressed: () async {
                              final uri = await pickImageDataUri(context);
                              if (uri != null) setState(() => _image = uri);
                            },
                          ),
                          OutlinedButton.icon(
                            icon: Icon(_recording
                                ? Icons.stop_circle_outlined
                                : Icons.mic_outlined),
                            label: Text(_recording
                                ? s.t("stopRecording")
                                : s.t("recordVoice")),
                            onPressed: _toggleRecord,
                          ),
                          if (_audio != null)
                            Chip(
                              avatar: const Icon(Icons.mic, size: 18),
                              label: Text(s.t("voiceNote")),
                              onDeleted: () => setState(() => _audio = null),
                            ),
                        ]),
                      ],
                      if (!isAdmin || _recipient != null)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text("منظوری والا کارڈ بھیجیں"),
                          subtitle: const Text(
                              "ایڈمن چیٹ میں ہی منظور یا نامنظور کرے گا"),
                          value: _approval,
                          onChanged: (v) =>
                              setState(() => _approval = v),
                        ),
                      const SizedBox(height: 14),
                      FilledButton(
                        onPressed: _busy
                            ? null
                            : (isAdmin && _recipient == null
                                ? _announce
                                : _send),
                        child: Text(isAdmin && _recipient == null
                            ? s.t("sendUpdate")
                            : s.t("send")),
                      ),
                    ]),
              ),
            ),
            const SizedBox(height: 18),
            if (snap.connectionState == ConnectionState.waiting)
              const Center(child: CircularProgressIndicator())
            else if (snap.hasError)
              ErrorRetry(error: snap.error!, onRetry: _reload)
            else ...[
              Text(s.t("receivedMessages"), style: urduHeading(21)),
              const SizedBox(height: 8),
              if (received.isEmpty) const EmptyState(),
              for (final m in received) _messageCard(m),
              if (sent.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(s.t("mySent"), style: urduHeading(21)),
                const SizedBox(height: 8),
                for (final m in sent) _messageCard(m),
              ],
            ],
          ]),
        );
      },
    );
  }
}
