import "package:file_picker/file_picker.dart";
import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "print_report.dart";

const _exportModules = [
  "all",
  "accountant",
  "accounts",
  "work",
  "stock",
  "store",
  "labour",
  "contractors",
  "bills",
  "payments",
  "attendance",
  "gate",
  "variety-summary",
  "kitchen",
  "maintenance",
  "bori",
  "packing",
  "kanta",
  "khata-kitchen",
  "khata-misc",
  "khata-labour",
  "khata-bardana",
  "khata-dailymazdoori",
  "khata-kachra",
  "khata-petrol",
  "khata-bardanaArrival",
];
const _importModules = [
  "accounts",
  "stock",
  "storeitems",
  "work",
  "bills",
  "payments",
  "gate",
  "packing",
  "khata-kitchen",
  "khata-misc",
  "khata-petrol",
  "khata-bardanaArrival",
];

String _moduleLabel(dynamic s, String m) {
  if (m == "all") return s.t("excelAll");
  if (m == "accountant") return s.t("excelAccountant");
  if (m.startsWith("khata-")) return m.substring(6);
  return s.t(m);
}

const _templates = <String, String>{
  "stock":
      "date,category,name,variety,party,qty,bagSizeKg,totalKg,unit,warehouse\n",
  "work": "date,contractor,type,qty,bagSizeKg,totalKg,workers,rate,amount\n",
  "bills": "date,contractor,title,amount,status\n",
  "payments": "date,contractor,amount,method,note\n",
  // Imported gate rows receive fresh sequential gate numbers + stock lots.
  "gate":
      "date,direction,kind,party,goods,variety,category,vehicles,bags,bagSizeKg,totalKg,note\n",
};

/// Date-range report + print/share, Excel CSV export, admin CSV import
/// with preview (valid entries / bad rows) before confirming.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key});
  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  DateTime _from = DateTime(DateTime.now().year, DateTime.now().month, 1);
  DateTime _to = DateTime.now();
  Json? _report;
  bool _busy = false;
  String _importModule = "work";
  final _csv = TextEditingController();
  Json? _preview;
  List<int>? _xlsxBytes;
  String _xlsxName = "";

  @override
  void dispose() {
    _csv.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isFrom) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() => isFrom ? _from = picked : _to = picked);
    }
  }

  void _preset(String kind) {
    final now = DateTime.now();
    setState(() {
      switch (kind) {
        case "today":
          _from = _to = now;
        case "yesterday":
          _from = _to = now.subtract(const Duration(days: 1));
        case "lastMonth":
          _from = DateTime(now.year, now.month - 1, 1);
          _to = DateTime(now.year, now.month, 0);
        default:
          _from = DateTime(now.year, now.month, 1);
          _to = now;
      }
    });
  }

  Future<void> _loadReport() async {
    setState(() => _busy = true);
    try {
      final r = await Api.instance.report(isoOf(_from), isoOf(_to));
      if (mounted) setState(() => _report = r);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _reportText() {
    final s = AppScope.of(context).s;
    final buf = StringBuffer()
      ..writeln("Al Ittefaq Rice Mill — ${s.t("reports")}")
      ..writeln("${isoOf(_from)} → ${isoOf(_to)}")
      ..writeln();
    void walk(String key, dynamic value, int depth) {
      final pad = "  " * depth;
      if (value is Map) {
        buf.writeln("$pad$key:");
        value.forEach((k, v) => walk("$k", v, depth + 1));
      } else if (value is List) {
        buf.writeln("$pad$key (${value.length}):");
        for (final e in value) {
          if (e is Map) {
            buf.writeln(
                "$pad  - ${e.entries.map((x) => "${x.key}: ${x.value}").join(" | ")}");
          } else {
            buf.writeln("$pad  - $e");
          }
        }
      } else {
        buf.writeln("$pad$key: $value");
      }
    }

    _report?.forEach((k, v) => walk(k, v, 0));
    return buf.toString();
  }

  Widget _reportView() {
    final report = _report!;
    final sections = <Widget>[];
    report.forEach((key, value) {
      if (value is List) {
        sections.add(Text("$key (${value.length})", style: urduHeading(19)));
        if (value.isEmpty) sections.add(const EmptyState());
        for (final e in value) {
          sections.add(Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Text(e is Map
                    ? e.entries
                        .where((x) => "${x.value}".isNotEmpty)
                        .map((x) => "${x.key}: ${x.value}")
                        .join("  •  ")
                    : "$e"),
              ),
            ),
          ));
        }
        sections.add(const SizedBox(height: 12));
      } else if (value is Map) {
        sections.add(Text(key, style: urduHeading(19)));
        sections.add(Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(value.entries
                  .map((x) => "${x.key}: ${x.value}")
                  .join("\n")),
            ),
          ),
        ));
      } else {
        sections.add(StatCard(label: key, value: "$value"));
        sections.add(const SizedBox(height: 12));
      }
    });
    return Column(
        crossAxisAlignment: CrossAxisAlignment.start, children: sections);
  }

  Future<void> _export(String module) async {
    try {
      final urdu = AppScope.of(context).isUrdu;
      final bytes = await Api.instance
          .exportXlsx(module, isoOf(_from), isoOf(_to), urdu: urdu);
      await shareBytesFile(
          "al-ittefaq-$module-${isoOf(_from)}-${isoOf(_to)}.xlsx", bytes);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _pickXlsx() async {
    try {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom, allowedExtensions: ["xlsx"], withData: true);
      final file = result?.files.single;
      if (file?.bytes == null) return;
      setState(() {
        _xlsxBytes = file!.bytes;
        _xlsxName = file.name;
        _preview = null;
      });
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _importXlsx(bool confirm) async {
    final s = AppScope.of(context).s;
    if (_xlsxBytes == null) {
      showSnack(context, s.t("pickExcelFile"));
      return;
    }
    setState(() => _busy = true);
    try {
      final r =
          await Api.instance.importXlsx(_importModule, _xlsxBytes!, confirm);
      if (!mounted) return;
      if (confirm) {
        showSnack(context, "${r["added"] ?? 0} ${s.t("entriesAdded")}");
        setState(() {
          _preview = null;
          _xlsxBytes = null;
          _xlsxName = "";
        });
      } else {
        setState(() => _preview = r);
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _import(bool confirm) async {
    final s = AppScope.of(context).s;
    if (_csv.text.trim().isEmpty) {
      showSnack(context, s.t("required"));
      return;
    }
    setState(() => _busy = true);
    try {
      final r = await Api.instance.importCsv(_importModule, _csv.text, confirm);
      if (!mounted) return;
      if (confirm) {
        showSnack(context,
            "${r["added"] ?? r["count"] ?? 0} ${s.t("entriesAdded")}");
        setState(() {
          _preview = null;
          _csv.clear();
        });
      } else {
        setState(() => _preview = r);
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final isAdmin = state.user?.isAdmin ?? false;
    Widget dateBtn(String label, DateTime value, bool isFrom) => Expanded(
          child: OutlinedButton.icon(
            onPressed: () => _pick(isFrom),
            icon: const Icon(Icons.calendar_month_outlined),
            label: Text("$label: ${isoOf(value)}"),
          ),
        );
    return ListView(padding: const EdgeInsets.all(16), children: [
      const PrintCentre(),
      const SizedBox(height: 16),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            Wrap(spacing: 8, children: [
              for (final (kind, label) in [
                ("today", s.t("today")),
                ("yesterday", s.t("yesterday")),
                ("thisMonth", s.t("thisMonth")),
                ("lastMonth", s.t("lastMonth")),
              ])
                ChoiceChip(
                    label: Text(label),
                    selected: false,
                    onSelected: (_) => _preset(kind)),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              dateBtn(s.t("fromDate"), _from, true),
              const SizedBox(width: 10),
              dateBtn(s.t("toDate"), _to, false),
            ]),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _loadReport,
                  child: Text(s.t("showReport")),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _report == null
                      ? null
                      : () => shareTextFile(
                          "al-ittefaq-report-${isoOf(_from)}-${isoOf(_to)}.txt",
                          _reportText()),
                  icon: const Icon(Icons.print_outlined),
                  label: Text(s.t("printShare")),
                ),
              ),
            ]),
          ]),
        ),
      ),
      const SizedBox(height: 16),
      if (_busy) const Center(child: CircularProgressIndicator()),
      if (_report != null) _reportView(),
      const SizedBox(height: 8),
      Text(s.t("excel"), style: urduHeading(22)),
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t("exportXlsx"),
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final m in _exportModules)
                    if ((state.user?.isAdmin ?? false) ||
                        (state.user?.can(m.startsWith("khata-")
                                ? m.substring(6)
                                : m == "all" || m == "accountant"
                                    ? "accounts"
                                    : m) ??
                            false))
                      OutlinedButton.icon(
                        onPressed: () => _export(m),
                        icon: const Icon(Icons.download_outlined, size: 18),
                        label: Text(_moduleLabel(s, m)),
                      ),
                ]),
                if (isAdmin) ...[
                  const Divider(height: 32),
                  Text(s.t("importXlsx"),
                      style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    value: _importModule,
                    decoration: InputDecoration(labelText: s.t("dataType")),
                    items: [
                      for (final m in _importModules)
                        DropdownMenuItem(value: m, child: Text(_moduleLabel(s, m))),
                    ],
                    onChanged: (v) => setState(() {
                      _importModule = v ?? "work";
                      _preview = null;
                    }),
                  ),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    OutlinedButton.icon(
                      onPressed: () async {
                        try {
                          final bytes = await Api.instance
                              .templateXlsx(_importModule);
                          await shareBytesFile(
                              "al-ittefaq-template-$_importModule.xlsx", bytes);
                        } catch (e) {
                          if (mounted) showSnack(context, "$e");
                        }
                      },
                      icon: const Icon(Icons.description_outlined),
                      label: Text(s.t("downloadTemplate")),
                    ),
                    OutlinedButton.icon(
                      onPressed: _pickXlsx,
                      icon: const Icon(Icons.upload_file_outlined),
                      label: Text(_xlsxName.isEmpty
                          ? s.t("pickExcelFile")
                          : _xlsxName),
                    ),
                  ]),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _csv,
                    maxLines: 6,
                    decoration: InputDecoration(hintText: s.t("pasteCsv")),
                  ),
                  const SizedBox(height: 10),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => _xlsxBytes != null ? _importXlsx(false) : _import(false),
                        child: Text(s.t("preview")),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton(
                        onPressed: (_busy || _preview == null)
                            ? null
                            : () => _xlsxBytes != null
                                ? _importXlsx(true)
                                : _import(true),
                        child: Text(s.t("addEntries")),
                      ),
                    ),
                  ]),
                  if (_preview != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      "${_preview!["valid"] ?? _preview!["added"] ?? _preview!["count"] ?? 0} ${s.t("validEntries")} • "
                      "${(_preview!["badRows"] as List?)?.length ?? 0} ${s.t("badRows")}",
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    for (final bad
                        in (_preview!["badRows"] as List? ?? const []))
                      Text("$bad",
                          style: const TextStyle(color: AppColors.red)),
                  ],
                ],
              ]),
        ),
      ),
    ]);
  }
}
