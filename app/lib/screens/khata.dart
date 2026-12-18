import "package:flutter/material.dart";

import "../api.dart";
import "../app_config.dart";
import "../i18n.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";
import "generic_screens.dart";

/// Gate khata (گیٹ کھاتہ) — one generic screen for every khata type:
/// kitchen | misc | labour | bardana | dailymazdoori | kachra.
/// Misc (متفرق سامان) is factory goods only: gate pass number, date,
/// items and total — NO contractor, labour work, payment, extra or
/// baqaya (those belong to labour / bardana / daily mazdoori).
/// Closed gate boxes open a new detail page; a gate carries dynamic
/// items (qty x rate = amount) and, for daily mazdoori, date rows
/// (date / workers / rate / amount). Payments show extra / baqaya,
/// print/share sends the khata text, WhatsApp opens the chat, and
/// "کھاتہ اوکے" calls POST /api/khata/:type/ok.
/// Collections: khatagates + khatapayments (generic CRUD), summary
/// from GET /api/khata/:type/summary.
const khataTypes = [
  "kitchen",
  "misc",
  "miscNikasi",
  "labour",
  "bardana",
  "dailymazdoori",
  "kachra",
  "petrol",
  "bardanaArrival",
  "bardanaNikasi",
];

String khataTitleKey(String type) => switch (type) {
      "kitchen" => "kitchenKhata",
      "misc" => "miscKhata",
      "miscNikasi" => "miscNikasiKhata",
      "labour" => "labourKhata",
      "bardana" => "bardanaKhata",
      "dailymazdoori" => "dailyMazdooriKhata",
      "kachra" => "kachraKhata",
      "petrol" => "petrolKhata",
      "bardanaArrival" => "bardanaArrival",
      "bardanaNikasi" => "bardanaNikasi",
      _ => "khata",
    };

/// Permission module gating each khata type (admin always passes).
String khataPermission(String type) =>
    AppConfigCache.customBox(type)?["perm"] as String? ??
    switch (type) {
      "kitchen" => "kitchen",
      "misc" => "misc",
      "miscNikasi" => "misc",
      "labour" => "labour",
      "bardana" => "bori",
      "dailymazdoori" => "dailymazdoori",
      "kachra" => "kachra",
      "petrol" => "petrol",
      "bardanaArrival" => "bardanaArrival",
      "bardanaNikasi" => "bardanaArrival",
      _ => "accounts",
    };

bool _isMisc(String type) => AppConfigCache.goodsOnly(type);

/// Khan Mahmood has BOTH paddy and rice labour — separate accounts.
/// Preset work/grades/pack sizes with rate in front; admin edits the
/// rate on the daily-work form (old entries keep their rate snapshot)
/// and adds more work/grade by typing a new name. No worker names.
const _paddyWorkTypes = [
  ("ان لوڈنگ", 25), ("شفٹنگ", 15), ("بھرائی", 18),
  ("ہودی چلائی / کرشنگ", 20), ("پلٹائی", 15),
];
const _riceGrades = [
  ("مین چاول", 30), ("B1", 30), ("B2", 28), ("B3", 26),
  ("شارٹ گرین", 24), ("نکو", 20), ("داغی چاول", 22),
];
const _ricePackSizes = [25, 40, 50];

String _itemCategory(Json i) {
  final c = strOf(i, ["category"]);
  if (c == "paddy" || c == "rice") return c;
  return strOf(i, ["name"]).contains("چاول") ? "rice" : "paddy";
}

/// Misc gates are gate passes; other khatas keep gate number wording.
String _gateLabelKey(String type) => _isMisc(type) ? "gatePassNo" : "gateNo";

String khataTitle(BuildContext context, String type) {
  final s = AppScope.of(context).s;
  return AppConfigCache.renamedTitle(type, s.isUrdu) ??
      AppConfigCache.customTitle(type, s.isUrdu) ??
      s.t(khataTitleKey(type));
}

bool _ofType(Json j, String type) =>
    strOf(j, ["type", "khataType", "kind"]) == type ||
    strOf(j, ["type", "khataType"]).isEmpty && type == "misc";

num _gateTotal(Json g) {
  final total = numOf(g, ["total", "totalAmount", "amount"]);
  if (total != 0) return total;
  var sum = 0.0;
  for (final i in jsonListOf(g["items"])) {
    sum += numOf(i, ["amount"]) != 0
        ? numOf(i, ["amount"])
        : numOf(i, ["qty", "quantity"]) * numOf(i, ["rate"]);
  }
  for (final r in jsonListOf(g["dateRows"])) {
    sum += numOf(r, ["amount"]) != 0
        ? numOf(r, ["amount"])
        : numOf(r, ["workers"]) * numOf(r, ["rate"]);
  }
  return sum;
}

String _contractorKey(Json j) {
  final id = strOf(j, ["contractorId"]);
  return id.isNotEmpty ? id : strOf(j, ["contractor", "name"]);
}

class KhataScreen extends StatefulWidget {
  const KhataScreen({super.key, required this.type, this.contractor});
  final String type;

  /// When set, this is that contractor's OWN khata only: his gates,
  /// work, payments, extra/baqaya and print — nobody else's.
  final Json? contractor;
  @override
  State<KhataScreen> createState() => _KhataScreenState();
}

class _KhataScreenState extends State<KhataScreen> {
  String _labourTab = "paddy"; // دھان لیبر / چاول لیبر
  Future<Json>? _kachraStock;
  late Future<({List<Json> gates, List<Json> payments, Json summary, List<Json> contractors})>
      _load;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
    if (widget.type == "kachra") {
      _kachraStock = Api.instance.percentage()
          .catchError((_) => <String, dynamic>{});
    }
  }

  bool _mine(Json j) {
    final c = widget.contractor;
    if (c == null) return true;
    return "${j["contractorId"] ?? ""}" == "${c["id"]}" ||
        (strOf(j, ["contractorId"]).isEmpty &&
            strOf(j, ["contractor"]) == strOf(c, ["name"]));
  }

  Future<({List<Json> gates, List<Json> payments, Json summary, List<Json> contractors})>
      _fetch() async {
    await AppConfigCache.load();
    final gates = (await Api.instance.list("khatagates"))
        .where((g) => _ofType(g, widget.type) && _mine(g))
        .toList()
      ..sort((a, b) {
        final d = strOf(b, ["date"]).compareTo(strOf(a, ["date"]));
        if (d != 0) return d;
        return numOf(a, ["gateNo"]).compareTo(numOf(b, ["gateNo"]));
      });
    var payments = const <Json>[];
    if (!_isMisc(widget.type)) try {
      payments = (await Api.instance.list("khatapayments"))
          .where((p) => _ofType(p, widget.type) && _mine(p))
          .toList();
    } catch (_) {}
    var summary = const <String, dynamic>{};
    if (widget.contractor == null) try {
      summary = await Api.instance.khataSummary(widget.type);
    } catch (_) {}
    var contractors = const <Json>[];
    if (!_isMisc(widget.type)) try {
      contractors = await Api.instance.list("contractors");
    } catch (_) {}
    return (
      gates: gates,
      payments: payments,
      summary: summary,
      contractors: contractors
    );
  }

  void _reload() => setState(() => _load = _fetch());

  int _nextGateNo(List<Json> gates) =>
      gates.fold<int>(0, (m, g) {
        final n = numOf(g, ["gateNo"]).toInt();
        return n > m ? n : m;
      }) +
      1;

  Future<void> _addGate(List<Json> gates, List<Json> contractors) async {
    final s = AppScope.of(context).s;
    final saved = await pushAppPage<Json>(
      context,
      s.t("addGate"),
      KhataGateForm(
        type: widget.type,
        nextGateNo: _nextGateNo(gates),
        contractors: contractors,
        fixedContractor: widget.contractor,
      ),
    );
    if (saved != null && mounted) {
      showSnack(context, s.t("saved"));
      _reload();
    }
  }

  Future<void> _addPayment(List<Json> contractors) async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(
      context,
      title: s.t("addPayment"),
      fields: [
        nameField("contractor", s.t("contractorName"),
            [for (final c in contractors) strOf(c, ["name"])],
            required: true,
            defaultValue: widget.contractor == null
                ? null
                : strOf(widget.contractor!, ["name"])),
        FieldSpec("amount", s.t("amount"),
            type: FieldType.number, required: true),
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("kind", s.t("dataType"),
            type: FieldType.dropdown,
            defaultValue: "payment",
            options: [
              ("advance", s.t("advanceTaken")),
              ("payment", s.t("payments")),
              ("extra", s.t("extraPayment")),
            ]),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
    );
    if (values == null || !mounted) return;
    final name = strOf(values, ["contractor"]);
    Json? match;
    for (final c in contractors) {
      if (strOf(c, ["name"]) == name) match = c;
    }
    try {
      await Api.instance.create("khatapayments", {
        ...values,
        "type": widget.type,
        if (match != null) "contractorId": match["id"],
        if (match != null) "mobile": strOf(match, ["phone", "mobile"]),
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _khataOk(Json row) async {
    final s = AppScope.of(context).s;
    try {
      final res = await Api.instance.khataOk(widget.type,
          contractorId: row["contractorId"] ?? row["id"] ?? _contractorKey(row));
      if (!mounted) return;
      final message = strOf(res, ["message"], s.t("khataOkDone"));
      showSnack(context, message);
      final url = strOf(res, ["whatsappUrl", "whatsapp", "url"]);
      if (url.isNotEmpty) {
        await launchExternalUrl(url);
      } else if (strOf(row, ["mobile", "phone"]).isNotEmpty) {
        await launchExternalUrl(
            whatsappUrlFor(strOf(row, ["mobile", "phone"]), message));
      }
      _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  /// Contractor-wise rows: server summary when present, else computed
  /// from gates + payments on the phone.
  List<Json> _contractorRows(
      Json summary, List<Json> gates, List<Json> payments) {
    final fromServer = jsonListOf(
        summary["contractors"] ?? summary["byContractor"] ?? summary["rows"]);
    if (fromServer.isNotEmpty) return fromServer;
    final byKey = <String, Json>{};
    Json rowFor(Json j) => byKey.putIfAbsent(
          _contractorKey(j),
          () => {
            "contractor": strOf(j, ["contractor", "name"]),
            "contractorId": j["contractorId"],
            "mobile": strOf(j, ["mobile", "phone"]),
            "total": 0,
            "paid": 0,
            "advance": 0,
          },
        );
    for (final g in gates) {
      final r = rowFor(g);
      r["total"] = numOf(r, ["total"]) + _gateTotal(g);
      if (strOf(r, ["mobile"]).isEmpty) r["mobile"] = strOf(g, ["mobile"]);
    }
    for (final p in payments) {
      final r = rowFor(p);
      r["paid"] = numOf(r, ["paid"]) + numOf(p, ["amount"]);
      if (strOf(p, ["kind"]) == "advance") {
        r["advance"] = numOf(r, ["advance"]) + numOf(p, ["amount"]);
      }
    }
    return byKey.values.toList();
  }

  /// fix60 date-wise work: each date total + its gate numbers.
  List<(String, num, List<String>)> _perDate(List<Json> gates) {
    final map = <String, (num, List<String>)>{};
    for (final g in gates) {
      final rows = jsonListOf(g["dateRows"]);
      final entries = rows.isNotEmpty
          ? [for (final r in rows) (strOf(r, ["date"]), numOf(r, ["amount"]))]
          : [(strOf(g, ["date"]), _gateTotal(g))];
      for (final e in entries) {
        final cur = map[e.$1] ?? (0, <String>[]);
        final gateNos = cur.$2;
        final gn = fmtNum(numOf(g, ["gateNo"]));
        if (!gateNos.contains(gn)) gateNos.add(gn);
        map[e.$1] = (cur.$1 + e.$2, gateNos);
      }
    }
    final out = [for (final e in map.entries) (e.key, e.value.$1, e.value.$2)]
      ..sort((a, b) => b.$1.compareTo(a.$1));
    return out;
  }

  /// Paddy vs rice split at the top: daily work added by admin shows
  /// here automatically — work-wise / grade-wise / packing-size-wise.
  List<Widget> _labourSplit(dynamic s, List<Json> gates) {
    final paddyWorks = <String, (num, num)>{};
    final riceGrades = <String, (num, num)>{};
    final ricePacking = <String, (num, num)>{};
    var paddyTotal = 0.0, riceTotal = 0.0;
    void bump(Map<String, (num, num)> m, String k, Json i) {
      final cur = m[k] ?? (0, 0);
      m[k] = (cur.$1 + numOf(i, ["qty"]),
          cur.$2 + (numOf(i, ["amount"]) != 0
              ? numOf(i, ["amount"])
              : numOf(i, ["qty"]) * numOf(i, ["rate"])));
    }
    for (final g in gates) {
      for (final i in jsonListOf(g["items"])) {
        final amt = numOf(i, ["amount"]) != 0
            ? numOf(i, ["amount"])
            : numOf(i, ["qty"]) * numOf(i, ["rate"]);
        if (_itemCategory(i) == "rice") {
          riceTotal += amt;
          if (strOf(i, ["work"]) == "پیکنگ" || numOf(i, ["packSizeKg"]) > 0) {
            bump(ricePacking,
                "${fmtNum(numOf(i, ["packSizeKg"]))} کلو"
                "${strOf(i, ["bardanaType"]).isEmpty ? "" : " — ${strOf(i, ["bardanaType"])}"}",
                i);
          } else {
            bump(riceGrades,
                strOf(i, ["grade"]).isEmpty ? strOf(i, ["name"]) : strOf(i, ["grade"]), i);
          }
        } else {
          paddyTotal += amt;
          bump(paddyWorks,
              strOf(i, ["work"]).isEmpty ? strOf(i, ["name"]) : strOf(i, ["work"]), i);
        }
      }
    }
    Widget rows(Map<String, (num, num)> m, List<(String, num)> presets) =>
        Column(children: [
          for (final pr in presets)
            ListTile(
              dense: true,
              title: Text(pr.$1),
              subtitle: Text("${s.t("rate")}: ${fmtNum(pr.$2)}"),
              trailing: Text(
                  "${fmtNum((m[pr.$1] ?? (0, 0)).$1)} • ${fmtNum((m[pr.$1] ?? (0, 0)).$2)}",
                  style: const TextStyle(fontWeight: FontWeight.w800)),
            ),
          for (final e in m.entries)
            if (!presets.any((pr) => pr.$1 == e.key))
              ListTile(
                dense: true,
                title: Text(e.key),
                trailing: Text("${fmtNum(e.value.$1)} • ${fmtNum(e.value.$2)}",
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
        ]);
    return [
      const SizedBox(height: 12),
      Text(s.t("paddyRiceSeparate"),
          style: const TextStyle(color: AppColors.muted)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        ChoiceChip(
          label: Text("${s.t("paddyLabour")} • ${fmtNum(paddyTotal)}"),
          selected: _labourTab == "paddy",
          onSelected: (_) => setState(() => _labourTab = "paddy"),
        ),
        ChoiceChip(
          label: Text("${s.t("riceLabour")} • ${fmtNum(riceTotal)}"),
          selected: _labourTab == "rice",
          onSelected: (_) => setState(() => _labourTab = "rice"),
        ),
      ]),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: _labourTab == "paddy"
              ? rows(paddyWorks, AppConfigCache.rateList("paddyWork", _paddyWorkTypes))
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(s.t("grade"),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  rows(riceGrades, AppConfigCache.rateList("riceGrades", _riceGrades)),
                  const SizedBox(height: 8),
                  Text(s.t("packing"),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  rows(ricePacking,
                      [for (final z in AppConfigCache.packSizes(_ricePackSizes)) ("${fmtNum(z)} کلو", 12)]),
                ]),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final perm = khataPermission(widget.type);
    final canAdd = user?.can(perm, "add") ?? false;
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final data = snap.data;
        final gates = data?.gates ?? const <Json>[];
        final payments = data?.payments ?? const <Json>[];
        final summary = data?.summary ?? const <String, dynamic>{};
        final contractors = data?.contractors ?? const <Json>[];
        final total = numOf(summary, ["total", "totalAmount"]) != 0
            ? numOf(summary, ["total", "totalAmount"])
            : gates.fold<num>(0, (sum, g) => sum + _gateTotal(g));
        final paid = numOf(summary, ["paid", "totalPaid"]) != 0
            ? numOf(summary, ["paid", "totalPaid"])
            : payments.fold<num>(0, (sum, p) => sum + numOf(p, ["amount"]));
        final extra = numOf(summary, ["extra", "extraPayment"]) != 0
            ? numOf(summary, ["extra", "extraPayment"])
            : (paid > total ? paid - total : 0);
        final baqaya = numOf(summary, ["baqaya", "balance"]) != 0
            ? numOf(summary, ["baqaya", "balance"])
            : (total > paid ? total - paid : 0);
        final advance = numOf(summary, ["advance", "demand"]) != 0
            ? numOf(summary, ["advance", "demand"])
            : payments
                .where((p) => strOf(p, ["kind"]) == "advance")
                .fold<num>(0, (sum, p) => sum + numOf(p, ["amount"]));
        final rows = _contractorRows(summary, gates, payments);
        var paddyWorkTotal = 0.0, riceWorkTotal = 0.0;
        if (widget.type == "labour") {
          for (final g in gates) {
            for (final i in jsonListOf(g["items"])) {
              final amt = numOf(i, ["amount"]) != 0
                  ? numOf(i, ["amount"])
                  : numOf(i, ["qty"]) * numOf(i, ["rate"]);
              if (_itemCategory(i) == "rice") {
                riceWorkTotal += amt;
              } else {
                paddyWorkTotal += amt;
              }
            }
          }
        }
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(
                widget.contractor == null
                    ? khataTitle(context, widget.type)
                    : "${strOf(widget.contractor!, ["name"])} — ${s.t("contractorKhata")}",
                style: urduHeading(22)),
            if (widget.type == "misc") ...[
              const SizedBox(height: 4),
              Text(s.t("miscGoodsOnly"),
                  style: const TextStyle(color: AppColors.muted)),
            ],
            const SizedBox(height: 10),
            StatGrid(stats: _isMisc(widget.type)
                ? [
                    (s.t("grandTotal"), fmtNum(total)),
                    (s.t("totalGates"), fmtNum(gates.length)),
                    (s.t("items"),
                        fmtNum(gates.fold<num>(0,
                            (sum, g) => sum + jsonListOf(g["items"]).length))),
                    (s.t("gatePassNo"), fmtNum(_nextGateNo(gates))),
                  ]
                : widget.type == "labour"
                    ? [
                        // Main total on top, paddy/rice separate below.
                        (s.t("mainTotal"), fmtNum(total)),
                        (s.t("advanceTaken"), fmtNum(advance)),
                        (s.t("paddyWorkTotal"), fmtNum(paddyWorkTotal)),
                        (s.t("riceWorkTotal"), fmtNum(riceWorkTotal)),
                        (s.t("paidSoFar"), fmtNum(paid)),
                        (s.t("baqaya"), fmtNum(baqaya)),
                      ]
                    : [
                        (s.t("workDoneTillNow"), fmtNum(total)),
                        (s.t("advanceTaken"), fmtNum(advance)),
                        (s.t("paidSoFar"), fmtNum(paid)),
                        (s.t("baqaya"), fmtNum(baqaya)),
                      ]),
            if (widget.type == "kachra") ...[
              const SizedBox(height: 12),
              // Kachra: ONLY daily entry (item gone) + stock
              // remaining/gone. No advance/work/paid/baqaya boxes.
              Text(s.t("kachraDailyEntry"),
                  style: const TextStyle(color: AppColors.muted,
                      fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              FutureBuilder<Json>(
                future: _kachraStock,
                builder: (context, ks) {
                  final rows = ks.data == null
                      ? const <Json>[]
                      : jsonListOf(ks.data!["kachraStock"]);
                  if (rows.isEmpty) return const SizedBox.shrink();
                  return Card(child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(s.t("kachraStock"),
                            style: const TextStyle(fontSize: 16,
                                fontWeight: FontWeight.w800)),
                        const SizedBox(height: 8),
                        for (final r in rows)
                          Padding(padding: const EdgeInsets.symmetric(vertical: 3),
                            child: Row(children: [
                              Expanded(child: Text(
                                  "${strOf(r, ["variety"])} — ${strOf(r, ["grade"])}",
                                  style: const TextStyle(fontWeight: FontWeight.w700))),
                              Text("${s.t("kachraRemaining")}: ${fmtNum(numOf(r, ["remainingBags"]))} ${s.t("bags")}  •  "
                                  "${s.t("kachraGone")}: ${fmtNum(numOf(r, ["nikasiBags"]))} ${s.t("bags")}"),
                            ])),
                      ]),
                  ));
                },
              ),
            ],
            if (widget.type == "bardana") ...[
              const SizedBox(height: 12),
              Builder(builder: (context) {
                // Bardana repair (Shan): repaired so far, which/how
                // many bags, and how much chhanti (sorting) done.
                final byName = <String, num>{};
                num repaired = 0, chhanti = 0;
                for (final g in gates) {
                  for (final i in jsonListOf(g["items"])) {
                    final name = strOf(i, ["name", "work"], "—");
                    final qty = numOf(i, ["qty", "quantity", "bags"]);
                    byName[name] = (byName[name] ?? 0) + qty;
                    if (name.contains("چھانٹی")) {
                      chhanti += qty;
                    } else if (name.contains("مرمت")) {
                      repaired += qty;
                    }
                  }
                }
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text("باردانہ مرمت — اب تک کا خلاصہ",
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.w800)),
                          const SizedBox(height: 8),
                          Wrap(spacing: 10, runSpacing: 10, children: [
                            StatCard(
                                label: "مرمت ہوئی (بوری)",
                                value: fmtNum(repaired)),
                            StatCard(
                                label: "چھانٹی ہوئی (بوری)",
                                value: fmtNum(chhanti)),
                          ]),
                          const SizedBox(height: 8),
                          for (final e in byName.entries)
                            Padding(
                              padding:
                                  const EdgeInsets.symmetric(vertical: 3),
                              child: Row(children: [
                                Expanded(
                                    child: Text(e.key,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.w700))),
                                Text("${fmtNum(e.value)} بوری"),
                              ]),
                            ),
                        ]),
                  ),
                );
              }),
            ],
            if (widget.type == "petrol" &&
                summary["petrol"] is Map) ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                          "${s.t("vehicleWise")} — ${s.t("totalLitres")}: ${fmtNum(numOf(Map<String, dynamic>.from(summary["petrol"] as Map), ["totalLitres"]))}",
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      for (final v in jsonListOf((summary["petrol"]
                          as Map)["byVehicle"]))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Row(children: [
                            Expanded(
                                child: Text(strOf(v, ["vehicle"], "—"),
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700))),
                            Text(
                                "${fmtNum(numOf(v, ["litres"]))} ${s.t("litres")}  •  ${fmtNum(numOf(v, ["amount"]))}"),
                          ]),
                        ),
                      const Divider(),
                      Text(s.t("bardanaUsedDetail"),
                          style: const TextStyle(fontWeight: FontWeight.w800)),
                      for (final r in jsonListOf(summary["bardanaStock"]))
                        for (final u in jsonListOf(r["usedDetail"]))
                          Text("${strOf(u, ["date"])} • ${strOf(u, ["variety"])} "
                              "${strOf(u, ["riceType"])} • "
                              "${fmtNum(numOf(u, ["bags"]))} ${s.t("bags")} "
                              "(${fmtNum(numOf(u, ["sizeKg"]))} kg ${strOf(u, ["brand"])}) — "
                              "${strOf(u, ["note"])}"),
                    ],
                  ),
                ),
              ),
            ],
            if (widget.type == "bardanaArrival") ...[
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.t("bardanaStock"),
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w800)),
                      const SizedBox(height: 6),
                      for (final r in jsonListOf(summary["bardanaBySize"]))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                              "کل ${fmtNum(numOf(r, ["sizeKg"]))} کلو: آمد ${fmtNum(numOf(r, ["arrived"]))} • پیکنگ میں لگا ${fmtNum(numOf(r, ["used"]))} • باقی ${fmtNum(numOf(r, ["remaining"]))}",
                              style: const TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      const Divider(),
                      for (final r in jsonListOf(summary["bardanaStock"]))
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(children: [
                            if (strOf(r, ["image"]).isNotEmpty) ...[
                              SizedBox(
                                  width: 54,
                                  child: dataUriImage(strOf(r, ["image"]),
                                      height: 54)),
                              const SizedBox(width: 8),
                            ],
                            Expanded(
                              child: Text(
                                  "${fmtNum(numOf(r, ["sizeKg"]))} ${s.t("kg")} — ${strOf(r, ["brand"])} ${strOf(r, ["bardanaType"])}",
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w700)),
                            ),
                            Text(
                                "${s.t("newBardana")} ${fmtNum(numOf(r, ["arrived"]))} • ${s.t("repairedBardana")} ${fmtNum(numOf(r, ["repaired"]))} • ${s.t("nikasiBardana")} ${fmtNum(numOf(r, ["nikasi"]))} • ${s.t("usedInPacking")} ${fmtNum(numOf(r, ["used"]))} • ${s.t("remainingBardana")} ${fmtNum(numOf(r, ["remaining"]))}"),
                          ]),
                        ),
                    ],
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            Card(
              color: AppColors.deep,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(children: [
                  Expanded(
                    child: Text(s.t("autoNextGate"),
                        style: const TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w700)),
                  ),
                  Text(fmtNum(_nextGateNo(gates)),
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 32,
                          height: 1.1,
                          fontWeight: FontWeight.w900)),
                  const SizedBox(width: 8),
                  const Icon(Icons.lock_outline,
                      color: AppColors.gold, size: 20),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            if (canAdd)
              Wrap(spacing: 10, runSpacing: 10, children: [
                NewEntryButton(
                  label:
                      "+ ${s.t(_isMisc(widget.type) ? "addMiscGate" : "addGate")}",
                  onPressed: () => _addGate(gates, contractors),
                ),
                if (!_isMisc(widget.type))
                  OutlinedButton.icon(
                    onPressed: () => _addPayment(contractors),
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: Text(s.t("addPayment")),
                  ),
                if (widget.contractor != null)
                  OutlinedButton.icon(
                    onPressed: () => printShareText(
                      "contractor-khata.txt",
                      [
                        "Al Ittefaq Rice Mill — ${strOf(widget.contractor!, ["name"])} ${s.t("contractorKhata")}",
                        for (final g in gates)
                          khataGateText(s, widget.type, g, paid: paid),
                        "${s.t("grandTotal")}: ${fmtNum(total)}",
                        "${s.t("paidSoFar")}: ${fmtNum(paid)}",
                        "${s.t("extraPayment")}: ${fmtNum(extra)}",
                        "${s.t("baqaya")}: ${fmtNum(baqaya)}",
                      ].join("\n"),
                    ),
                    icon: const Icon(Icons.print_outlined, size: 18),
                    label: Text(s.t("printShare")),
                  ),
              ]),
            if (widget.type == "labour") ..._labourSplit(s, gates),
            if (!_isMisc(widget.type) && gates.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(s.t("dateWiseWork"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(children: [
                    for (final e in _perDate(gates))
                      detailLine(
                          "${e.$1}  •  ${s.t(_gateLabelKey(widget.type))} ${e.$3.join(", ")}",
                          fmtNum(e.$2)),
                  ]),
                ),
              ),
            ],
            const SizedBox(height: 16),
            Text(s.t("gateKhata"),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (data != null && gates.isEmpty) const EmptyState(),
            // Closed gate boxes — tap opens the gate detail page.
            for (final g in gates)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    onTap: () async {
                      final changed = await pushAppPage<bool>(
                        context,
                        "${s.t(_gateLabelKey(widget.type))} ${fmtNum(numOf(g, ["gateNo"]))}",
                        KhataGateDetail(
                          type: widget.type,
                          gate: g,
                          allGates: gates,
                          payments: payments,
                          contractors: contractors,
                          nextGateNo: _nextGateNo(gates),
                        ),
                      );
                      if (changed == true && mounted) _reload();
                    },
                    leading: CircleAvatar(
                      backgroundColor: AppColors.mint,
                      foregroundColor: AppColors.green,
                      child: Text(fmtNum(numOf(g, ["gateNo"])),
                          style: const TextStyle(fontWeight: FontWeight.w900)),
                    ),
                    title: Text(
                      [
                        "${s.t(_gateLabelKey(widget.type))} ${fmtNum(numOf(g, ["gateNo"]))}",
                        if (!_isMisc(widget.type) &&
                            strOf(g, ["contractor"]).isNotEmpty)
                          strOf(g, ["contractor"]),
                        if (_isMisc(widget.type) &&
                            jsonListOf(g["items"]).isNotEmpty)
                          jsonListOf(g["items"])
                              .map((i) => strOf(i, ["name"]))
                              .where((n) => n.isNotEmpty)
                              .take(3)
                              .join(", "),
                      ].join(" — "),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    subtitle: Text([
                      _periodOf(g),
                      if (g["billOk"] == true) "✓ ${s.t("billOkDone")}",
                      "${jsonListOf(g["items"]).length} ${s.t("items")}",
                      if (jsonListOf(g["dateRows"]).isNotEmpty)
                        "${jsonListOf(g["dateRows"]).length} ${s.t("date")}",
                      "${s.t("grandTotal")}: ${fmtNum(_gateTotal(g))}",
                    ].where((e) => e.trim().isNotEmpty).join("  •  ")),
                    trailing: const Icon(Icons.lock_outline,
                        color: AppColors.gold, size: 20),
                  ),
                ),
              ),
            if (!_isMisc(widget.type) && rows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t("contractorSummary"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                strOf(r, ["contractor", "name"], "—"),
                                style: const TextStyle(
                                    fontSize: 17, fontWeight: FontWeight.w800)),
                            const SizedBox(height: 6),
                            detailLine(s.t("workDoneTillNow"),
                                fmtNum(numOf(r, ["total", "totalAmount"]))),
                            detailLine(s.t("advanceTaken"),
                                fmtNum(numOf(r, ["advance", "demand"]))),
                            detailLine(s.t("paidSoFar"),
                                fmtNum(numOf(r, ["paid", "totalPaid"]))),
                            detailLine(
                                s.t("extraPayment"),
                                fmtNum(numOf(r, ["extra", "extraPayment"]) != 0
                                    ? numOf(r, ["extra", "extraPayment"])
                                    : (numOf(r, ["paid"]) >
                                            numOf(r, ["total"])
                                        ? numOf(r, ["paid"]) -
                                            numOf(r, ["total"])
                                        : 0))),
                            detailLine(
                                s.t("baqaya"),
                                fmtNum(numOf(r, ["baqaya", "balance"]) != 0
                                    ? numOf(r, ["baqaya", "balance"])
                                    : (numOf(r, ["total"]) >
                                            numOf(r, ["paid"])
                                        ? numOf(r, ["total"]) -
                                            numOf(r, ["paid"])
                                        : 0)),
                                bold: true),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, runSpacing: 8, children: [
                              FilledButton.icon(
                                onPressed: () => _khataOk(r),
                                icon: const Icon(Icons.check_circle_outline,
                                    size: 18),
                                label: Text(s.t("khataOk")),
                              ),
                              if (strOf(r, ["mobile", "phone"]).isNotEmpty)
                                OutlinedButton.icon(
                                  onPressed: () => launchExternalUrl(
                                      whatsappUrlFor(
                                          strOf(r, ["mobile", "phone"]))),
                                  icon: const Icon(Icons.chat_outlined,
                                      size: 18),
                                  label: Text(s.t("whatsapp")),
                                ),
                            ]),
                          ]),
                    ),
                  ),
                ),
            ],
            if (!_isMisc(widget.type) && payments.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t("payments"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final p in payments)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.payments_outlined,
                          color: AppColors.green),
                      title: Text(strOf(p, ["contractor", "name"], "—"),
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      subtitle: Text([
                        strOf(p, ["date"]),
                        if (strOf(p, ["kind"]) == "advance")
                          s.t("advanceTaken"),
                        if (strOf(p, ["kind"]) == "extra")
                          s.t("extraPayment"),
                        strOf(p, ["note"]),
                      ].where((e) => e.trim().isNotEmpty).join("  •  ")),
                      trailing: Text(fmtNum(numOf(p, ["amount"])),
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                    ),
                  ),
                ),
            ],
          ]),
        );
      },
    );
  }
}

/// fix60 bill period: one day, or many dates in one gate.
String _periodOf(Json g) {
  final from = strOf(g, ["dateFrom"], strOf(g, ["date"]));
  final to = strOf(g, ["dateTo"], strOf(g, ["date"]));
  return from.isNotEmpty && to.isNotEmpty && from != to
      ? "$from تا $to"
      : strOf(g, ["date"]);
}

/// Plain-text khata for print / share / WhatsApp.
String khataGateText(Strings s, String type, Json gate,
    {num paid = 0}) {
  final buf = StringBuffer()
    ..writeln("Al Ittefaq Rice Mill — ${s.t(khataTitleKey(type))}")
    ..writeln(
        "${s.t(_gateLabelKey(type))}: ${fmtNum(numOf(gate, ["gateNo"]))}  •  ${s.t("date")}: ${_periodOf(gate)}");
  if (gate["billOk"] == true) buf.writeln(s.t("billOkDone"));
  if (!_isMisc(type)) {
    buf.writeln("${s.t("contractorName")}: ${strOf(gate, ["contractor"])}");
  }
  if (!_isMisc(type) && strOf(gate, ["mobile"]).isNotEmpty) {
    buf.writeln("${s.t("mobileNumber")}: ${strOf(gate, ["mobile"])}");
  }
  for (final i in jsonListOf(gate["items"])) {
    buf.writeln(
        "• ${strOf(i, ["name"])} — ${fmtNum(numOf(i, ["qty", "quantity"]))} ${strOf(i, ["unit"])} x ${fmtNum(numOf(i, ["rate"]))} = ${fmtNum(numOf(i, ["amount"]))}");
  }
  for (final r in jsonListOf(gate["dateRows"])) {
    buf.writeln(
        "• ${strOf(r, ["date"])} — ${fmtNum(numOf(r, ["workers"]))} ${s.t("workers")} x ${fmtNum(numOf(r, ["rate"]))} = ${fmtNum(numOf(r, ["amount"]))}");
  }
  final total = _gateTotal(gate);
  buf.writeln("${s.t("grandTotal")}: ${fmtNum(total)}");
  if (!_isMisc(type)) {
    buf
      ..writeln("${s.t("paidSoFar")}: ${fmtNum(paid)}")
      ..writeln(
          "${s.t("extraPayment")}: ${fmtNum(paid > total ? paid - total : 0)}")
      ..writeln("${s.t("baqaya")}: ${fmtNum(total > paid ? total - paid : 0)}");
  }
  if (strOf(gate, ["note"]).isNotEmpty) {
    buf.writeln("${s.t("note")}: ${strOf(gate, ["note"])}");
  }
  return buf.toString();
}

/// One gate's full page: items, date rows, payments, extra/baqaya,
/// print/share text, WhatsApp, khata-ok, edit/delete (permission).
class KhataGateDetail extends StatelessWidget {
  const KhataGateDetail({
    super.key,
    required this.type,
    required this.gate,
    required this.allGates,
    required this.payments,
    required this.contractors,
    required this.nextGateNo,
  });
  final String type;
  final Json gate;
  final List<Json> allGates;
  final List<Json> payments;
  final List<Json> contractors;
  final int nextGateNo;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final perm = khataPermission(type);
    final canEdit = user?.can(perm, "edit") ?? false;
    final canDelete = user?.can(perm, "delete") ?? false;
    final key = _contractorKey(gate);
    final myPayments =
        payments.where((p) => _contractorKey(p) == key).toList();
    final paidAll =
        myPayments.fold<num>(0, (sum, p) => sum + numOf(p, ["amount"]));
    final totalAll = allGates
        .where((g) => _contractorKey(g) == key)
        .fold<num>(0, (sum, g) => sum + _gateTotal(g));
    final advanceAll = myPayments
        .where((p) => strOf(p, ["kind"]) == "advance")
        .fold<num>(0, (sum, p) => sum + numOf(p, ["amount"]));
    final text = khataGateText(s, type, gate, paid: paidAll);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(
          _isMisc(type)
              ? "${s.t("gatePassNo")} ${fmtNum(numOf(gate, ["gateNo"]))}"
              : "${s.t("gateNo")} ${fmtNum(numOf(gate, ["gateNo"]))} — ${strOf(gate, ["contractor"], "—")}",
          style: urduHeading(22)),
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            detailLine(s.t("date"), _periodOf(gate)),
            if (gate["billOk"] == true)
              detailLine(s.t("billOk"), "✓", bold: true),
            if (!_isMisc(type))
              detailLine(
                  s.t("mobileNumber"), strOf(gate, ["mobile", "phone"])),
            const Divider(height: 22),
            for (final i in jsonListOf(gate["items"]))
              detailLine(
                "${strOf(i, ["name"], "—")} — ${fmtNum(numOf(i, ["qty", "quantity"]))} ${strOf(i, ["unit"])} x ${fmtNum(numOf(i, ["rate"]))}",
                fmtNum(numOf(i, ["amount"]) != 0
                    ? numOf(i, ["amount"])
                    : numOf(i, ["qty", "quantity"]) * numOf(i, ["rate"])),
              ),
            for (final r in jsonListOf(gate["dateRows"]))
              detailLine(
                "${strOf(r, ["date"])} — ${fmtNum(numOf(r, ["workers"]))} ${s.t("workers")} x ${fmtNum(numOf(r, ["rate"]))}",
                fmtNum(numOf(r, ["amount"]) != 0
                    ? numOf(r, ["amount"])
                    : numOf(r, ["workers"]) * numOf(r, ["rate"])),
              ),
            const Divider(height: 22),
            detailLine(s.t("grandTotal"), fmtNum(_gateTotal(gate)),
                bold: true),
            if (!_isMisc(type)) ...[
              detailLine(s.t("workDoneTillNow"), fmtNum(totalAll)),
              detailLine(s.t("advanceTaken"), fmtNum(advanceAll)),
              detailLine(s.t("paidSoFar"), fmtNum(paidAll)),
              detailLine(s.t("extraPayment"),
                  fmtNum(paidAll > totalAll ? paidAll - totalAll : 0)),
              detailLine(s.t("baqaya"),
                  fmtNum(totalAll > paidAll ? totalAll - paidAll : 0),
                  bold: true),
            ],
            if (strOf(gate, ["note"]).isNotEmpty)
              detailLine(s.t("note"), strOf(gate, ["note"])),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (!_isMisc(type))
          FilledButton.icon(
            onPressed: () async {
              // fix60: bill OK, then print / share / WhatsApp options.
              var billText = text;
              try {
                final res = await Api.instance.khataGateOk(type, gate["id"]);
                billText = strOf(res, ["billText"], text);
                if (context.mounted) showSnack(context, s.t("billOkDone"));
              } catch (e) {
                if (context.mounted) showSnack(context, "$e");
                return;
              }
              if (!context.mounted) return;
              await showModalBottomSheet<void>(
                context: context,
                builder: (c) => SafeArea(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    ListTile(
                      leading: const Icon(Icons.print_outlined),
                      title: Text(s.t("printBill")),
                      onTap: () {
                        Navigator.pop(c);
                        printShareText(
                            "khata-$type-bill-${numOf(gate, ["gateNo"]).toInt()}.txt",
                            billText);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.share_outlined),
                      title: Text(s.t("shareText")),
                      onTap: () {
                        Navigator.pop(c);
                        sharePlainText(billText);
                      },
                    ),
                    ListTile(
                      leading: const Icon(Icons.chat_outlined),
                      title: Text(s.t("whatsapp")),
                      onTap: () {
                        Navigator.pop(c);
                        launchExternalUrl(strOf(gate, ["mobile"]).isNotEmpty
                            ? whatsappUrlFor(strOf(gate, ["mobile"]), billText)
                            : "https://wa.me/?text=${Uri.encodeComponent(billText)}");
                      },
                    ),
                  ]),
                ),
              );
            },
            icon: const Icon(Icons.check_circle, size: 18),
            label: Text(s.t("billOk")),
          ),
        if (!_isMisc(type))
          FilledButton.icon(
            onPressed: () async {
              try {
                final res = await Api.instance.khataOk(type,
                  contractorId: gate["contractorId"] ?? key);
              if (!context.mounted) return;
              final message = strOf(res, ["message"], s.t("khataOkDone"));
              showSnack(context, message);
              final url = strOf(res, ["whatsappUrl", "whatsapp", "url"]);
              if (url.isNotEmpty) {
                await launchExternalUrl(url);
              } else if (strOf(gate, ["mobile"]).isNotEmpty) {
                await launchExternalUrl(
                    whatsappUrlFor(strOf(gate, ["mobile"]), message));
              }
            } catch (e) {
              if (context.mounted) showSnack(context, "$e");
            }
          },
          icon: const Icon(Icons.check_circle_outline, size: 18),
          label: Text(s.t("khataOk")),
        ),
        OutlinedButton.icon(
          onPressed: () => printShareText(
              "khata-$type-gate-${numOf(gate, ["gateNo"]).toInt()}.txt", text),
          icon: const Icon(Icons.print_outlined, size: 18),
          label: Text(s.t("printShare")),
        ),
        OutlinedButton.icon(
          onPressed: () => sharePlainText(text),
          icon: const Icon(Icons.share_outlined, size: 18),
          label: Text(s.t("shareText")),
        ),
        if (_isMisc(type))
          OutlinedButton.icon(
            onPressed: () => launchExternalUrl(
                "https://wa.me/?text=${Uri.encodeComponent(text)}"),
            icon: const Icon(Icons.chat_outlined, size: 18),
            label: Text(s.t("whatsapp")),
          )
        else if (strOf(gate, ["mobile"]).isNotEmpty)
          OutlinedButton.icon(
            onPressed: () => launchExternalUrl(
                whatsappUrlFor(strOf(gate, ["mobile"]), text)),
            icon: const Icon(Icons.chat_outlined, size: 18),
            label: Text(s.t("whatsapp")),
          ),
        if (canEdit)
          OutlinedButton.icon(
            onPressed: () async {
              final saved = await pushAppPage<Json>(
                context,
                s.t("edit"),
                KhataGateForm(
                  type: type,
                  initial: gate,
                  nextGateNo: nextGateNo,
                  contractors: contractors,
                ),
              );
              if (saved != null && context.mounted) {
                Navigator.pop(context, true);
              }
            },
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(s.t("edit")),
          ),
        if (canDelete)
          OutlinedButton.icon(
            onPressed: () async {
              if (!await confirmDialog(context, s.t("confirmDelete")) ||
                  !context.mounted) {
                return;
              }
              try {
                await Api.instance.remove("khatagates", "${gate["id"]}");
                if (context.mounted) Navigator.pop(context, true);
              } catch (e) {
                if (context.mounted) showSnack(context, "$e");
              }
            },
            icon: const Icon(Icons.delete_outline,
                size: 18, color: AppColors.red),
            label: Text(s.t("delete"),
                style: const TextStyle(color: AppColors.red)),
          ),
      ]),
      if (!_isMisc(type) && myPayments.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(s.t("payments"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (final p in myPayments)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Card(
              child: ListTile(
                leading: const Icon(Icons.payments_outlined,
                    color: AppColors.green),
                title: Text(fmtNum(numOf(p, ["amount"])),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text([
                  strOf(p, ["date"]),
                  if (strOf(p, ["kind"]) == "advance") s.t("advanceTaken"),
                  if (strOf(p, ["kind"]) == "extra") s.t("extraPayment"),
                  strOf(p, ["note"]),
                ].where((e) => e.trim().isNotEmpty).join("  •  ")),
              ),
            ),
          ),
      ],
    ]);
  }
}

class _ItemRow {
  _ItemRow({String name = "", String qty = "", String unit = "",
      String rate = "", String amount = "", this.category = "paddy",
      String work = "", String grade = "", String packSize = "",
      String bardana = "", String variety = "", String riceType = "",
      String vehicle = "", String parchiNo = "", String brand = "",
      String sizeKg = "", this.image = ""})
      : name = TextEditingController(text: name),
        qty = TextEditingController(text: qty),
        unit = TextEditingController(text: unit),
        rate = TextEditingController(text: rate),
        amount = TextEditingController(text: amount),
        work = TextEditingController(text: work),
        grade = TextEditingController(text: grade),
        packSize = TextEditingController(text: packSize),
        bardana = TextEditingController(text: bardana),
        variety = TextEditingController(text: variety),
        riceType = TextEditingController(text: riceType),
        vehicle = TextEditingController(text: vehicle),
        parchiNo = TextEditingController(text: parchiNo),
        brand = TextEditingController(text: brand),
        sizeKg = TextEditingController(text: sizeKg);
  final TextEditingController name;
  final TextEditingController qty;
  final TextEditingController unit;
  final TextEditingController rate;
  final TextEditingController amount;
  String category; // paddy | rice (labour khata)
  final TextEditingController work;
  final TextEditingController grade;
  final TextEditingController packSize;
  final TextEditingController bardana;
  final TextEditingController variety;
  final TextEditingController riceType;
  final TextEditingController vehicle; // petrol
  final TextEditingController parchiNo; // petrol
  final TextEditingController brand; // bardana arrival
  final TextEditingController sizeKg; // bardana arrival
  String image; // bardana picture (data URI)
  bool amountManual = false;
  void dispose() {
    name.dispose();
    qty.dispose();
    unit.dispose();
    rate.dispose();
    amount.dispose();
    work.dispose();
    grade.dispose();
    packSize.dispose();
    bardana.dispose();
    variety.dispose();
    riceType.dispose();
    vehicle.dispose();
    parchiNo.dispose();
    brand.dispose();
    sizeKg.dispose();
  }
}

class _DayRow {
  _DayRow({String date = "", String workers = "", String rate = "",
      String amount = ""})
      : date = TextEditingController(text: date),
        workers = TextEditingController(text: workers),
        rate = TextEditingController(text: rate),
        amount = TextEditingController(text: amount);
  final TextEditingController date;
  final TextEditingController workers;
  final TextEditingController rate;
  final TextEditingController amount;
  bool amountManual = false;
  void dispose() {
    date.dispose();
    workers.dispose();
    rate.dispose();
    amount.dispose();
  }
}

/// Add/edit one khata gate. Gate number is automatic (next shown);
/// gateNo/date fields are editable only for the main admin.
class KhataGateForm extends StatefulWidget {
  const KhataGateForm({
    super.key,
    required this.type,
    required this.nextGateNo,
    this.initial,
    this.contractors = const [],
    this.fixedContractor,
  });
  final String type;
  final int nextGateNo;
  final Json? initial;
  final List<Json> contractors;

  /// Contractor's own khata: name/mobile prefilled and locked to him.
  final Json? fixedContractor;
  @override
  State<KhataGateForm> createState() => _KhataGateFormState();
}

class _KhataGateFormState extends State<KhataGateForm> {
  final _contractor = TextEditingController();
  final _mobile = TextEditingController();
  final _note = TextEditingController();
  final _gateNo = TextEditingController();
  final _date = TextEditingController();
  final _dateFrom = TextEditingController();
  final _dateTo = TextEditingController();
  final List<_ItemRow> _items = [];
  final List<_DayRow> _days = [];
  Object? _contractorId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    _date.text = init == null ? todayIso() : strOf(init, ["date"], todayIso());
    _dateFrom.text = init == null ? "" : strOf(init, ["dateFrom"]);
    _dateTo.text = init == null ? "" : strOf(init, ["dateTo"]);
    _gateNo.text = init == null
        ? "${widget.nextGateNo}"
        : fmtNum(numOf(init, ["gateNo"]));
    if (init != null) {
      _contractor.text = strOf(init, ["contractor"]);
      _contractorId = init["contractorId"];
      _mobile.text = strOf(init, ["mobile", "phone"]);
      _note.text = strOf(init, ["note"]);
      for (final i in jsonListOf(init["items"])) {
        _items.add(_ItemRow(
          name: strOf(i, ["name"]),
          qty: numOf(i, ["qty", "quantity"]) == 0
              ? ""
              : fmtNum(numOf(i, ["qty", "quantity"])),
          unit: strOf(i, ["unit"]),
          rate: numOf(i, ["rate"]) == 0 ? "" : fmtNum(numOf(i, ["rate"])),
          amount:
              numOf(i, ["amount"]) == 0 ? "" : fmtNum(numOf(i, ["amount"])),
          category: _itemCategory(i),
          work: strOf(i, ["work"]),
          grade: strOf(i, ["grade"]),
          packSize: numOf(i, ["packSizeKg"]) == 0
              ? ""
              : fmtNum(numOf(i, ["packSizeKg"])),
          bardana: strOf(i, ["bardanaType"]),
          variety: strOf(i, ["variety"]),
          riceType: strOf(i, ["riceType"]),
        ));
      }
      for (final r in jsonListOf(init["dateRows"])) {
        _days.add(_DayRow(
          date: strOf(r, ["date"], todayIso()),
          workers: numOf(r, ["workers"]) == 0
              ? ""
              : fmtNum(numOf(r, ["workers"])),
          rate: numOf(r, ["rate"]) == 0 ? "" : fmtNum(numOf(r, ["rate"])),
          amount:
              numOf(r, ["amount"]) == 0 ? "" : fmtNum(numOf(r, ["amount"])),
        ));
      }
    }
    if (widget.fixedContractor != null && init == null) {
      _contractor.text = strOf(widget.fixedContractor!, ["name"]);
      _contractorId = widget.fixedContractor!["id"];
      _mobile.text = strOf(widget.fixedContractor!, ["phone", "mobile"]);
    }
    if (_items.isEmpty && widget.type == "labour" && init == null) {
      // Daily work presets: paddy work + rice grade bharai + packing
      // sizes, rate in front of each; admin fills qty (today's paddy
      // arrived goes in unloading qty), zero-qty rows are not saved.
      for (final w in AppConfigCache.rateList("paddyWork", _paddyWorkTypes)) {
        _items.add(_ItemRow(
            name: "دھان — ${w.$1}", rate: "${w.$2}",
            category: "paddy", work: w.$1));
      }
      for (final g in AppConfigCache.rateList("riceGrades", _riceGrades)) {
        _items.add(_ItemRow(
            name: "چاول بھرائی — ${g.$1}", rate: "${g.$2}",
            category: "rice", work: "بھرائی", grade: g.$1));
      }
      for (final z in AppConfigCache.packSizes(_ricePackSizes)) {
        _items.add(_ItemRow(
            name: "چاول پیکنگ — $z کلو", rate: "12",
            category: "rice", work: "پیکنگ", packSize: "$z",
            bardana: "سادہ باردانہ"));
      }
      _items.add(_ItemRow(
          name: "چاول پیکنگ — دیگر سائز", rate: "12",
          category: "rice", work: "پیکنگ", bardana: "سادہ باردانہ"));
      // لیبر کھاتہ: سارا ٹھیکیدار نظام اندر — کام منتخب کریں
      // (دھان/چاول/پھک/کچرہ/پیکنگ/لوڈ/ان لوڈ/باردانہ)۔
      // ٹھیکیدار بدلیں تو یہی قسمیں نئے ٹھیکیدار کے اندر آتی ہیں۔
      for (final w in const [
        ("لوڈنگ", 20), ("پھک — لوڈنگ", 15), ("کچرہ — لوڈنگ", 15),
        ("باردانہ مرمت", 15), ("بوری چھانٹی", 8), ("تھیلا مرمت", 10),
      ]) {
        _items.add(_ItemRow(
            name: w.$1, rate: "${w.$2}", category: "rice", work: w.$1));
      }
    }
    if (_items.isEmpty) _items.add(_ItemRow());
    if (widget.type == "dailymazdoori" && _days.isEmpty) {
      _days.add(_DayRow(date: todayIso()));
    }
  }

  @override
  void dispose() {
    _contractor.dispose();
    _mobile.dispose();
    _note.dispose();
    _gateNo.dispose();
    _date.dispose();
    _dateFrom.dispose();
    _dateTo.dispose();
    for (final r in _items) {
      r.dispose();
    }
    for (final r in _days) {
      r.dispose();
    }
    super.dispose();
  }

  num _num(TextEditingController c) => num.tryParse(c.text.trim()) ?? 0;

  num get _total =>
      _items.fold<num>(0, (sum, r) => sum + _num(r.amount)) +
      _days.fold<num>(0, (sum, r) => sum + _num(r.amount));

  void _syncItem(_ItemRow r) {
    if (!r.amountManual) {
      final a = _num(r.qty) * _num(r.rate);
      r.amount.text = a == 0 ? "" : fmtNum(a);
    }
    setState(() {});
  }

  void _syncDay(_DayRow r) {
    if (!r.amountManual) {
      final a = _num(r.workers) * _num(r.rate);
      r.amount.text = a == 0 ? "" : fmtNum(a);
    }
    setState(() {});
  }

  Future<void> _pickDate(TextEditingController c) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(c.text) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => c.text = isoOf(picked));
  }

  /// Item search (GET /api/item-search?q=) to fill an item name.
  Future<void> _pickItem(_ItemRow row) async {
    final s = AppScope.of(context).s;
    final query = TextEditingController(text: row.name.text);
    List<Json> results = const [];
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setLocal) => AlertDialog(
          title: Text(s.t("globalSearch")),
          content: SizedBox(
            width: double.maxFinite,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: query,
                    decoration:
                        InputDecoration(hintText: s.t("itemSearchHint")),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.search),
                  onPressed: () async {
                    try {
                      final found =
                          await Api.instance.itemSearch(query.text);
                      setLocal(() => results = found);
                    } catch (_) {
                      setLocal(() => results = const []);
                    }
                  },
                ),
              ]),
              const SizedBox(height: 8),
              Flexible(
                child: results.isEmpty
                    ? Text(s.t("noSearchResults"),
                        style: const TextStyle(color: AppColors.muted))
                    : ListView.builder(
                        shrinkWrap: true,
                        itemCount: results.length,
                        itemBuilder: (c, i) {
                          final r = results[i];
                          final name = strOf(
                              r, ["name", "item", "title", "variety"], "—");
                          return ListTile(
                            dense: true,
                            title: Text(name),
                            subtitle: Text(strOf(
                                r, ["subtitle", "module", "type"])),
                            onTap: () => Navigator.pop(c, name),
                          );
                        },
                      ),
              ),
            ]),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c),
                child: Text(s.t("cancel"))),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => row.name.text = picked);
  }

  Future<void> _save(bool isAdmin) async {
    final s = AppScope.of(context).s;
    if (_isMisc(widget.type)) {
      if (_items.every((r) => r.name.text.trim().isEmpty)) {
        showSnack(context, "${s.t("itemName")}: ${s.t("required")}");
        return;
      }
    } else if (_contractor.text.trim().isEmpty) {
      showSnack(context, "${s.t("contractorName")}: ${s.t("required")}");
      return;
    }
    setState(() => _saving = true);
    try {
      final payload = <String, dynamic>{
        "type": widget.type,
        // Gate number/date: automatic for everyone; only the main
        // admin's typed values are sent as overrides.
        if (isAdmin && num.tryParse(_gateNo.text.trim()) != null)
          "gateNo": num.tryParse(_gateNo.text.trim()),
        "date": _date.text.trim().isEmpty ? todayIso() : _date.text.trim(),
        if (_dateFrom.text.trim().isNotEmpty)
          "dateFrom": _dateFrom.text.trim(),
        if (_dateTo.text.trim().isNotEmpty) "dateTo": _dateTo.text.trim(),
        if (!_isMisc(widget.type)) "contractor": _contractor.text.trim(),
        if (!_isMisc(widget.type) && _contractorId != null)
          "contractorId": _contractorId,
        if (!_isMisc(widget.type)) "mobile": _mobile.text.trim(),
        "items": [
          for (final r in _items)
            if (r.name.text.trim().isNotEmpty &&
                (widget.type != "labour" || _num(r.qty) > 0))
              {
                "name": r.name.text.trim(),
                "qty": _num(r.qty),
                "unit": r.unit.text.trim(),
                "rate": _num(r.rate),
                "amount": _num(r.amount),
                if (widget.type == "labour") "category": r.category,
                if (widget.type == "labour") "work": r.work.text.trim(),
                if (widget.type == "labour") "grade": r.grade.text.trim(),
                if (widget.type == "labour" && _num(r.packSize) > 0)
                  "packSizeKg": _num(r.packSize),
                if (widget.type == "labour")
                  "bardanaType": r.bardana.text.trim(),
                if (widget.type == "labour")
                  "variety": r.variety.text.trim(),
                if (widget.type == "labour")
                  "riceType": r.riceType.text.trim(),
                if (widget.type == "petrol")
                  "vehicle": r.vehicle.text.trim(),
                if (widget.type == "petrol")
                  "parchiNo": r.parchiNo.text.trim(),
                if (widget.type == "bardanaArrival")
                  "brand": r.brand.text.trim(),
                if (widget.type == "bardanaArrival" && _num(r.sizeKg) > 0)
                  "sizeKg": _num(r.sizeKg),
                if (widget.type == "bardanaArrival")
                  "bardanaType": r.bardana.text.trim(),
                if (widget.type == "bardanaArrival" && r.image.isNotEmpty)
                  "image": r.image,
                if (widget.type == "bardanaNikasi")
                  "vehicle": r.vehicle.text.trim(),
                if (widget.type == "bardanaNikasi")
                  "party": r.parchiNo.text.trim(),
                if (widget.type == "bardanaNikasi")
                  "brand": r.brand.text.trim(),
                if (widget.type == "bardanaNikasi" && _num(r.sizeKg) > 0)
                  "sizeKg": _num(r.sizeKg),
                if (widget.type == "bardanaNikasi")
                  "bardanaType": r.bardana.text.trim(),
              },
        ],
        "dateRows": [
          if (!_isMisc(widget.type))
            for (final r in _days)
            if (_num(r.workers) != 0 || _num(r.amount) != 0)
              {
                "date": r.date.text.trim(),
                "workers": _num(r.workers),
                "rate": _num(r.rate),
                "amount": _num(r.amount),
              },
        ],
        "total": _total,
        "note": _note.text.trim(),
      };
      final res = widget.initial == null
          ? await Api.instance.create("khatagates", payload)
          : await Api.instance
              .update("khatagates", "${widget.initial!["id"]}", payload);
      if (mounted) Navigator.pop(context, res);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  // Rate rule (Shan): a past gate's rate stays confirmed/locked;
  // only today's new gate bill can take an adjusted rate.
  bool get _rateLocked {
    final init = widget.initial;
    if (init == null) return false;
    final d = strOf(init, ["date"]);
    return d.isNotEmpty && d.compareTo(todayIso()) < 0;
  }

  Widget _numField(TextEditingController c, String label,
          {void Function(String)? onChanged, bool readOnly = false}) =>
      TextField(
        controller: c,
        readOnly: readOnly,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
            labelText: readOnly ? "$label 🔒" : label, isDense: true),
        onChanged: onChanged,
      );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final isAdmin = state.user?.isAdmin ?? false;
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(khataTitle(context, widget.type), style: urduHeading(22)),
      const SizedBox(height: 12),
      // Automatic next gate number (admin may override gateNo/date).
      Card(
        color: AppColors.deep,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(children: [
            Expanded(
              child: Text(
                  widget.initial == null
                      ? s.t("autoNextGate")
                      : s.t(_gateLabelKey(widget.type)),
                  style: const TextStyle(
                      color: Colors.white70, fontWeight: FontWeight.w700)),
            ),
            Text(_gateNo.text,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 34,
                    height: 1.1,
                    fontWeight: FontWeight.w900)),
            const SizedBox(width: 8),
            const Icon(Icons.lock_outline, color: AppColors.gold, size: 20),
          ]),
        ),
      ),
      if (isAdmin) ...[
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _numField(_gateNo, s.t(_gateLabelKey(widget.type)),
              onChanged: (_) => setState(() {}))),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _date,
              readOnly: true,
              decoration: InputDecoration(
                  labelText: s.t("date"),
                  isDense: true,
                  suffixIcon: const Icon(Icons.calendar_month_outlined)),
              onTap: () => _pickDate(_date),
            ),
          ),
        ]),
        const SizedBox(height: 6),
        Text(s.t("adminOnlyEdit"),
            style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
      ] else ...[
        const SizedBox(height: 8),
        Text("${s.t("date")}: ${_date.text}",
            style: const TextStyle(color: AppColors.muted)),
      ],
      if (widget.type == "misc") ...[
        const SizedBox(height: 8),
        Text(s.t("miscGoodsOnly"),
            style: const TextStyle(color: AppColors.muted)),
      ] else ...[
      const SizedBox(height: 14),
      TextField(
        controller: _contractor,
        decoration: InputDecoration(labelText: s.t("contractorName")),
        onChanged: (_) => _contractorId = null,
      ),
      if (widget.fixedContractor == null &&
          widget.contractors.isNotEmpty) ...[
        const SizedBox(height: 8),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (final c in widget.contractors.take(12))
            ChoiceChip(
              label: Text(strOf(c, ["name"], "—")),
              selected: _contractor.text == strOf(c, ["name"]),
              onSelected: (_) => setState(() {
                _contractor.text = strOf(c, ["name"]);
                _contractorId = c["id"];
                final mobile = strOf(c, ["phone", "mobile"]);
                if (mobile.isNotEmpty) _mobile.text = mobile;
              }),
            ),
        ]),
      ],
      const SizedBox(height: 12),
      TextField(
        controller: _mobile,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(labelText: s.t("mobileNumber")),
      ),
      ],
      if (!_isMisc(widget.type)) ...[
        const SizedBox(height: 14),
        Text(s.t("multiDateBill"),
            style: const TextStyle(fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
            child: TextField(
              controller: _dateFrom,
              readOnly: true,
              decoration: InputDecoration(
                  labelText: s.t("fromDate"),
                  isDense: true,
                  suffixIcon: const Icon(Icons.calendar_month_outlined)),
              onTap: () => _pickDate(_dateFrom),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              controller: _dateTo,
              readOnly: true,
              decoration: InputDecoration(
                  labelText: s.t("toDate"),
                  isDense: true,
                  suffixIcon: const Icon(Icons.calendar_month_outlined)),
              onTap: () => _pickDate(_dateTo),
            ),
          ),
        ]),
      ],
      const SizedBox(height: 18),
      Text(s.t("items"),
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      const SizedBox(height: 8),
      for (var i = 0; i < _items.length; i++) ...[
        Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(children: [
              Row(children: [
                Expanded(
                  child: TextField(
                    controller: _items[i].name,
                    decoration:
                        InputDecoration(labelText: s.t("itemName"), isDense: true),
                  ),
                ),
                VoiceButton(controller: _items[i].name),
                IconButton(
                  icon: const Icon(Icons.search, color: AppColors.green),
                  tooltip: s.t("globalSearch"),
                  onPressed: () => _pickItem(_items[i]),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppColors.red),
                  onPressed: () =>
                      setState(() => _items.removeAt(i).dispose()),
                ),
              ]),
              if (widget.type == "petrol") ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _items[i].vehicle,
                      decoration: InputDecoration(
                          labelText: s.t("vehicleNo"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].parchiNo,
                      decoration: InputDecoration(
                          labelText: s.t("parchiNo"), isDense: true),
                    ),
                  ),
                ]),
              ],
              if (widget.type == "bardanaNikasi") ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _items[i].parchiNo,
                      decoration: InputDecoration(
                          labelText: s.t("partyName"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].vehicle,
                      decoration: InputDecoration(
                          labelText: s.t("vehicleNo"), isDense: true),
                    ),
                  ),
                ]),
              ],
              if (widget.type == "bardanaArrival" ||
                  widget.type == "bardanaNikasi") ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _items[i].bardana,
                      decoration: InputDecoration(
                          labelText: s.t("bardanaType"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].brand,
                      decoration: InputDecoration(
                          labelText: s.t("brand"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: _numField(_items[i].sizeKg, s.t("sizeKg"))),
                ]),
                const SizedBox(height: 6),
                Wrap(spacing: 6, children: [
                  for (final p in const [(25, "thaila", "25 کلو تھیلا"), (50, "plastic", "50 کلو پلاسٹک"), (100, "bori", "100 کلو بوری")])
                    ActionChip(
                      label: Text(p.$3),
                      onPressed: () => setState(() {
                        _items[i].sizeKg.text = "${p.$1}";
                        _items[i].bardana.text = p.$2;
                      }),
                    ),
                  const Chip(label: Text("مزید بیگ: نام/سائز اوپر لکھیں")),
                ]),
                const SizedBox(height: 6),
                Row(children: [
                  OutlinedButton.icon(
                    icon: const Icon(Icons.image_outlined, size: 18),
                    label: Text(s.t("attachPicture")),
                    onPressed: () async {
                      final uri = await pickImageDataUri(context);
                      if (uri != null && mounted) {
                        setState(() => _items[i].image = uri);
                      }
                    },
                  ),
                  if (_items[i].image.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    const Icon(Icons.check_circle,
                        color: AppColors.green, size: 20),
                  ],
                ]),
              ],
              if (widget.type == "labour") ...[
                const SizedBox(height: 10),
                Wrap(spacing: 8, children: [
                  ChoiceChip(
                    label: Text(s.t("paddyLabour")),
                    selected: _items[i].category == "paddy",
                    onSelected: (_) =>
                        setState(() => _items[i].category = "paddy"),
                  ),
                  ChoiceChip(
                    label: Text(s.t("riceLabour")),
                    selected: _items[i].category == "rice",
                    onSelected: (_) =>
                        setState(() => _items[i].category = "rice"),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _items[i].work,
                      decoration: InputDecoration(
                          labelText: s.t("workType"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].grade,
                      decoration: InputDecoration(
                          labelText: s.t("grade"), isDense: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _items[i].variety,
                      decoration: InputDecoration(
                          labelText: s.t("variety"), isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].riceType,
                      decoration: InputDecoration(
                          labelText: s.t("riceType"), isDense: true),
                    ),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: _numField(_items[i].packSize, s.t("packSizeKg"))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _items[i].bardana,
                      decoration: InputDecoration(
                          labelText: s.t("bardanaType"), isDense: true),
                    ),
                  ),
                ]),
              ],
              const SizedBox(height: 10),
              Row(children: [
                Expanded(
                    child: _numField(_items[i].qty, s.t("quantity"),
                        onChanged: (_) => _syncItem(_items[i]))),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _items[i].unit,
                    decoration:
                        InputDecoration(labelText: s.t("unit"), isDense: true),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                    child: _numField(_items[i].rate, s.t("rate"),
                        readOnly: _rateLocked,
                        onChanged: (_) => _syncItem(_items[i]))),
                const SizedBox(width: 8),
                Expanded(
                    child: _numField(_items[i].amount, s.t("amount"),
                        onChanged: (_) {
                  _items[i].amountManual = true;
                  setState(() {});
                })),
              ]),
            ]),
          ),
        ),
        const SizedBox(height: 10),
      ],
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: OutlinedButton.icon(
          onPressed: () => setState(() => _items.add(_ItemRow())),
          icon: const Icon(Icons.add),
          label: Text(s.t("addItem")),
        ),
      ),
      if (["dailymazdoori", "labour", "bardana"].contains(widget.type) ||
          _days.isNotEmpty) ...[
        const SizedBox(height: 18),
        Text(s.t("dailyMazdoori"),
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        const SizedBox(height: 8),
        for (var i = 0; i < _days.length; i++) ...[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      controller: _days[i].date,
                      readOnly: true,
                      decoration: InputDecoration(
                          labelText: s.t("date"),
                          isDense: true,
                          suffixIcon:
                              const Icon(Icons.calendar_month_outlined)),
                      onTap: () => _pickDate(_days[i].date),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline,
                        color: AppColors.red),
                    onPressed: () =>
                        setState(() => _days.removeAt(i).dispose()),
                  ),
                ]),
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(
                      child: _numField(_days[i].workers, s.t("workers"),
                          onChanged: (_) => _syncDay(_days[i]))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField(_days[i].rate, s.t("perDayRate"),
                          readOnly: _rateLocked,
                          onChanged: (_) => _syncDay(_days[i]))),
                  const SizedBox(width: 8),
                  Expanded(
                      child: _numField(_days[i].amount, s.t("amount"),
                          onChanged: (_) {
                    _days[i].amountManual = true;
                    setState(() {});
                  })),
                ]),
              ]),
            ),
          ),
          const SizedBox(height: 10),
        ],
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: OutlinedButton.icon(
            onPressed: () =>
                setState(() => _days.add(_DayRow(date: todayIso()))),
            icon: const Icon(Icons.add),
            label: Text(s.t("addDayRow")),
          ),
        ),
      ],
      const SizedBox(height: 14),
      Card(
        color: AppColors.mint,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Text("${s.t("grandTotal")}: ${fmtNum(_total)}",
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppColors.green)),
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        maxLines: 2,
        decoration: InputDecoration(labelText: s.t("note")),
      ),
      const SizedBox(height: 16),
      FilledButton(
        onPressed: _saving ? null : () => _save(isAdmin),
        child: Text(_saving ? "…" : s.t("save")),
      ),
      const SizedBox(height: 24),
    ]);
  }
}
