import "package:flutter/material.dart";
import "package:intl/intl.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "attendance.dart";
import "demo_common.dart";

/// Staff hazriyan (عملہ حاضریاں): staff list with in/out marking,
/// person detail page (hazri / chutti / salary advance + carry,
/// print proforma, share). Role views: owner sees hazri only, guard
/// only marks in/out, main admin manages staff + salary.
/// Collections: staff + staffsalary (generic CRUD), detail from
/// GET /api/staff/:id/detail, marking writes attendance entries.
class StaffScreen extends StatefulWidget {
  const StaffScreen({super.key});
  @override
  State<StaffScreen> createState() => _StaffScreenState();
}

class _StaffScreenState extends State<StaffScreen> {
  late Future<({List<Json> staff, List<Json> attendance})> _load;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<({List<Json> staff, List<Json> attendance})> _fetch() async {
    final staff = await Api.instance.list("staff");
    var attendance = const <Json>[];
    try {
      attendance = await Api.instance.list("attendance");
    } catch (_) {}
    return (staff: staff, attendance: attendance);
  }

  void _reload() => setState(() => _load = _fetch());

  /// Latest today entry for a person decides in/out status.
  String _statusOf(Json person, List<Json> attendance) {
    final id = "${person["id"]}";
    final name = strOf(person, ["name"]);
    Json? latest;
    for (final a in attendance) {
      if (strOf(a, ["date"]) != todayIso()) continue;
      if ("${a["staffId"] ?? ""}" != id && strOf(a, ["name", "person"]) != name) {
        continue;
      }
      if (latest == null ||
          strOf(a, ["time"]).compareTo(strOf(latest, ["time"])) >= 0) {
        latest = a;
      }
    }
    if (latest == null) return "none";
    final type = strOf(latest, ["type", "kind"]);
    return (type == "departure" || type == "out") ? "out" : "in";
  }

  Future<void> _mark(Json person, String type) async {
    final s = AppScope.of(context).s;
    setState(() => _busyId = "${person["id"]}");
    try {
      await Api.instance.create("attendance", {
        "name": strOf(person, ["name"]),
        "staffId": person["id"],
        "type": type,
        "date": todayIso(),
        "time": DateFormat("HH:mm").format(DateTime.now()),
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _addStaff() async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(
      context,
      title: s.t("addStaff"),
      fields: [
        FieldSpec("name", s.t("personName"), required: true),
        FieldSpec("mobile", s.t("mobileNumber")),
        FieldSpec("department", s.t("department")),
        FieldSpec("designation", s.t("departmentHint")),
        FieldSpec("monthlySalary", s.t("monthlySalary"),
            type: FieldType.number),
        FieldSpec("joinDate", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
    );
    if (values == null || !mounted) return;
    try {
      await Api.instance.create("staff", values);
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
    final role = user?.role ?? "";
    final isOwner = role == "owner";
    final isGuard = role == "guard" || role == "gatekeeper";
    // Owner: hazri only. Guard: mark only. Admin / attendance-add: mark.
    final canMark = !isOwner &&
        (isGuard || (user?.can("attendance", "add") ?? false));
    final canManage = user?.isAdmin ?? false;
    return FutureBuilder(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final staff = snap.data?.staff ?? const <Json>[];
        final attendance = snap.data?.attendance ?? const <Json>[];
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Row(children: [
              Expanded(
                child: Text(s.t("hazriyan"), style: urduHeading(22)),
              ),
              OutlinedButton.icon(
                onPressed: () => pushAppPage<void>(
                    context, s.t("attendanceRegister"),
                    const AttendanceScreen()),
                icon: const Icon(Icons.list_alt_outlined, size: 18),
                label: Text(s.t("attendanceRegister")),
              ),
            ]),
            const SizedBox(height: 6),
            Text("${s.t("date")}: ${todayIso()}",
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            if (canManage)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: NewEntryButton(
                  label: "+ ${s.t("addStaff")}",
                  onPressed: _addStaff,
                ),
              ),
            const SizedBox(height: 12),
            if (snap.hasData && staff.isEmpty) const EmptyState(),
            for (final person in staff)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          InkWell(
                            onTap: () async {
                              final changed = await pushAppPage<bool>(
                                context,
                                strOf(person, ["name"], "—"),
                                StaffDetailScreen(person: person),
                              );
                              if (changed == true && mounted) _reload();
                            },
                            child: Row(children: [
                              CircleAvatar(
                                backgroundColor: AppColors.mint,
                                foregroundColor: AppColors.green,
                                child: const Icon(Icons.person_outline,
                                    size: 20),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(strOf(person, ["name"], "—"),
                                          style: const TextStyle(
                                              fontSize: 17,
                                              fontWeight: FontWeight.w800)),
                                      Text(
                                        [
                                          strOf(person,
                                              ["department", "designation"]),
                                          strOf(person, ["mobile", "phone"]),
                                        ]
                                            .where((e) => e.trim().isNotEmpty)
                                            .join("  •  "),
                                        style: const TextStyle(
                                            color: AppColors.muted),
                                      ),
                                    ]),
                              ),
                              _statusChip(s, _statusOf(person, attendance)),
                            ]),
                          ),
                          if (canMark) ...[
                            const SizedBox(height: 12),
                            Row(children: [
                              Expanded(
                                child: FilledButton.icon(
                                  onPressed: _busyId == "${person["id"]}"
                                      ? null
                                      : () => _mark(person, "arrival"),
                                  icon: const Icon(Icons.login, size: 18),
                                  label: Text(s.t("markIn")),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: OutlinedButton.icon(
                                  onPressed: _busyId == "${person["id"]}"
                                      ? null
                                      : () => _mark(person, "departure"),
                                  icon: const Icon(Icons.logout, size: 18),
                                  label: Text(s.t("markOut")),
                                ),
                              ),
                            ]),
                          ],
                        ]),
                  ),
                ),
              ),
          ]),
        );
      },
    );
  }

  Widget _statusChip(dynamic s, String status) {
    final (label, color) = switch (status) {
      "in" => (s.t("insideNow") as String, AppColors.green),
      "out" => (s.t("outsideNow") as String, AppColors.gold),
      _ => (s.t("notMarked") as String, AppColors.muted),
    };
    return Chip(
      label: Text(label,
          style: const TextStyle(
              color: Colors.white, fontSize: 12, fontWeight: FontWeight.w700)),
      backgroundColor: color,
      visualDensity: VisualDensity.compact,
    );
  }
}

/// Person page: hazri, chutti, salary/advance/carry (hidden for owner
/// and guard), proforma print/share, WhatsApp, admin salary entry.
class StaffDetailScreen extends StatefulWidget {
  const StaffDetailScreen({super.key, required this.person});
  final Json person;
  @override
  State<StaffDetailScreen> createState() => _StaffDetailScreenState();
}

class _StaffDetailScreenState extends State<StaffDetailScreen> {
  late Future<Json> _load;

  @override
  void initState() {
    super.initState();
    _load = _fetch();
  }

  Future<Json> _fetch() async {
    try {
      return await Api.instance.staffDetail("${widget.person["id"]}");
    } catch (_) {
      // Fall back to local collections so the page still works.
      var attendance = const <Json>[];
      var salary = const <Json>[];
      try {
        attendance = await Api.instance.list("attendance");
      } catch (_) {}
      try {
        salary = await Api.instance.list("staffsalary");
      } catch (_) {}
      final id = "${widget.person["id"]}";
      final name = strOf(widget.person, ["name"]);
      bool mine(Json j) =>
          "${j["staffId"] ?? ""}" == id ||
          strOf(j, ["name", "person"]) == name;
      return {
        "staff": widget.person,
        "attendance": [for (final a in attendance) if (mine(a)) a],
        "salary": [for (final r in salary) if (mine(r)) r],
      };
    }
  }

  void _reload() => setState(() => _load = _fetch());

  Future<void> _addSalaryEntry() async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(
      context,
      title: s.t("addSalaryEntry"),
      fields: [
        FieldSpec("kind", s.t("dataType"),
            type: FieldType.dropdown,
            defaultValue: "advance",
            options: [
              ("advance", s.t("salaryAdvance")),
              ("salary", s.t("paidSalary")),
              ("carry", s.t("carryForward")),
              ("chutti", s.t("chutti")),
            ]),
        FieldSpec("amount", s.t("amount"), type: FieldType.number),
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
    );
    if (values == null || !mounted) return;
    try {
      await Api.instance.create("staffsalary", {
        ...values,
        "staffId": widget.person["id"],
        "name": strOf(widget.person, ["name"]),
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
    final role = state.user?.role ?? "";
    final hazriOnly = role == "owner" || role == "guard" ||
        role == "gatekeeper";
    final canManage = state.user?.isAdmin ?? false;
    return FutureBuilder<Json>(
      future: _load,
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
        final detail = snap.data ?? const {};
        final person = sectionOf(detail, ["staff", "person"]).isNotEmpty
            ? sectionOf(detail, ["staff", "person"])
            : widget.person;
        final hazri = jsonListOf(detail["attendance"] ??
            detail["hazri"] ??
            detail["entries"]);
        final chutti = jsonListOf(detail["chutti"] ?? detail["leaves"]);
        final salaryRows = jsonListOf(
            detail["salary"] ?? detail["salaryRows"] ?? detail["advances"]);
        num sumKind(String kind) => salaryRows
            .where((r) => strOf(r, ["kind", "type"]) == kind)
            .fold<num>(0, (a, r) => a + numOf(r, ["amount"]));
        final monthly = numOf(detail, ["monthlySalary"]) != 0
            ? numOf(detail, ["monthlySalary"])
            : numOf(person, ["monthlySalary", "salary"]);
        final advance = numOf(detail, ["advance", "totalAdvance"]) != 0
            ? numOf(detail, ["advance", "totalAdvance"])
            : sumKind("advance");
        final paidSalary = numOf(detail, ["paidSalary"]) != 0
            ? numOf(detail, ["paidSalary"])
            : sumKind("salary");
        final carry = numOf(detail, ["carryForward", "carry"]) != 0
            ? numOf(detail, ["carryForward", "carry"])
            : sumKind("carry");
        final remaining = numOf(detail, ["remainingSalary", "balance"]) != 0
            ? numOf(detail, ["remainingSalary", "balance"])
            : monthly + carry - advance - paidSalary;
        final presentDays = numOf(detail, ["presentDays", "present"]) != 0
            ? numOf(detail, ["presentDays", "present"])
            : hazri
                .where((a) =>
                    strOf(a, ["type", "kind"]) == "arrival" ||
                    strOf(a, ["type", "kind"]) == "present" ||
                    strOf(a, ["type", "kind"]) == "in")
                .length;
        final chuttiDays = numOf(detail, ["chuttiDays", "leavesCount"]) != 0
            ? numOf(detail, ["chuttiDays", "leavesCount"])
            : chutti.length +
                salaryRows
                    .where((r) => strOf(r, ["kind", "type"]) == "chutti")
                    .length;
        final proforma = StringBuffer()
          ..writeln("Al Ittefaq Rice Mill — ${s.t("proforma")}")
          ..writeln("${s.t("personName")}: ${strOf(person, ["name"])}")
          ..writeln(
              "${s.t("department")}: ${strOf(person, ["department", "designation"])}")
          ..writeln("${s.t("present")}: ${fmtNum(presentDays)}")
          ..writeln("${s.t("chuttiyan")}: ${fmtNum(chuttiDays)}");
        if (!hazriOnly) {
          proforma
            ..writeln("${s.t("monthlySalary")}: ${fmtNum(monthly)}")
            ..writeln("${s.t("salaryAdvance")}: ${fmtNum(advance)}")
            ..writeln("${s.t("paidSalary")}: ${fmtNum(paidSalary)}")
            ..writeln("${s.t("carryForward")}: ${fmtNum(carry)}")
            ..writeln("${s.t("remainingSalary")}: ${fmtNum(remaining)}");
        }
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(strOf(person, ["name"], "—"), style: urduHeading(22)),
            const SizedBox(height: 10),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  detailLine(s.t("department"),
                      strOf(person, ["department", "designation"])),
                  detailLine(
                      s.t("mobileNumber"), strOf(person, ["mobile", "phone"])),
                  detailLine(s.t("present"), fmtNum(presentDays)),
                  detailLine(s.t("chuttiyan"), fmtNum(chuttiDays)),
                  if (!hazriOnly) ...[
                    const Divider(height: 22),
                    detailLine(s.t("monthlySalary"), fmtNum(monthly)),
                    detailLine(s.t("salaryAdvance"), fmtNum(advance)),
                    detailLine(s.t("paidSalary"), fmtNum(paidSalary)),
                    detailLine(s.t("carryForward"), fmtNum(carry)),
                    detailLine(s.t("remainingSalary"), fmtNum(remaining),
                        bold: true),
                  ],
                ]),
              ),
            ),
            const SizedBox(height: 14),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: () => printShareText(
                    "proforma-${strOf(person, ["name"])}.txt",
                    proforma.toString()),
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(s.t("printProforma")),
              ),
              OutlinedButton.icon(
                onPressed: () => sharePlainText(proforma.toString()),
                icon: const Icon(Icons.share_outlined, size: 18),
                label: Text(s.t("shareText")),
              ),
              if (strOf(person, ["mobile", "phone"]).isNotEmpty)
                OutlinedButton.icon(
                  onPressed: () => launchExternalUrl(whatsappUrlFor(
                      strOf(person, ["mobile", "phone"]),
                      proforma.toString())),
                  icon: const Icon(Icons.chat_outlined, size: 18),
                  label: Text(s.t("whatsapp")),
                ),
              if (canManage)
                OutlinedButton.icon(
                  onPressed: _addSalaryEntry,
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: Text(s.t("addSalaryEntry")),
                ),
              if (canManage)
                OutlinedButton.icon(
                  onPressed: () async {
                    if (!await confirmDialog(context, s.t("confirmDelete")) ||
                        !context.mounted) {
                      return;
                    }
                    try {
                      await Api.instance
                          .remove("staff", "${widget.person["id"]}");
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
            const SizedBox(height: 18),
            Text(s.t("hazriDetail"),
                style:
                    const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            if (hazri.isEmpty) const EmptyState(),
            for (final a in hazri)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: ListTile(
                    leading: Icon(
                      strOf(a, ["type", "kind"]) == "departure"
                          ? Icons.logout
                          : Icons.login,
                      color: AppColors.green,
                    ),
                    title: Text(attendanceLabel(
                        context, strOf(a, ["type", "kind"], "arrival"))),
                    subtitle: Text([
                      strOf(a, ["date"]),
                      strOf(a, ["time"]),
                      strOf(a, ["note"]),
                    ].where((e) => e.trim().isNotEmpty).join("  •  ")),
                  ),
                ),
              ),
            if (chutti.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t("chuttiyan"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final c in chutti)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.event_busy_outlined,
                          color: AppColors.gold),
                      title: Text(strOf(c, ["date"], "—")),
                      subtitle: Text(strOf(c, ["note", "reason"])),
                    ),
                  ),
                ),
            ],
            if (!hazriOnly && salaryRows.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(s.t("salary"),
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              for (final r in salaryRows)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      leading: const Icon(Icons.payments_outlined,
                          color: AppColors.green),
                      title: Text(
                        switch (strOf(r, ["kind", "type"])) {
                          "salary" => s.t("paidSalary"),
                          "carry" => s.t("carryForward"),
                          "chutti" => s.t("chutti"),
                          _ => s.t("salaryAdvance"),
                        },
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text([
                        strOf(r, ["date"]),
                        strOf(r, ["note"]),
                      ].where((e) => e.trim().isNotEmpty).join("  •  ")),
                      trailing: Text(fmtNum(numOf(r, ["amount"])),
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
