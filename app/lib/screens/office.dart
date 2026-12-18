import "dart:convert";
import "dart:math" as math;

import "package:file_picker/file_picker.dart";
import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Excel-like sheets + Word-like documents inside the accountant
/// section (Shan: APK + desktop, poora Excel/Word jaisa system).
/// Microsoft Excel itself cannot be bundled (it is Microsoft's
/// software); this is our own Excel-like system: cells, formulas
/// (SUM/AVERAGE/MIN/MAX/COUNT/COUNTA/IF/AND/OR/NOT/ROUND/ROUNDUP/
/// ROUNDDOWN/ABS/SQRT/POWER/MOD/INT/SUMIF/COUNTIF/AVERAGEIF/VLOOKUP/
/// INDEX/MATCH/CONCAT/LEFT/RIGHT/MID/LEN/UPPER/LOWER/TRIM/TODAY/NOW/
/// DATE/YEAR/MONTH/DAY and more, ranges, + - * / ^ & %),
/// multiple sheets, saved on the server, real .xlsx import/export
/// (formulas included, opens in Excel) and Word-like documents
/// (bold/italic/underline, size, heading, alignment) with real
/// .docx import/export. Same screen runs on Android APK, Windows
/// desktop and web because it is one Flutter codebase.
class OfficeScreen extends StatefulWidget {
  const OfficeScreen({super.key, this.initialKind = "sheet"});
  final String initialKind;
  @override
  State<OfficeScreen> createState() => _OfficeScreenState();
}

class _OfficeScreenState extends State<OfficeScreen> {
  late Future<List<Json>> _load;
  late String _kind = widget.initialKind;

  @override
  void initState() {
    super.initState();
    _load = Api.instance.list("officedocs");
  }

  void _reload() => setState(() => _load = Api.instance.list("officedocs"));

  Future<void> _newDoc(String kind) async {
    final s = AppScope.of(context).s;
    final doc = <String, dynamic>{
      "kind": kind,
      "title": kind == "doc" ? s.t("newWordDoc") : s.t("newExcelSheet"),
      if (kind == "sheet")
        "sheets": [
          {"name": "Sheet1", "cells": <String, dynamic>{}}
        ],
      if (kind == "doc")
        "paragraphs": [
          {"text": "", "size": 14, "align": "right"}
        ],
    };
    await pushAppPage(context,
        kind == "doc" ? s.t("wordDoc") : s.t("excelSheet"),
        kind == "doc" ? DocEditor(doc: doc) : SheetEditor(doc: doc));
    _reload();
  }

  Future<void> _import() async {
    final s = AppScope.of(context).s;
    try {
      final result = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ["xlsx", "docx"],
          withData: true);
      final file = result?.files.single;
      if (file?.bytes == null) return;
      final r = await Api.instance.officeImport(file!.name, file.bytes!);
      if (!mounted) return;
      showSnack(context, s.t("officeImported"));
      final item = (r["item"] as Map?)?.cast<String, dynamic>();
      _reload();
      if (item != null) {
        await pushAppPage(
            context,
            strOf(item, ["title"]),
            item["kind"] == "doc"
                ? DocEditor(doc: item)
                : SheetEditor(doc: item));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _export(Json doc) async {
    try {
      final bytes = await Api.instance
          .officeExport("${doc["id"]}", doc["kind"] == "doc" ? "docx" : "xlsx");
      await shareBytesFile(
          "${strOf(doc, ["title"])}.${doc["kind"] == "doc" ? "docx" : "xlsx"}",
          bytes);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<List<Json>>(
      future: _load,
      builder: (context, snap) {
        if (snap.hasError) {
          return Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorRetry(error: snap.error!, onRetry: _reload));
        }
        final docs = (snap.data ?? const <Json>[])
            .where((d) => d["kind"] == _kind)
            .toList();
        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Text(s.t("officeTitle"), style: urduHeading(22)),
            const SizedBox(height: 4),
            Text(s.t("officeHint"),
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(
                    value: "sheet",
                    icon: const Icon(Icons.table_chart_outlined),
                    label: Text(s.t("excelSheets"))),
                ButtonSegment(
                    value: "doc",
                    icon: const Icon(Icons.description_outlined),
                    label: Text(s.t("wordDocs"))),
              ],
              selected: {_kind},
              onSelectionChanged: (v) => setState(() => _kind = v.first),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                icon: const Icon(Icons.add, size: 18),
                label: Text(
                    _kind == "doc" ? s.t("newWordDoc") : s.t("newExcelSheet")),
                onPressed: () => _newDoc(_kind),
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.upload_file_outlined, size: 18),
                label: Text(s.t("officeImport")),
                onPressed: _import,
              ),
            ]),
            const SizedBox(height: 12),
            if (docs.isEmpty)
              Card(
                  child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(s.t("officeEmpty")))),
            for (final d in docs)
              Card(
                child: ListTile(
                  leading: Icon(
                      d["kind"] == "doc"
                          ? Icons.description_outlined
                          : Icons.table_chart_outlined,
                      color: AppColors.green),
                  title: Text(strOf(d, ["title"]),
                      style: const TextStyle(fontWeight: FontWeight.w800)),
                  subtitle: Text(
                      "${d["kind"] == "doc" ? s.t("wordDoc") : s.t("excelSheet")} • ${strOf(d, ["date"])} • ${strOf(d, ["updatedBy"])}"),
                  trailing: Wrap(children: [
                    IconButton(
                      icon: const Icon(Icons.download_outlined),
                      tooltip: s.t("officeExport"),
                      onPressed: () => _export(d),
                    ),
                    IconButton(
                      icon: const Icon(Icons.delete_outline),
                      tooltip: s.t("delete"),
                      onPressed: () async {
                        await Api.instance.remove("officedocs", "${d["id"]}");
                        _reload();
                      },
                    ),
                  ]),
                  onTap: () async {
                    await pushAppPage(
                        context,
                        strOf(d, ["title"]),
                        d["kind"] == "doc"
                            ? DocEditor(doc: d)
                            : SheetEditor(doc: d));
                    _reload();
                  },
                ),
              ),
          ]),
        );
      },
    );
  }
}

// ---------- formula engine (same rules as server) ----------
// Excel-style values: num | String | bool | null | _Range.
// SUM AVERAGE MIN MAX COUNT COUNTA COUNTBLANK PRODUCT MEDIAN MODE
// LARGE SMALL STDEV VAR SUMPRODUCT SUMIF COUNTIF AVERAGEIF SUMIFS
// COUNTIFS AVERAGEIFS IF IFS IFERROR IFNA AND OR NOT XOR SWITCH
// CHOOSE ROUND ROUNDUP ROUNDDOWN CEILING FLOOR MROUND ABS SQRT POWER
// MOD INT TRUNC SIGN EXP LN LOG LOG10 PI RAND RANDBETWEEN FACT GCD
// LCM VLOOKUP HLOOKUP XLOOKUP INDEX MATCH CONCAT CONCATENATE
// TEXTJOIN LEFT RIGHT MID LEN UPPER LOWER PROPER TRIM FIND SEARCH
// SUBSTITUTE REPLACE REPT EXACT CHAR CODE VALUE TEXT TODAY NOW DATE
// TIME YEAR MONTH DAY HOUR MINUTE SECOND WEEKDAY EDATE EOMONTH DAYS
// DATEDIF ISBLANK ISNUMBER ISTEXT ISERROR ISNA N T TYPE PMT FV PV.
String colNameOf(int n) {
  var s = "";
  var x = n + 1;
  while (x > 0) {
    s = String.fromCharCode(65 + (x - 1) % 26) + s;
    x = (x - 1) ~/ 26;
  }
  return s;
}

int colIndexOf(String letters) {
  var n = 0;
  for (final ch in letters.codeUnits) {
    n = n * 26 + ch - 64;
  }
  return n - 1;
}

class _Range {
  _Range(this.rows);
  final List<List<dynamic>> rows;
}

Never _err(String c) => throw FormatException(c);

dynamic _cellRaw(dynamic cell) {
  if (cell is! Map) return null;
  final v = cell["v"];
  if (v == null || "$v".trim().isEmpty) return null;
  if (v is num) return v.toDouble();
  final s = "$v".trim();
  if (RegExp(r"^(TRUE|FALSE)$", caseSensitive: false).hasMatch(s)) {
    return s.toUpperCase() == "TRUE";
  }
  final n = double.tryParse(s.replaceAll(",", "").replaceAll("%", ""));
  if (n != null &&
      RegExp(r"^[-+]?[\d,]*\.?\d+%?$").hasMatch(s)) {
    return s.endsWith("%") ? n / 100 : n;
  }
  return "$v";
}

double _serial(int y, int mo, int d, [int h = 0, int mi = 0, int s = 0]) =>
    DateTime.utc(y, mo, d, h, mi, s).millisecondsSinceEpoch / 86400000 +
    25569;

DateTime _fromSerial(num n) => DateTime.fromMillisecondsSinceEpoch(
    ((n - 25569) * 86400000).round(),
    isUtc: true);

double _dateSerial(dynamic v) {
  if (v is num) return v.toDouble();
  final s = _str(v).trim();
  var m = RegExp(r"^(\d{4})[-/](\d{1,2})[-/](\d{1,2})").firstMatch(s);
  if (m != null) {
    return _serial(int.parse(m.group(1)!), int.parse(m.group(2)!),
        int.parse(m.group(3)!));
  }
  m = RegExp(r"^(\d{1,2})[-/](\d{1,2})[-/](\d{4})").firstMatch(s);
  if (m != null) {
    return _serial(int.parse(m.group(3)!), int.parse(m.group(2)!),
        int.parse(m.group(1)!));
  }
  return _num(v);
}

double _num(dynamic v) {
  if (v == null) return 0;
  if (v is num) return v.toDouble();
  if (v is bool) return v ? 1 : 0;
  if (v is _Range) _err("#VALUE!");
  final s = "$v".trim();
  if (s.isEmpty) return 0;
  if (RegExp(r"^(TRUE|FALSE)$", caseSensitive: false).hasMatch(s)) {
    return s.toUpperCase() == "TRUE" ? 1 : 0;
  }
  final n = double.tryParse(s.replaceAll(",", "").replaceAll("%", ""));
  if (n != null && RegExp(r"^[-+]?[\d,]*\.?\d+%?$").hasMatch(s)) {
    return s.endsWith("%") ? n / 100 : n;
  }
  if (RegExp(r"^\d{4}[-/]\d{1,2}[-/]\d{1,2}").hasMatch(s) ||
      RegExp(r"^\d{1,2}[-/]\d{1,2}[-/]\d{4}").hasMatch(s)) {
    return _dateSerial(s);
  }
  _err("#VALUE!");
}

String _str(dynamic v) {
  if (v == null) return "";
  if (v is bool) return v ? "TRUE" : "FALSE";
  if (v is num) {
    final r = (v * 1e10).round() / 1e10;
    return r == r.roundToDouble() ? "${r.toInt()}" : "$r";
  }
  if (v is _Range) _err("#VALUE!");
  return "$v";
}

bool _bool(dynamic v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  final s = _str(v).trim();
  if (RegExp(r"^(TRUE|FALSE)$", caseSensitive: false).hasMatch(s)) {
    return s.toUpperCase() == "TRUE";
  }
  return _num(v) != 0;
}

int _rank(dynamic v) => v is num ? 0 : v is String ? 1 : 2;

int _cmpVals(dynamic a, dynamic b) {
  var x = a, y = b;
  if (x == null) x = y is String ? "" : 0;
  if (y == null) y = x is String ? "" : 0;
  if (_rank(x) != _rank(y)) return _rank(x) - _rank(y);
  if (x is String) {
    return x.toLowerCase().compareTo((y as String).toLowerCase());
  }
  if (x is bool) return (x ? 1 : 0) - ((y as bool) ? 1 : 0);
  final d = (x as num).toDouble() - (y as num).toDouble();
  return d < 0 ? -1 : d > 0 ? 1 : 0;
}

List<dynamic> _flat(List<dynamic> args) {
  final out = <dynamic>[];
  for (final a in args) {
    if (a is _Range) {
      for (final row in a.rows) {
        out.addAll(row);
      }
    } else {
      out.add(a);
    }
  }
  return out;
}

List<double> _nums(List<dynamic> args) {
  final out = <double>[];
  for (final a in args) {
    if (a is _Range) {
      for (final row in a.rows) {
        for (final v in row) {
          if (v is num) out.add(v.toDouble());
        }
      }
    } else if (a != null && a != "") {
      out.add(_num(a));
    }
  }
  return out;
}

bool _wild(String pat, String s) {
  var re = "^";
  for (var i = 0; i < pat.length; i++) {
    final c = pat[i];
    if (c == "~" && i + 1 < pat.length) {
      re += RegExp.escape(pat[++i]);
    } else if (c == "*") {
      re += ".*";
    } else if (c == "?") {
      re += ".";
    } else {
      re += RegExp.escape(c);
    }
  }
  return RegExp("$re\$", caseSensitive: false).hasMatch(s);
}

bool _matchCrit(dynamic v, dynamic crit) {
  if (crit == null || crit == "") return v == null || v == "";
  if (crit is num || crit is bool) return _cmpVals(v, crit) == 0;
  final s = "$crit";
  final m = RegExp(r"^(>=|<=|<>|>|<|=)(.*)$", dotAll: true).firstMatch(s);
  final op = m != null ? m.group(1)! : "=";
  final rhs = m != null ? m.group(2)! : s;
  if (rhs.isEmpty) {
    if (op == "=") return v == null || v == "";
    if (op == "<>") return !(v == null || v == "");
    return false;
  }
  dynamic rv = rhs;
  final rn = double.tryParse(rhs.replaceAll(",", ""));
  if (rn != null && RegExp(r"^[-+]?[\d,]*\.?\d+$").hasMatch(rhs.trim())) {
    rv = rn;
  } else if (RegExp(r"^(TRUE|FALSE)$", caseSensitive: false)
      .hasMatch(rhs)) {
    rv = rhs.toUpperCase() == "TRUE";
  }
  if (op == "=" && rv is String && (rv.contains("*") || rv.contains("?"))) {
    return v is String && _wild(rv, v);
  }
  if (op == "<>" && rv is String && (rv.contains("*") || rv.contains("?"))) {
    return !(v is String && _wild(rv, v));
  }
  final c = _cmpVals(v, rv);
  if (op == "=") return c == 0;
  if (op == "<>") return c != 0;
  if (op == ">") return c > 0;
  if (op == "<") return c < 0;
  if (op == ">=") return c >= 0;
  return c <= 0;
}

double _roundHalf(double x, int d, String mode) {
  final p = math.pow(10, d).toDouble();
  final y = x * p;
  double r;
  if (mode == "up") {
    r = y.abs().ceil() * y.sign;
  } else if (mode == "down") {
    r = y.truncateToDouble();
  } else {
    r = y.abs().round() * y.sign;
  }
  return r / p;
}

class SheetFormula {
  static dynamic cellValue(Map<String, dynamic> cells, String ref,
      [Set<String>? seen]) {
    final cell = cells[ref];
    if (cell is! Map) return null;
    final f = "${cell["f"] ?? ""}".trim();
    if (f.isNotEmpty) {
      final visiting = seen ?? <String>{};
      if (visiting.contains(ref)) throw const FormatException("#CYCLE");
      visiting.add(ref);
      try {
        return _Parser(f, cells, visiting).parse();
      } finally {
        visiting.remove(ref);
      }
    }
    return _cellRaw(cell);
  }

  static String display(Map<String, dynamic> cells, String ref) {
    final cell = cells[ref];
    if (cell is! Map) return "";
    final f = "${cell["f"] ?? ""}".trim();
    if (f.isEmpty) return "${cell["v"] ?? ""}";
    try {
      final v = cellValue(cells, ref);
      if (v == null) return "0";
      return _str(v);
    } on FormatException catch (e) {
      return e.message;
    } catch (_) {
      return "#ERR";
    }
  }
}

class _Tok {
  _Tok(this.t, this.v);
  final String t;
  final dynamic v;
}

class _N {
  _N(this.k, {this.v, this.op = "", this.a, this.b, this.args, this.fn = ""});
  final String k;
  final dynamic v;
  final String op;
  final _N? a;
  final _N? b;
  final List<_N>? args;
  final String fn;
}

class _Parser {
  _Parser(String src, this.cells, this.seen) {
    final text = src.replaceFirst(RegExp(r"^="), "");
    var i = 0;
    while (i < text.length) {
      final ch = text[i];
      if (ch.trim().isEmpty) {
        i++;
        continue;
      }
      if (ch == '"') {
        var s = "";
        i++;
        while (i < text.length) {
          if (text[i] == '"') {
            if (i + 1 < text.length && text[i + 1] == '"') {
              s += '"';
              i += 2;
            } else {
              i++;
              break;
            }
          } else {
            s += text[i++];
          }
        }
        toks.add(_Tok("str", s));
        continue;
      }
      final rest = text.substring(i);
      var m = RegExp(r"^(?:\d+(?:\.\d*)?|\.\d+)(?:[eE][-+]?\d+)?")
          .firstMatch(rest);
      if (m != null) {
        toks.add(_Tok("num", double.parse(m.group(0)!)));
        i += m.group(0)!.length;
        continue;
      }
      m = RegExp(r"^\$?[A-Za-z_][A-Za-z0-9_.]*\$?\d*").firstMatch(rest);
      if (m != null) {
        final word = m.group(0)!;
        final after = i + word.length < text.length
            ? text[i + word.length]
            : "";
        final clean = word.replaceAll("\$", "").toUpperCase();
        if (after == "(") {
          toks.add(_Tok("fn", clean));
        } else if (RegExp(r"^[A-Z]{1,3}\d+$").hasMatch(clean)) {
          toks.add(_Tok("ref", clean));
        } else if (clean == "TRUE" || clean == "FALSE") {
          toks.add(_Tok("bool", clean == "TRUE"));
        } else {
          toks.add(_Tok("fn", clean));
        }
        i += word.length;
        continue;
      }
      final two = i + 2 <= text.length ? text.substring(i, i + 2) : "";
      if ([">=", "<=", "<>"].contains(two)) {
        toks.add(_Tok("op", two));
        i += 2;
        continue;
      }
      toks.add(_Tok("op", ch));
      i++;
    }
  }
  final Map<String, dynamic> cells;
  final Set<String> seen;
  final List<_Tok> toks = [];
  int pos = 0;

  _Tok? get peek => pos < toks.length ? toks[pos] : null;
  _Tok next() {
    if (pos >= toks.length) throw const FormatException("#ERR");
    return toks[pos++];
  }

  bool _opIn(List<String> ops) =>
      peek != null && peek!.t == "op" && ops.contains(peek!.v);

  dynamic parse() {
    final ast = _expr();
    if (pos < toks.length) throw const FormatException("#ERR");
    final out = _ev(ast);
    if (out is _Range) {
      return out.rows.isEmpty || out.rows[0].isEmpty
          ? null
          : out.rows[0][0];
    }
    return out;
  }

  _N _expr() => _cmp();

  _N _cmp() {
    var a = _concat();
    while (_opIn([">", "<", ">=", "<=", "=", "<>"])) {
      final op = next().v as String;
      a = _N("cmp", op: op, a: a, b: _concat());
    }
    return a;
  }

  _N _concat() {
    var a = _add();
    while (_opIn(["&"])) {
      next();
      a = _N("cat", a: a, b: _add());
    }
    return a;
  }

  _N _add() {
    var a = _mul();
    while (_opIn(["+", "-"])) {
      final op = next().v as String;
      a = _N("bin", op: op, a: a, b: _mul());
    }
    return a;
  }

  _N _mul() {
    var a = _pow();
    while (_opIn(["*", "/"])) {
      final op = next().v as String;
      a = _N("bin", op: op, a: a, b: _pow());
    }
    return a;
  }

  _N _pow() {
    final a = _unary();
    if (_opIn(["^"])) {
      next();
      return _N("bin", op: "^", a: a, b: _pow());
    }
    return a;
  }

  _N _unary() {
    if (_opIn(["-"])) {
      next();
      return _N("neg", a: _unary());
    }
    if (_opIn(["+"])) {
      next();
      return _N("pos", a: _unary());
    }
    var a = _atom();
    while (_opIn(["%"])) {
      next();
      a = _N("pct", a: a);
    }
    return a;
  }

  _N _atom() {
    final tk = next();
    if (tk.t == "num" || tk.t == "str" || tk.t == "bool") {
      return _N("lit", v: tk.v);
    }
    if (tk.t == "ref") {
      if (_opIn([":"])) {
        next();
        final b = next();
        if (b.t != "ref") _err("#REF!");
        return _N("range", a: _N("lit", v: tk.v), b: _N("lit", v: b.v));
      }
      return _N("ref", v: tk.v);
    }
    if (tk.t == "op" && tk.v == "(") {
      final v = _expr();
      if (!_opIn([")"])) _err("#ERR");
      next();
      return v;
    }
    if (tk.t == "fn") {
      if (!_opIn(["("])) _err("#NAME?");
      next();
      final args = <_N>[];
      if (!_opIn([")"])) {
        while (true) {
          if (_opIn([",", ";", ")"])) {
            args.add(_N("lit", v: null));
          } else {
            args.add(_expr());
          }
          if (_opIn([",", ";"])) {
            next();
            continue;
          }
          break;
        }
      }
      if (!_opIn([")"])) _err("#ERR");
      next();
      return _N("call", fn: tk.v as String, args: args);
    }
    _err("#ERR");
  }

  _Range _rangeOf(String a, String b) {
    final ma = RegExp(r"^([A-Z]+)(\d+)$").firstMatch(a);
    final mb = RegExp(r"^([A-Z]+)(\d+)$").firstMatch(b);
    if (ma == null || mb == null) _err("#REF!");
    final c1 = colIndexOf(ma.group(1)!), c2 = colIndexOf(mb.group(1)!);
    final r1 = int.parse(ma.group(2)!), r2 = int.parse(mb.group(2)!);
    final rows = <List<dynamic>>[];
    for (var r = math.min(r1, r2); r <= math.max(r1, r2); r++) {
      final row = <dynamic>[];
      for (var c = math.min(c1, c2); c <= math.max(c1, c2); c++) {
        row.add(SheetFormula.cellValue(cells, "${colNameOf(c)}$r", seen));
      }
      rows.add(row);
    }
    return _Range(rows);
  }

  dynamic _ev(_N node) {
    if (node.k == "lit") return node.v;
    if (node.k == "ref") {
      return SheetFormula.cellValue(cells, node.v as String, seen);
    }
    if (node.k == "range") {
      return _rangeOf(node.a!.v as String, node.b!.v as String);
    }
    if (node.k == "neg") return -_num(_ev(node.a!));
    if (node.k == "pos") return _num(_ev(node.a!));
    if (node.k == "pct") return _num(_ev(node.a!)) / 100;
    if (node.k == "cat") return _str(_ev(node.a!)) + _str(_ev(node.b!));
    if (node.k == "cmp") {
      final c = _cmpVals(_ev(node.a!), _ev(node.b!));
      if (node.op == ">") return c > 0;
      if (node.op == "<") return c < 0;
      if (node.op == ">=") return c >= 0;
      if (node.op == "<=") return c <= 0;
      if (node.op == "=") return c == 0;
      return c != 0;
    }
    if (node.k == "bin") {
      final a = _num(_ev(node.a!)), b = _num(_ev(node.b!));
      if (node.op == "+") return a + b;
      if (node.op == "-") return a - b;
      if (node.op == "*") return a * b;
      if (node.op == "/") {
        if (b == 0) _err("#DIV/0!");
        return a / b;
      }
      return math.pow(a, b).toDouble();
    }
    if (node.k == "call") return _call(node);
    _err("#ERR");
  }

  dynamic _call(_N node) {
    final fn = node.fn;
    final a = node.args!;
    dynamic evA(int idx) => idx < a.length ? _ev(a[idx]) : null;
    if (fn == "IF") {
      return _bool(evA(0)) ? evA(1) : a.length > 2 ? evA(2) : false;
    }
    if (fn == "IFS") {
      for (var j = 0; j + 1 < a.length; j += 2) {
        if (_bool(_ev(a[j]))) return _ev(a[j + 1]);
      }
      _err("#N/A");
    }
    if (fn == "IFERROR" || fn == "IFNA") {
      try {
        return evA(0);
      } on FormatException catch (e) {
        if (fn == "IFNA" && e.message != "#N/A") rethrow;
        return evA(1);
      }
    }
    if (fn == "ISERROR" || fn == "ISNA") {
      try {
        evA(0);
        return false;
      } on FormatException catch (e) {
        return fn == "ISERROR" || e.message == "#N/A";
      }
    }
    if (fn == "CHOOSE") {
      final n = _num(evA(0)).truncate();
      if (n < 1 || n >= a.length) _err("#VALUE!");
      return _ev(a[n]);
    }
    if (fn == "SWITCH") {
      final v = evA(0);
      for (var j = 1; j + 1 < a.length; j += 2) {
        if (_cmpVals(v, _ev(a[j])) == 0) return _ev(a[j + 1]);
      }
      if (a.length % 2 == 0) return _ev(a[a.length - 1]);
      _err("#N/A");
    }
    final args = a.map(_ev).toList();
    dynamic arg(int i) => i < args.length ? args[i] : null;
    double n0() => _num(arg(0));
    double n1() => _num(arg(1));
    double sumOf(List<double> xs) => xs.fold(0, (x, y) => x + y);

    if (fn == "SUM") return sumOf(_nums(args));
    if (fn == "AVERAGE" || fn == "AVG") {
      final xs = _nums(args);
      if (xs.isEmpty) _err("#DIV/0!");
      return sumOf(xs) / xs.length;
    }
    if (fn == "MIN") {
      final xs = _nums(args);
      return xs.isEmpty ? 0 : xs.reduce(math.min);
    }
    if (fn == "MAX") {
      final xs = _nums(args);
      return xs.isEmpty ? 0 : xs.reduce(math.max);
    }
    if (fn == "COUNT") return _nums(args).length;
    if (fn == "COUNTA") {
      return _flat(args).where((v) => v != null).length;
    }
    if (fn == "COUNTBLANK") {
      return _flat(args).where((v) => v == null || v == "").length;
    }
    if (fn == "PRODUCT") return _nums(args).fold(1.0, (x, y) => x * y);
    if (fn == "MEDIAN") {
      final xs = _nums(args)..sort();
      if (xs.isEmpty) _err("#NUM!");
      final mid = xs.length ~/ 2;
      return xs.length % 2 == 1 ? xs[mid] : (xs[mid - 1] + xs[mid]) / 2;
    }
    if (fn == "MODE") {
      final freq = <double, int>{};
      double? best;
      var bn = 0;
      for (final x in _nums(args)) {
        final c = (freq[x] ?? 0) + 1;
        freq[x] = c;
        if (c > bn) {
          bn = c;
          best = x;
        }
      }
      if (bn <= 1) _err("#N/A");
      return best;
    }
    if (fn == "LARGE" || fn == "SMALL") {
      final xs = _nums(args)
        ..sort((x, y) => fn == "LARGE" ? y.compareTo(x) : x.compareTo(y));
      final k = n1().truncate();
      if (k < 1 || k > xs.length) _err("#NUM!");
      return xs[k - 1];
    }
    if (["STDEV", "STDEVS", "STDEVP", "VAR", "VARS", "VARP"].contains(fn)) {
      final xs = _nums(args);
      final pop = fn.endsWith("P");
      if (xs.length < (pop ? 1 : 2)) _err("#DIV/0!");
      final mean = sumOf(xs) / xs.length;
      final v = sumOf(xs.map((x) => (x - mean) * (x - mean)).toList()) /
          (xs.length - (pop ? 0 : 1));
      return fn.startsWith("VAR") ? v : math.sqrt(v);
    }
    if (fn == "SUMPRODUCT") {
      final cols = args.map((x) => _flat([x])).toList();
      final len = cols.isEmpty ? 0 : cols[0].length;
      var total = 0.0;
      for (var j = 0; j < len; j++) {
        var p = 1.0;
        for (final c in cols) {
          p *= c[j] is num ? (c[j] as num).toDouble() : 0;
        }
        total += p;
      }
      return total;
    }
    if (fn == "COUNTIF" || fn == "SUMIF" || fn == "AVERAGEIF") {
      final critRange = _flat([arg(0)]);
      final sumRange = args.length > 2 ? _flat([arg(2)]) : critRange;
      var total = 0.0, count = 0;
      for (var j = 0; j < critRange.length; j++) {
        if (_matchCrit(critRange[j], arg(1))) {
          count++;
          final sv = fn == "COUNTIF" ? 0 : sumRange[j];
          if (sv is num) total += sv.toDouble();
        }
      }
      if (fn == "COUNTIF") return count;
      if (fn == "SUMIF") return total;
      if (count == 0) _err("#DIV/0!");
      return total / count;
    }
    if (fn == "COUNTIFS" || fn == "SUMIFS" || fn == "AVERAGEIFS") {
      final isCount = fn == "COUNTIFS";
      final base = _flat([arg(0)]);
      var total = 0.0, count = 0;
      for (var j = 0; j < base.length; j++) {
        var ok = true;
        for (var p = isCount ? 0 : 1; p + 1 < args.length; p += 2) {
          if (!_matchCrit(_flat([args[p]])[j], args[p + 1])) ok = false;
        }
        if (ok) {
          count++;
          if (!isCount && base[j] is num) {
            total += (base[j] as num).toDouble();
          }
        }
      }
      if (isCount) return count;
      if (fn == "SUMIFS") return total;
      if (count == 0) _err("#DIV/0!");
      return total / count;
    }
    if (fn == "AND") return _flat(args).every(_bool);
    if (fn == "OR") return _flat(args).any(_bool);
    if (fn == "NOT") return !_bool(arg(0));
    if (fn == "XOR") {
      return _flat(args).where(_bool).length % 2 == 1;
    }
    if (fn == "TRUE") return true;
    if (fn == "FALSE") return false;
    if (fn == "ROUND") return _roundHalf(n0(), n1().truncate(), "round");
    if (fn == "ROUNDUP") return _roundHalf(n0(), n1().truncate(), "up");
    if (fn == "ROUNDDOWN" || fn == "TRUNC") {
      return _roundHalf(n0(), n1().truncate(), "down");
    }
    if (fn == "CEILING") {
      final sig = args.length > 1 ? n1().abs() : 1.0;
      return sig == 0 ? 0 : (n0() / sig).ceil() * sig;
    }
    if (fn == "FLOOR") {
      final sig = args.length > 1 ? n1().abs() : 1.0;
      return sig == 0 ? 0 : (n0() / sig).floor() * sig;
    }
    if (fn == "MROUND") {
      final m = n1();
      return m == 0 ? 0 : _roundHalf(n0() / m, 0, "round") * m;
    }
    if (fn == "ABS") return n0().abs();
    if (fn == "SQRT") {
      if (n0() < 0) _err("#NUM!");
      return math.sqrt(n0());
    }
    if (fn == "POWER") return math.pow(n0(), n1()).toDouble();
    if (fn == "MOD") {
      if (n1() == 0) _err("#DIV/0!");
      return n0() - n1() * (n0() / n1()).floor();
    }
    if (fn == "INT") return n0().floor();
    if (fn == "SIGN") return n0().sign;
    if (fn == "EXP") return math.exp(n0());
    if (fn == "LN") {
      if (n0() <= 0) _err("#NUM!");
      return math.log(n0());
    }
    if (fn == "LOG") {
      if (n0() <= 0) _err("#NUM!");
      return math.log(n0()) / math.log(args.length > 1 ? n1() : 10);
    }
    if (fn == "LOG10") {
      if (n0() <= 0) _err("#NUM!");
      return math.log(n0()) / math.ln10;
    }
    if (fn == "PI") return math.pi;
    if (fn == "RAND") return math.Random().nextDouble();
    if (fn == "RANDBETWEEN") {
      final lo = n0().ceil(), hi = n1().floor();
      return lo + math.Random().nextInt(hi - lo + 1);
    }
    if (fn == "FACT") {
      var r = 1.0;
      for (var j = 2; j <= n0().truncate(); j++) {
        r *= j;
      }
      return r;
    }
    if (fn == "GCD" || fn == "LCM") {
      int gcd(int x, int y) => y == 0 ? x : gcd(y, x % y);
      final xs = _nums(args).map((x) => x.truncate().abs()).toList();
      if (fn == "GCD") return xs.fold(0, gcd);
      return xs.fold(1, (x, y) => x == 0 || y == 0 ? 0 : x ~/ gcd(x, y) * y);
    }
    if (fn == "VLOOKUP" || fn == "HLOOKUP") {
      final table = arg(1) is _Range
          ? (arg(1) as _Range).rows
          : [
              [arg(1)]
            ];
      final idx = _num(arg(2)).truncate();
      final exact = args.length > 3 && !_bool(arg(3));
      final lines = fn == "VLOOKUP"
          ? table
          : List.generate(
              table.isEmpty ? 0 : table[0].length,
              (c) => table.map((r) => r[c]).toList());
      if (idx < 1 || lines.isEmpty || idx > lines[0].length) {
        _err("#REF!");
      }
      var found = -1;
      for (var j = 0; j < lines.length; j++) {
        if (exact) {
          if (found < 0 && _matchCrit(lines[j][0], arg(0))) found = j;
        } else if (_cmpVals(lines[j][0], arg(0)) <= 0) {
          found = j;
        }
      }
      if (found < 0) _err("#N/A");
      return lines[found][idx - 1];
    }
    if (fn == "XLOOKUP") {
      final search = _flat([arg(1)]);
      final ret = _flat([arg(2)]);
      final j = search.indexWhere((v) => _matchCrit(v, arg(0)));
      if (j < 0) {
        if (args.length > 3) return arg(3);
        _err("#N/A");
      }
      return j < ret.length ? ret[j] : null;
    }
    if (fn == "INDEX") {
      final table = arg(0) is _Range
          ? (arg(0) as _Range).rows
          : [
              [arg(0)]
            ];
      var r = _num(arg(1)).truncate();
      int? c = args.length > 2 ? _num(arg(2)).truncate() : null;
      if (c == null) {
        if (table.length == 1) {
          c = r;
          r = 1;
        } else {
          c = 1;
        }
      }
      if (r == 0 && c >= 1) {
        return _Range(table.map((row) => [row[c! - 1]]).toList());
      }
      if (c == 0 && r >= 1) {
        return _Range([r - 1 < table.length ? table[r - 1] : []]);
      }
      if (r < 1 || r > table.length || c < 1 || c > table[r - 1].length) {
        _err("#REF!");
      }
      return table[r - 1][c - 1];
    }
    if (fn == "MATCH") {
      final xs = _flat([arg(1)]);
      final type = args.length > 2 ? _num(arg(2)).truncate() : 1;
      var found = -1;
      for (var j = 0; j < xs.length; j++) {
        if (type == 0) {
          if (found < 0 && _matchCrit(xs[j], arg(0))) found = j;
        } else if (type > 0) {
          if (_cmpVals(xs[j], arg(0)) <= 0) found = j;
        } else if (_cmpVals(xs[j], arg(0)) >= 0) {
          found = j;
        }
      }
      if (found < 0) _err("#N/A");
      return found + 1;
    }
    if (fn == "CONCAT" || fn == "CONCATENATE") {
      return _flat(args).map(_str).join();
    }
    if (fn == "TEXTJOIN") {
      final ignore = _bool(arg(1));
      return _flat(args.sublist(2))
          .map(_str)
          .where((s) => !ignore || s.isNotEmpty)
          .join(_str(arg(0)));
    }
    if (fn == "LEFT") {
      final s = _str(arg(0));
      final n = args.length > 1 ? math.max(0, n1().truncate()) : 1;
      return s.substring(0, math.min(n, s.length));
    }
    if (fn == "RIGHT") {
      final s = _str(arg(0));
      final n = args.length > 1 ? math.max(0, n1().truncate()) : 1;
      return n == 0 ? "" : s.substring(math.max(0, s.length - n));
    }
    if (fn == "MID") {
      final s = _str(arg(0));
      final start = math.max(0, n1().truncate() - 1);
      final len = math.max(0, _num(arg(2)).truncate());
      if (start >= s.length) return "";
      return s.substring(start, math.min(s.length, start + len));
    }
    if (fn == "LEN") return _str(arg(0)).length;
    if (fn == "UPPER") return _str(arg(0)).toUpperCase();
    if (fn == "LOWER") return _str(arg(0)).toLowerCase();
    if (fn == "PROPER") {
      return _str(arg(0)).toLowerCase().replaceAllMapped(
          RegExp(r"(^|[^A-Za-z])([a-z])"),
          (m) => "${m.group(1)}${m.group(2)!.toUpperCase()}");
    }
    if (fn == "TRIM") {
      return _str(arg(0)).trim().replaceAll(RegExp(r"\s+"), " ");
    }
    if (fn == "FIND" || fn == "SEARCH") {
      final needle = _str(arg(0)), hay = _str(arg(1));
      final start = args.length > 2 ? _num(arg(2)).truncate() - 1 : 0;
      final at = fn == "FIND"
          ? hay.indexOf(needle, start)
          : hay.toLowerCase().indexOf(needle.toLowerCase(), start);
      if (at < 0) _err("#VALUE!");
      return at + 1;
    }
    if (fn == "SUBSTITUTE") {
      final s = _str(arg(0)), from = _str(arg(1)), to = _str(arg(2));
      if (from.isEmpty) return s;
      if (args.length > 3) {
        var count = 0;
        final nth = _num(arg(3)).truncate();
        return s.replaceAllMapped(from, (m) => ++count == nth ? to : from);
      }
      return s.replaceAll(from, to);
    }
    if (fn == "REPLACE") {
      final s = _str(arg(0));
      final start = n1().truncate() - 1;
      final len = _num(arg(2)).truncate();
      return s.substring(0, start) +
          _str(arg(3)) +
          s.substring(math.min(s.length, start + len));
    }
    if (fn == "REPT") {
      return _str(arg(0)) * math.max(0, math.min(10000, n1().truncate()));
    }
    if (fn == "EXACT") return _str(arg(0)) == _str(arg(1));
    if (fn == "CHAR") return String.fromCharCode(n0().truncate());
    if (fn == "CODE") {
      final s = _str(arg(0));
      return s.isEmpty ? 0 : s.codeUnitAt(0);
    }
    if (fn == "VALUE") return _num(arg(0));
    if (fn == "TEXT") {
      final fmt = _str(arg(1));
      if (RegExp(r"[ymd]", caseSensitive: false).hasMatch(fmt) &&
          !RegExp(r"^[#0.,%]+$").hasMatch(fmt)) {
        final d = _fromSerial(_dateSerial(arg(0)));
        String pad(int x) => x.toString().padLeft(2, "0");
        return fmt
            .replaceAll(RegExp(r"yyyy", caseSensitive: false),
                "${d.year}")
            .replaceAll(
                RegExp(r"yy", caseSensitive: false), pad(d.year % 100))
            .replaceAll(
                RegExp(r"mm", caseSensitive: false), pad(d.month))
            .replaceAll(RegExp(r"dd", caseSensitive: false), pad(d.day))
            .replaceAll(RegExp(r"m", caseSensitive: false), "${d.month}")
            .replaceAll(RegExp(r"d", caseSensitive: false), "${d.day}");
      }
      final parts = fmt.split(".");
      final dec = parts.length > 1
          ? parts[1].replaceAll(RegExp(r"[^0#]"), "").length
          : 0;
      var v = n0();
      if (fmt.contains("%")) v *= 100;
      var s = v.abs().toStringAsFixed(dec);
      if (fmt.contains(",")) {
        final bits = s.split(".");
        var whole = bits[0];
        final buf = StringBuffer();
        for (var j = 0; j < whole.length; j++) {
          if (j > 0 && (whole.length - j) % 3 == 0) buf.write(",");
          buf.write(whole[j]);
        }
        whole = buf.toString();
        s = bits.length > 1 ? "$whole.${bits[1]}" : whole;
      }
      return "${v < 0 ? "-" : ""}$s${fmt.contains("%") ? "%" : ""}";
    }
    if (fn == "TODAY") {
      final d = DateTime.now();
      return _serial(d.year, d.month, d.day);
    }
    if (fn == "NOW") {
      final d = DateTime.now();
      return _serial(d.year, d.month, d.day, d.hour, d.minute, d.second);
    }
    if (fn == "DATE") {
      return _serial(n0().truncate(), n1().truncate(),
          _num(arg(2)).truncate());
    }
    if (fn == "TIME") {
      return (n0() * 3600 + n1() * 60 + _num(arg(2))) / 86400;
    }
    if (["YEAR", "MONTH", "DAY", "HOUR", "MINUTE", "SECOND"]
        .contains(fn)) {
      final d = _fromSerial(_dateSerial(arg(0)));
      if (fn == "YEAR") return d.year;
      if (fn == "MONTH") return d.month;
      if (fn == "DAY") return d.day;
      if (fn == "HOUR") return d.hour;
      if (fn == "MINUTE") return d.minute;
      return d.second;
    }
    if (fn == "WEEKDAY") {
      final d = _fromSerial(_dateSerial(arg(0)));
      final type = args.length > 1 ? n1().truncate() : 1;
      final dow = d.weekday % 7;
      if (type == 2) return dow == 0 ? 7 : dow;
      if (type == 3) return (dow + 6) % 7;
      return dow + 1;
    }
    if (fn == "EDATE" || fn == "EOMONTH") {
      final d = _fromSerial(_dateSerial(arg(0)));
      final months = n1().truncate();
      if (fn == "EOMONTH") {
        return _serial(d.year, d.month + months + 1, 0);
      }
      final base = _serial(d.year, d.month + months, 1);
      final bd = _fromSerial(base);
      final last = DateTime.utc(bd.year, bd.month + 1, 0).day;
      return base + math.min(d.day, last) - 1;
    }
    if (fn == "DAYS") return _dateSerial(arg(0)) - _dateSerial(arg(1));
    if (fn == "DATEDIF") {
      final a = _fromSerial(_dateSerial(arg(0)));
      final b = _fromSerial(_dateSerial(arg(1)));
      final unit = _str(arg(2)).toUpperCase();
      if (unit == "D") {
        return (_dateSerial(arg(1)) - _dateSerial(arg(0))).round();
      }
      final months = (b.year - a.year) * 12 +
          b.month -
          a.month -
          (b.day < a.day ? 1 : 0);
      return unit == "Y" ? months ~/ 12 : months;
    }
    if (fn == "ISBLANK") return arg(0) == null;
    if (fn == "ISNUMBER") return arg(0) is num;
    if (fn == "ISTEXT") return arg(0) is String;
    if (fn == "ISLOGICAL") return arg(0) is bool;
    if (fn == "NA") _err("#N/A");
    if (fn == "N") {
      final v = arg(0);
      return v is num ? v : v is bool ? (v ? 1 : 0) : 0;
    }
    if (fn == "T") return arg(0) is String ? arg(0) : "";
    if (fn == "TYPE") {
      final v = arg(0);
      return v is num ? 1 : v is String ? 2 : v is bool ? 4 : 1;
    }
    if (fn == "PMT" || fn == "FV" || fn == "PV") {
      final rate = n0(), nper = n1();
      if (fn == "PMT") {
        final present = _num(arg(2));
        return rate == 0
            ? -present / nper
            : -(rate * present) / (1 - math.pow(1 + rate, -nper));
      }
      final pmt = _num(arg(2)), pv = _num(arg(3));
      if (fn == "FV") {
        return rate == 0
            ? -(pv + pmt * nper)
            : -(pv * math.pow(1 + rate, nper) +
                pmt * (math.pow(1 + rate, nper) - 1) / rate);
      }
      return rate == 0
          ? -(pv + pmt * nper)
          : -(pv + pmt * (1 - math.pow(1 + rate, -nper)) / rate) /
              math.pow(1 + rate, nper);
    }
    _err("#NAME?");
  }
}

// ---------- Excel-like sheet editor ----------
class SheetEditor extends StatefulWidget {
  const SheetEditor({super.key, required this.doc});
  final Json doc;
  @override
  State<SheetEditor> createState() => _SheetEditorState();
}

class _SheetEditorState extends State<SheetEditor> {
  late Json _doc;
  late final TextEditingController _title;
  final _bar = TextEditingController();
  int _sheet = 0;
  String _sel = "A1";
  int _rows = 30;
  int _cols = 10;
  bool _busy = false;

  List<dynamic> get _sheets => _doc["sheets"] as List<dynamic>;
  Json get _sheetJson => (_sheets[_sheet] as Map).cast<String, dynamic>();
  Map<String, dynamic> get _cells =>
      (_sheetJson["cells"] as Map).cast<String, dynamic>();

  @override
  void initState() {
    super.initState();
    _doc = (jsonDecode(jsonEncode(widget.doc)) as Map)
        .cast<String, dynamic>();
    _doc["sheets"] ??= [
      {"name": "Sheet1", "cells": <String, dynamic>{}}
    ];
    for (final sh in _sheets) {
      final m = (sh as Map).cast<String, dynamic>();
      m["cells"] ??= <String, dynamic>{};
      for (final ref in (m["cells"] as Map).keys) {
        final mm = RegExp(r"^([A-Z]+)(\d+)$").firstMatch("$ref");
        if (mm != null) {
          _cols = math.max(_cols, colIndexOf(mm.group(1)!) + 2);
          _rows = math.max(_rows, int.parse(mm.group(2)!) + 5);
        }
      }
    }
    _title = TextEditingController(text: strOf(_doc, ["title"]));
    _syncBar();
  }

  @override
  void dispose() {
    _title.dispose();
    _bar.dispose();
    super.dispose();
  }

  void _syncBar() {
    final cell = _cells[_sel];
    if (cell is Map && "${cell["f"] ?? ""}".isNotEmpty) {
      _bar.text = "=${cell["f"]}";
    } else if (cell is Map) {
      _bar.text = "${cell["v"] ?? ""}";
    } else {
      _bar.text = "";
    }
  }

  void _applyBar(String raw) {
    final text = raw.trim();
    setState(() {
      final old = _cells[_sel];
      final cell = <String, dynamic>{
        if (old is Map) ...old.cast<String, dynamic>(),
      };
      cell.remove("f");
      cell.remove("v");
      if (text.startsWith("=") && text.length > 1) {
        cell["f"] = text.substring(1);
      } else if (text.isNotEmpty) {
        cell["v"] = double.tryParse(text.replaceAll(",", "")) ?? text;
      }
      if (cell.isEmpty) {
        _cells.remove(_sel);
      } else {
        _cells[_sel] = cell;
      }
    });
  }

  void _toggleBold() {
    setState(() {
      final old = _cells[_sel];
      final cell = <String, dynamic>{
        if (old is Map) ...old.cast<String, dynamic>(),
      };
      if (cell["bold"] == true) {
        cell.remove("bold");
      } else {
        cell["bold"] = true;
      }
      _cells[_sel] = cell;
    });
  }

  void _cycleFmt() {
    setState(() {
      final old = _cells[_sel];
      final cell = <String, dynamic>{
        if (old is Map) ...old.cast<String, dynamic>(),
      };
      cell["fmt"] = switch (cell["fmt"]) {
        null => "money",
        "money" => "percent",
        _ => null,
      };
      if (cell["fmt"] == null) cell.remove("fmt");
      _cells[_sel] = cell;
    });
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      _doc["title"] = _title.text.trim();
      final Json r;
      if (_doc["id"] == null) {
        r = await Api.instance.create("officedocs", _doc);
      } else {
        r = await Api.instance.update("officedocs", "${_doc["id"]}", _doc);
      }
      final item = (r["item"] as Map?)?.cast<String, dynamic>();
      if (item != null) _doc["id"] = item["id"];
      if (mounted) showSnack(context, s.t("officeSaved"));
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    await _save();
    if (_doc["id"] == null || !mounted) return;
    try {
      final bytes =
          await Api.instance.officeExport("${_doc["id"]}", "xlsx");
      await shareBytesFile("${_title.text.trim()}.xlsx", bytes);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  String _printText() {
    final b = StringBuffer()
      ..writeln("Al Ittefaq Rice Mill — ${_title.text.trim()}")
      ..writeln("${_sheetJson["name"]}");
    for (var r = 1; r <= _rows; r++) {
      final row = [
        for (var c = 0; c < _cols; c++)
          SheetFormula.display(_cells, "${colNameOf(c)}$r")
      ];
      if (row.any((x) => x.isNotEmpty)) b.writeln(row.join("\t"));
    }
    return b.toString();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final selCell = _cells[_sel];
    final isBold = selCell is Map && selCell["bold"] == true;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Column(children: [
          TextField(
            controller: _title,
            decoration: InputDecoration(
                labelText: s.t("officeName"),
                border: const OutlineInputBorder()),
          ),
          const SizedBox(height: 8),
          Row(children: [
            Container(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
              decoration: BoxDecoration(
                  color: AppColors.mint,
                  borderRadius: BorderRadius.circular(8)),
              child: Text(_sel,
                  style: const TextStyle(fontWeight: FontWeight.w900)),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _bar,
                decoration: InputDecoration(
                    labelText: s.t("formulaBar"),
                    hintText: "=SUM(B2:B10)",
                    border: const OutlineInputBorder()),
                onSubmitted: _applyBar,
                onChanged: _applyBar,
              ),
            ),
          ]),
          const SizedBox(height: 6),
          Wrap(spacing: 6, runSpacing: 6, children: [
            IconButton.filledTonal(
              icon: Icon(Icons.format_bold,
                  color: isBold ? AppColors.green : null),
              tooltip: s.t("bold"),
              onPressed: _toggleBold,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.attach_money, size: 18),
              label: Text(s.t("moneyFormat")),
              onPressed: _cycleFmt,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.add, size: 18),
              label: Text(s.t("addSheet")),
              onPressed: () => setState(() {
                _sheets.add({
                  "name": "Sheet${_sheets.length + 1}",
                  "cells": <String, dynamic>{}
                });
                _sheet = _sheets.length - 1;
                _sel = "A1";
                _syncBar();
              }),
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.table_rows_outlined, size: 18),
              label: Text(s.t("addRows")),
              onPressed: () => setState(() => _rows += 20),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.save_outlined, size: 18),
              label: Text(s.t("save")),
              onPressed: _busy ? null : _save,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.download_outlined, size: 18),
              label: Text("Excel (.xlsx)"),
              onPressed: _busy ? null : _export,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.print_outlined, size: 18),
              label: Text(s.t("printReport")),
              onPressed: () =>
                  shareTextFile("${_title.text.trim()}.txt", _printText()),
            ),
          ]),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(children: [
              for (var i = 0; i < _sheets.length; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: Text("${(_sheets[i] as Map)["name"]}"),
                    selected: i == _sheet,
                    onSelected: (_) => setState(() {
                      _sheet = i;
                      _sel = "A1";
                      _syncBar();
                    }),
                  ),
                ),
            ]),
          ),
        ]),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    _headCell(""),
                    for (var c = 0; c < _cols; c++) _headCell(colNameOf(c)),
                  ]),
                  for (var r = 1; r <= _rows; r++)
                    Row(children: [
                      _headCell("$r"),
                      for (var c = 0; c < _cols; c++)
                        _gridCell("${colNameOf(c)}$r"),
                    ]),
                ],
              ),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _headCell(String text) => Container(
        width: text.length <= 2 && int.tryParse(text) != null ? 44 : 96,
        height: 30,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: AppColors.mint,
          border: Border.all(color: const Color(0xFFD9E2DC)),
        ),
        child: Text(text,
            style: const TextStyle(
                fontWeight: FontWeight.w800, color: AppColors.green)),
      );

  Widget _gridCell(String ref) {
    final cell = _cells[ref];
    final selected = ref == _sel;
    var text = SheetFormula.display(_cells, ref);
    if (cell is Map && cell["fmt"] == "money" && text.isNotEmpty) {
      final n = double.tryParse(text);
      if (n != null) text = fmtNum(n);
    }
    if (cell is Map && cell["fmt"] == "percent" && text.isNotEmpty) {
      final n = double.tryParse(text);
      if (n != null) text = "${(n * 100).toStringAsFixed(1)}%";
    }
    return InkWell(
      onTap: () => setState(() {
        _sel = ref;
        _syncBar();
      }),
      child: Container(
        width: 96,
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.centerRight,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFFFF3CD) : Colors.white,
          border: Border.all(
              color: selected ? AppColors.gold : const Color(0xFFD9E2DC),
              width: selected ? 2 : 1),
        ),
        child: Text(text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                fontWeight: cell is Map && cell["bold"] == true
                    ? FontWeight.w900
                    : FontWeight.w500)),
      ),
    );
  }
}

// ---------- Word-like document editor ----------
class DocEditor extends StatefulWidget {
  const DocEditor({super.key, required this.doc});
  final Json doc;
  @override
  State<DocEditor> createState() => _DocEditorState();
}

class _DocEditorState extends State<DocEditor> {
  late Json _doc;
  late final TextEditingController _title;
  List<TextEditingController> _ctrls = [];
  int _sel = 0;
  bool _busy = false;

  List<dynamic> get _paras => _doc["paragraphs"] as List<dynamic>;
  Json _para(int i) => (_paras[i] as Map).cast<String, dynamic>();

  @override
  void initState() {
    super.initState();
    _doc = (jsonDecode(jsonEncode(widget.doc)) as Map)
        .cast<String, dynamic>();
    _doc["paragraphs"] ??= [
      {"text": "", "size": 14, "align": "right"}
    ];
    _title = TextEditingController(text: strOf(_doc, ["title"]));
    _rebuildCtrls();
  }

  void _rebuildCtrls() {
    for (final c in _ctrls) {
      c.dispose();
    }
    _ctrls = [
      for (var i = 0; i < _paras.length; i++)
        TextEditingController(text: "${_para(i)["text"] ?? ""}")
    ];
  }

  @override
  void dispose() {
    _title.dispose();
    for (final c in _ctrls) {
      c.dispose();
    }
    super.dispose();
  }

  void _syncTexts() {
    for (var i = 0; i < _paras.length; i++) {
      _para(i)["text"] = _ctrls[i].text;
    }
  }

  Future<void> _save() async {
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    try {
      _syncTexts();
      _doc["title"] = _title.text.trim();
      final Json r;
      if (_doc["id"] == null) {
        r = await Api.instance.create("officedocs", _doc);
      } else {
        r = await Api.instance.update("officedocs", "${_doc["id"]}", _doc);
      }
      final item = (r["item"] as Map?)?.cast<String, dynamic>();
      if (item != null) _doc["id"] = item["id"];
      if (mounted) showSnack(context, s.t("officeSaved"));
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    await _save();
    if (_doc["id"] == null || !mounted) return;
    try {
      final bytes =
          await Api.instance.officeExport("${_doc["id"]}", "docx");
      await shareBytesFile("${_title.text.trim()}.docx", bytes);
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  TextAlign _alignOf(Json p) => switch (p["align"]) {
        "center" => TextAlign.center,
        "left" => TextAlign.left,
        "justify" => TextAlign.justify,
        _ => TextAlign.right,
      };

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final sel = _paras.isEmpty ? <String, dynamic>{} : _para(_sel);
    return ListView(padding: const EdgeInsets.all(16), children: [
      TextField(
        controller: _title,
        decoration: InputDecoration(
            labelText: s.t("officeName"),
            border: const OutlineInputBorder()),
      ),
      const SizedBox(height: 10),
      Wrap(spacing: 6, runSpacing: 6, children: [
        IconButton.filledTonal(
          icon: const Icon(Icons.format_bold),
          tooltip: s.t("bold"),
          onPressed: () =>
              setState(() => sel["bold"] = sel["bold"] != true),
        ),
        IconButton.filledTonal(
          icon: const Icon(Icons.format_italic),
          tooltip: s.t("italic"),
          onPressed: () =>
              setState(() => sel["italic"] = sel["italic"] != true),
        ),
        IconButton.filledTonal(
          icon: const Icon(Icons.format_underlined),
          tooltip: s.t("underline"),
          onPressed: () =>
              setState(() => sel["underline"] = sel["underline"] != true),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.title, size: 18),
          label: Text(s.t("heading")),
          onPressed: () => setState(() {
            final h = (sel["heading"] as num?)?.toInt() ?? 0;
            sel["heading"] = h >= 3 ? 0 : h + 1;
          }),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.format_align_center, size: 18),
          label: Text(s.t("alignment")),
          onPressed: () => setState(() {
            sel["align"] = switch (sel["align"]) {
              "right" => "center",
              "center" => "left",
              "left" => "justify",
              _ => "right",
            };
          }),
        ),
        IconButton.filledTonal(
          icon: const Icon(Icons.text_increase),
          tooltip: s.t("biggerText"),
          onPressed: () => setState(() =>
              sel["size"] = math.min(48, ((sel["size"] as num?) ?? 14) + 2)),
        ),
        IconButton.filledTonal(
          icon: const Icon(Icons.text_decrease),
          tooltip: s.t("smallerText"),
          onPressed: () => setState(() =>
              sel["size"] = math.max(8, ((sel["size"] as num?) ?? 14) - 2)),
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.add, size: 18),
          label: Text(s.t("addParagraph")),
          onPressed: () => setState(() {
            _syncTexts();
            _paras.insert(_sel + 1, {"text": "", "size": 14, "align": "right"});
            _rebuildCtrls();
            _sel = _sel + 1;
          }),
        ),
        FilledButton.icon(
          icon: const Icon(Icons.save_outlined, size: 18),
          label: Text(s.t("save")),
          onPressed: _busy ? null : _save,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.download_outlined, size: 18),
          label: Text("Word (.docx)"),
          onPressed: _busy ? null : _export,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.print_outlined, size: 18),
          label: Text(s.t("printReport")),
          onPressed: () {
            _syncTexts();
            shareTextFile(
                "${_title.text.trim()}.txt",
                "Al Ittefaq Rice Mill — ${_title.text.trim()}\n\n" +
                    _paras.map((p) => "${(p as Map)["text"] ?? ""}").join("\n\n"));
          },
        ),
      ]),
      const SizedBox(height: 12),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(children: [
            for (var i = 0; i < _paras.length; i++) ...[
              TextField(
                controller: _ctrls[i],
                maxLines: null,
                textAlign: _alignOf(_para(i)),
                onTap: () => setState(() => _sel = i),
                style: TextStyle(
                  fontSize: switch ((_para(i)["heading"] as num?)?.toInt() ?? 0) {
                    1 => 24,
                    2 => 20,
                    3 => 17,
                    _ => ((_para(i)["size"] as num?) ?? 14).toDouble(),
                  },
                  fontWeight: _para(i)["bold"] == true ||
                          ((_para(i)["heading"] as num?)?.toInt() ?? 0) > 0
                      ? FontWeight.w900
                      : FontWeight.w500,
                  fontStyle: _para(i)["italic"] == true
                      ? FontStyle.italic
                      : FontStyle.normal,
                  decoration: _para(i)["underline"] == true
                      ? TextDecoration.underline
                      : TextDecoration.none,
                  height: 1.8,
                ),
                decoration: InputDecoration(
                  border: _sel == i
                      ? const OutlineInputBorder()
                      : InputBorder.none,
                  hintText: s.t("writeHere"),
                ),
              ),
              const SizedBox(height: 8),
            ],
          ]),
        ),
      ),
    ]);
  }
}
