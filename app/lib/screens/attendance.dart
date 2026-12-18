import "package:flutter/material.dart";
import "package:intl/intl.dart";

import "../api.dart";
import "../models.dart";
import "../widgets.dart";
import "module_screen.dart";

const attendanceTypes = ["arrival", "departure", "break_start", "break_end"];

String attendanceLabel(BuildContext context, String type) {
  final s = AppScope.of(context).s;
  return s.t(switch (type) {
    "departure" => "departure",
    "break_start" => "breakStart",
    "break_end" => "breakEnd",
    _ => "arrival",
  });
}

/// Guard attendance: arrival / departure / break start / break end,
/// repeatable through the day. Quick buttons stamp the current time.
class AttendanceScreen extends StatefulWidget {
  const AttendanceScreen({super.key});
  @override
  State<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends State<AttendanceScreen> {
  final _name = TextEditingController();
  int _refresh = 0;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _quick(String type) async {
    final s = AppScope.of(context).s;
    if (_name.text.trim().isEmpty) {
      showSnack(context, "${s.t("personName")}: ${s.t("required")}");
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.create("attendance", {
        "name": _name.text.trim(),
        "type": type,
        "date": todayIso(),
        "time": DateFormat("HH:mm").format(DateTime.now()),
      });
      if (mounted) {
        showSnack(context, s.t("saved"));
        setState(() => _refresh++);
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
    final canWrite = state.user?.can("attendance", "add") ?? false;
    return ModuleScreen(
      key: ValueKey(_refresh),
      module: "attendance",
      title: s.t("attendance"),
      canCreate: canWrite,
      fields: [
        FieldSpec("name", s.t("personName"), required: true),
        FieldSpec("type", s.t("direction"),
            type: FieldType.dropdown,
            required: true,
            defaultValue: "arrival",
            options: [
              for (final t in attendanceTypes) (t, attendanceLabel(context, t)),
            ]),
        FieldSpec("date", s.t("date"),
            type: FieldType.date, defaultValue: todayIso()),
        FieldSpec("time", s.t("time"),
            defaultValue: DateFormat("HH:mm").format(DateTime.now())),
        FieldSpec("note", s.t("note"), type: FieldType.textarea),
      ],
      titleOf: (j) =>
          "${strOf(j, ["name", "person"], "—")} — ${attendanceLabel(context, strOf(j, ["type"]))}",
      subtitleOf: (j) => [
        strOf(j, ["date"]),
        strOf(j, ["time"]),
        strOf(j, ["note"]),
      ].where((e) => e.trim().isNotEmpty).join("  •  "),
      extraTop: canWrite
          ? Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(children: [
                  TextField(
                    controller: _name,
                    decoration: InputDecoration(labelText: s.t("personName")),
                  ),
                  const SizedBox(height: 12),
                  Wrap(spacing: 10, runSpacing: 10, children: [
                    for (final t in attendanceTypes)
                      FilledButton(
                        onPressed: _busy ? null : () => _quick(t),
                        child: Text(attendanceLabel(context, t)),
                      ),
                  ]),
                ]),
              ),
            )
          : null,
    );
  }
}
