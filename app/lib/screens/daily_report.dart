import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";
import "package:flutter/material.dart";

/// روز کی رپورٹ — today vs yesterday at a glance: work bags by type,
/// gate in/out, bills, payments, attendance present. Built from the
/// existing /api/report range endpoint (permission-filtered server-side);
/// money rows only appear for users who may view bills/payments, and
/// never on the dashboard itself.
class DailyReportScreen extends StatefulWidget {
  const DailyReportScreen({super.key});
  @override
  State<DailyReportScreen> createState() => _DailyReportScreenState();
}

class _DailyReportScreenState extends State<DailyReportScreen> {
  late Future<(Json, Json)> _future = _load();

  Future<(Json, Json)> _load() async {
    final now = DateTime.now();
    final today = isoOf(now);
    final yesterday = isoOf(now.subtract(const Duration(days: 1)));
    final results = await Future.wait([
      Api.instance.report(today, today),
      Api.instance.report(yesterday, yesterday),
    ]);
    return (results[0], results[1]);
  }

  List<Json> _rows(Json r, String key) => [
        for (final e in (r[key] as List? ?? const []))
          (e as Map).cast<String, dynamic>()
      ];

  num _sum(List<Json> rows, String field) =>
      rows.fold(0, (s, r) => s + (num.tryParse("${r[field]}") ?? 0));

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user!;
    return FutureBuilder<(Json, Json)>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorRetry(
                  error: snap.error!,
                  onRetry: () => setState(() => _future = _load())));
        }
        final (today, yesterday) = snap.data!;
        Widget row(String label, num t, num y, {String unit = ""}) => Card(
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                child: Row(children: [
                  Expanded(
                      child: Text(label,
                          style: const TextStyle(
                              fontSize: 14, fontWeight: FontWeight.w700))),
                  SizedBox(
                      width: 92,
                      child: Text("${fmtNum(t)}$unit",
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              fontSize: 16, fontWeight: FontWeight.w900))),
                  SizedBox(
                      width: 92,
                      child: Text("${fmtNum(y)}$unit",
                          textAlign: TextAlign.end,
                          style: TextStyle(
                              fontSize: 14,
                              color:
                                  Theme.of(context).colorScheme.onSurfaceVariant))),
                ]),
              ),
            );
        final byTypeT = (today["byType"] as Map? ?? const {})
            .cast<String, dynamic>();
        final byTypeY = (yesterday["byType"] as Map? ?? const {})
            .cast<String, dynamic>();
        num bags(Map<String, dynamic> m, String type) =>
            numOf((m[type] as Map? ?? const {}).cast<String, dynamic>(),
                ["bags"]);
        final gateT = _rows(today, "gate"), gateY = _rows(yesterday, "gate");
        num gateDir(List<Json> rows, String dir) =>
            rows.where((r) => "${r["direction"]}" == dir).length;
        final attT = _rows(today, "attendance"),
            attY = _rows(yesterday, "attendance");
        num present(List<Json> rows) => rows
            .where((r) => "${r["kind"]}".contains("in") ||
                "${r["kind"]}" == "present")
            .length;
        return RefreshIndicator(
          onRefresh: () async => setState(() => _future = _load()),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              const Expanded(child: SizedBox.shrink()),
              SizedBox(
                  width: 92,
                  child: Text(s.t("today"),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800))),
              SizedBox(
                  width: 92,
                  child: Text(s.t("yesterday"),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w800))),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                icon: const Icon(Icons.chat_outlined),
                label: Text(s.t("whatsappReport")),
                onPressed: () async {
                  try {
                    final sum = await Api.instance.dailySummary();
                    await sharePlainText(strOf(sum, ["textUr"]));
                  } catch (e) {
                    if (context.mounted) showSnack(context, "$e");
                  }
                },
              ),
              if (user.isAdmin)
                OutlinedButton.icon(
                  icon: const Icon(Icons.send_outlined),
                  label: Text(s.t("sendDailyReport")),
                  onPressed: () async {
                    try {
                      await Api.instance.sendDailySummary();
                      if (context.mounted) showSnack(context, s.t("saved"));
                    } catch (e) {
                      if (context.mounted) showSnack(context, "$e");
                    }
                  },
                ),
            ]),
            const SizedBox(height: 12),
            if (user.can("work")) ...[
              Text(s.t("work"), style: urduHeading(18)),
              const SizedBox(height: 6),
              for (final type in workTypeNames)
                if (bags(byTypeT, type) != 0 || bags(byTypeY, type) != 0)
                  Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: row(
                          s.workType(type),
                          bags(byTypeT, type),
                          bags(byTypeY, type),
                          unit: " ${s.t("bags")}")),
            ],
            if (user.can("gate")) ...[
              Text(s.t("gate"), style: urduHeading(18)),
              const SizedBox(height: 6),
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: row(s.t("goodsIn"), gateDir(gateT, "in"),
                      gateDir(gateY, "in"))),
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: row(s.t("goodsOut"), gateDir(gateT, "out"),
                      gateDir(gateY, "out"))),
            ],
            if (user.can("bills"))
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: row(
                      s.t("bills"),
                      _sum(_rows(today, "bills"), "amount"),
                      _sum(_rows(yesterday, "bills"), "amount"),
                      unit: " ${s.t("rupees")}")),
            if (user.can("payments"))
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: row(
                      s.t("payments"),
                      _sum(_rows(today, "payments"), "amount"),
                      _sum(_rows(yesterday, "payments"), "amount"),
                      unit: " ${s.t("rupees")}")),
            if (user.can("attendance"))
              Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: row(s.t("presentToday"), present(attT),
                      present(attY))),
          ]),
        );
      },
    );
  }
}
