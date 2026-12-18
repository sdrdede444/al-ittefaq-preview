import "dart:typed_data";

import "package:flutter/material.dart";
import "package:flutter/services.dart" show rootBundle;
import "package:pdf/pdf.dart";
import "package:pdf/widgets.dart" as pw;
import "package:printing/printing.dart";
import "package:share_plus/share_plus.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "demo_common.dart";

/// Letterhead print system (fix47): contractor letterhead report as a
/// real PDF, system print dialog (printer select/connect on Android,
/// Windows and browser), PDF share (WhatsApp etc.) and WhatsApp text.
/// Urdu text uses the bundled Noto Naskh Arabic font in the PDF.
class LetterheadReport {
  const LetterheadReport({
    required this.title,
    this.subtitle = "",
    this.meta = const [],
    this.headers = const [],
    this.rows = const [],
    this.totals = const [],
    this.footerNote = "",
  });
  final String title;
  final String subtitle;
  final List<(String, String)> meta;
  final List<String> headers;
  final List<List<String>> rows;
  final List<(String, String)> totals;
  final String footerNote;

  String get plainText {
    final b = StringBuffer()
      ..writeln("Al Ittefaq Rice Mill")
      ..writeln("Cantonment Area Chowk Bahdar Pur, Rahim Yar Khan")
      ..writeln(title);
    if (subtitle.isNotEmpty) b.writeln(subtitle);
    for (final (k, v) in meta) {
      b.writeln("$k: $v");
    }
    b.writeln();
    if (headers.isNotEmpty) b.writeln(headers.join(" | "));
    for (final r in rows) {
      b.writeln(r.join(" | "));
    }
    b.writeln();
    for (final (k, v) in totals) {
      b.writeln("$k: $v");
    }
    if (footerNote.isNotEmpty) b.writeln(footerNote);
    return b.toString();
  }
}

Future<pw.Font> _font(String asset) async =>
    pw.Font.ttf(await rootBundle.load(asset));

Future<Uint8List> buildLetterheadPdf(LetterheadReport r) async {
  final regular = await _font("assets/fonts/NotoNaskhArabic-Regular.ttf");
  final bold = await _font("assets/fonts/NotoNaskhArabic-Bold.ttf");
  final doc = pw.Document();
  const green = PdfColor.fromInt(0xFF046A38);
  const gold = PdfColor.fromInt(0xFFC9A227);
  pw.TextStyle st(double size, {bool b = false, PdfColor? c}) => pw.TextStyle(
      font: b ? bold : regular, fontSize: size, color: c);
  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 36),
    header: (ctx) => pw.Column(children: [
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Text("Al Ittefaq Rice Mill", style: st(20, b: true, c: green)),
          pw.Text("Cantonment Area Chowk Bahdar Pur, Rahim Yar Khan",
              style: st(9)),
          pw.Text("Tel: 068-5674500 / 0300-9676620", style: st(9)),
        ]),
        pw.Container(
          padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: pw.BoxDecoration(
              color: green, borderRadius: pw.BorderRadius.circular(8)),
          child: pw.Text("الاتفاق",
              style: st(16, b: true, c: PdfColors.white)),
        ),
      ]),
      pw.SizedBox(height: 6),
      pw.Container(height: 2.5, color: gold),
      pw.SizedBox(height: 10),
    ]),
    footer: (ctx) => pw.Column(children: [
      pw.Container(height: 1, color: gold),
      pw.SizedBox(height: 4),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text("Al Ittefaq Rice Mill — printed report", style: st(8)),
        pw.Text("${ctx.pageNumber} / ${ctx.pagesCount}", style: st(8)),
      ]),
    ]),
    build: (ctx) => [
      pw.Text(r.title, style: st(17, b: true, c: green)),
      if (r.subtitle.isNotEmpty) pw.Text(r.subtitle, style: st(11)),
      pw.SizedBox(height: 8),
      for (final (k, v) in r.meta)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 2),
          child: pw.Row(children: [
            pw.SizedBox(width: 170, child: pw.Text(k, style: st(10))),
            pw.Expanded(child: pw.Text(v, style: st(10, b: true))),
          ]),
        ),
      pw.SizedBox(height: 10),
      if (r.headers.isNotEmpty)
        pw.TableHelper.fromTextArray(
          headers: r.headers,
          data: r.rows,
          headerStyle: st(9.5, b: true, c: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: green),
          cellStyle: st(9.5),
          cellAlignment: pw.Alignment.centerLeft,
          border: pw.TableBorder.all(color: gold, width: 0.5),
        ),
      pw.SizedBox(height: 12),
      for (final (k, v) in r.totals)
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 3),
          child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(k, style: st(11, b: true)),
                pw.Text(v, style: st(11, b: true, c: green)),
              ]),
        ),
      if (r.footerNote.isNotEmpty) ...[
        pw.SizedBox(height: 10),
        pw.Text(r.footerNote, style: st(9)),
      ],
      pw.SizedBox(height: 28),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Column(children: [
          pw.Container(width: 150, height: 1, color: PdfColors.black),
          pw.Text("Contractor signature", style: st(9)),
        ]),
        pw.Column(children: [
          pw.Container(width: 150, height: 1, color: PdfColors.black),
          pw.Text("Admin signature", style: st(9)),
        ]),
      ]),
    ],
  ));
  return doc.save();
}

/// System print dialog — user selects/connects the printer there
/// (Android print service, Windows printer, browser print).
Future<void> printLetterhead(LetterheadReport r) async {
  await Printing.layoutPdf(
      name: "Al-Ittefaq-${r.title}",
      onLayout: (_) => buildLetterheadPdf(r));
}

/// Share the PDF file (choose WhatsApp in the share sheet to send it).
Future<void> shareLetterheadPdf(LetterheadReport r) async {
  final bytes = await buildLetterheadPdf(r);
  await Share.shareXFiles([
    XFile.fromData(bytes,
        name: "Al-Ittefaq-report.pdf", mimeType: "application/pdf")
  ], text: r.title);
}

/// WhatsApp: text report to the contractor number (wa.me cannot attach
/// files; use shareLetterheadPdf to send the PDF itself via WhatsApp).
Future<void> whatsappLetterhead(LetterheadReport r, String mobile) async {
  if (mobile.trim().isEmpty) {
    await shareLetterheadPdf(r);
    return;
  }
  await launchExternalUrl(whatsappUrlFor(mobile, r.plainText));
}

/// Print centre: select a report, then print / PDF / WhatsApp it.
class PrintCentre extends StatefulWidget {
  const PrintCentre({super.key});
  @override
  State<PrintCentre> createState() => _PrintCentreState();
}

class _PrintCentreState extends State<PrintCentre> {
  String _kind = "contractor";
  String _contractor = "";
  List<Json> _contractors = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    Api.instance.list("contractors").then((c) {
      if (mounted) {
        setState(() {
          _contractors = c;
          if (c.isNotEmpty) {
            _contractor = strOf(c.first, ["name", "contractorName"]);
          }
        });
      }
    }).catchError((_) {});
  }

  Future<LetterheadReport> _build() async {
    final s = AppScope.of(context).s;
    final today = isoOf(DateTime.now());
    if (_kind == "contractor") {
      final summary = await Api.instance.summary();
      final raw = summary["contractors"] ?? summary["perContractor"] ?? [];
      Json mine = const {};
      if (raw is List) {
        for (final e in raw) {
          if (e is Map &&
              "${e["name"] ?? e["contractorName"]}" == _contractor) {
            mine = e.cast<String, dynamic>();
          }
        }
      }
      var work = const <Json>[];
      try {
        work = (await Api.instance.list("work"))
            .where((j) =>
                strOf(j, ["contractorName", "contractor", "person"]) ==
                _contractor)
            .toList();
      } catch (_) {}
      final bill = numOf(mine, ["bill", "totalBill"]);
      final paid = numOf(mine, ["paid", "payments"]);
      return LetterheadReport(
        title: "${s.t("contractorReport")} — $_contractor",
        meta: [(s.t("date"), today), (s.t("contractor"), _contractor)],
        headers: [s.t("date"), s.t("work"), s.t("qty"), s.t("rate"), s.t("amount")],
        rows: [
          for (final w in work)
            [
              strOf(w, ["date"]),
              strOf(w, ["type", "workType"]),
              fmtNum(numOf(w, ["qty", "quantity", "bags"])),
              fmtNum(numOf(w, ["rate"])),
              fmtNum(numOf(w, ["amount", "total"])),
            ]
        ],
        totals: [
          (s.t("totalBill"), fmtNum(bill)),
          (s.t("paidSoFar"), fmtNum(paid)),
          (s.t("balance"), fmtNum(bill - paid)),
        ],
      );
    }
    final from = isoOf(DateTime(DateTime.now().year, DateTime.now().month, 1));
    final report = await Api.instance.report(from, today);
    final rows = <List<String>>[];
    report.forEach((k, v) {
      if (v is List) {
        rows.add([k, "${v.length}"]);
      } else if (v is Map) {
        v.forEach((kk, vv) => rows.add(["$k — $kk", "$vv"]));
      } else {
        rows.add([k, "$v"]);
      }
    });
    return LetterheadReport(
      title: s.t(_kind == "daily" ? "dailyReport" : "reports"),
      meta: [(s.t("fromDate"), from), (s.t("toDate"), today)],
      headers: [s.t("item"), s.t("total")],
      rows: rows,
    );
  }

  Future<void> _run(Future<void> Function(LetterheadReport) action) async {
    setState(() => _busy = true);
    try {
      await action(await _build());
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String get _mobile {
    for (final c in _contractors) {
      if (strOf(c, ["name", "contractorName"]) == _contractor) {
        return strOf(c, ["phone", "mobile"]);
      }
    }
    return "";
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(s.t("printCentre"), style: urduHeading(20)),
          const SizedBox(height: 4),
          Text(s.t("printCentreNote"),
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, children: [
            for (final (kind, label) in [
              ("contractor", s.t("contractorReport")),
              ("daily", s.t("dailyReport")),
              ("month", s.t("reports")),
            ])
              ChoiceChip(
                label: Text(label),
                selected: _kind == kind,
                onSelected: (_) => setState(() => _kind = kind),
              ),
          ]),
          if (_kind == "contractor") ...[
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _contractor.isEmpty ? null : _contractor,
              decoration: InputDecoration(labelText: s.t("contractor")),
              items: [
                for (final c in _contractors)
                  DropdownMenuItem(
                      value: strOf(c, ["name", "contractorName"]),
                      child: Text(strOf(c, ["name", "contractorName"]))),
              ],
              onChanged: (v) => setState(() => _contractor = v ?? ""),
            ),
          ],
          const SizedBox(height: 14),
          Wrap(spacing: 10, runSpacing: 10, children: [
            FilledButton.icon(
              onPressed: _busy ? null : () => _run(printLetterhead),
              icon: const Icon(Icons.print_outlined),
              label: Text(s.t("printNow")),
            ),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _run(shareLetterheadPdf),
              icon: const Icon(Icons.picture_as_pdf_outlined),
              label: Text(s.t("sendPdf")),
            ),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _run((r) => whatsappLetterhead(r, _mobile)),
              icon: const Icon(Icons.chat_outlined),
              label: Text(s.t("whatsapp")),
            ),
          ]),
        ]),
      ),
    );
  }
}
