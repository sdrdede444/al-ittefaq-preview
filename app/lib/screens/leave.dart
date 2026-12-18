import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Staff leave application (چھٹی کی درخواست): any staff/worker applies
/// from here; main admin is always notified, company owners only if
/// admin allows it (Admin Tools switch). Admin approves/rejects;
/// approval marks leave in attendance. Applicant sees own status.
class LeaveScreen extends StatefulWidget {
  const LeaveScreen({super.key});
  @override
  State<LeaveScreen> createState() => _LeaveScreenState();
}

class _LeaveScreenState extends State<LeaveScreen> {
  late Future<Json> _load = Api.instance.leaveApplications();
  final _from = TextEditingController(text: todayIso());
  final _to = TextEditingController(text: todayIso());
  final _reason = TextEditingController();
  String _type = "personal";
  bool _busy = false;

  @override
  void dispose() {
    _from.dispose();
    _to.dispose();
    _reason.dispose();
    super.dispose();
  }

  void _reload() =>
      setState(() => _load = Api.instance.leaveApplications());

  Future<void> _pickDate(TextEditingController c) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: DateTime.tryParse(c.text) ?? now,
      firstDate: now.subtract(const Duration(days: 30)),
      lastDate: now.add(const Duration(days: 365)),
    );
    if (picked != null) {
      c.text = picked.toIso8601String().substring(0, 10);
      setState(() {});
    }
  }

  Future<void> _submit() async {
    final s = AppScope.of(context).s;
    if (_reason.text.trim().isEmpty) {
      showSnack(context, s.t("leaveReasonRequired"));
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.applyLeave({
        "fromDate": _from.text.trim(),
        "toDate": _to.text.trim(),
        "type": _type,
        "reason": _reason.text.trim(),
      });
      if (mounted) {
        showSnack(context, s.t("leaveSent"));
        _reason.clear();
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _decide(Json app, String decision) async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      await Api.instance.decideLeave("${app["id"]}", decision);
      if (mounted) {
        showSnack(context,
            s.t(decision == "approved" ? "leaveApproved" : "leaveRejected"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(Json app) async {
    setState(() => _busy = true);
    try {
      await Api.instance.cancelLeave("${app["id"]}");
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _statusLabel(dynamic s, String status) => switch (status) {
        "approved" => s.t("leaveApproved"),
        "rejected" => s.t("leaveRejected"),
        "cancelled" => s.t("leaveCancelled"),
        _ => s.t("leavePending"),
      };

  Color _statusColor(String status) => switch (status) {
        "approved" => Colors.green.shade700,
        "rejected" => Colors.red.shade700,
        "cancelled" => AppColors.muted,
        _ => Colors.orange.shade800,
      };

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final s = scope.s;
    final user = scope.user;
    final isAdmin = user?.isAdmin ?? false;
    return FutureBuilder<Json>(
      future: _load,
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
        final apps = jsonListOf(data["applications"]);
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("leaveApplication"), style: urduHeading(21)),
            const SizedBox(height: 4),
            Text(s.t("leaveHint"),
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        Expanded(
                          child: TextField(
                            controller: _from,
                            readOnly: true,
                            onTap: () => _pickDate(_from),
                            decoration: InputDecoration(
                                labelText: s.t("leaveFrom"),
                                suffixIcon:
                                    const Icon(Icons.calendar_month_outlined)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: _to,
                            readOnly: true,
                            onTap: () => _pickDate(_to),
                            decoration: InputDecoration(
                                labelText: s.t("leaveTo"),
                                suffixIcon:
                                    const Icon(Icons.calendar_month_outlined)),
                          ),
                        ),
                      ]),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: _type,
                        decoration:
                            InputDecoration(labelText: s.t("leaveType")),
                        items: [
                          for (final (v, k) in const [
                            ("personal", "leavePersonal"),
                            ("sick", "leaveSick"),
                            ("emergency", "leaveEmergency"),
                            ("other", "leaveOther"),
                          ])
                            DropdownMenuItem(value: v, child: Text(s.t(k))),
                        ],
                        onChanged: (v) =>
                            setState(() => _type = v ?? "personal"),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _reason,
                        maxLines: 3,
                        decoration: InputDecoration(
                            labelText: s.t("leaveReason"),
                            hintText: s.t("leaveReasonHint")),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _busy ? null : _submit,
                          icon: const Icon(Icons.send_outlined),
                          label: Text(s.t("leaveSubmit")),
                        ),
                      ),
                    ]),
              ),
            ),
            const SizedBox(height: 20),
            Text(
                isAdmin ? s.t("leaveAllApplications") : s.t("leaveMyApplications"),
                style: urduHeading(19)),
            const SizedBox(height: 8),
            if (apps.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(s.t("leaveNone"),
                      style: const TextStyle(color: AppColors.muted)),
                ),
              ),
            for (final app in apps)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [
                          Expanded(
                            child: Text(strOf(app, ["name"]),
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w900)),
                          ),
                          Chip(
                            label: Text(
                                _statusLabel(s, strOf(app, ["status"])),
                                style: TextStyle(
                                    color: _statusColor(
                                        strOf(app, ["status"])),
                                    fontWeight: FontWeight.w800)),
                            visualDensity: VisualDensity.compact,
                          ),
                        ]),
                        const SizedBox(height: 4),
                        Text(
                            "${strOf(app, ["fromDate"])}  ←  ${strOf(app, ["toDate"])}"
                            "  •  ${fmtNum(numOf(app, ["days"]))} ${s.t("days")}",
                            style: const TextStyle(
                                fontWeight: FontWeight.w700)),
                        if (strOf(app, ["reason"]).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(strOf(app, ["reason"])),
                          ),
                        if (strOf(app, ["decisionNote"]).isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(strOf(app, ["decisionNote"]),
                                style:
                                    const TextStyle(color: AppColors.muted)),
                          ),
                        if (strOf(app, ["status"]) == "pending") ...[
                          const SizedBox(height: 10),
                          Wrap(spacing: 8, runSpacing: 8, children: [
                            if (isAdmin) ...[
                              FilledButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _decide(app, "approved"),
                                icon: const Icon(Icons.check),
                                label: Text(s.t("approve")),
                              ),
                              OutlinedButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _decide(app, "rejected"),
                                icon: const Icon(Icons.close),
                                label: Text(s.t("reject")),
                              ),
                            ] else
                              OutlinedButton.icon(
                                onPressed: _busy ? null : () => _cancel(app),
                                icon: const Icon(Icons.undo_outlined),
                                label: Text(s.t("leaveCancel")),
                              ),
                          ]),
                        ],
                      ]),
                ),
              ),
          ]),
        );
      },
    );
  }
}

