import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "accounts.dart";
import "demo_common.dart";
import "office.dart";

/// اکاؤنٹنٹ — accountant section: cash book, bank, party ledger
/// (debit/credit/balance), receipts/payments, expenses, sales/purchase,
/// daily cash closing, khata totals and stock view. Date-range with
/// print / Excel (CSV) / WhatsApp share. Access is the admin-ticked
/// "accounts" permission; the accountant role preset carries it.
class AccountantScreen extends StatefulWidget {
  const AccountantScreen({super.key});
  @override
  State<AccountantScreen> createState() => _AccountantScreenState();
}

class _AccountantScreenState extends State<AccountantScreen> {
  late Future<Json> _load;
  String? _from;
  String? _to;
  String _stmtType = "party";
  final _stmtName = TextEditingController();
  final _ledgerQ = TextEditingController();
  Json? _statement;
  Json? _trial;
  Json? _ledger;
  final _gateQ = TextEditingController();
  Json? _gateResult;

  @override
  void dispose() {
    _stmtName.dispose();
    _ledgerQ.dispose();
    _gateQ.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _load = Api.instance.accountantSummary(from: _from, to: _to);
  }

  void _reload() => setState(
      () => _load = Api.instance.accountantSummary(from: _from, to: _to));

  Future<void> _pick(bool isFrom) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: now,
      firstDate: DateTime(now.year - 5),
      lastDate: DateTime(now.year + 1),
    );
    if (picked == null) return;
    final iso =
        "${picked.year}-${picked.month.toString().padLeft(2, "0")}-${picked.day.toString().padLeft(2, "0")}";
    setState(() => isFrom ? _from = iso : _to = iso);
    _reload();
  }

  String _reportText(BuildContext context, Json d) {
    final s = AppScope.of(context).s;
    final cash = (d["cash"] as Map?)?.cast<String, dynamic>() ?? {};
    final bank = (d["bank"] as Map?)?.cast<String, dynamic>() ?? {};
    final b = StringBuffer()
      ..writeln("Al Ittefaq Rice Mill — ${s.t("accountant")}")
      ..writeln("${strOf(d, ["from"])}  →  ${strOf(d, ["to"])}")
      ..writeln(
          "${s.t("cashBook")}: ${s.t("balance")} ${fmtNum(numOf(cash, ["balance"]))} • ${s.t("cashIn")} ${fmtNum(numOf(cash, ["in"]))} • ${s.t("cashOut")} ${fmtNum(numOf(cash, ["out"]))}")
      ..writeln(
          "${s.t("bank")}: ${s.t("balance")} ${fmtNum(numOf(bank, ["balance"]))} • ${s.t("cashIn")} ${fmtNum(numOf(bank, ["in"]))} • ${s.t("cashOut")} ${fmtNum(numOf(bank, ["out"]))}")
      ..writeln(
          "${s.t("receipts")}: ${fmtNum(numOf(d, ["receipts"]))} • ${s.t("paymentsOut")}: ${fmtNum(numOf(d, ["paymentsOut"]))}")
      ..writeln(
          "${s.t("sales")}: ${fmtNum(numOf(d, ["sales"]))} • ${s.t("purchase")}: ${fmtNum(numOf(d, ["purchase"]))}")
      ..writeln("— ${s.t("partyLedger")} —");
    for (final p in jsonListOf(d["partyLedger"])) {
      b.writeln(
          "${strOf(p, ["party"])}: ${s.t("debit")} ${fmtNum(numOf(p, ["debit"]))} • ${s.t("credit")} ${fmtNum(numOf(p, ["credit"]))} • ${s.t("balance")} ${fmtNum(numOf(p, ["balance"]))}");
    }
    b.writeln("— ${s.t("dailyClosing")} —");
    for (final c in jsonListOf(d["dailyClosing"])) {
      b.writeln(
          "${strOf(c, ["date"])}: ${s.t("cashIn")} ${fmtNum(numOf(c, ["cashIn"]))} • ${s.t("cashOut")} ${fmtNum(numOf(c, ["cashOut"]))} • ${s.t("closingBalance")} ${fmtNum(numOf(c, ["closingBalance"]))}");
    }
    return b.toString();
  }

  String _csv(Json d) {
    final b = StringBuffer("date,account,type,category,person,amount,note\n");
    for (final r in jsonListOf(d["entries"])) {
      String cell(Object? v) =>
          '"${"$v".replaceAll('"', '""')}"';
      b.writeln([
        cell(r["date"]),
        cell(r["account"]),
        cell(r["type"]),
        cell(r["category"]),
        cell(r["person"]),
        cell(r["amount"]),
        cell(r["note"]),
      ].join(","));
    }
    return b.toString();
  }

  Widget _section(String title, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              ...children,
            ],
          ),
        ),
      );

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  style: const TextStyle(fontWeight: FontWeight.w700))),
          Text(value),
        ]),
      );

  Future<void> _showStatement() async {
    try {
      final r = await Api.instance.accountantStatement(
          _stmtType, _stmtName.text.trim(),
          from: _from, to: _to);
      if (mounted) setState(() => _statement = r);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  String _statementText(BuildContext context) {
    final s = AppScope.of(context).s;
    final st = _statement!;
    final b = StringBuffer()
      ..writeln("Al Ittefaq Rice Mill — ${s.t("statement")}")
      ..writeln("${st["name"]}  ${st["from"]} → ${st["to"]}")
      ..writeln("${s.t("openingBalance")}: ${fmtNum(numOf(st, ["openingBalance"]))}");
    for (final l in jsonListOf(st["lines"])) {
      b.writeln(
          "${strOf(l, ["date"])}  ${strOf(l, ["description"])}  ${s.t("debit")} ${fmtNum(numOf(l, ["debit"]))}  ${s.t("credit")} ${fmtNum(numOf(l, ["credit"]))}  ${s.t("balance")} ${fmtNum(numOf(l, ["balance"]))}");
    }
    b.writeln(
        "${s.t("closingBalance")}: ${fmtNum(numOf(st, ["closingBalance"]))}");
    return b.toString();
  }

  Future<void> _quickEntry(String kind) async {
    final s = AppScope.of(context).s;
    final values = await showRecordForm(context,
        title: "${s.t("quickEntry")} — ${s.t(kind == "receipt" ? "receipt" : kind)}",
        fields: [
          FieldSpec("date", s.t("date"), type: FieldType.date, required: true),
          if (kind == "journal") ...[
            FieldSpec("debitAccount", s.t("debitAccount"), required: true),
            FieldSpec("creditAccount", s.t("creditAccount"), required: true),
          ] else
            FieldSpec("account", s.t("account"),
                required: true, defaultValue: "نقد"),
          FieldSpec("person", s.t("partyName")),
          FieldSpec("category", s.t("category")),
          FieldSpec("amount", s.t("amount"),
              type: FieldType.number, required: true),
          FieldSpec("note", s.t("note")),
        ]);
    if (values == null) return;
    try {
      await Api.instance.accountantEntry({...values, "kind": kind});
      if (mounted) {
        showSnack(context, s.t("entrySaved"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<Json>(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: ErrorRetry(error: snap.error!, onRetry: _reload),
          );
        }
        final d = snap.data ?? const <String, dynamic>{};
        final cash = (d["cash"] as Map?)?.cast<String, dynamic>() ?? {};
        final bank = (d["bank"] as Map?)?.cast<String, dynamic>() ?? {};
        final flow = (d["stockFlow"] as Map?)?.cast<String, dynamic>() ?? {};
        final paddy =
            (flow["paddy"] as Map?)?.cast<String, dynamic>() ?? {};
        final rice = (flow["rice"] as Map?)?.cast<String, dynamic>() ?? {};
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("accountant"), style: urduHeading(22)),
            const SizedBox(height: 4),
            Text("${strOf(d, ["from"])}  →  ${strOf(d, ["to"])}",
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: Text("${s.t("fromDate")}: ${_from ?? ""}"),
                onPressed: () => _pick(true),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.calendar_month_outlined, size: 18),
                label: Text("${s.t("toDate")}: ${_to ?? ""}"),
                onPressed: () => _pick(false),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.table_chart_outlined, size: 18),
                label: Text(s.t("excelSheets")),
                onPressed: () => pushAppPage(context, s.t("officeTitle"),
                    const OfficeScreen(initialKind: "sheet")),
              ),
              FilledButton.icon(
                icon: const Icon(Icons.description_outlined, size: 18),
                label: Text(s.t("wordDocs")),
                onPressed: () => pushAppPage(context, s.t("officeTitle"),
                    const OfficeScreen(initialKind: "doc")),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.book_outlined, size: 18),
                label: Text(s.t("cashBook")),
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const Scaffold(
                            body: SafeArea(child: AccountsScreen())))),
              ),
            ]),
            const SizedBox(height: 12),
            StatGrid(stats: [
              (s.t("cashBalance"), fmtNum(numOf(cash, ["balance"]))),
              (s.t("bankBalance"), fmtNum(numOf(bank, ["balance"]))),
              (s.t("receipts"), fmtNum(numOf(d, ["receipts"]))),
              (s.t("paymentsOut"), fmtNum(numOf(d, ["paymentsOut"]))),
              (s.t("sales"), fmtNum(numOf(d, ["sales"]))),
              (s.t("purchase"), fmtNum(numOf(d, ["purchase"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("cashBook"), [
              _row(s.t("cashIn"), fmtNum(numOf(cash, ["in"]))),
              _row(s.t("cashOut"), fmtNum(numOf(cash, ["out"]))),
              _row(s.t("balance"), fmtNum(numOf(cash, ["balance"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("bank"), [
              _row(s.t("cashIn"), fmtNum(numOf(bank, ["in"]))),
              _row(s.t("cashOut"), fmtNum(numOf(bank, ["out"]))),
              _row(s.t("balance"), fmtNum(numOf(bank, ["balance"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("bankAccounts"), [
              for (final b in jsonListOf(d["bankAccounts"]))
                _row(
                    [strOf(b, ["name"]), strOf(b, ["bankName"]),
                     strOf(b, ["accountTitle"]), strOf(b, ["accountNumber"])]
                        .where((e) => e.trim().isNotEmpty).join("  •  "),
                    fmtNum(numOf(b, ["balance"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("pendingCheck"), [
              for (final g in jsonListOf(d["gatePending"])) ...[
                _row(
                    "${s.t("gateNo")} ${fmtNum(numOf(g, ["gateNo"]))} • ${strOf(g, ["party"])} • ${strOf(g, ["nikasiType", "variety", "goods"])}",
                    "${fmtNum(numOf(g, ["bags"]))} • ${fmtNum(numOf(g, ["maund"]))} ${s.t("maund")} • ${strOf(g, ["vehicle"])} • ${strOf(g, ["kantaParchiNo"])}"),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: FilledButton.icon(
                    icon: const Icon(Icons.check_circle_outline, size: 18),
                    label: Text(s.t("gateOk")),
                    onPressed: () async {
                      final values = await showRecordForm(context,
                          title: s.t("gateOk"),
                          fields: [
                            FieldSpec("ratePerMaund", s.t("ratePerMaund"),
                                type: FieldType.number, required: true),
                          ]);
                      if (values == null) return;
                      try {
                        await Api.instance.accountantGateOk(
                            {...values, "gatePassId": g["gatePassId"]});
                        if (mounted) _reload();
                      } catch (e) {
                        if (mounted) showSnack(context, "$e");
                      }
                    },
                  ),
                ),
              ],
            ]),
            const SizedBox(height: 12),
            _section(s.t("nikasiRecord"), [
              _row(s.t("gateAmount"),
                  fmtNum(numOf((d["gateNikasi"] as Map?)?.cast<String, dynamic>() ?? {}, ["amount"]))),
              _row(s.t("receipts"),
                  fmtNum(numOf((d["gateNikasi"] as Map?)?.cast<String, dynamic>() ?? {}, ["received"]))),
              _row(s.t("baqayaAmount"),
                  fmtNum(numOf((d["gateNikasi"] as Map?)?.cast<String, dynamic>() ?? {}, ["baqaya"]))),
              for (final g in jsonListOf(
                  ((d["gateNikasi"] as Map?) ?? {})["gates"]))
                _row(
                    "${s.t("gateNo")} ${fmtNum(numOf(g, ["gateNo"]))} • ${strOf(g, ["party"])} • ${strOf(g, ["nikasiType", "variety", "goods"])}",
                    "${fmtNum(numOf(g, ["amount"]))} • ${s.t("baqayaAmount")} ${fmtNum(numOf(g, ["remaining"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("receivables"), [
              for (final p in jsonListOf(d["receivables"]))
                _row(strOf(p, ["party"]), fmtNum(numOf(p, ["balance"]))),
              _row(s.t("balance"), fmtNum(numOf(d, ["receivablesTotal"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("payables"), [
              for (final p in jsonListOf(d["payables"]))
                _row(strOf(p, ["party"]), fmtNum(-numOf(p, ["balance"]))),
              _row(s.t("balance"), fmtNum(numOf(d, ["payablesTotal"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("khataMoney"), [
              _row(s.t("kitchenMoney"),
                  "${s.t("givenAmount")} ${fmtNum(numOf(sectionOf(sectionOf(d, ["khataMoney"]), ["kitchen"]), ["given"]))} • ${s.t("spentAmount")} ${fmtNum(numOf(sectionOf(sectionOf(d, ["khataMoney"]), ["kitchen"]), ["spent"]))} • ${s.t("balance")} ${fmtNum(numOf(sectionOf(sectionOf(d, ["khataMoney"]), ["kitchen"]), ["balance"]))}"),
              _row(s.t("miscMoney"),
                  fmtNum(numOf(sectionOf(sectionOf(d, ["khataMoney"]), ["misc"]), ["total"]))),
              for (final k in jsonListOf(sectionOf(d, ["khataMoney"])["list"]))
                _row("${strOf(k, ["label"])} (${fmtNum(numOf(k, ["gates"]))})",
                    "${fmtNum(numOf(k, ["total"]))} • ${s.t("paidAmount")} ${fmtNum(numOf(k, ["paid"]))} • ${s.t("baqayaAmount")} ${fmtNum(numOf(k, ["baqaya"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("contractorDetail"), [
              for (final c in jsonListOf(d["contractorDetail"]))
                _row(strOf(c, ["name"]),
                    "${s.t("workAmount")} ${fmtNum(numOf(c, ["work"]))} • ${s.t("advanceAmount")} ${fmtNum(numOf(c, ["advance"]))} • ${s.t("baqayaAmount")} ${fmtNum(numOf(c, ["baqaya"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("salaryDetail"), [
              for (final c in jsonListOf(d["salaryDetail"]))
                _row(strOf(c, ["staff"]),
                    "${fmtNum(numOf(c, ["salary"]))} • ${s.t("advanceAmount")} ${fmtNum(numOf(c, ["advance"]))} • ${s.t("baqayaAmount")} ${fmtNum(numOf(c, ["baqaya"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("gateAccountSearch"), [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _gateQ,
                        decoration: InputDecoration(
                            labelText: s.t("gateNo"),
                            hintText: "1 / پارٹی / گاڑی"))),
                IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () async {
                      try {
                        final r = await Api.instance
                            .accountantGate(_gateQ.text.trim());
                        if (mounted) setState(() => _gateResult = r);
                      } catch (e) {
                        if (mounted) showSnack(context, "$e");
                      }
                    }),
              ]),
              if (_gateResult != null)
                for (final g in jsonListOf(_gateResult!["gates"])) ...[
                  const Divider(),
                  _row(
                      "${s.t("gateNo")} ${fmtNum(numOf(g, ["gateNo"]))} • ${strOf(g, ["party"])}",
                      strOf(g, ["kindLabel"])),
                  _row(strOf(g, ["variety", "goods"]),
                      "${fmtNum(numOf(g, ["bags"]))} • ${fmtNum(numOf(g, ["totalKg"]))} kg • ${fmtNum(numOf(g, ["maund"]))} ${s.t("maund")}"),
                  _row(s.t("ratePerMaund"),
                      fmtNum(numOf(g, ["ratePerMaund"]))),
                  _row(s.t("gateAmount"), fmtNum(numOf(g, ["amount"]))),
                  _row(s.t("paidAmount"), fmtNum(numOf(g, ["paid"]))),
                  _row(s.t("remainingAmount"),
                      fmtNum(numOf(g, ["remaining"]))),
                  _row(s.t("bankPaid"), fmtNum(numOf(g, ["bankPaid"]))),
                  _row(s.t("cashPaid"), fmtNum(numOf(g, ["cashPaid"]))),
                  _row(s.t("partyBalance"),
                      "${fmtNum(numOf(g, ["partyBalance"]))} • ${strOf(g, ["partyBalanceLabel"])}"),
                  for (final pay in jsonListOf(g["payments"]))
                    _row(
                        "${strOf(pay, ["date"])} • ${strOf(pay, ["account"])} • ${strOf(pay, ["bankName"])} ${strOf(pay, ["accountTitle"])} ${strOf(pay, ["bankAccountNumber"])}",
                        fmtNum(numOf(pay, ["amount"]))),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: Text(s.t("gatePaymentAdd")),
                      onPressed: () async {
                        final values = await showRecordForm(context,
                            title: s.t("gatePaymentAdd"),
                            fields: [
                              FieldSpec("date", s.t("date"),
                                  type: FieldType.date, required: true),
                              FieldSpec("account", s.t("paymentAccount"),
                                  required: true, defaultValue: "نقد"),
                              FieldSpec("amount", s.t("amount"),
                                  type: FieldType.number, required: true),
                              FieldSpec("note", s.t("note")),
                            ]);
                        if (values == null) return;
                        try {
                          await Api.instance.accountantGatePayment({
                            ...values,
                            "gatePassId": g["gatePassId"],
                          });
                          final r = await Api.instance
                              .accountantGate(_gateQ.text.trim());
                          if (mounted) {
                            setState(() => _gateResult = r);
                            _reload();
                          }
                        } catch (e) {
                          if (mounted) showSnack(context, "$e");
                        }
                      },
                    ),
                  ),
                ],
            ]),
            const SizedBox(height: 12),
            _section(s.t("partyLedger"), [
              for (final p in jsonListOf(d["partyLedger"]))
                _row(
                    strOf(p, ["party"], "—"),
                    "${s.t("debit")} ${fmtNum(numOf(p, ["debit"]))} • ${s.t("credit")} ${fmtNum(numOf(p, ["credit"]))} • ${s.t("balance")} ${fmtNum(numOf(p, ["balance"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("expenses"), [
              for (final e in jsonListOf(d["expensesByCategory"]))
                _row(strOf(e, ["category"], "—"),
                    fmtNum(numOf(e, ["amount"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("dailyClosing"), [
              for (final c in jsonListOf(d["dailyClosing"]))
                _row(
                    strOf(c, ["date"]),
                    "${s.t("cashIn")} ${fmtNum(numOf(c, ["cashIn"]))} • ${s.t("cashOut")} ${fmtNum(numOf(c, ["cashOut"]))} • ${s.t("closingBalance")} ${fmtNum(numOf(c, ["closingBalance"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("khataTotals"), [
              for (final k in jsonListOf(d["khataTotals"]))
                _row(
                    "${strOf(k, ["label"])} (${fmtNum(numOf(k, ["gates"]))})",
                    fmtNum(numOf(k, ["total"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("stockView"), [
              _row(s.t("paddyRemaining"),
                  fmtNum(numOf(paddy, ["remainingBags"]))),
              _row(s.t("riceRemaining"),
                  fmtNum(numOf(rice, ["remainingBags"]))),
            ]),
            const SizedBox(height: 12),
            _section(s.t("statement"), [
              Wrap(spacing: 8, children: [
                for (final (value, label) in [
                  ("party", s.t("partyStatement")),
                  ("bank", s.t("bankStatement")),
                  ("cash", s.t("cashStatement")),
                  ("account", s.t("account")),
                ])
                  ChoiceChip(
                      label: Text(label),
                      selected: _stmtType == value,
                      onSelected: (_) => setState(() => _stmtType = value)),
              ]),
              const SizedBox(height: 8),
              if (_stmtType == "party" || _stmtType == "account")
                TextField(
                    controller: _stmtName,
                    decoration:
                        InputDecoration(labelText: s.t("partyName"))),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(
                    onPressed: _showStatement,
                    child: Text(s.t("showStatement"))),
                OutlinedButton.icon(
                    icon: const Icon(Icons.table_view_outlined, size: 18),
                    label: Text(s.t("excelReport")),
                    onPressed: () async {
                      try {
                        final bytes =
                            await Api.instance.accountantStatementXlsx(
                                _stmtType, _stmtName.text.trim(),
                                from: _from,
                                to: _to,
                                urdu: AppScope.of(context).isUrdu);
                        await shareBytesFile("statement.xlsx", bytes);
                      } catch (e) {
                        if (mounted) showSnack(context, "$e");
                      }
                    }),
                if (_statement != null) ...[
                  OutlinedButton.icon(
                      icon: const Icon(Icons.print_outlined, size: 18),
                      label: Text(s.t("printReport")),
                      onPressed: () => shareTextFile(
                          "statement.txt", _statementText(context))),
                  OutlinedButton.icon(
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: Text(s.t("whatsappReport")),
                      onPressed: () => launchExternalUrl(
                          "https://wa.me/?text=${Uri.encodeComponent(_statementText(context))}")),
                ],
              ]),
              if (_statement != null) ...[
                const SizedBox(height: 8),
                _row(s.t("openingBalance"),
                    fmtNum(numOf(_statement!, ["openingBalance"]))),
                for (final l in jsonListOf(_statement!["lines"]))
                  _row(
                      "${strOf(l, ["date"])} ${strOf(l, ["description"])}",
                      "${s.t("debit")} ${fmtNum(numOf(l, ["debit"]))} • ${s.t("credit")} ${fmtNum(numOf(l, ["credit"]))} • ${s.t("balance")} ${fmtNum(numOf(l, ["balance"]))}"),
                _row(s.t("closingBalance"),
                    fmtNum(numOf(_statement!, ["closingBalance"]))),
              ],
            ]),
            const SizedBox(height: 12),
            _section(s.t("trialBalance"), [
              FilledButton(
                  onPressed: () async {
                    try {
                      final r = await Api.instance
                          .trialBalance(from: _from, to: _to);
                      if (mounted) setState(() => _trial = r);
                    } catch (e) {
                      if (mounted) showSnack(context, "$e");
                    }
                  },
                  child: Text(s.t("trialBalance"))),
              if (_trial != null)
                for (final a in jsonListOf(_trial!["accounts"]))
                  _row(
                      strOf(a, ["account"]),
                      "${s.t("openingBalance")} ${fmtNum(numOf(a, ["openingBalance"]))} • ${s.t("cashIn")} ${fmtNum(numOf(a, ["cashIn"]))} • ${s.t("cashOut")} ${fmtNum(numOf(a, ["cashOut"]))} • ${s.t("closingBalance")} ${fmtNum(numOf(a, ["closingBalance"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("ledgerSearch"), [
              Row(children: [
                Expanded(
                    child: TextField(
                        controller: _ledgerQ,
                        decoration:
                            InputDecoration(labelText: s.t("ledgerSearch")))),
                IconButton(
                    icon: const Icon(Icons.search),
                    onPressed: () async {
                      try {
                        final r = await Api.instance.ledgerSearch(
                            _ledgerQ.text.trim(),
                            from: _from,
                            to: _to);
                        if (mounted) setState(() => _ledger = r);
                      } catch (e) {
                        if (mounted) showSnack(context, "$e");
                      }
                    }),
              ]),
              if (_ledger != null)
                for (final e in jsonListOf(_ledger!["entries"]))
                  _row(
                      "${strOf(e, ["date"])} ${strOf(e, ["person"])} ${strOf(e, ["category"])}",
                      "${strOf(e, ["type"])} ${fmtNum(numOf(e, ["amount"]))}"),
            ]),
            const SizedBox(height: 12),
            _section(s.t("quickEntry"), [
              Wrap(spacing: 8, runSpacing: 8, children: [
                FilledButton(
                    onPressed: () => _quickEntry("receipt"),
                    child: Text(s.t("receipt"))),
                FilledButton(
                    onPressed: () => _quickEntry("payment"),
                    child: Text(s.t("paymentsOut"))),
                FilledButton(
                    onPressed: () => _quickEntry("journal"),
                    child: Text(s.t("journal"))),
              ]),
            ]),
            const SizedBox(height: 14),
            Wrap(spacing: 10, runSpacing: 10, children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.print_outlined, size: 18),
                label: Text(s.t("printReport")),
                onPressed: () => shareTextFile(
                    "accountant-report.txt", _reportText(context, d)),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.table_view_outlined, size: 18),
                label: Text(s.t("excelReport")),
                onPressed: () async {
                  try {
                    final bytes = await Api.instance.exportXlsx(
                        "accountant", _from ?? strOf(d, ["from"]),
                        _to ?? strOf(d, ["to"]),
                        urdu: AppScope.of(context).isUrdu);
                    await shareBytesFile("al-ittefaq-accountant.xlsx", bytes);
                  } catch (e) {
                    if (mounted) showSnack(context, "$e");
                  }
                },
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.chat_outlined, size: 18),
                label: Text(s.t("whatsappReport")),
                onPressed: () => launchExternalUrl(
                    "https://wa.me/?text=${Uri.encodeComponent(_reportText(context, d))}"),
              ),
            ]),
          ]),
        );
      },
    );
  }
}
