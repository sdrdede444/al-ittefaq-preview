import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "generic_screens.dart";
import "module_screen.dart";

/// Simple fields, used for the contractor approval-request flow and for
/// editing a plain work row.
List<FieldSpec> workFields(BuildContext context) {
  final s = AppScope.of(context).s;
  return [
    FieldSpec("contractor", s.t("contractorName"), required: true),
    FieldSpec("type", s.t("workType"),
        type: FieldType.dropdown,
        required: true,
        defaultValue: "processing",
        options: [for (final t in workTypeNames) (t, s.workType(t))]),
    FieldSpec("qty", "${s.t("quantity")} (${s.t("bags")})",
        type: FieldType.number, required: true),
    FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
    FieldSpec("date", s.t("date"), type: FieldType.date, defaultValue: todayIso()),
    FieldSpec("note", s.t("details"), type: FieldType.textarea),
  ];
}

String workTitle(Json j) => strOf(
    j, ["person", "contractor", "contractorName", "name"], "—");

String workSubtitle(BuildContext context, Json j) {
  final s = AppScope.of(context).s;
  final qty = numOf(j, ["qty", "quantity", "bags"]);
  final rate = numOf(j, ["rate"]);
  final amount = numOf(j, ["amount"]) != 0 ? numOf(j, ["amount"]) : qty * rate;
  final shares = jsonListOf(j["shares"]);
  return [
    s.workType(strOf(j, ["type"], "processing")),
    "${fmtNum(qty)} ${s.t("bags")}",
    if (j["isShare"] == true) s.t("myShare"),
    if (rate != 0) "${s.t("ratePerBag")}: ${fmtNum(rate)}",
    if (amount != 0) "${s.t("amount")}: ${fmtNum(amount)}",
    if (shares.isNotEmpty)
      "${s.t("shares")}: ${shares.map((sh) => "${strOf(sh, ["person", "name"])} ${fmtNum(numOf(sh, ["qty"]))}").join("، ")}",
    strOf(j, ["date"]),
    strOf(j, ["note", "details"]),
  ].where((e) => e.trim().isNotEmpty).join("  •  ");
}

/// Work entries. One entry carries the total bags under a main
/// contractor plus share assignments for sub-contractors / labourers;
/// the server prices each share from that person's rate. Sub/labour
/// accounts only ever receive their own share rows from GET /api/work.
/// Contractors without the add action keep the approval-request flow;
/// admin (approve action) sees pending requests on top.
class WorkScreen extends StatefulWidget {
  const WorkScreen({super.key});
  @override
  State<WorkScreen> createState() => _WorkScreenState();
}

class _WorkScreenState extends State<WorkScreen> {
  int _refresh = 0;

  Future<bool> _request(BuildContext context) async {
    final s = AppScope.of(context).s;
    final user = AppScope.of(context).user;
    final fields = [
      for (final f in workFields(context))
        if (f.name == "contractor")
          FieldSpec(f.name, f.label,
              required: true,
              defaultValue: user?.linkedName ?? user?.name ?? "")
        else
          f,
    ];
    final values = await showRecordForm(context,
        title: s.t("sendForApproval"), fields: fields);
    if (values == null || !context.mounted) return false;
    try {
      await Api.instance.createRequest(
          {...values, "contractorName": values["contractor"]});
      if (context.mounted) showSnack(context, s.t("requestSent"));
      return true;
    } catch (e) {
      if (context.mounted) showSnack(context, "$e");
      return false;
    }
  }

  Future<bool> _singleEntry(BuildContext context) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => const _WorkEntryPage(),
    ));
    return saved == true;
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canAdd = user?.can("work", "add") ?? false;
    // A contractor who may add work directly uses the single-entry form;
    // otherwise the request-for-approval flow stays.
    final requestMode = user?.role == "contractor" && !(user?.isAdmin ?? false);
    final canApprove = user?.can("work", "approve") ?? false;
    return ModuleScreen(
      key: ValueKey(_refresh),
      module: "work",
      title: s.t("work"),
      fields: workFields(context),
      canCreate: requestMode || canAdd,
      createLabel: requestMode ? s.t("workRequest") : s.t("singleWorkEntry"),
      onCreate: requestMode ? _request : _singleEntry,
      // Own share rows are read-only; the parent entry is edited instead.
      canEditItem: (j) => j["isShare"] != true,
      titleOf: workTitle,
      subtitleOf: (j) => workSubtitle(context, j),
      extraTop: Column(children: [
        if (requestMode)
          Card(
            color: AppColors.mint,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Text(s.t("requestNote")),
            ),
          ),
        if (canApprove)
          _PendingRequests(onChanged: () => setState(() => _refresh++)),
        if (requestMode) const _MyRequests(),
      ]),
    );
  }
}

class _Assignment {
  String? personKey; // "contractor:<id>" or "labour:<id>"
  final qty = TextEditingController();
  void dispose() => qty.dispose();
}

/// Single work entry: date, type, total bags, main contractor, then
/// share rows (sub-contractor / labourer + share bags). Shows each
/// share's expected amount when that person's rate is known.
class _WorkEntryPage extends StatefulWidget {
  const _WorkEntryPage();
  @override
  State<_WorkEntryPage> createState() => _WorkEntryPageState();
}

class _WorkEntryPageState extends State<_WorkEntryPage> {
  final _formKey = GlobalKey<FormState>();
  String _date = todayIso();
  String _type = "processing";
  final _totalQty = TextEditingController();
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
    _totalQty.dispose();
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
      if (mains.length == 1) _mainId = "${mains.first["id"]}";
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

  /// Share candidates: the chosen main's subs first, then other subs,
  /// then labourers (the main's own labour first).
  List<(String, String, Json)> get _people {
    final subs = _contractors
        .where((c) => strOf(c, ["level", "type"]) == "sub" ||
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
    final s = AppScope.of(context).s;
    return [
      for (final c in subs)
        ("contractor:${c["id"]}", "${strOf(c, ["name"])} (${s.t("subContractor")})", c),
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
      person == null ? 0 : (ratesOf(person)[_type] ?? 0);

  num get _assigned => _rows.fold(
      0, (sum, r) => sum + (num.tryParse(r.qty.text.trim()) ?? 0));

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(_date) ?? DateTime.now(),
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) setState(() => _date = isoOf(picked));
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    if (!_formKey.currentState!.validate()) return;
    final main = _mains.where((m) => "${m["id"]}" == _mainId).firstOrNull;
    if (main == null) {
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
    setState(() => _busy = true);
    try {
      await Api.instance.create("work", {
        "date": _date,
        "type": _type,
        "qty": num.tryParse(_totalQty.text.trim()) ?? 0,
        "mainContractorId": main["id"],
        "contractor": strOf(main, ["name"]),
        "assignments": assignments,
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        Navigator.pop(context, true);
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
    final total = num.tryParse(_totalQty.text.trim()) ?? 0;
    final remaining = total - _assigned;
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: s.t("singleWorkEntry")),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Form(
                  key: _formKey,
                  child: ListView(padding: const EdgeInsets.all(16), children: [
                    Card(
                      color: AppColors.mint,
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Text(s.t("workEntryHint")),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              TextFormField(
                                readOnly: true,
                                controller: TextEditingController(text: _date),
                                decoration: InputDecoration(
                                    labelText: s.t("date"),
                                    suffixIcon: const Icon(
                                        Icons.calendar_month_outlined)),
                                onTap: _pickDate,
                              ),
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                value: _type,
                                decoration:
                                    InputDecoration(labelText: s.t("workType")),
                                items: [
                                  for (final t in workTypeNames)
                                    DropdownMenuItem(
                                        value: t, child: Text(s.workType(t))),
                                ],
                                onChanged: (v) =>
                                    setState(() => _type = v ?? "processing"),
                              ),
                              const SizedBox(height: 14),
                              TextFormField(
                                controller: _totalQty,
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
                              const SizedBox(height: 14),
                              DropdownButtonFormField<String>(
                                value: _mains.any((m) => "${m["id"]}" == _mainId)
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
                                onChanged: (v) => setState(() => _mainId = v),
                                validator: (v) =>
                                    v == null ? s.t("required") : null,
                              ),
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
              value: people.any((p) => p.$1 == row.personKey)
                  ? row.personKey
                  : null,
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
            icon: const Icon(Icons.remove_circle_outline, color: AppColors.red),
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

class _PendingRequests extends StatefulWidget {
  const _PendingRequests({required this.onChanged});
  final VoidCallback onChanged;
  @override
  State<_PendingRequests> createState() => _PendingRequestsState();
}

class _PendingRequestsState extends State<_PendingRequests> {
  late Future<List<Json>> _future = Api.instance.requests();

  Future<void> _act(Json r, bool approve) async {
    final s = AppScope.of(context).s;
    try {
      if (approve) {
        await Api.instance.approveRequest("${r["id"]}");
      } else {
        await Api.instance.rejectRequest("${r["id"]}");
      }
      if (mounted) {
        showSnack(context, s.t(approve ? "approved" : "rejected"));
        setState(() => _future = Api.instance.requests());
        widget.onChanged();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<List<Json>>(
      future: _future,
      builder: (context, snap) {
        final pending = (snap.data ?? const <Json>[])
            .where((r) => strOf(r, ["status"], "pending") == "pending")
            .toList();
        if (pending.isEmpty) return const SizedBox.shrink();
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text("${s.t("approvals")} (${pending.length})",
                      style: urduHeading(20)),
                  for (final r in pending) ...[
                    const Divider(),
                    Text(workTitle(r),
                        style: const TextStyle(
                            fontSize: 17, fontWeight: FontWeight.w800)),
                    Text(workSubtitle(context, r),
                        style: const TextStyle(color: AppColors.muted)),
                    Row(children: [
                      FilledButton(
                          onPressed: () => _act(r, true),
                          child: Text(s.t("approve"))),
                      const SizedBox(width: 10),
                      OutlinedButton(
                        onPressed: () => _act(r, false),
                        style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.red),
                        child: Text(s.t("reject")),
                      ),
                    ]),
                  ],
                ]),
          ),
        );
      },
    );
  }
}

class _MyRequests extends StatelessWidget {
  const _MyRequests();
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<List<Json>>(
      future: Api.instance.requests(),
      builder: (context, snap) {
        final mine = snap.data ?? const <Json>[];
        if (mine.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.t("approvals"), style: urduHeading(20)),
                    for (final r in mine)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(workSubtitle(context, r)),
                        trailing: Chip(
                            label: Text(s.t(
                                strOf(r, ["status"], "pending") == "pending"
                                    ? "pending"
                                    : strOf(r, ["status"])))),
                      ),
                  ]),
            ),
          ),
        );
      },
    );
  }
}
