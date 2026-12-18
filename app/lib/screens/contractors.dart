import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";
import "generic_screens.dart";
import "khata.dart";
import "work.dart";

bool _isMain(Json c) =>
    strOf(c, ["level", "type"], "main") != "sub" &&
    strOf(c, ["parentId"]).isEmpty;

String _ratesLine(BuildContext context, Json c) {
  final s = AppScope.of(context).s;
  final rates = ratesOf(c);
  return [
    for (final t in workTypeNames)
      if ((rates[t] ?? 0) != 0) "${s.workType(t)}: ${fmtNum(rates[t]!)}",
  ].join("  •  ");
}

/// Contractors as a tree: main contractor -> sub-contractors -> their
/// labourers. Rates per work type are set per contractor; money lives
/// here and in bills/payments/reports — never on the dashboard.
class ContractorsScreen extends StatefulWidget {
  const ContractorsScreen({super.key});
  @override
  State<ContractorsScreen> createState() => _ContractorsScreenState();
}

class _ContractorsScreenState extends State<ContractorsScreen> {
  late Future<({List<Json> contractors, List<Json> labourers})> _future =
      _load();
  String _query = "";

  Future<({List<Json> contractors, List<Json> labourers})> _load() async {
    final contractors = await Api.instance.list("contractors");
    final labourers = await loadDefs("labourers");
    return (contractors: contractors, labourers: labourers);
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _openForm(List<Json> all, {Json? existing, Json? parent}) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) =>
          _ContractorFormPage(all: all, existing: existing, parent: parent),
    ));
    if (saved == true && mounted) _reload();
  }

  Future<void> _openRates(Json contractor) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _RatesPage(contractor: contractor),
    ));
    if (saved == true && mounted) _reload();
  }

  Future<void> _delete(Json contractor) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDelete")) || !mounted) {
      return;
    }
    try {
      await Api.instance.remove("contractors", "${contractor["id"]}");
      if (mounted) {
        showSnack(context, s.t("deleted"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _addLabourer(Json contractor) async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(
      context,
      title: s.t("addLabourer"),
      fields: [
        FieldSpec("name", s.t("labourerName"), required: true),
        FieldSpec("phone", s.t("phone")),
        FieldSpec("rate", s.t("ratePerBag"), type: FieldType.number),
        FieldSpec("workType", s.t("workType"),
            type: FieldType.dropdown,
            options: [for (final t in workTypeNames) (t, s.workType(t))]),
        FieldSpec("username", s.t("username")),
      ],
    );
    if (values == null || !mounted) return;
    try {
      await Api.instance.create("labourers", {
        ...values,
        "contractor": strOf(contractor, ["name"]),
        "contractorId": contractor["id"],
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final canAdd = user?.can("contractors", "add") ?? false;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: InputDecoration(
                hintText: s.t("search"),
                prefixIcon: const Icon(Icons.search),
                isDense: true,
              ),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          if (canAdd) ...[
            const SizedBox(width: 10),
            NewEntryButton(
                label: "+ ${s.t("addContractor")}",
                onPressed: () async {
              final data = await _future;
              if (mounted) _openForm(data.contractors);
            }),
          ],
        ]),
      ),
      Expanded(
        child: FutureBuilder<({List<Json> contractors, List<Json> labourers})>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState == ConnectionState.waiting) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return Padding(
                padding: const EdgeInsets.all(16),
                child: ErrorRetry(error: snap.error!, onRetry: _reload),
              );
            }
            final all = snap.data!.contractors;
            final labourers = snap.data!.labourers;
            bool matches(Json c) =>
                _query.isEmpty || strOf(c, ["name"]).contains(_query);
            final mains = all.where(_isMain).toList();
            final subsOf = <String, List<Json>>{};
            final orphans = <Json>[];
            for (final c in all.where((c) => !_isMain(c))) {
              final pid = strOf(c, ["parentId"]);
              if (mains.any((m) => "${m["id"]}" == pid)) {
                subsOf.putIfAbsent(pid, () => []).add(c);
              } else {
                orphans.add(c);
              }
            }
            List<Json> labourOf(Json c) => labourers
                .where((l) =>
                    "${l["contractorId"] ?? ""}" == "${c["id"]}" ||
                    (strOf(l, ["contractorId"]).isEmpty &&
                        strOf(l, ["contractor"]) == strOf(c, ["name"])))
                .toList();

            Widget labourRow(Json l, double indent) => Padding(
                  padding: EdgeInsetsDirectional.only(start: indent, top: 6),
                  child: Row(children: [
                    const Icon(Icons.person_outline,
                        size: 18, color: AppColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        [
                          strOf(l, ["name"], "—"),
                          if (strOf(l, ["workType"]).isNotEmpty)
                            s.workType(strOf(l, ["workType"])),
                          if (numOf(l, ["rate"]) != 0)
                            "${s.t("ratePerBag")}: ${fmtNum(numOf(l, ["rate"]))}",
                          strOf(l, ["phone"]),
                        ].where((e) => e.trim().isNotEmpty).join("  •  "),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ),
                  ]),
                );

            Widget contractorCard(Json c, double indent) {
              final isMain = _isMain(c);
              final rates = _ratesLine(context, c);
              final myLabour = labourOf(c);
              return Padding(
                padding: EdgeInsetsDirectional.only(start: indent, bottom: 10),
                child: Card(
                  color: isMain ? Colors.white : AppColors.mint,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Text(strOf(c, ["name"], "—"),
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800)),
                            ),
                            Chip(
                              label: Text(isMain
                                  ? s.t("mainContractor")
                                  : s.t("subContractor")),
                              visualDensity: VisualDensity.compact,
                            ),
                          ]),
                          Text(
                            [
                              strOf(c, ["phone"]),
                              if (strOf(c, ["status"]) == "inactive")
                                s.t("inactive"),
                              if (rates.isNotEmpty) "${s.t("rates")}: $rates",
                            ].where((e) => e.trim().isNotEmpty).join("  •  "),
                            style: const TextStyle(
                                color: AppColors.muted, height: 1.7),
                          ),
                          for (final l in myLabour) labourRow(l, 12),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            FilledButton.icon(
                              icon: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18),
                              label: Text(s.t("openKhata")),
                              onPressed: () => openBoxPage(
                                context,
                                "${strOf(c, ["name"])} — ${s.t("contractorKhata")}",
                                KhataScreen(type: "labour", contractor: c),
                              ),
                            ),
                            OutlinedButton.icon(
                              icon: const Icon(Icons.bar_chart_outlined,
                                  size: 18),
                              label: Text(s.t("details")),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute(
                                  builder: (_) => ContractorDetail(
                                      name: strOf(c, ["name"])),
                                ),
                              ),
                            ),
                            if (user?.can("contractors", "edit") ?? false) ...[
                              OutlinedButton.icon(
                                icon: const Icon(Icons.price_change_outlined,
                                    size: 18),
                                label: Text(s.t("setRates")),
                                onPressed: () => _openRates(c),
                              ),
                              OutlinedButton.icon(
                                icon: const Icon(Icons.edit_outlined, size: 18),
                                label: Text(s.t("edit")),
                                onPressed: () => _openForm(all, existing: c),
                              ),
                            ],
                            if (isMain && canAdd)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.group_add_outlined,
                                    size: 18),
                                label: Text(s.t("addSubContractor")),
                                onPressed: () => _openForm(all, parent: c),
                              ),
                            if (user?.can("labour", "add") ?? false)
                              OutlinedButton.icon(
                                icon: const Icon(Icons.person_add_outlined,
                                    size: 18),
                                label: Text(s.t("addLabourer")),
                                onPressed: () => _addLabourer(c),
                              ),
                            if (user?.can("contractors", "delete") ?? false)
                              OutlinedButton.icon(
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.red),
                                icon: const Icon(Icons.delete_outline, size: 18),
                                label: Text(s.t("delete")),
                                onPressed: () => _delete(c),
                              ),
                          ]),
                        ]),
                  ),
                ),
              );
            }

            final visibleMains = mains
                .where((m) =>
                    matches(m) ||
                    (subsOf["${m["id"]}"] ?? const []).any(matches))
                .toList();
            if (all.isEmpty) {
              return const Padding(
                  padding: EdgeInsets.all(16), child: EmptyState());
            }
            return RefreshIndicator(
              onRefresh: () async => _reload(),
              child: ListView(padding: const EdgeInsets.all(16), children: [
                for (final m in visibleMains) ...[
                  contractorCard(m, 0),
                  for (final sub in (subsOf["${m["id"]}"] ?? const <Json>[])
                      .where(matches))
                    contractorCard(sub, 28),
                ],
                if (orphans.where(matches).isNotEmpty) ...[
                  Text(s.t("orphans"), style: urduHeading(20)),
                  const SizedBox(height: 8),
                  for (final o in orphans.where(matches))
                    contractorCard(o, 0),
                ],
              ]),
            );
          },
        ),
      ),
    ]);
  }
}

/// Add / edit a contractor: name, level (main/sub), parent, phone,
/// status, note and a rate per work type.
class _ContractorFormPage extends StatefulWidget {
  const _ContractorFormPage({required this.all, this.existing, this.parent});
  final List<Json> all;
  final Json? existing;
  final Json? parent;
  @override
  State<_ContractorFormPage> createState() => _ContractorFormPageState();
}

class _ContractorFormPageState extends State<_ContractorFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name =
      TextEditingController(text: strOf(widget.existing ?? const {}, ["name"]));
  late final _phone =
      TextEditingController(text: strOf(widget.existing ?? const {}, ["phone"]));
  late final _note =
      TextEditingController(text: strOf(widget.existing ?? const {}, ["note"]));
  late String _level = widget.parent != null
      ? "sub"
      : strOf(widget.existing ?? const {}, ["level", "type"], "main");
  late String? _parentId = widget.parent != null
      ? "${widget.parent!["id"]}"
      : (strOf(widget.existing ?? const {}, ["parentId"]).isEmpty
          ? null
          : strOf(widget.existing ?? const {}, ["parentId"]));
  late String _status =
      strOf(widget.existing ?? const {}, ["status"], "active");
  late final Map<String, TextEditingController> _rates = {
    for (final t in workTypeNames)
      t: TextEditingController(
          text: (ratesOf(widget.existing ?? const {})[t] ?? 0) == 0
              ? ""
              : "${ratesOf(widget.existing ?? const {})[t]}"),
  };
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _note.dispose();
    for (final c in _rates.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    final data = <String, dynamic>{
      "name": _name.text.trim(),
      "level": _level,
      "type": _level,
      "parentId": _level == "sub" ? _parentId : null,
      "phone": _phone.text.trim(),
      "status": _status,
      "note": _note.text.trim(),
      "rates": {
        for (final t in workTypeNames)
          t: num.tryParse(_rates[t]!.text.trim()) ?? 0,
      },
    };
    try {
      if (widget.existing == null) {
        await Api.instance.create("contractors", data);
      } else {
        await Api.instance
            .update("contractors", "${widget.existing!["id"]}", data);
      }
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
    final mains = widget.all
        .where((c) => _isMain(c) && "${c["id"]}" != "${widget.existing?["id"]}")
        .toList();
    return Scaffold(
      body: Column(children: [
        AppHeader(
            pageTitle: widget.existing == null
                ? s.t("newEntry").replaceAll("+ ", "")
                : s.t("edit")),
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _name,
                          decoration:
                              InputDecoration(labelText: s.t("contractorName")),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? s.t("required")
                              : null,
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _level,
                          decoration: InputDecoration(labelText: s.t("level")),
                          items: [
                            DropdownMenuItem(
                                value: "main",
                                child: Text(s.t("mainContractor"))),
                            DropdownMenuItem(
                                value: "sub",
                                child: Text(s.t("subContractor"))),
                          ],
                          onChanged: (v) =>
                              setState(() => _level = v ?? "main"),
                        ),
                        if (_level == "sub") ...[
                          const SizedBox(height: 14),
                          DropdownButtonFormField<String>(
                            value: mains.any((m) => "${m["id"]}" == _parentId)
                                ? _parentId
                                : null,
                            decoration: InputDecoration(
                                labelText: s.t("parentContractor")),
                            items: [
                              for (final m in mains)
                                DropdownMenuItem(
                                    value: "${m["id"]}",
                                    child: Text(strOf(m, ["name"]))),
                            ],
                            onChanged: (v) => setState(() => _parentId = v),
                            validator: (v) =>
                                v == null ? s.t("required") : null,
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _phone,
                          keyboardType: TextInputType.phone,
                          decoration: InputDecoration(labelText: s.t("phone")),
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _status,
                          decoration: InputDecoration(labelText: s.t("status")),
                          items: [
                            DropdownMenuItem(
                                value: "active", child: Text(s.t("active"))),
                            DropdownMenuItem(
                                value: "inactive",
                                child: Text(s.t("inactive"))),
                          ],
                          onChanged: (v) =>
                              setState(() => _status = v ?? "active"),
                        ),
                        const SizedBox(height: 18),
                        Text(s.t("rates"), style: urduHeading(20)),
                        for (final t in workTypeNames) ...[
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _rates[t],
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            decoration: InputDecoration(
                                labelText:
                                    "${s.workType(t)} — ${s.t("rateFor")}"),
                          ),
                        ],
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _note,
                          maxLines: 3,
                          decoration: InputDecoration(labelText: s.t("note")),
                        ),
                        const SizedBox(height: 18),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context, false),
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
}

/// Rate-only editor: PUT /api/contractors/:id/rates.
class _RatesPage extends StatefulWidget {
  const _RatesPage({required this.contractor});
  final Json contractor;
  @override
  State<_RatesPage> createState() => _RatesPageState();
}

class _RatesPageState extends State<_RatesPage> {
  late final Map<String, TextEditingController> _rates = {
    for (final t in workTypeNames)
      t: TextEditingController(
          text: (ratesOf(widget.contractor)[t] ?? 0) == 0
              ? ""
              : "${ratesOf(widget.contractor)[t]}"),
  };
  bool _busy = false;

  @override
  void dispose() {
    for (final c in _rates.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      await Api.instance.setContractorRates("${widget.contractor["id"]}", {
        for (final t in workTypeNames)
          t: num.tryParse(_rates[t]!.text.trim()) ?? 0,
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
    return Scaffold(
      body: Column(children: [
        AppHeader(
            pageTitle:
                "${s.t("setRates")} — ${strOf(widget.contractor, ["name"])}"),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(children: [
                  for (final t in workTypeNames) ...[
                    TextFormField(
                      controller: _rates[t],
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      decoration: InputDecoration(
                          labelText: "${s.workType(t)} — ${s.t("rateFor")}"),
                    ),
                    const SizedBox(height: 14),
                  ],
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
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
      ]),
    );
  }
}

/// One contractor: today/previous/total work and bill/paid/balance.
class ContractorDetail extends StatelessWidget {
  const ContractorDetail({super.key, required this.name});
  final String name;

  Future<({Json summary, List<Json> work})> _load() async {
    final summary = await Api.instance.summary();
    var work = const <Json>[];
    try {
      work = (await Api.instance.list("work"))
          .where((j) =>
              strOf(j, ["contractorName", "contractor", "person"]) == name)
          .toList();
    } catch (_) {
      work = const [];
    }
    return (summary: summary, work: work);
  }

  Json _mine(Json summary) {
    final raw = summary["contractors"] ?? summary["perContractor"] ?? const [];
    if (raw is List) {
      for (final e in raw) {
        if (e is Map && "${e["name"] ?? e["contractorName"]}" == name) {
          return e.cast<String, dynamic>();
        }
      }
    }
    if (raw is Map && raw[name] is Map) {
      return (raw[name] as Map).cast<String, dynamic>();
    }
    return const {};
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: name),
        Expanded(
          child: FutureBuilder<({Json summary, List<Json> work})>(
            future: _load(),
            builder: (context, snap) {
              if (snap.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snap.hasError) {
                return Padding(
                    padding: const EdgeInsets.all(16),
                    child: ErrorRetry(
                        error: snap.error!,
                        onRetry: () => Navigator.of(context)
                            .pushReplacement(MaterialPageRoute(
                                builder: (_) =>
                                    ContractorDetail(name: name)))));
              }
              final mine = _mine(snap.data!.summary);
              num pick(List<String> keys) => numOf(mine, keys);
              final byType = mine["byType"] is Map
                  ? (mine["byType"] as Map).cast<String, dynamic>()
                  : const <String, dynamic>{};
              return ListView(padding: const EdgeInsets.all(16), children: [
                TripleCard(label: s.t("todayPrevTotal"), values: mine),
                const SizedBox(height: 12),
                for (final type in workTypeNames)
                  if (byType[type] is Map) ...[
                    TripleCard(
                        label: s.workType(type),
                        values: (byType[type] as Map).cast<String, dynamic>()),
                    const SizedBox(height: 12),
                  ],
                Row(children: [
                  Expanded(
                      child: StatCard(
                          label: s.t("totalBill"),
                          value: fmtNum(pick(["bill", "totalBill"])))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: StatCard(
                          label: s.t("paidSoFar"),
                          value: fmtNum(pick(["paid", "payments"])))),
                ]),
                const SizedBox(height: 12),
                StatCard(
                    label: s.t("balance"),
                    value: fmtNum(pick(["balance"]) != 0
                        ? pick(["balance"])
                        : pick(["bill", "totalBill"]) -
                            pick(["paid", "payments"]))),
                const SizedBox(height: 18),
                Text(s.t("work"), style: urduHeading(22)),
                const SizedBox(height: 8),
                if (snap.data!.work.isEmpty) const EmptyState(),
                for (final w in snap.data!.work)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Card(
                      child: ListTile(
                        title: Text(workSubtitle(context, w)),
                        subtitle: Text(strOf(w, ["date"])),
                      ),
                    ),
                  ),
              ]);
            },
          ),
        ),
      ]),
    );
  }
}
