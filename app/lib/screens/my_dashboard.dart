import "package:flutter/material.dart";

import "../api.dart";
import "../app_config.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";
import "messages.dart";

/// Every person's own dashboard (Shan 2026-12-16): a worker (e.g. مالی)
/// sees his own info, hazriyan, chuttiyan, salary earned, advance,
/// baqaya and own messages — each section only if the main admin
/// allowed it for him. The server enforces the toggles; hidden
/// sections simply do not arrive. Admin designs each dashboard in
/// [PersonDashboardsEditor] (per user or per role, saved on server).
class MyDashboardCard extends StatelessWidget {
  const MyDashboardCard({super.key, required this.data});
  final Json data;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    if (data.isEmpty) return const SizedBox.shrink();
    final profile = sectionOf(data, ["profile"]);
    final att = sectionOf(data, ["attendance"]);
    final leaves = sectionOf(data, ["leaves"]);
    final money = sectionOf(data, ["money"]);
    final msgs = sectionOf(data, ["messages"]);
    String moneyLine(String key, String label) {
      final v = money[key];
      return v is num ? "$label: ${fmtNum(v)}" : "";
    }

    final moneyParts = [
      moneyLine("monthlySalary", s.t("monthlySalary")),
      moneyLine("earnedThisMonth", s.t("earnedThisMonth")),
      moneyLine("earnedTotal", s.t("earnedTotal")),
      moneyLine("paidThisMonth", s.t("paidSalary")),
      moneyLine("advanceTotal", s.t("advance")),
      moneyLine("remainingAdvance", s.t("remainingAdvance")),
      moneyLine("baqaya", s.t("baqaya")),
      moneyLine("extra", s.t("extraPayment")),
    ].where((e) => e.isNotEmpty).toList();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            const Icon(Icons.person_outline, color: AppColors.green),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.t("myDashboard"),
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.w900)),
            ),
            if (profile.isNotEmpty)
              Text(strOf(profile, ["name"]),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
          ]),
          if (profile.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              [
                s.role(strOf(profile, ["role"])),
                strOf(profile, ["staffRole"]),
                strOf(profile, ["department"]),
                strOf(profile, ["mobile"]),
              ].where((e) => e.trim().isNotEmpty).join("  •  "),
              style: const TextStyle(color: AppColors.muted),
            ),
          ],
          if (att.isNotEmpty || leaves.isNotEmpty) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (att.isNotEmpty)
                Chip(
                  avatar: const Icon(Icons.how_to_reg_outlined, size: 16),
                  label: Text(
                      "${s.t("hazriyan")}: ${fmtNum(numOf(att, ["hazriThisMonth"]))} / ${fmtNum(numOf(att, ["hazri"]))}"),
                ),
              if (leaves.isNotEmpty)
                Chip(
                  avatar: const Icon(Icons.event_busy_outlined, size: 16),
                  label: Text(
                      "${s.t("chuttiyan")}: ${fmtNum(numOf(leaves, ["chuttiThisMonth"]))} / ${fmtNum(numOf(leaves, ["chutti"]))}"),
                ),
            ]),
          ],
          if (moneyParts.isNotEmpty) ...[
            const Divider(height: 22),
            for (final part in moneyParts)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(part,
                    style: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w800)),
              ),
          ],
          if (msgs.isNotEmpty) ...[
            const Divider(height: 22),
            InkWell(
              onTap: () =>
                  openBoxPage(context, s.t("messages"), const MessagesScreen()),
              child: Row(children: [
                const Icon(Icons.chat_bubble_outline,
                    color: AppColors.green, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                      "${s.t("messages")}: ${fmtNum(numOf(msgs, ["count"]))}",
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                ),
                const Icon(Icons.chevron_left, color: AppColors.muted),
              ]),
            ),
            for (final m in jsonListOf(msgs["latest"]).take(3))
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  "${strOf(m, ["fromName", "from"])}: ${strOf(m, ["text"])}",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppColors.muted),
                ),
              ),
          ],
        ]),
      ),
    );
  }
}

/// Admin editor: design each person's dashboard — pick a role or a
/// single user, tick which boxes he sees (in order), and which of his
/// own-info sections are shown. Saved on the server; that person's
/// phone updates itself, no new APK.
class PersonDashboardsEditor extends StatefulWidget {
  const PersonDashboardsEditor({super.key});
  @override
  State<PersonDashboardsEditor> createState() =>
      _PersonDashboardsEditorState();
}

class _PersonDashboardsEditorState extends State<PersonDashboardsEditor> {
  late Future<Json> _load = Api.instance.dashboards();
  String _scope = "user"; // user | role
  String? _key;
  List<String> _boxes = [];
  Map<String, bool> _self = {};
  bool _busy = false;
  bool _dirty = false;

  void _pick(Json data, String scope, String key) {
    final layouts = sectionOf(data, ["layouts"]);
    final mine = sectionOf(
        sectionOf(layouts, [scope == "user" ? "users" : "roles"]), [key]);
    final users = jsonListOf(data["users"]);
    final roleOf = scope == "user"
        ? strOf(users.firstWhere((u) => strOf(u, ["username"]) == key,
            orElse: () => const {}), ["role"])
        : key;
    final defaults = sectionOf(data, ["roleDefaults"])[roleOf];
    final selfDefaults =
        sectionOf(sectionOf(data, ["selfDefaults"]), [roleOf]);
    setState(() {
      _scope = scope;
      _key = key;
      _dirty = false;
      _boxes = mine["boxes"] is List
          ? [for (final b in mine["boxes"] as List) "$b"]
          : defaults is List
              ? [for (final b in defaults) "$b"]
              : [...builtinBoxIds];
      _self = {
        for (final k in const [
          "profile", "attendance", "leaves", "salary", "advance",
          "baqaya", "messages"
        ])
          k: sectionOf(mine, ["self"])[k] is bool
              ? sectionOf(mine, ["self"])[k] as bool
              : selfDefaults[k] != false,
      };
    });
  }

  Future<void> _save({bool reset = false}) async {
    final s = AppScope.of(context).s;
    if (_key == null) return;
    setState(() => _busy = true);
    try {
      await Api.instance.saveDashboard(
        _scope,
        _key!,
        reset ? null : {"boxes": _boxes, "self": _self},
      );
      if (mounted) {
        showSnack(context, s.t("configSavedAll"));
        setState(() {
          _dirty = false;
          _load = Api.instance.dashboards();
        });
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<Json>(
      future: _load,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(
                error: snap.error!,
                onRetry: () =>
                    setState(() => _load = Api.instance.dashboards())),
          );
        }
        final data = snap.data ?? const <String, dynamic>{};
        final users = jsonListOf(data["users"]);
        final roles = jsonListOf(data["roles"]);
        final allBoxIds = [
          ...builtinBoxIds,
          for (final b in AppConfigCache.custom) strOf(b, ["id"]),
        ];
        String boxLabel(String id) =>
            AppConfigCache.renamedTitle(id, s.isUrdu) ??
            AppConfigCache.customTitle(id, s.isUrdu) ??
            s.t(id);
        return ListView(padding: const EdgeInsets.all(16), children: [
          Text(s.t("personDashboards"), style: urduHeading(22)),
          const SizedBox(height: 4),
          Text(s.t("personDashboardsHint"),
              style: const TextStyle(color: AppColors.muted)),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: [
              ButtonSegment(
                  value: "user", label: Text(s.t("dashboardForUser"))),
              ButtonSegment(
                  value: "role", label: Text(s.t("dashboardForRole"))),
            ],
            selected: {_scope},
            onSelectionChanged: (v) => setState(() {
              _scope = v.first;
              _key = null;
            }),
          ),
          const SizedBox(height: 12),
          if (_scope == "user")
            DropdownButtonFormField<String>(
              value: users.any((u) => strOf(u, ["username"]) == _key)
                  ? _key
                  : null,
              decoration: InputDecoration(labelText: s.t("selectPerson")),
              items: [
                for (final u in users)
                  DropdownMenuItem(
                    value: strOf(u, ["username"]),
                    child: Text(
                        "${strOf(u, ["name"])} — ${s.role(strOf(u, ["role"]))}"),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _pick(data, "user", v);
              },
            )
          else
            DropdownButtonFormField<String>(
              value: roles.any((r) => strOf(r, ["key"]) == _key) ? _key : null,
              decoration: InputDecoration(labelText: s.t("selectRole")),
              items: [
                for (final r in roles)
                  DropdownMenuItem(
                    value: strOf(r, ["key"]),
                    child: Text(s.isUrdu
                        ? strOf(r, ["nameUr"], strOf(r, ["key"]))
                        : strOf(r, ["nameEn"], strOf(r, ["key"]))),
                  ),
              ],
              onChanged: (v) {
                if (v != null) _pick(data, "role", v);
              },
            ),
          if (_key != null) ...[
            const SizedBox(height: 18),
            Text(s.t("ownInfoSections"),
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900)),
            Card(
              child: Column(children: [
                for (final k in const [
                  "profile", "attendance", "leaves", "salary", "advance",
                  "baqaya", "messages"
                ])
                  SwitchListTile(
                    dense: true,
                    title: Text(s.t("self_$k")),
                    value: _self[k] ?? true,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              _self[k] = v;
                              _dirty = true;
                            }),
                  ),
              ]),
            ),
            const SizedBox(height: 18),
            Text(s.t("dashboardBoxes"),
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w900)),
            const SizedBox(height: 4),
            Text(s.t("personBoxesHint"),
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            Card(
              child: Column(children: [
                for (var i = 0; i < allBoxIds.length; i++)
                  CheckboxListTile(
                    dense: true,
                    title: Text(boxLabel(allBoxIds[i])),
                    value: _boxes.contains(allBoxIds[i]),
                    secondary: _boxes.contains(allBoxIds[i])
                        ? Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              icon: const Icon(Icons.arrow_upward, size: 18),
                              onPressed: _busy ||
                                      _boxes.indexOf(allBoxIds[i]) == 0
                                  ? null
                                  : () => setState(() {
                                        final j =
                                            _boxes.indexOf(allBoxIds[i]);
                                        _boxes[j] = _boxes[j - 1];
                                        _boxes[j - 1] = allBoxIds[i];
                                        _dirty = true;
                                      }),
                            ),
                            IconButton(
                              icon:
                                  const Icon(Icons.arrow_downward, size: 18),
                              onPressed: _busy ||
                                      _boxes.indexOf(allBoxIds[i]) ==
                                          _boxes.length - 1
                                  ? null
                                  : () => setState(() {
                                        final j =
                                            _boxes.indexOf(allBoxIds[i]);
                                        _boxes[j] = _boxes[j + 1];
                                        _boxes[j + 1] = allBoxIds[i];
                                        _dirty = true;
                                      }),
                            ),
                          ])
                        : null,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() {
                              if (v == true) {
                                _boxes.add(allBoxIds[i]);
                              } else {
                                _boxes.remove(allBoxIds[i]);
                              }
                              _dirty = true;
                            }),
                  ),
              ]),
            ),
            const SizedBox(height: 16),
            Row(children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy || !_dirty ? null : () => _save(),
                  child: Text(s.t("save")),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton(
                  onPressed: _busy ? null : () => _save(reset: true),
                  child: Text(s.t("resetDashboard")),
                ),
              ),
            ]),
          ],
          const SizedBox(height: 16),
        ]);
      },
    );
  }
}
