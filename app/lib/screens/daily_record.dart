import "package:flutter/material.dart";

import "../api.dart";
import "../i18n.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "work.dart";

/// Icon per work type, shared by the total bar, boxes and entry list.
IconData _typeIcon(String type) => switch (type) {
      "unloading" => Icons.unarchive_outlined,
      "loading" => Icons.local_shipping_outlined,
      "processing" => Icons.precision_manufacturing_outlined,
      "packing" => Icons.all_inbox_outlined,
      "bori" => Icons.handyman_outlined,
      _ => Icons.category_outlined,
    };

/// "اتوار، 14 دسمبر 2026" / "Sunday, 14 December 2026".
String _formattedDate(Strings s, DateTime d) =>
    "${s.t("weekday_${d.weekday}")}، ${d.day} ${s.t("month_${d.month}")} ${d.year}";

/// One work type's {bags, kg, entries} block inside a daily section
/// (totals / previous / cumulative), empty when absent.
Json _typeBlock(Json data, String section, String type) {
  final sec = sectionOf(data, [section]);
  final block = sec[type];
  return block is Map ? block.cast<String, dynamic>() : const {};
}

/// Daily Work Record (روزانہ کام کا ریکارڈ): pick a date, see the day's
/// total bar across everyone, tap a work-type box to add an entry
/// (bags + bag size + main contractor + optional shares), and the
/// totals and entry list refresh instantly from GET /api/daily.
/// Visible with work view; the add affordance needs work add.
class DailyRecordScreen extends StatefulWidget {
  const DailyRecordScreen({super.key});
  @override
  State<DailyRecordScreen> createState() => _DailyRecordScreenState();
}

class _DailyRecordScreenState extends State<DailyRecordScreen> {
  DateTime _date = DateTime.now();
  late Future<Json> _future = Api.instance.daily(isoOf(_date));

  void _reload() =>
      setState(() => _future = Api.instance.daily(isoOf(_date)));

  void _shift(int days) {
    setState(() => _date = _date.add(Duration(days: days)));
    _reload();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
      _reload();
    }
  }

  Future<void> _addEntry(String type) async {
    final s = AppScope.of(context).s;
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _DailyEntryPage(type: type, date: _date),
    ));
    if (saved == true && mounted) {
      showSnack(context, s.t("saved"));
      _reload();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final canAdd = state.user?.can("work", "add") ?? false;
    final isToday = isoOf(_date) == todayIso();
    return RefreshIndicator(
      onRefresh: () async {
        _reload();
        try {
          await _future;
        } catch (_) {
          // The FutureBuilder below shows the real error with retry.
        }
      },
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(s.t("dailyRecordTitle"), style: urduHeading(22)),
          const SizedBox(height: 10),
          // ---- Date header: prev / formatted date + picker / next ----
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
              child: Row(children: [
                IconButton(
                  tooltip: s.t("prevDay"),
                  icon: const Icon(Icons.chevron_left,
                      size: 30, color: AppColors.green),
                  onPressed: () => _shift(-1),
                ),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: _pickDate,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(children: [
                        Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(Icons.calendar_month_outlined,
                                  size: 20, color: AppColors.green),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Text(_formattedDate(s, _date),
                                    textAlign: TextAlign.center,
                                    style: urduHeading(20)),
                              ),
                              if (isToday) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: AppColors.mint2,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(s.t("today"),
                                      style: const TextStyle(
                                          color: AppColors.green,
                                          fontWeight: FontWeight.w800)),
                                ),
                              ],
                            ]),
                        Text("${isoOf(_date)}  •  ${s.t("chooseDate")}",
                            style: const TextStyle(color: AppColors.muted)),
                      ]),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: s.t("nextDay"),
                  icon: const Icon(Icons.chevron_right,
                      size: 30, color: AppColors.green),
                  onPressed: () => _shift(1),
                ),
              ]),
            ),
          ),
          const SizedBox(height: 12),
          FutureBuilder<Json>(
            future: _future,
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(40),
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snap.hasError) {
                return ErrorRetry(error: snap.error!, onRetry: _reload);
              }
              final data = snap.data ?? const <String, dynamic>{};
              return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _totalBar(s, data),
                    const SizedBox(height: 14),
                    if (canAdd) ...[
                      Text(s.t("tapBoxToAdd"),
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 10),
                    ],
                    _boxes(s, data, canAdd),
                    const SizedBox(height: 18),
                    _entryList(s, data),
                  ]);
            },
          ),
        ],
      ),
    );
  }

  /// Deep-green total bar: the day's bags + kg per work type across
  /// everyone, bag-size breakdown chips, and a previous / cumulative
  /// line per type for continuity.
  Widget _totalBar(Strings s, Json data) {
    // Main four always; bori/other only when they have something today.
    final shown = <String>[
      "unloading",
      "loading",
      "processing",
      "packing",
      for (final t in ["bori", "other"])
        if (numOf(_typeBlock(data, "totals", t), ["bags"]) != 0 ||
            numOf(_typeBlock(data, "totals", t), ["kg"]) != 0)
          t,
    ];
    final bySize = jsonListOf(data["bySize"]);
    final packingBySize = jsonListOf(data["packingBySize"]);

    List<Json> sizesFor(String type) {
      final rows = [
        for (final r in bySize)
          if (strOf(r, ["type"]) == type) r,
      ];
      if (rows.isNotEmpty) return rows;
      return type == "packing" ? packingBySize : const [];
    }

    Widget sizeChips(List<Json> rows) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final r in rows)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white38),
                ),
                child: Text(
                  "${fmtNum(numOf(r, ["bagSizeKg"]))} ${s.t("kg")}: "
                  "${fmtNum(numOf(r, ["bags"]))} ${s.t("bags")} = "
                  "${fmtNum(numOf(r, ["kg"]))} ${s.t("kg")}",
                  style: const TextStyle(
                      color: Colors.white, fontWeight: FontWeight.w700),
                ),
              ),
          ]),
        );

    String bagsKg(Json block) {
      final bags = numOf(block, ["bags"]);
      final kg = numOf(block, ["kg"]);
      return kg == 0
          ? "${fmtNum(bags)} ${s.t("bags")}"
          : "${fmtNum(bags)} ${s.t("bags")}  •  ${fmtNum(kg)} ${s.t("kg")}";
    }

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: headerGradient,
        borderRadius: BorderRadius.circular(24),
      ),
      padding: const EdgeInsets.all(18),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const Icon(Icons.summarize_outlined, color: Colors.white),
          const SizedBox(width: 8),
          Text(s.t("dayTotal"),
              style: urduHeading(20, color: Colors.white)),
          const Spacer(),
          Text(isoOf(_date),
              style: const TextStyle(color: Color(0xFFB9D8C8))),
        ]),
        const SizedBox(height: 8),
        for (final type in shown) ...[
          const Divider(color: Colors.white24, height: 18),
          Row(children: [
            Icon(_typeIcon(type), size: 20, color: const Color(0xFFB9D8C8)),
            const SizedBox(width: 8),
            Expanded(
              child: Text(s.workType(type),
                  style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700)),
            ),
            Text(bagsKg(_typeBlock(data, "totals", type)),
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.w900)),
          ]),
          if (numOf(_typeBlock(data, "totals", type), ["entries"]) != 0)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                "${fmtNum(numOf(_typeBlock(data, "totals", type), ["entries"]))} ${s.t("entries")}",
                style: const TextStyle(color: Color(0xFFB9D8C8), fontSize: 13),
              ),
            ),
          if (type == "packing" && sizesFor(type).isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(s.t("packingBySize"),
                  style: const TextStyle(
                      color: Color(0xFFB9D8C8), fontWeight: FontWeight.w700)),
            ),
            sizeChips(sizesFor(type)),
          ] else if (sizesFor(type).isNotEmpty)
            sizeChips(sizesFor(type)),
        ],
        // Previous / cumulative continuity lines.
        if (shown.any((t) =>
            numOf(_typeBlock(data, "cumulative", t), ["bags"]) != 0)) ...[
          const Divider(color: Colors.white24, height: 22),
          for (final type in shown)
            if (numOf(_typeBlock(data, "cumulative", type), ["bags"]) != 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  "${s.workType(type)} — ${s.t("previous")}: "
                  "${bagsKg(_typeBlock(data, "previous", type))}  •  "
                  "${s.t("cumulative")}: "
                  "${bagsKg(_typeBlock(data, "cumulative", type))}",
                  style:
                      const TextStyle(color: Color(0xFFD9EBE0), fontSize: 13),
                ),
              ),
        ],
      ]),
    );
  }

  /// Big tap-target boxes, one per work type, with today's total.
  Widget _boxes(Strings s, Json data, bool canAdd) {
    final w = MediaQuery.of(context).size.width;
    return GridView.count(
      crossAxisCount: w > 1100 ? 4 : (w > 700 ? 3 : 2),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.92,
      children: [
        for (final type in workTypeNames)
          Card(
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: canAdd ? () => _addEntry(type) : null,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: const BoxDecoration(
                          color: AppColors.mint,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(_typeIcon(type),
                            size: 26, color: AppColors.green),
                      ),
                      const SizedBox(height: 8),
                      Text(s.workType(type),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: urduHeading(18)),
                      Text(
                        "${fmtNum(numOf(_typeBlock(data, "totals", type), ["bags"]))} ${s.t("bags")}",
                        style: const TextStyle(
                            fontSize: 26, fontWeight: FontWeight.w900),
                      ),
                      if (numOf(_typeBlock(data, "totals", type), ["kg"]) != 0)
                        Text(
                          "${fmtNum(numOf(_typeBlock(data, "totals", type), ["kg"]))} ${s.t("kg")}",
                          style: const TextStyle(
                              color: AppColors.muted,
                              fontWeight: FontWeight.w700),
                        ),
                      const Spacer(),
                      if (canAdd)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 6),
                          decoration: BoxDecoration(
                            color: AppColors.mint2,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(s.t("addEntry"),
                              style: const TextStyle(
                                  color: AppColors.green,
                                  fontWeight: FontWeight.w800)),
                        ),
                    ]),
              ),
            ),
          ),
      ],
    );
  }

  /// The selected day's entries (scoped to the user by the server);
  /// share rows are marked.
  Widget _entryList(Strings s, Json data) {
    final entries = jsonListOf(data["entries"]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text("${s.t("dayEntries")} (${entries.length})",
          style: urduHeading(20)),
      const SizedBox(height: 10),
      if (entries.isEmpty)
        EmptyState(message: s.t("noDayEntries"))
      else
        for (final e in entries) ...[
          _entryCard(s, e),
          const SizedBox(height: 10),
        ],
    ]);
  }

  Widget _entryCard(Strings s, Json e) {
    final type = strOf(e, ["type"], "other");
    final qty = numOf(e, ["qty", "quantity", "bags"]);
    final size = e["bagSizeKg"] is num ? e["bagSizeKg"] as num : null;
    final kg = numOf(e, ["totalKg"]) != 0
        ? numOf(e, ["totalKg"])
        : (size == null ? 0 : qty * size);
    final rate = numOf(e, ["rate"]);
    final amount = numOf(e, ["amount"]) != 0 ? numOf(e, ["amount"]) : qty * rate;
    final workers = numOf(e, ["workers"]);
    final isShare = e["isShare"] == true;
    final shares = jsonListOf(e["shares"]);
    final detail = [
      "${fmtNum(qty)} ${s.t("bags")}",
      if (size != null) "${fmtNum(size)} ${s.t("kgBag")}",
      if (kg != 0) "${fmtNum(kg)} ${s.t("kg")}",
      if (workers != 0) "${s.t("workers")}: ${fmtNum(workers)}",
      if (rate != 0) "${s.t("ratePerBag")}: ${fmtNum(rate)}",
      if (amount != 0) "${s.t("amount")}: ${fmtNum(amount)}",
      if (shares.isNotEmpty)
        "${s.t("shares")}: ${shares.map((sh) => "${strOf(sh, ["person", "name"])} ${fmtNum(numOf(sh, ["qty"]))}").join("، ")}",
      strOf(e, ["note", "details"]),
    ].where((x) => x.trim().isNotEmpty).join("  •  ");
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: const BoxDecoration(
              color: AppColors.mint,
              shape: BoxShape.circle,
            ),
            child: Icon(_typeIcon(type), size: 24, color: AppColors.green),
          ),
          const SizedBox(width: 12),
          Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(
                    "${s.workType(type)} — ${workTitle(e)}",
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                if (isShare)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.mint2,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(s.t("shareEntry"),
                        style: const TextStyle(
                            color: AppColors.green,
                            fontSize: 12,
                            fontWeight: FontWeight.w800)),
                  ),
              ]),
              const SizedBox(height: 4),
              Text(detail, style: const TextStyle(color: AppColors.muted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _Assignment {
  String? personKey; // "contractor:<id>" or "labour:<id>"
  final qty = TextEditingController();
  void dispose() => qty.dispose();
}

/// Entry form for one work type on the selected date: bags, bag-size
/// chips (25 / 50 / 100 / custom / none; packing defaults to 50, the
/// rest to none) with a live kg preview, main contractor picker
/// (rate auto-filled from the contractor when known), optional
/// workers/rate, and optional sub/labour share rows like the work
/// form. Saves through POST /api/work and pops true.
class _DailyEntryPage extends StatefulWidget {
  const _DailyEntryPage({required this.type, required this.date});
  final String type;
  final DateTime date;
  @override
  State<_DailyEntryPage> createState() => _DailyEntryPageState();
}

class _DailyEntryPageState extends State<_DailyEntryPage> {
  final _formKey = GlobalKey<FormState>();
  final _qty = TextEditingController();
  final _customKg = TextEditingController();
  final _workers = TextEditingController();
  final _rate = TextEditingController();
  final _contractorName = TextEditingController();

  /// "25" / "50" / "100" / "custom" / "none".
  late String _sizeChoice = widget.type == "packing" ? "50" : "none";
  String? _mainId;
  final List<_Assignment> _rows = [_Assignment()];
  List<Json> _contractors = const [];
  List<Json> _labourers = const [];
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _customKg.dispose();
    _workers.dispose();
    _rate.dispose();
    _contractorName.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final contractors = await loadDefs("contractors");
    final labourers = await loadDefs("labourers");
    if (!mounted) return;
    setState(() {
      _contractors = contractors;
      _labourers = labourers;
      _loading = false;
      final mains = _mains;
      if (mains.length == 1) _selectMain("${mains.first["id"]}");
    });
  }

  List<Json> get _mains {
    final mains = _contractors
        .where((c) =>
            strOf(c, ["level", "type"], "main") != "sub" &&
            strOf(c, ["parentId"]).isEmpty)
        .toList();
    return mains.isEmpty ? _contractors : mains;
  }

  Json? get _main =>
      _mains.where((m) => "${m["id"]}" == _mainId).firstOrNull;

  /// Picking a main contractor auto-fills the rate from his rate card
  /// for this work type when one is set.
  void _selectMain(String? id) {
    _mainId = id;
    final rate = _main == null ? 0 : (ratesOf(_main!)[widget.type] ?? 0);
    if (rate != 0) {
      _rate.text =
          rate == rate.roundToDouble() ? "${rate.toInt()}" : "$rate";
    }
  }

  /// Share candidates: the chosen main's subs first, then other subs,
  /// then labourers (the main's own labour first) — same as work.dart.
  List<(String, String, Json)> get _people {
    final s = AppScope.of(context).s;
    final subs = _contractors
        .where((c) =>
            strOf(c, ["level", "type"]) == "sub" ||
            strOf(c, ["parentId"]).isNotEmpty)
        .toList()
      ..sort((a, b) {
        final aMine = strOf(a, ["parentId"]) == _mainId ? 0 : 1;
        final bMine = strOf(b, ["parentId"]) == _mainId ? 0 : 1;
        return aMine.compareTo(bMine);
      });
    final labour = [..._labourers]..sort((a, b) {
        final aMine = "${a["contractorId"] ?? ""}" == _mainId ? 0 : 1;
        final bMine = "${b["contractorId"] ?? ""}" == _mainId ? 0 : 1;
        return aMine.compareTo(bMine);
      });
    return [
      for (final c in subs)
        (
          "contractor:${c["id"]}",
          "${strOf(c, ["name"])} (${s.t("subContractor")})",
          c
        ),
      for (final l in labour)
        ("labour:${l["id"]}", "${strOf(l, ["name"])} (${s.t("labourer")})", l),
    ];
  }

  Json? _personOf(String? key) {
    for (final (k, _, person) in _people) {
      if (k == key) return person;
    }
    return null;
  }

  num _rateOf(Json? person) =>
      person == null ? 0 : (ratesOf(person)[widget.type] ?? 0);

  num get _assigned => _rows.fold(
      0, (sum, r) => sum + (num.tryParse(r.qty.text.trim()) ?? 0));

  /// Chosen bag size in kg, or null for "none" / an unfilled custom.
  num? get _bagSizeKg => switch (_sizeChoice) {
        "25" => 25,
        "50" => 50,
        "100" => 100,
        "custom" => num.tryParse(_customKg.text.trim()),
        _ => null,
      };

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    if (!_formKey.currentState!.validate()) return;
    if (_sizeChoice == "custom" && (_bagSizeKg ?? 0) <= 0) {
      showSnack(context, "${s.t("bagSize")}: ${s.t("required")}");
      return;
    }
    final main = _main;
    final contractor =
        main != null ? strOf(main, ["name"]) : _contractorName.text.trim();
    if (contractor.isEmpty) {
      showSnack(context, "${s.t("mainContractor")}: ${s.t("required")}");
      return;
    }
    final assignments = <Json>[];
    for (final row in _rows) {
      final person = _personOf(row.personKey);
      final qty = num.tryParse(row.qty.text.trim()) ?? 0;
      if (person == null && qty == 0) continue;
      if (person == null || qty <= 0) {
        showSnack(context, "${s.t("shares")}: ${s.t("required")}");
        return;
      }
      final rate = _rateOf(person);
      assignments.add({
        "personType": row.personKey!.split(":").first,
        "personId": person["id"],
        "person": strOf(person, ["name"]),
        "qty": qty,
        if (rate != 0) "rate": rate,
      });
    }
    final rate = num.tryParse(_rate.text.trim()) ?? 0;
    final workers = num.tryParse(_workers.text.trim()) ?? 0;
    setState(() => _busy = true);
    try {
      await Api.instance.create("work", {
        "date": isoOf(widget.date),
        "type": widget.type,
        "qty": num.tryParse(_qty.text.trim()) ?? 0,
        "bagSizeKg": _bagSizeKg,
        if (main != null) "mainContractorId": main["id"],
        "contractor": contractor,
        "assignments": assignments,
        if (rate != 0) "rate": rate,
        if (workers != 0) "workers": workers,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final qty = num.tryParse(_qty.text.trim()) ?? 0;
    final size = _bagSizeKg;
    final remaining = qty - _assigned;
    return Scaffold(
      body: Column(children: [
        AppHeader(
            pageTitle:
                "${s.workType(widget.type)} — ${s.t("dailyRecord")}"),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _formKey,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(children: [
                                const Icon(Icons.calendar_month_outlined,
                                    color: AppColors.green),
                                const SizedBox(width: 8),
                                Text(
                                  "${_formattedDate(s, widget.date)}  (${isoOf(widget.date)})",
                                  style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w800),
                                ),
                              ]),
                              const SizedBox(height: 16),
                              TextFormField(
                                controller: _qty,
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                        decimal: true),
                                decoration: InputDecoration(
                                    labelText:
                                        "${s.t("totalBags")} (${s.t("bags")})"),
                                validator: (v) =>
                                    (num.tryParse((v ?? "").trim()) ?? 0) <= 0
                                        ? s.t("required")
                                        : null,
                                onChanged: (_) => setState(() {}),
                              ),
                              const SizedBox(height: 16),
                              Text(s.t("bagSize"), style: urduHeading(18)),
                              const SizedBox(height: 8),
                              Wrap(spacing: 8, runSpacing: 8, children: [
                                for (final choice in [
                                  ("25", "25 ${s.t("kg")}"),
                                  ("50", "50 ${s.t("kg")}"),
                                  ("100", "100 ${s.t("kg")}"),
                                  ("custom", s.t("customSize")),
                                  ("none", s.t("noSize")),
                                ])
                                  ChoiceChip(
                                    label: Text(choice.$2),
                                    selected: _sizeChoice == choice.$1,
                                    selectedColor: AppColors.mint2,
                                    checkmarkColor: AppColors.green,
                                    labelStyle: TextStyle(
                                      fontWeight: FontWeight.w800,
                                      color: _sizeChoice == choice.$1
                                          ? AppColors.green
                                          : AppColors.ink,
                                    ),
                                    onSelected: (_) => setState(
                                        () => _sizeChoice = choice.$1),
                                  ),
                              ]),
                              if (_sizeChoice == "custom") ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _customKg,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                          decimal: true),
                                  decoration:
                                      InputDecoration(labelText: s.t("customKg")),
                                  onChanged: (_) => setState(() {}),
                                ),
                              ],
                              const SizedBox(height: 14),
                              // Live preview: 400 بوری × 25 کلو = 10,000 کلو
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: AppColors.mint,
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(
                                  size != null && size > 0
                                      ? "${fmtNum(qty)} ${s.t("bags")} × "
                                          "${fmtNum(size)} ${s.t("kg")} = "
                                          "${fmtNum(qty * size)} ${s.t("kg")}"
                                      : "${fmtNum(qty)} ${s.t("bags")}",
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w900,
                                      color: AppColors.green),
                                ),
                              ),
                              const SizedBox(height: 16),
                              if (_mains.isNotEmpty)
                                DropdownButtonFormField<String>(
                                  value: _mains
                                          .any((m) => "${m["id"]}" == _mainId)
                                      ? _mainId
                                      : null,
                                  decoration: InputDecoration(
                                      labelText: s.t("mainContractor")),
                                  items: [
                                    for (final m in _mains)
                                      DropdownMenuItem(
                                          value: "${m["id"]}",
                                          child: Text(strOf(m, ["name"]))),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _selectMain(v)),
                                  validator: (v) =>
                                      v == null ? s.t("required") : null,
                                )
                              else
                                TextFormField(
                                  controller: _contractorName,
                                  decoration: InputDecoration(
                                      labelText: s.t("contractorName")),
                                  validator: (v) =>
                                      (v ?? "").trim().isEmpty
                                          ? s.t("required")
                                          : null,
                                ),
                              const SizedBox(height: 14),
                              Row(children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _workers,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: InputDecoration(
                                        labelText: s.t("workers")),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _rate,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    decoration: InputDecoration(
                                        labelText: s.t("ratePerBag")),
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ]),
                              if ((num.tryParse(_rate.text.trim()) ?? 0) != 0 &&
                                  qty > 0) ...[
                                const SizedBox(height: 8),
                                Text(
                                  "${s.t("previewAmount")}: "
                                  "${fmtNum(qty * (num.tryParse(_rate.text.trim()) ?? 0))}",
                                  style:
                                      const TextStyle(color: AppColors.muted),
                                ),
                              ],
                              const SizedBox(height: 18),
                              Text(s.t("shares"), style: urduHeading(20)),
                              for (var i = 0; i < _rows.length; i++)
                                _assignmentRow(i),
                              const SizedBox(height: 10),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.add, size: 18),
                                label: Text(s.t("addAssignment")),
                                onPressed: () =>
                                    setState(() => _rows.add(_Assignment())),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                "${s.t("assignedBags")}: ${fmtNum(_assigned)}  •  "
                                "${s.t("remainingBags")}: ${fmtNum(remaining)}",
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: remaining < 0
                                      ? AppColors.red
                                      : AppColors.green,
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(children: [
                                Expanded(
                                  child: OutlinedButton(
                                    onPressed: () =>
                                        Navigator.pop(context, false),
                                    child: Text(s.t("cancel")),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: FilledButton(
                                    onPressed: _busy ? null : _save,
                                    child: Text(s.t("save")),
                                  ),
                                ),
                              ]),
                            ]),
                      ),
                    ),
                  ]),
                ),
        ),
      ]),
    );
  }

  Widget _assignmentRow(int i) {
    final s = AppScope.of(context).s;
    final row = _rows[i];
    final person = _personOf(row.personKey);
    final rate = _rateOf(person);
    final qty = num.tryParse(row.qty.text.trim()) ?? 0;
    final people = _people;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              value:
                  people.any((p) => p.$1 == row.personKey) ? row.personKey : null,
              decoration: InputDecoration(labelText: s.t("choosePerson")),
              items: [
                for (final (key, label, _) in people)
                  DropdownMenuItem(value: key, child: Text(label)),
              ],
              onChanged: (v) => setState(() => row.personKey = v),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 2,
            child: TextFormField(
              controller: row.qty,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(labelText: s.t("shareBags")),
              onChanged: (_) => setState(() {}),
            ),
          ),
          IconButton(
            icon:
                const Icon(Icons.remove_circle_outline, color: AppColors.red),
            onPressed: _rows.length == 1
                ? null
                : () => setState(() => _rows.removeAt(i).dispose()),
          ),
        ]),
        if (person != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              rate == 0
                  ? s.t("rateUnknown")
                  : "${s.t("ratePerBag")}: ${fmtNum(rate)}"
                      "${qty > 0 ? "  •  ${s.t("previewAmount")}: ${fmtNum(qty * rate)}" : ""}",
              style: const TextStyle(color: AppColors.muted),
            ),
          ),
      ]),
    );
  }
}
