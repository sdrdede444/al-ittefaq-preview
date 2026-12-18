import "package:flutter/material.dart";
import "package:flutter_tts/flutter_tts.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "accounts.dart";
import "staff.dart";
import "contacts.dart";
import "gallery.dart";
import "gate.dart";
import "khata.dart";
import "kitchen.dart";
import "lab.dart";
import "labour_khata.dart";
import "qabli_wapsi.dart";
import "stock.dart";

/// AI section (AI حصہ) — fix54 AI control permissions:
/// * Ask by voice or text; answer is shown AND spoken (voice-to-voice)
///   when voice reply is on. Answers come from this mill's own data,
///   permission-aware; admin decides which info owners may get.
/// * AI data entry: speak/type a command ("پارٹی احمد کائنات 100 بوری
///   آمد ہودی پر") and/or attach a photo — AI enters the gate data and
///   stock updates itself. This needs the data-entry control the admin
///   gave AI (ON by default); admin may revoke it.
/// * Lock/hide switches are enforced on the server: only the highest
///   authority can lock the control (then admin cannot take it back)
///   or hide AI from everyone else. The UI never names that authority.
/// * Own AI only; Gemini API key (free) for photo reading (fix58).
///   No API key in the app; a key set by admin lives on the server only.
class AiScreen extends StatefulWidget {
  const AiScreen({super.key, this.autoVoice = false});
  // fix75: opened from centre mic -> listening starts at once and
  // the spoken question is asked automatically when speech ends.
  final bool autoVoice;
  @override
  State<AiScreen> createState() => _AiScreenState();
}

class _AiScreenState extends State<AiScreen> {
  final _q = TextEditingController();
  final _cmd = TextEditingController();
  final _key = TextEditingController();
  final _blocked = TextEditingController();
  final _tts = FlutterTts();
  final List<({bool mine, String text})> _chat = [];
  bool _busy = false;
  bool _visible = true;
  bool _voiceReply = true;
  bool _dataEntryControl = true;
  bool _controlLocked = false;
  bool _hidden = false;
  String? _photo;
  String _provider = "local";
  bool _keySet = false;
  final Map<String, bool> _ownerInfo = {
    "stock": true,
    "rates": true,
    "todayReport": true,
    "prediction": true,
    "money": false,
    "search": true,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    _cmd.dispose();
    _key.dispose();
    _blocked.dispose();
    _tts.stop();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final st = await Api.instance.aiState();
      if (!mounted) return;
      setState(() {
        _visible = st["visible"] == true;
        _dataEntryControl = st["dataEntryControl"] != false;
        _voiceReply = st["voiceReply"] != false;
        _controlLocked = st["controlLocked"] == true;
      });
      final user = AppScope.of(context).user;
      if (_visible && user != null && user.isAdmin) {
        final r = await Api.instance.aiSettings();
        final ai = (r["ai"] as Map?)?.cast<String, dynamic>() ?? {};
        if (!mounted) return;
        setState(() {
          _provider = (ai["provider"] ?? "local").toString();
          _keySet = ai["keySet"] == true;
          _dataEntryControl = ai["dataEntryControl"] != false;
          _controlLocked = ai["controlLocked"] == true;
          _hidden = ai["hidden"] == true;
          _voiceReply = ai["voiceReply"] != false;
          final oi = (ai["ownerInfo"] as Map?)?.cast<String, dynamic>() ?? {};
          for (final k in _ownerInfo.keys) {
            if (oi[k] != null) _ownerInfo[k] = oi[k] == true;
          }
          _blocked.text =
              ((ai["blockedUsers"] as List?) ?? const []).join(", ");
        });
      }
    } catch (_) {
      // Old server without AI state: keep screen usable, ask will report.
    }
  }

  Future<void> _speak(String text) async {
    if (!_voiceReply || text.trim().isEmpty) return;
    try {
      final s = AppScope.of(context).s;
      await _tts.setLanguage(s.isUrdu ? "ur-PK" : "en-US");
      await _tts.setSpeechRate(0.48);
      await _tts.speak(text);
    } catch (_) {
      // Voice reply is best-effort; the written answer always shows.
    }
  }

  void _addAnswer(String text) {
    if (!mounted) return;
    setState(() => _chat.add((mine: false, text: text)));
    _speak(text);
  }


  // fix56: AI controls the whole app by voice/text. "کھولو" commands
  // open the named khata/screen directly; add commands go to server.
  bool _tryOpen(String text) {
    final t = text.trim();
    if (!RegExp(r'کھولو|کھول|open|دکھاؤ|دکھا').hasMatch(t)) return false;
    Widget? screen; String title = '';
    void pick(Widget w, String name) { screen = w; title = name; }
    if (RegExp(r'خان محمود|لیبر|labour|مزدور').hasMatch(t)) pick(const LabourKhataScreen(), 'لیبر کھاتہ');
    else if (RegExp(r'کچن|kitchen').hasMatch(t)) pick(const KitchenScreen(), 'کچن کھاتہ');
    else if (RegExp(r'متفرق|misc').hasMatch(t)) pick(const KhataScreen(type: "misc"), 'متفرق سامان کھاتہ');
    else if (RegExp(r'پیٹرول|petrol').hasMatch(t)) pick(const KhataScreen(type: "petrol"), 'پیٹرول کھاتہ');
    else if (RegExp(r'کچرہ|kachra').hasMatch(t)) pick(const KhataScreen(type: "kachra"), 'کچرہ کھاتہ');
    else if (RegExp(r'قابلی|واپسی').hasMatch(t)) pick(const QabliWapsiScreen(), 'قابلی واپسی کھاتہ');
    else if (RegExp(r'اکاؤنٹنٹ|حساب|account').hasMatch(t)) pick(const AccountsOverviewScreen(), 'اکاؤنٹس');
    else if (RegExp(r'حاضری|attendance').hasMatch(t)) pick(const StaffScreen(), 'حاضریاں');
    else if (RegExp(r'اسٹاک|stock|دھان|چاول').hasMatch(t)) pick(const StockScreen(), 'اسٹاک');
    else if (RegExp(r'لیب|lab|سیمپل').hasMatch(t)) pick(const LabScreen(), 'لیب رپورٹ');
    else if (RegExp(r'رابطہ|نمبر|contact').hasMatch(t)) pick(const ContactsScreen(), 'رابطہ نمبر');
    else if (RegExp(r'گیلری|تصویر|gallery').hasMatch(t)) pick(const GalleryScreen(), 'گیلری');
    else if (RegExp(r'گیٹ|gate').hasMatch(t)) pick(const GateScreen(), 'گیٹ');
    if (screen == null) return false;
    _addAnswer('$title کھول دیا ہے۔');
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(title)),
        body: screen!,
      ),
    ));
    return true;
  }

  Future<void> _ask([String? preset]) async {
    final s = AppScope.of(context).s;
    final question = (preset ?? _q.text).trim();
    if (question.isEmpty || _busy) return;
    setState(() {
      _chat.add((mine: true, text: question));
      _q.clear();
    });
    if (_tryOpen(question)) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.aiAsk(question);
      final ans = s.isUrdu
          ? (r["answerUr"] ?? r["answerEn"] ?? "").toString()
          : (r["answerEn"] ?? r["answerUr"] ?? "").toString();
      if (mounted) {
        setState(() {
          _provider = (r["provider"] ?? "local").toString();
          _keySet = r["keySet"] == true;
          if (r["dataEntryControl"] != null) {
            _dataEntryControl = r["dataEntryControl"] == true;
          }
        });
      }
      _addAnswer(ans);
    } catch (_) {
      _addAnswer(s.t("aiUnavailable"));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _entry() async {
    final s = AppScope.of(context).s;
    final command = _cmd.text.trim();
    if ((command.isEmpty && _photo == null) || _busy) return;
    setState(() {
      _chat.add((mine: true, text: command.isEmpty ? s.t("aiPhotoButton") : command));
    });
    if (command.isNotEmpty && _tryOpen(command)) return;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.aiEntry(command, photo: _photo);
      final ans = s.isUrdu
          ? (r["answerUr"] ?? r["answerEn"] ?? "").toString()
          : (r["answerEn"] ?? r["answerUr"] ?? "").toString();
      if (r["created"] == true && mounted) {
        setState(() {
          _cmd.clear();
          _photo = null;
        });
      }
      _addAnswer(ans);
    } catch (_) {
      _addAnswer(s.t("aiUnavailable"));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickPhoto() async {
    final uri = await pickImageDataUri(context);
    if (uri != null && mounted) setState(() => _photo = uri);
  }

  /// Variety check: photo of paddy/rice sample -> AI identifies
  /// variety + quality, then searches matching records.
  Future<void> _varietyCheck() async {
    final uri = await pickImageDataUri(context);
    if (uri == null || !mounted) return;
    setState(() { _busy = true; _chat.add((mine: true, text: 'ورائٹی چیک کریں')); });
    try {
      final r = await Api.instance.aiPhotoSearch(photo: uri, mode: "variety");
      final id = (r["identified"] as Map?)?.cast<String, dynamic>() ?? {};
      final variety = "${id["variety"] ?? ''}".trim();
      final notes = "${id["party"] ?? ''}".trim();
      var ans = variety.isEmpty
          ? 'ورائٹی پہچانی نہیں گئی۔ Gemini چابی لگی ہو اور سرور تازہ ہو تو تصویر سے ورائٹی بتائی جائے گی؛ لیب نمونہ قریب سے صاف تصویر لیں۔'
          : 'ورائٹی: $variety${notes.isEmpty ? '' : '\nنوٹ: $notes'}';
      final rec = "${r["answerUr"] ?? ''}".trim();
      if (rec.isNotEmpty) ans = '$ans\n$rec';
      if (mounted) setState(() => _chat.add((mine: false, text: ans)));
      if (_voiceReply) _speak(ans);
    } catch (e) {
      if (mounted) setState(() => _chat.add((mine: false, text: "$e")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Chhela/bag photo (Shan): AI tells which bag and its stock.
  Future<void> _bagCheck() async {
    final uri = await pickImageDataUri(context);
    if (uri == null || !mounted) return;
    setState(() { _busy = true; _chat.add((mine: true, text: 'چھیلا اسٹاک چیک کریں')); });
    try {
      final r = await Api.instance.aiPhotoSearch(photo: uri, mode: "bag");
      final ans = "${r["answerUr"] ?? ''}";
      if (mounted) setState(() => _chat.add((mine: false, text: ans)));
      if (_voiceReply && ans.isNotEmpty) _speak(ans);
    } catch (e) {
      if (mounted) setState(() => _chat.add((mine: false, text: "$e")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// fix58: camera photo of thing/vehicle -> AI searches its record.
  Future<void> _photoSearch() async {
    final uri = await pickImageDataUri(context);
    if (uri == null || !mounted) return;
    setState(() { _busy = true; _chat.add((mine: true, text: 'تصویر سے ریکارڈ تلاش کریں')); });
    try {
      final r = await Api.instance.aiPhotoSearch(photo: uri);
      final ans = "${r["answerUr"] ?? ''}";
      if (mounted) setState(() => _chat.add((mine: false, text: ans)));
      if (_voiceReply && ans.isNotEmpty) _speak(ans);
    } catch (e) {
      if (mounted) setState(() => _chat.add((mine: false, text: "$e")));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }


  Future<void> _save(Map<String, dynamic> data) async {
    final s = AppScope.of(context).s;
    try {
      final r = await Api.instance.saveAiSettings({
        ...data,
        if (_key.text.trim().isNotEmpty) "apiKey": _key.text.trim(),
      });
      _key.clear();
      final ai = (r["ai"] as Map?)?.cast<String, dynamic>() ?? {};
      if (mounted) {
        setState(() {
          _provider = (ai["provider"] ?? _provider).toString();
          _keySet = ai["keySet"] == true;
          _dataEntryControl = ai["dataEntryControl"] != false;
          _controlLocked = ai["controlLocked"] == true;
          _hidden = ai["hidden"] == true;
          _voiceReply = ai["voiceReply"] != false;
        });
        showSnack(context, s.t("saved"));
      }
    } catch (_) {
      // Server refused (e.g. locked control): reload the true state.
      if (mounted) showSnack(context, s.t("aiControlLocked"));
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    if (!_visible) {
      return Center(child: Text(s.t("aiUnavailable")));
    }
    final chips = <String>[
      s.t("aiChipStock"),
      s.t("aiChipRates"),
      s.t("aiChipToday"),
      s.t("aiChipPrediction"),
    ];
    final infoLabels = <String, String>{
      "stock": s.t("aiInfoStock"),
      "rates": s.t("aiInfoRates"),
      "todayReport": s.t("aiInfoToday"),
      "prediction": s.t("aiInfoPrediction"),
      "money": s.t("aiInfoMoney"),
      "search": s.t("aiInfoSearch"),
    };
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        Text(s.t("aiHint"),
            style: const TextStyle(fontSize: 13.5, color: AppColors.muted)),
        const SizedBox(height: 12),
        // fix58: own AI only (Gemini key); no Muse/ChatGPT buttons.
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in chips)
              ActionChip(label: Text(c), onPressed: () => _ask(c)),
          ],
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(s.t("aiVoiceReply")),
          value: _voiceReply,
          onChanged: (v) => setState(() => _voiceReply = v),
        ),
        Row(children: [
          Expanded(child: OutlinedButton.icon(
            onPressed: _busy ? null : _photoSearch,
            icon: const Icon(Icons.photo_camera_outlined),
            label: const Text("تصویر سے ریکارڈ تلاش کریں"),
          )),
          const SizedBox(width: 8),
          Expanded(child: OutlinedButton.icon(
            onPressed: _busy ? null : _varietyCheck,
            icon: const Icon(Icons.grass_outlined),
            label: const Text("ورائٹی چیک کریں"),
          )),
        ]),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _busy ? null : _bagCheck,
          icon: const Icon(Icons.shopping_bag_outlined),
          label: const Text("چھیلا / بوری اسٹاک چیک کریں"),
        ),
        const SizedBox(height: 4),
        for (final m in _chat)
          Align(
            alignment:
                m.mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              constraints: const BoxConstraints(maxWidth: 520),
              decoration: BoxDecoration(
                color: m.mine ? AppColors.green : AppColors.card,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppColors.line),
              ),
              child: SelectableText(m.text,
                  style: TextStyle(
                      fontSize: 14,
                      color: m.mine ? Colors.white : AppColors.ink)),
            ),
          ),
        if (_busy) const LinearProgressIndicator(),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _q,
              decoration: InputDecoration(
                hintText: s.t("aiAskHint"),
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) => _ask(),
            ),
          ),
          VoiceButton(
            controller: _q,
            autoStart: widget.autoVoice,
            onFinal: (text) {
              if (text.trim().isNotEmpty && !_busy) _ask();
            },
          ),
          IconButton(
            icon: const Icon(Icons.send, color: AppColors.green),
            tooltip: s.t("aiAsk"),
            onPressed: _busy ? null : () => _ask(),
          ),
        ]),
        if (_dataEntryControl) ...[
          const SizedBox(height: 20),
          const Divider(),
          Text(s.t("aiEntryTitle"),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _cmd,
                decoration: InputDecoration(
                  hintText: s.t("aiEntryHint"),
                  border: const OutlineInputBorder(),
                ),
                onSubmitted: (_) => _entry(),
              ),
            ),
            VoiceButton(controller: _cmd),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickPhoto,
              icon: const Icon(Icons.photo_camera_outlined),
              label: Text(_photo == null
                  ? s.t("aiPhotoButton")
                  : s.t("aiPhotoAttached")),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton.icon(
                onPressed: _busy ? null : _entry,
                icon: const Icon(Icons.auto_awesome),
                label: Text(s.t("aiEntryButton")),
              ),
            ),
          ]),
        ],
        if (user != null && user.isAdmin) ...[
          const SizedBox(height: 20),
          const Divider(),
          Text(s.t("aiAdminSettings"),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text(
              "${s.t("aiProvider")}: $_provider"
              "${_keySet ? " • ${s.t("aiKeySet")}" : ""}",
              style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, children: [
            ChoiceChip(
              label: Text(s.t("aiLocal")),
              selected: _provider == "local",
              onSelected: (_) => _save({"provider": "local"}),
            ),
            ChoiceChip(
              label: const Text("Google Gemini (مفت)"),
              selected: _provider == "gemini",
              onSelected: (_) => _save({"provider": "gemini"}),
            ),
          ]),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.t("aiControl")),
            subtitle: _controlLocked ? Text(s.t("aiControlLocked")) : null,
            value: _dataEntryControl,
            onChanged: _controlLocked
                ? null
                : (v) => _save({"dataEntryControl": v}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.t("aiVoiceReply")),
            value: _voiceReply,
            onChanged: (v) => _save({"voiceReply": v}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.t("aiLockControl")),
            value: _controlLocked,
            onChanged: (v) => _save({"controlLocked": v}),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(s.t("aiHide")),
            value: _hidden,
            onChanged: (v) => _save({"hidden": v}),
          ),
          const SizedBox(height: 6),
          Text(s.t("aiOwnerInfo"),
              style: const TextStyle(fontWeight: FontWeight.bold)),
          for (final e in infoLabels.entries)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text(e.value),
              value: _ownerInfo[e.key] ?? false,
              onChanged: (v) {
                setState(() => _ownerInfo[e.key] = v);
                _save({
                  "ownerInfo": {e.key: v}
                });
              },
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _blocked,
            decoration: InputDecoration(
              labelText: s.t("aiBlockedUsers"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _key,
            obscureText: true,
            decoration: InputDecoration(
              labelText: s.t("aiApiKey"),
              hintText: s.t("aiApiKeyHint"),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: () => _save({
              "provider": _provider,
              "blockedUsers": _blocked.text
                  .split(",")
                  .map((x) => x.trim())
                  .where((x) => x.isNotEmpty)
                  .toList(),
            }),
            child: Text(s.t("save")),
          ),
        ],
      ],
    );
  }
}
