import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Accounts: money in/out per cash/bank account, balances on top.
/// Account definitions (accountdefs) live one tap away.
class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  List<Json> _defs = const [];
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    _loadDefs();
  }

  Future<void> _loadDefs() async {
    final defs = await loadDefs("accountdefs");
    if (mounted) setState(() => _defs = defs);
  }

  Widget _summary(BuildContext context, Json summary) {
    final s = AppScope.of(context).s;
    final balances = jsonListOf(
        summary["accounts"] ?? summary["balances"] ?? summary["perAccount"]);
    final stats = summaryStats(context, summary, [
      (["balance", "totalBalance"], "balance"),
      (["todayIn"], "todayIn"),
      (["todayOut"], "todayOut"),
      (["totalIn", "in"], "totalIn"),
      (["totalOut", "out"], "totalOut"),
    ]);
    return Column(children: [
      if (stats.isNotEmpty) ...[
        StatGrid(stats: stats),
        const SizedBox(height: 12),
      ],
      summaryRows(
        context,
        title: s.t("balances"),
        rows: balances,
        nameOf: (r) => strOf(r, ["account", "name"], "—"),
        lineOf: (r) => fmtNum(numOf(r, ["balance", "amount"])),
      ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return ModuleScreen(
      module: "accounts",
      title: s.t("accounts"),
      onChanged: () => setState(() => _refresh++),
      fields: [
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        nameField("account", s.t("account"), namesOf(_defs), required: true),
        FieldSpec("type", s.t("direction"),
            type: FieldType.dropdown,
            required: true,
            defaultValue: "in",
            options: [("in", s.t("moneyIn")), ("out", s.t("moneyOut"))]),
        FieldSpec("category", s.t("category")),
        FieldSpec("amount", s.t("amount"),
            type: FieldType.number, required: true),
        FieldSpec("person", s.t("person")),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["account", "name"], "—")} — ${strOf(j, ["type"]) == "out" ? "−" : "+"}${fmtNum(numOf(j, ["amount"]))}",
      subtitleOf: (j) => [
        strOf(j, ["type"]) == "out" ? s.t("moneyOut") : s.t("moneyIn"),
        strOf(j, ["category"]),
        strOf(j, ["person"]),
        strOf(j, ["date"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: Column(children: [
        SummaryBar(module: "accounts", refreshKey: _refresh, builder: _summary),
        DefinitionsButton(
          label: s.t("accountList"),
          module: "accountdefs",
          permissionModule: "accounts",
          onReturn: _loadDefs,
          fields: [
            FieldSpec("name", s.t("accountName"), required: true),
            FieldSpec("kind", s.t("accountKind"),
                type: FieldType.dropdown,
                defaultValue: "cash",
                options: [("cash", s.t("cash")), ("bank", s.t("bank"))]),
            FieldSpec("bankName", s.t("bankName")),
            FieldSpec("accountTitle", s.t("accountTitle")),
            FieldSpec("accountNumber", s.t("bankAccountNumber")),
          ],
          titleOf: (j) => strOf(j, ["name"], "—"),
          subtitleOf: (j) => [
            strOf(j, ["kind"]) == "bank" ? s.t("bank") : s.t("cash"),
            strOf(j, ["bankName"]),
            strOf(j, ["accountTitle"]),
            strOf(j, ["accountNumber"]),
          ].where((e) => e.trim().isNotEmpty).join("  •  "),
        ),
      ]),
    );
  }
}


/// fix58 Accounts (Shan evening): ONE Accounts option. All stock and
/// records come here. Accounts person sees everything, creates no
/// bills/ledgers/khatas, edits only when admin approved it — and any
/// such change is attributed to the accounts person (server audit).
class AccountsOverviewScreen extends StatefulWidget {
  const AccountsOverviewScreen({super.key});
  @override
  State<AccountsOverviewScreen> createState() => _AccountsOverviewState();
}

class _AccountsOverviewState extends State<AccountsOverviewScreen> {
  Json? _data;
  String? _error;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final d = await Api.instance.accountsOverview();
      if (mounted) setState(() => _data = d);
    } catch (e) {
      // Old server has no accounts-overview (Not found): build the
      // same stock detail from board + percentage + gates instead.
      try {
        final board = await Api.instance.stockBoard();
        Json? pct;
        try { pct = await Api.instance.percentage(); } catch (_) {}
        var gates = const <Json>[];
        try { gates = await Api.instance.list("gate"); } catch (_) {}
        if (mounted) {
          setState(() => _data = {
            "counts": {"gate": gates.length},
            "records": {"gate": gates.reversed.take(20).toList()},
            "stockDetail": {
              "paddy": board["byVariety"],
              "paddyLocations": board["locations"],
              "paddyLots": board["lots"],
              "riceGrades": pct?["kachraStock"] ?? const [],
              "percentage": pct,
            },
            "noteUr": "اسٹاک تفصیل",
          });
        }
      } catch (_) {
        if (mounted) setState(() => _error = "$e");
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AppScope.of(context).user;
    if (_error != null) return Center(child: Text(_error!));
    final d = _data;
    if (d == null) return const Center(child: CircularProgressIndicator());
    final counts = (d["counts"] as Map?)?.cast<String, dynamic>() ?? {};
    final canEdit = d["accountsCanEdit"] == true;
    const labels = {
      "gate": "گیٹ ریکارڈ",
      "stock": "اسٹاک",
      "khatagates": "کھاتہ گیٹ",
      "kitchen": "کچن",
      "labour": "لیبر",
      "packing": "پیکنگ",
      "lab": "لیب",
      "repair": "قابلی واپسی",
      "udhaar": "ادھار",
    };
    return ListView(padding: const EdgeInsets.all(14), children: [
      const Text("اکاؤنٹس — سارا اسٹاک اور ریکارڈ",
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
      const SizedBox(height: 6),
      Text("${d["noteUr"] ?? ""}",
          style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 12),
      for (final e in counts.entries)
        Card(
          child: ListTile(
            title: Text(labels[e.key] ?? e.key),
            trailing: Text("${e.value}",
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold)),
          ),
        ),
      const SizedBox(height: 12),
      // Stock detail: paddy + rice B1/B2 arrived/used/remaining/where.
      Builder(builder: (context) {
        final detail = sectionOf(d, ["stockDetail"]);
        final paddy = jsonListOf(detail["paddy"]);
        final rice = jsonListOf(detail["riceGrades"]);
        final locs = sectionOf(detail, ["paddyLocations"]);
        String locText(Json r) {
          final m = sectionOf(r, ["locations"]);
          return [
            for (final k in m.keys)
              if (numOf(m, [k]) != 0)
                "${["hodi","shed","godam","main"].contains(k) ? AppScope.of(context).s.t("loc_$k") : k}: ${fmtNum(numOf(m, [k]))}",
          ].join("  •  ");
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text("دھان اسٹاک تفصیل",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900,
                  color: AppColors.paddy)),
          const SizedBox(height: 6),
          if (locs.isNotEmpty)
            Text([
              for (final k in locs.keys)
                if (numOf(locs, [k]) != 0)
                  "${["hodi","shed","godam","main"].contains(k) ? AppScope.of(context).s.t("loc_$k") : k}: ${fmtNum(numOf(locs, [k]))} بوری",
            ].join("  •  "),
                style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(height: 6),
          if (paddy.isEmpty)
            const Text("دھان اسٹاک نہیں", style: TextStyle(color: AppColors.muted)),
          for (final v in paddy)
            Card(child: ListTile(
              leading: const CircleAvatar(backgroundColor: AppColors.paddyBg,
                  child: Icon(Icons.grass, color: AppColors.paddy, size: 20)),
              title: Text(strOf(v, ["variety"], "—"),
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text([
                "آیا: ${fmtNum(numOf(sectionOf(v, ["kg"]), ["total"]))} kg",
                "کرش/استعمال: ${fmtNum(numOf(sectionOf(v, ["crushedBags"]), ["total"]))} بوری",
                "باقی: ${fmtNum(numOf(v, ["remainingBags"]))} بوری",
                if (locText(v).isNotEmpty) "کہاں پڑا ہے: ${locText(v)}",
              ].join("\n")),
            )),
          const SizedBox(height: 10),
          const Text("چاول اسٹاک تفصیل (مین / B1 / B2 / B3)",
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900,
                  color: AppColors.rice)),
          const SizedBox(height: 6),
          if (rice.isEmpty)
            const Text("چاول اسٹاک نہیں", style: TextStyle(color: AppColors.muted)),
          for (final r in rice)
            Card(child: ListTile(
              leading: const CircleAvatar(backgroundColor: AppColors.riceBg,
                  child: Icon(Icons.rice_bowl, color: AppColors.rice, size: 20)),
              title: Text("${strOf(r, ["variety"])} — ${strOf(r, ["riceType"])} — ${strOf(r, ["grade"])}",
                  style: const TextStyle(fontWeight: FontWeight.w800)),
              subtitle: Text([
                "بنا/آیا: ${fmtNum(numOf(r, ["madeBags"]))} بوری • ${fmtNum(numOf(r, ["madeKg"]))} kg",
                "نکاسی/استعمال: ${fmtNum(numOf(r, ["nikasiBags"]))} بوری • ${fmtNum(numOf(r, ["nikasiKg"]))} kg",
                "باقی: ${fmtNum(numOf(r, ["remainingBags"]))} بوری • ${fmtNum(numOf(r, ["remainingKg"]))} kg",
                if (r["places"] is Map && (r["places"] as Map).isNotEmpty)
                  "کہاں پڑا ہے: ${(r["places"] as Map).entries.map((e) => "${e.key}: ${fmtNum(e.value is num ? e.value : 0)}").join(" • ")}",
              ].join("\n")),
            )),
        ]);
      }),
      const SizedBox(height: 12),
      // fix61: all stock + records visible here, attributed edits shown
      for (final r in jsonListOf(d["attributedEdits"]))
        Card(
          color: AppColors.mint,
          child: ListTile(
            leading: const Icon(Icons.edit_note_outlined),
            title: Text(strOf(r, ["label"], "اکاؤنٹس والے نے تبدیلی کی ہے")),
            subtitle: Text(
                "${strOf(r, ["module"])} • ${strOf(r, ["editedByName", "editedBy"])} • ${strOf(r, ["editedAt"])}"),
          ),
        ),
      const SizedBox(height: 8),
      // Dispatched stock (Shan): paddy/rice out, party-wise and
      // variety/grade-wise (B1/B2 etc.) on the accounts screen.
      Builder(builder: (context) {
        final out = jsonListOf(sectionOf(d, ["records"])["gate"])
            .where((g) => strOf(g, ["direction"]) == "out")
            .toList();
        final byParty = <String, List<Json>>{};
        final byVariety = <String, num>{};
        for (final g in out) {
          byParty.putIfAbsent(strOf(g, ["party"], "—"), () => []).add(g);
          final v = [
            strOf(g, ["variety", "goods"]),
            strOf(g, ["grade", "type"]),
          ].where((x) => x.isNotEmpty).join(" ");
          byVariety[v.isEmpty ? "—" : v] =
              (byVariety[v.isEmpty ? "—" : v] ?? 0) +
                  numOf(g, ["finalWeightKg", "weightKg", "kg"]);
        }
        Widget group(String title, Map<String, String> rows) => Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      if (rows.isEmpty)
                        const Text("ابھی نکاسی نہیں ہوئی",
                            style: TextStyle(color: AppColors.muted)),
                      for (final e in rows.entries)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(children: [
                            Expanded(
                                child: Text(e.key,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                            Text(e.value),
                          ]),
                        ),
                    ]),
              ),
            );
        return Column(children: [
          group("نکاسی اسٹاک — پارٹی وار", {
            for (final e in byParty.entries)
              e.key:
                  "${e.value.length} گیٹ • ${fmtNum(e.value.fold<num>(0, (a, g) => a + numOf(g, ["finalWeightKg", "weightKg", "kg"])))} kg",
          }),
          group("نکاسی اسٹاک — ورائٹی / گریڈ وار", {
            for (final e in byVariety.entries)
              e.key: "${fmtNum(e.value)} kg",
          }),
        ]);
      }),
      const SizedBox(height: 8),
      // Loading / unloading detail (Shan): paddy loaded (nikasi)
      // and unloaded (aamad) with detail below.
      Builder(builder: (context) {
        final gates = jsonListOf(sectionOf(d, ["records"])["gate"]);
        Widget block(String title, List<Json> rows) => Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          "$title — ${rows.length} گیٹ • ${fmtNum(rows.fold<num>(0, (a, g) => a + numOf(g, ["finalWeightKg", "weightKg", "kg"])))} kg",
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900)),
                      const SizedBox(height: 6),
                      if (rows.isEmpty)
                        const Text("ریکارڈ نہیں",
                            style: TextStyle(color: AppColors.muted)),
                      for (final g in rows.take(20))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(children: [
                            Expanded(
                                child: Text(
                                    "گیٹ ${fmtNum(numOf(g, ["gateNo"]))} — ${strOf(g, ["party"])} ${strOf(g, ["variety", "goods"])}",
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                            Text(
                                "${fmtNum(numOf(g, ["finalWeightKg", "weightKg", "kg"]))} kg • ${strOf(g, ["date"])}"),
                          ]),
                        ),
                    ]),
              ),
            );
        return Column(children: [
          block("ان لوڈنگ (دھان آمد)",
              gates.where((g) => strOf(g, ["direction"]) != "out").toList()),
          block("لوڈنگ (نکاسی)",
              gates.where((g) => strOf(g, ["direction"]) == "out").toList()),
        ]);
      }),
      const SizedBox(height: 8),
      const Text("حالیہ گیٹ ریکارڈ",
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
      for (final g in jsonListOf(sectionOf(d, ["records"])["gate"]))
        Card(
          child: ListTile(
            title: Text(
                "گیٹ ${fmtNum(numOf(g, ["gateNo"]))} — ${strOf(g, ["party"])} ${strOf(g, ["variety", "goods"])}"),
            subtitle: Text([
              strOf(g, ["date"]),
              if (numOf(g, ["finalWeightKg"]) != 0)
                "${fmtNum(numOf(g, ["finalWeightMaund"]))} من (${fmtNum(numOf(g, ["finalWeightKg"]))} kg)",
              strOf(g, ["editedLabelUr"]),
            ].where((x) => x.isNotEmpty).join("  •  ")),
          ),
        ),
      if (user != null && user.isAdmin)
        SwitchListTile(
          title: const Text("اکاؤنٹس والے کو تبدیلی کی منظوری"),
          subtitle: const Text(
              "منظوری ہو تو اکاؤنٹس والا بدل سکے گا، اور لکھا آئے گا کہ اکاؤنٹس والے نے تبدیلی کی ہے"),
          value: canEdit,
          onChanged: (v) async {
            await Api.instance.accountsEditApproval(v);
            _load();
          },
        ),
    ]);
  }
}
