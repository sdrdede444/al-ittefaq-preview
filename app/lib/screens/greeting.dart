import "package:flutter/material.dart";
import "package:flutter_tts/flutter_tts.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Mubarakbad (Shan): admin sends a beautiful Eid / Jumma / Muharram /
/// holiday greeting from the admin panel; it shows stylishly on
/// everyone's screen once, and a notification also reaches them.
Future<void> checkGreeting(BuildContext context, AppUser user) async {
  try {
    final r = await Api.instance.greeting();
    final g = r["greeting"];
    if (g is! Map) return;
    final gj = g.cast<String, dynamic>();
    final id = strOf(gj, ["id"]);
    if (id.isEmpty) return;
    final p = await SharedPreferences.getInstance();
    final key = "greeting_seen_${user.username}";
    if (p.getString(key) == id) return;
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => _GreetingDialog(greeting: gj),
    );
    await p.setString(key, id);
  } catch (_) {
    // Old server without greeting: app works as usual, no popup.
  }
}

List<Color> _styleColors(String style) => switch (style) {
      "gold" => const [Color(0xFF3A2A08), Color(0xFF7A5A14), Color(0xFFC9A45C)],
      "night" => const [Color(0xFF060D24), Color(0xFF12224D), Color(0xFF2B4A8A)],
      "rose" => const [Color(0xFF3D0E1E), Color(0xFF7A1E3C), Color(0xFFC45C7A)],
      "emerald" => const [Color(0xFF022C22), Color(0xFF065F46), Color(0xFF10B981)],
      "royal" => const [Color(0xFF1E1B4B), Color(0xFF4338CA), Color(0xFF818CF8)],
      "sunset" => const [Color(0xFF431407), Color(0xFFC2410C), Color(0xFFF59E0B)],
      "ocean" => const [Color(0xFF082F49), Color(0xFF0369A1), Color(0xFF38BDF8)],
      "purple" => const [Color(0xFF2E1065), Color(0xFF6D28D9), Color(0xFFC084FC)],
      "crimson" => const [Color(0xFF450A0A), Color(0xFF991B1B), Color(0xFFF87171)],
      _ => const [AppColors.deep, AppColors.green, AppColors.green2],
    };

IconData _styleIcon(String icon) => switch (icon) {
      "mosque" => Icons.mosque_outlined,
      "gift" => Icons.card_giftcard_outlined,
      "star" => Icons.star,
      "lantern" => Icons.lightbulb_outline,
      "beads" => Icons.circle_outlined,
      "book" => Icons.menu_book_outlined,
      "dome" => Icons.account_balance_outlined,
      "minaret" => Icons.location_city_outlined,
      "hands" => Icons.volunteer_activism_outlined,
      "cube" => Icons.view_in_ar_outlined,
      "sphere" => Icons.bubble_chart_outlined,
      "gem" => Icons.diamond_outlined,
      "crown" => Icons.workspace_premium_outlined,
      "trophy" => Icons.emoji_events_outlined,
      "rocket" => Icons.rocket_launch_outlined,
      "heart" => Icons.favorite,
      "balloon" => Icons.celebration_outlined,
      "smile" => Icons.emoji_emotions_outlined,
      "cake" => Icons.cake_outlined,
      "party" => Icons.celebration,
      "flag" => Icons.flag,
      "shield" => Icons.shield_outlined,
      "medal" => Icons.military_tech_outlined,
      "mountain" => Icons.landscape_outlined,
      "wave" => Icons.waves_outlined,
      "leaf" => Icons.eco_outlined,
      "bird" => Icons.flutter_dash_outlined,
      "flower" => Icons.local_florist_outlined,
      "sun" => Icons.wb_sunny_outlined,
      "cloud" => Icons.cloud_outlined,
      "rainbow" => Icons.gradient_outlined,
      "tree" => Icons.park_outlined,
      "butterfly" => Icons.bug_report_outlined,
      "rain" => Icons.water_drop_outlined,
      "fireworks" => Icons.auto_awesome,
      "sparkles" => Icons.auto_awesome_outlined,
      "ribbon" => Icons.redeem_outlined,
      "bell" => Icons.notifications_outlined,
      "lights" => Icons.light_mode_outlined,
      "confetti" => Icons.celebration,
      "candle" => Icons.local_fire_department_outlined,
      "drum" => Icons.music_note_outlined,
      "flame" => Icons.local_fire_department,
      "frame" => Icons.crop_square_outlined,
      "key" => Icons.key_outlined,
      _ => Icons.nightlight_round,
    };

/// fix51: animated 3D-style element (glow / float / shine / sparkle /
/// bounce / rotate3d) over a patterned card background.
class _AnimatedElement extends StatefulWidget {
  const _AnimatedElement({required this.icon, required this.effect});
  final String icon;
  final String effect;
  @override
  State<_AnimatedElement> createState() => _AnimatedElementState();
}

class _AnimatedElementState extends State<_AnimatedElement>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) {
        final t = _c.value;
        final dy = switch (widget.effect) {
          "float" => -8 * t,
          "bounce" => -12 * (t < 0.5 ? t * 2 : (1 - t) * 2),
          _ => -3 * t,
        };
        final scale = widget.effect == "sparkle" ? 1 + 0.12 * t : 1.0;
        final rotY = widget.effect == "rotate3d" ? (t - 0.5) * 0.9 : 0.0;
        return Transform(
          alignment: Alignment.center,
          transform: Matrix4.identity()
            ..setEntry(3, 2, 0.002)
            ..rotateY(rotY)
            ..translateByDouble(0, dy, 0, 1)
            ..scaleByDouble(scale, scale, 1, 1),
          child: Container(
            width: 104,
            height: 104,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: const RadialGradient(colors: [
                Color(0xFFFFF3C4),
                Color(0xFFC9A45C),
                Color(0xFF7A5A14),
              ]),
              boxShadow: [
                BoxShadow(
                    color: const Color(0xFFF3D98B)
                        .withValues(alpha: 0.35 + 0.45 * t),
                    blurRadius: 24 + 22 * t,
                    spreadRadius: 2 + 4 * t),
              ],
            ),
            child: Icon(_styleIcon(widget.icon),
                size: 56, color: const Color(0xFF2A1E05)),
          ),
        );
      },
    );
  }
}

String _patternRow(String pattern) => switch (pattern) {
      "petals" => "❀ ✿ ❀ ✿ ❀",
      "rays" => "✦ ✧ ✦ ✧ ✦",
      "dots" => "• • • • •",
      "waves" => "≈ ≈ ≈ ≈ ≈",
      "diamonds" => "◆ ◇ ◆ ◇ ◆",
      _ => "✦ ✦ ✦ ✦ ✦",
    };

class _GreetingDialog extends StatelessWidget {
  const _GreetingDialog({required this.greeting});
  final Json greeting;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final ur = s.isUrdu;
    final title = ur
        ? strOf(greeting, ["titleUr"], strOf(greeting, ["titleEn"]))
        : strOf(greeting, ["titleEn"], strOf(greeting, ["titleUr"]));
    final message = ur
        ? strOf(greeting, ["messageUr"], strOf(greeting, ["messageEn"]))
        : strOf(greeting, ["messageEn"], strOf(greeting, ["messageUr"]));
    final from = strOf(greeting, ["fromName"]);
    final colors = _styleColors(strOf(greeting, ["style"], "green"));
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(18),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: colors),
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: AppColors.gold, width: 1.6),
          boxShadow: [
            BoxShadow(
                color: AppColors.gold.withValues(alpha: 0.45),
                blurRadius: 28,
                spreadRadius: 2),
          ],
        ),
        padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          _AnimatedElement(
              icon: strOf(greeting, ["icon"], "moon"),
              effect: strOf(greeting, ["effect"], "glow")),
          const SizedBox(height: 8),
          Text(_patternRow(strOf(greeting, ["pattern"], "stars")),
              style: const TextStyle(color: Color(0xFFF3D98B), fontSize: 14)),
          const SizedBox(height: 10),
          Text(title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Colors.white,
                  fontSize: 30,
                  fontWeight: FontWeight.w900,
                  decoration: TextDecoration.none)),
          const SizedBox(height: 12),
          Container(
              width: 90,
              height: 1.6,
              color: AppColors.gold.withValues(alpha: 0.8)),
          const SizedBox(height: 14),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: Color(0xFFF5EFE0),
                  fontSize: 16,
                  height: 1.7,
                  decoration: TextDecoration.none)),
          const SizedBox(height: 16),
          Text("Al Ittefaq Rice Mill",
              style: TextStyle(
                  color: const Color(0xFFF3D98B).withValues(alpha: 0.95),
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  decoration: TextDecoration.none)),
          if (from.isNotEmpty)
            Text(from,
                style: const TextStyle(
                    color: Color(0xFFF5EFE0),
                    fontSize: 13,
                    decoration: TextDecoration.none)),
          const SizedBox(height: 18),
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
                foregroundColor: Colors.white,
                side: const BorderSide(color: AppColors.gold)),
            icon: const Icon(Icons.volume_up_outlined),
            label: Text(ur ? "آواز میں سنیں" : "Listen"),
            onPressed: () async {
              final tts = FlutterTts();
              await tts.setLanguage(ur ? "ur-PK" : "en-US");
              await tts.speak("$title. $message");
            },
          ),
          const SizedBox(height: 10),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF2A1E05)),
            onPressed: () => Navigator.pop(context),
            child: Text(s.t("greetingThanks")),
          ),
        ]),
      ),
    );
  }
}

/// Admin panel: choose template (Eid/Jumma/Muharram/...), edit,
/// preview, send to all / owners / a role, or stop current greeting.
Future<void> showGreetingAdmin(BuildContext context, AppUser user) async {
  await Navigator.of(context).push(MaterialPageRoute(
    builder: (_) => Scaffold(
      appBar: AppBar(title: Text(AppScope.of(context).s.t("greeting"))),
      body: const _GreetingAdminScreen(),
    ),
  ));
}

class _GreetingAdminScreen extends StatefulWidget {
  const _GreetingAdminScreen();
  @override
  State<_GreetingAdminScreen> createState() => _GreetingAdminScreenState();
}

class _GreetingAdminScreenState extends State<_GreetingAdminScreen> {
  bool _loading = true;
  bool _busy = false;
  List<Json> _templates = const [];
  List<Json> _elements = const [];
  List<Json> _holidays = const [];
  List<Json> _reminders = const [];
  String _elementId = "";
  String _category = "all";
  Json? _current;
  String _template = "eid";
  String _audience = "all";
  int _days = 3;
  final _titleUr = TextEditingController();
  final _titleEn = TextEditingController();
  final _msgUr = TextEditingController();
  final _msgEn = TextEditingController();
  final _from = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_titleUr, _titleEn, _msgUr, _msgEn, _from]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Api.instance.greeting();
      final t = r["templates"];
      if (t is List) {
        _templates = t
            .whereType<Map>()
            .map((e) => e.cast<String, dynamic>())
            .toList();
      }
      final c = r["current"];
      if (c is Map) _current = c.cast<String, dynamic>();
      List<Json> listOf(String k) {
        final v = r[k];
        return v is List
            ? v.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList()
            : const [];
      }

      _elements = listOf("elements");
      _holidays = listOf("holidays");
      _reminders = listOf("reminders");
      if (_templates.isNotEmpty) _apply(_templates.first);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
    if (mounted) setState(() => _loading = false);
  }

  void _apply(Json t) {
    _template = strOf(t, ["id"], "custom");
    _titleUr.text = strOf(t, ["titleUr"]);
    _titleEn.text = strOf(t, ["titleEn"]);
    _msgUr.text = strOf(t, ["messageUr"]);
    _msgEn.text = strOf(t, ["messageEn"]);
    setState(() {});
  }

  void _applyHoliday(Json h) {
    final tplId = strOf(h, ["template"], "custom");
    final t = _templates.firstWhere((e) => strOf(e, ["id"]) == tplId,
        orElse: () => const {});
    if (t.isNotEmpty) _apply(t);
    // Prefer a matching beautiful element for this occasion.
    final match = _elements.firstWhere(
        (e) => strOf(e, ["category"]) ==
            (strOf(h, ["id"]) == "jumma" || h["islamic"] == true
                ? "islamic"
                : "pakistan"),
        orElse: () => const {});
    if (match.isNotEmpty) _elementId = strOf(match, ["id"]);
    setState(() {});
  }

  Json _draft() => {
        "elementId": _elementId,
        "template": _template,
        "titleUr": _titleUr.text.trim(),
        "titleEn": _titleEn.text.trim(),
        "messageUr": _msgUr.text.trim(),
        "messageEn": _msgEn.text.trim(),
        "fromName": _from.text.trim(),
        "audience": _audience,
        "days": _days,
      };

  Future<void> _send() async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      final r = await Api.instance.sendGreeting(_draft());
      if (!mounted) return;
      showSnack(context, "${s.t("greetingSent")} (${r["sent"] ?? 0})");
      final g = r["greeting"];
      if (g is Map) setState(() => _current = g.cast<String, dynamic>());
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _stop() async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      await Api.instance.stopGreeting();
      if (!mounted) return;
      showSnack(context, s.t("greetingStopped"));
      setState(() => _current = {...?_current, "active": false});
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (_loading) return const Center(child: CircularProgressIndicator());
    final active = _current?["active"] == true;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(s.t("greetingHint"),
          style: const TextStyle(fontSize: 14, height: 1.6)),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final t in _templates)
          ChoiceChip(
            label: Text(s.isUrdu
                ? strOf(t, ["titleUr"])
                : strOf(t, ["titleEn"])),
            selected: _template == strOf(t, ["id"]),
            onSelected: (_) => _apply(t),
          ),
      ]),
      if (_reminders.isNotEmpty) ...[
        const SizedBox(height: 14),
        Card(
          color: const Color(0xFFFFF3C4),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text("🔔 ${s.t("greetingReminder")}",
                      style: const TextStyle(
                          fontWeight: FontWeight.w900, fontSize: 16)),
                  for (final h in _reminders)
                    ListTile(
                      dense: true,
                      title: Text(s.isUrdu
                          ? strOf(h, ["nameUr"])
                          : strOf(h, ["nameEn"])),
                      subtitle: Text(
                          "${strOf(h, ["date"])} • ${h["daysUntil"] == 0 ? s.t("today") : "${h["daysUntil"]} ${s.t("greetingDaysLeft")}"}"),
                      trailing: FilledButton(
                        onPressed: () => _applyHoliday(h),
                        child: Text(s.t("greetingApply")),
                      ),
                    ),
                ]),
          ),
        ),
      ],
      if (_holidays.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text(s.t("greetingPakistanHolidays"),
            style:
                const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final h in _holidays)
            ActionChip(
              avatar: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                  "${s.isUrdu ? strOf(h, ["nameUr"]) : strOf(h, ["nameEn"])} • ${strOf(h, ["date"])}"),
              onPressed: () => _applyHoliday(h),
            ),
        ]),
      ],
      if (_elements.isNotEmpty) ...[
        const SizedBox(height: 14),
        Text("${s.t("greetingElements")} (${_elements.length})",
            style:
                const TextStyle(fontWeight: FontWeight.w900, fontSize: 16)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 8, children: [
          ChoiceChip(
            label: Text(s.t("greetingAll")),
            selected: _category == "all",
            onSelected: (_) => setState(() => _category = "all"),
          ),
          for (final cat in {
            for (final e in _elements) strOf(e, ["category"])
          })
            ChoiceChip(
              label: Text(s.isUrdu
                  ? strOf(
                      _elements.firstWhere(
                          (e) => strOf(e, ["category"]) == cat),
                      ["categoryUr"])
                  : strOf(
                      _elements.firstWhere(
                          (e) => strOf(e, ["category"]) == cat),
                      ["categoryEn"])),
              selected: _category == cat,
              onSelected: (_) => setState(() => _category = cat),
            ),
        ]),
        const SizedBox(height: 8),
        SizedBox(
          height: 240,
          child: GridView.count(
            crossAxisCount: 4,
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (final e in _elements.where((e) =>
                  _category == "all" ||
                  strOf(e, ["category"]) == _category))
                InkWell(
                  onTap: () =>
                      setState(() => _elementId = strOf(e, ["id"])),
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                          colors: _styleColors(strOf(e, ["style"]))),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                          color: _elementId == strOf(e, ["id"])
                              ? AppColors.gold
                              : Colors.transparent,
                          width: 3),
                    ),
                    padding: const EdgeInsets.all(6),
                    child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(_styleIcon(strOf(e, ["icon"])),
                              color: const Color(0xFFF3D98B), size: 30),
                          const SizedBox(height: 4),
                          Text(
                              s.isUrdu
                                  ? strOf(e, ["nameUr"])
                                  : strOf(e, ["nameEn"]),
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700)),
                        ]),
                  ),
                ),
            ],
          ),
        ),
      ],
      const SizedBox(height: 14),
      TextField(
          controller: _titleUr,
          decoration: InputDecoration(labelText: s.t("greetingTitleUr"))),
      const SizedBox(height: 10),
      TextField(
          controller: _titleEn,
          decoration: InputDecoration(labelText: s.t("greetingTitleEn"))),
      const SizedBox(height: 10),
      TextField(
          controller: _msgUr,
          maxLines: 4,
          decoration: InputDecoration(labelText: s.t("greetingMsgUr"))),
      const SizedBox(height: 10),
      TextField(
          controller: _msgEn,
          maxLines: 3,
          decoration: InputDecoration(labelText: s.t("greetingMsgEn"))),
      const SizedBox(height: 10),
      TextField(
          controller: _from,
          decoration: InputDecoration(labelText: s.t("greetingFrom"))),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _audience,
            decoration: InputDecoration(labelText: s.t("greetingAudience")),
            items: [
              DropdownMenuItem(value: "all", child: Text(s.t("greetingAll"))),
              DropdownMenuItem(
                  value: "owners", child: Text(s.t("greetingOwners"))),
              DropdownMenuItem(
                  value: "role:storekeeper",
                  child: Text(s.role("storekeeper"))),
              DropdownMenuItem(
                  value: "role:accountant",
                  child: Text(s.role("accountant"))),
              DropdownMenuItem(
                  value: "role:contractor",
                  child: Text(s.role("contractor"))),
              DropdownMenuItem(
                  value: "role:guard", child: Text(s.role("guard"))),
            ],
            onChanged: (v) => setState(() => _audience = v ?? "all"),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: DropdownButtonFormField<int>(
            initialValue: _days,
            decoration: InputDecoration(labelText: s.t("greetingDays")),
            items: [
              for (final d in [1, 2, 3, 5, 7, 14])
                DropdownMenuItem(value: d, child: Text("$d")),
            ],
            onChanged: (v) => setState(() => _days = v ?? 3),
          ),
        ),
      ]),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: () => showDialog<void>(
          context: context,
          builder: (_) => _GreetingDialog(greeting: {
            ..._draft(),
            "style": strOf(
                _elements.firstWhere((e) => strOf(e, ["id"]) == _elementId,
                    orElse: () => _templates.firstWhere(
                        (t) => strOf(t, ["id"]) == _template,
                        orElse: () => const {})),
                ["style"],
                "green"),
            "icon": strOf(
                _elements.firstWhere((e) => strOf(e, ["id"]) == _elementId,
                    orElse: () => _templates.firstWhere(
                        (t) => strOf(t, ["id"]) == _template,
                        orElse: () => const {})),
                ["icon"],
                "moon"),
            "pattern": strOf(
                _elements.firstWhere((e) => strOf(e, ["id"]) == _elementId,
                    orElse: () => const {}),
                ["pattern"],
                "stars"),
            "effect": strOf(
                _elements.firstWhere((e) => strOf(e, ["id"]) == _elementId,
                    orElse: () => const {}),
                ["effect"],
                "glow"),
          }),
        ),
        icon: const Icon(Icons.visibility_outlined),
        label: Text(s.t("greetingPreview")),
      ),
      const SizedBox(height: 10),
      FilledButton.icon(
        onPressed: _busy ? null : _send,
        icon: const Icon(Icons.send_outlined),
        label: Text(s.t("greetingSend")),
      ),
      if (active) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _busy ? null : _stop,
          icon: const Icon(Icons.stop_circle_outlined),
          label: Text(
              "${s.t("greetingStop")} — ${strOf(_current ?? const {}, ["titleUr"])}"),
        ),
      ],
    ]);
  }
}
