import "dart:convert";

import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Admin-only Phase 4 controls:
///  - owner change notifications: global / per-module / per-owner switches
///  - message recipients: who each user may send text/image/voice to
///  - full audit log with user/module filters and CSV export
class AdminToolsScreen extends StatefulWidget {
  const AdminToolsScreen({super.key});
  @override
  State<AdminToolsScreen> createState() => _AdminToolsScreenState();
}

class _AdminToolsScreenState extends State<AdminToolsScreen> {
  late Future<Json> _future = Api.instance.adminSettings();
  bool _busy = false;

  void _reload() => setState(() => _future = Api.instance.adminSettings());

  Future<void> _save(Json settings) async {
    setState(() => _busy = true);
    try {
      await Api.instance.saveAdminSettings(settings);
      if (mounted) {
        showSnack(context, AppScope.of(context).s.t("saved"));
        _reload();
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
    return Scaffold(
      appBar: AppBar(title: Text(s.t("adminTools"))),
      body: FutureBuilder<Json>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorRetry(error: snap.error!, onRetry: _reload));
          }
          final data = snap.data ?? const {};
          final settings = sectionOf(data, ["settings"]);
          final notify = sectionOf(settings, ["notifyOwners"]);
          final moduleSwitches = sectionOf(notify, ["modules"]);
          final ownerSwitches = sectionOf(notify, ["owners"]);
          final recipients = sectionOf(settings, ["messageRecipients"]);
          final acctAccess = sectionOf(settings, ["accountantAccess"]);
          final owners = jsonListOf(data["owners"]);
          final users = jsonListOf(data["users"]);
          final globalOn = notify["enabled"] != false;

          bool moduleOn(String m) => moduleSwitches[m] != false;
          bool ownerOn(String u) => ownerSwitches[u] != false;

          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(padding: const EdgeInsets.all(16), children: [
              // ---- Notification switches ----
              Text(s.t("notificationSettings"), style: urduHeading(21)),
              const SizedBox(height: 8),
              Card(
                child: Column(children: [
                  SwitchListTile(
                    title: Text(s.t("notifyGlobal"),
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    value: globalOn,
                    onChanged: _busy
                        ? null
                        : (v) => _save({
                              "notifyOwners": {"enabled": v}
                            }),
                  ),
                  const Divider(height: 1),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t("notifyByModule"),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          for (final m in moduleNames)
                            if (m != "admin" && m != "dashboard")
                              SwitchListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                title: Text(s.module(m)),
                                value: globalOn && moduleOn(m),
                                onChanged: _busy || !globalOn
                                    ? null
                                    : (v) => _save({
                                          "notifyOwners": {
                                            "modules": {m: v}
                                          }
                                        }),
                              ),
                          const SizedBox(height: 8),
                          Text(s.t("notifyByOwner"),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          for (final o in owners)
                            SwitchListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              title: Text(strOf(o, ["name"])),
                              subtitle: Text("@${strOf(o, ["username"])}"),
                              value: globalOn &&
                                  ownerOn(strOf(o, ["username"])),
                              onChanged: _busy || !globalOn
                                  ? null
                                  : (v) => _save({
                                        "notifyOwners": {
                                          "owners": {
                                            strOf(o, ["username"]): v
                                          }
                                        }
                                      }),
                            ),
                        ]),
                  ),
                ]),
              ),
              const SizedBox(height: 20),
              Card(
                child: SwitchListTile(
                  title: Text(s.t("udhaarOwnerVisible"),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(s.t("udhaarOwnerVisibleHint")),
                  value: settings["udhaarOwnerVisible"] == true,
                  onChanged: _busy
                      ? null
                      : (v) => _save({"udhaarOwnerVisible": v}),
                ),
              ),

              const SizedBox(height: 12),
              Card(
                child: SwitchListTile(
                  title: Text(s.t("leaveOwnerNotify"),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(s.t("leaveOwnerNotifyHint")),
                  value: settings["leaveOwnerNotify"] == true,
                  onChanged: _busy
                      ? null
                      : (v) => _save({"leaveOwnerNotify": v}),
                ),
              ),
              const SizedBox(height: 20),

              // ---- Accountant visibility / edit rights (admin chooses) ----
              Text(s.t("accountantAccess"), style: urduHeading(21)),
              const SizedBox(height: 8),
              Card(
                child: Column(children: [
                  for (final (key, label) in [
                    ("partyLedger", s.t("visPartyLedger")),
                    ("bankNumbers", s.t("visBankNumbers")),
                    ("kitchen", s.t("visKitchen")),
                    ("misc", s.t("visMisc")),
                    ("contractor", s.t("visContractor")),
                    ("nikasi", s.t("visNikasi")),
                    ("salary", s.t("visSalary")),
                    ("cash", s.t("visCash")),
                    ("statements", s.t("visStatements")),
                    ("excel", s.t("visExcel")),
                  ])
                    ListTile(
                      title: Text(label,
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      trailing: DropdownButton<String>(
                        value: ["view", "edit", "none"]
                                .contains(acctAccess[key])
                            ? acctAccess[key] as String
                            : "edit",
                        items: [
                          DropdownMenuItem(
                              value: "edit", child: Text(s.t("accessEdit"))),
                          DropdownMenuItem(
                              value: "view", child: Text(s.t("accessView"))),
                          DropdownMenuItem(
                              value: "none", child: Text(s.t("accessNone"))),
                        ],
                        onChanged: _busy
                            ? null
                            : (v) => _save({
                                  "accountantAccess": {key: v}
                                }),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 20),

              // ---- Message recipients ----
              Text(s.t("messageRecipients"), style: urduHeading(21)),
              Text(s.t("messageRecipientsHint"),
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 8),
              for (final sender in users)
                if (strOf(sender, ["role"]) != "admin")
                  Card(
                    child: ExpansionTile(
                      title: Text(
                          "${strOf(sender, ["name"])} (@${strOf(sender, ["username"])})",
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      subtitle: Text(s.role(strOf(sender, ["role"]))),
                      children: [
                        for (final target in users)
                          if (strOf(target, ["username"]) !=
                                  strOf(sender, ["username"]) &&
                              strOf(target, ["role"]) != "admin")
                            CheckboxListTile(
                              dense: true,
                              title: Text(
                                  "${strOf(target, ["name"])} (@${strOf(target, ["username"])})"),
                              subtitle: Text(s.role(strOf(target, ["role"]))),
                              value: (recipients[strOf(sender, ["username"])]
                                          as List? ??
                                      const [])
                                  .map((e) => "$e")
                                  .contains(strOf(target, ["username"])),
                              onChanged: _busy
                                  ? null
                                  : (v) {
                                      final current =
                                          (recipients[strOf(
                                                      sender, ["username"])]
                                                  as List? ??
                                              const [])
                                              .map((e) => "$e")
                                              .toList();
                                      if (v == true) {
                                        current.add(
                                            strOf(target, ["username"]));
                                      } else {
                                        current.remove(
                                            strOf(target, ["username"]));
                                      }
                                      _save({
                                        "messageRecipients": {
                                          strOf(sender, ["username"]): current
                                        }
                                      });
                                    },
                            ),
                      ],
                    ),
                  ),
              const SizedBox(height: 20),

              // ---- Audit ----
              const _AuditSection(),
            ]),
          );
        },
      ),
    );
  }
}

class _AuditSection extends StatefulWidget {
  const _AuditSection();
  @override
  State<_AuditSection> createState() => _AuditSectionState();
}

class _AuditSectionState extends State<_AuditSection> {
  String _module = "";
  final _user = TextEditingController();
  late Future<List<Json>> _future = Api.instance.auditLog();

  void _reload() => setState(() => _future = Api.instance
      .auditLog(user: _user.text.trim(), module: _module));

  @override
  void dispose() {
    _user.dispose();
    super.dispose();
  }

  Future<void> _export() async {
    try {
      final csv = await Api.instance
          .auditCsv(user: _user.text.trim(), module: _module);
      await shareTextFile("al-ittefaq-audit-${todayIso()}.csv", csv);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text(s.t("auditLog"), style: urduHeading(21))),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_outlined),
          label: Text(s.t("exportCsv")),
          onPressed: _export,
        ),
      ]),
      Text(s.t("auditHint"), style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 10),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _user,
            decoration: InputDecoration(
                labelText: s.t("filterUser"), hintText: "username"),
            onSubmitted: (_) => _reload(),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: DropdownButtonFormField<String>(
            value: _module,
            decoration: InputDecoration(labelText: s.t("filterModule")),
            items: [
              DropdownMenuItem(value: "", child: Text(s.t("all"))),
              for (final m in moduleNames)
                DropdownMenuItem(value: m, child: Text(s.module(m))),
            ],
            onChanged: (v) {
              _module = v ?? "";
              _reload();
            },
          ),
        ),
      ]),
      const SizedBox(height: 12),
      FutureBuilder<List<Json>>(
        future: _future,
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snap.hasError) {
            return ErrorRetry(error: snap.error!, onRetry: _reload);
          }
          final rows = snap.data ?? const <Json>[];
          if (rows.isEmpty) return const EmptyState();
          return Column(children: [
            for (final r in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Card(
                  child: ExpansionTile(
                    title: Text(
                        "${strOf(r, ["actor"])} — ${strOf(r, ["action"])}",
                        style: const TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: Text(
                        "${strOf(r, ["created"])}  •  ${s.module(strOf(r, ["module"]))}"),
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: SelectableText(
                          const JsonEncoder.withIndent("  ")
                              .convert(r["detailParsed"] ?? r["detail"]),
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ]);
        },
      ),
    ]);
  }
}
