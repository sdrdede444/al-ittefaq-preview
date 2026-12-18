import "package:flutter/material.dart";

import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Calculator (کیلکولیٹر): full + − × ÷ % with big buttons, plus a
/// maund/kg helper (1 maund = 40 kg, bags × kg per bag).
/// Opens from the three-dot menu and the dashboard box; no server data.
class CalculatorScreen extends StatefulWidget {
  const CalculatorScreen({super.key});
  @override
  State<CalculatorScreen> createState() => _CalculatorScreenState();
}

class _CalculatorScreenState extends State<CalculatorScreen> {
  String _entry = "0"; // number being typed / last result
  String _expr = ""; // e.g. "1,200 ×"
  double? _acc;
  String? _op;
  bool _fresh = true; // next digit starts a new number

  final _kgCtrl = TextEditingController();
  final _maundCtrl = TextEditingController();
  final _bagsCtrl = TextEditingController();
  final _kgPerBagCtrl = TextEditingController(text: "40");

  @override
  void dispose() {
    _kgCtrl.dispose();
    _maundCtrl.dispose();
    _bagsCtrl.dispose();
    _kgPerBagCtrl.dispose();
    super.dispose();
  }

  double get _value => double.tryParse(_entry) ?? 0;

  String _fmt(double v) {
    if (v.isNaN || v.isInfinite) return "Error";
    if (v == v.roundToDouble() && v.abs() < 1e15) return fmtNum(v);
    var s = v.toStringAsFixed(6);
    while (s.contains(".") && s.endsWith("0")) {
      s = s.substring(0, s.length - 1);
    }
    if (s.endsWith(".")) s = s.substring(0, s.length - 1);
    return s;
  }

  double? _apply(double a, String op, double b) => switch (op) {
        "+" => a + b,
        "−" => a - b,
        "×" => a * b,
        "÷" => b == 0 ? null : a / b,
        _ => b,
      };

  void _digit(String d) {
    setState(() {
      if (_fresh || _entry == "0" || _entry == "Error") {
        _entry = d == "." ? "0." : d;
      } else if (d == ".") {
        if (!_entry.contains(".")) _entry = "$_entry.";
      } else if (_entry.replaceAll("-", "").length < 15) {
        _entry = "$_entry$d";
      }
      _fresh = false;
    });
  }

  void _operator(String op) {
    setState(() {
      if (_entry == "Error") return;
      if (_acc != null && _op != null && !_fresh) {
        final r = _apply(_acc!, _op!, _value);
        if (r == null) {
          _entry = "Error";
          _expr = "";
          _acc = null;
          _op = null;
          _fresh = true;
          return;
        }
        _acc = r;
        _entry = _fmt(r).replaceAll(",", "");
      } else {
        _acc = _value;
      }
      _op = op;
      _expr = "${_fmt(_acc!)} $op";
      _fresh = true;
    });
  }

  void _equals() {
    setState(() {
      if (_acc == null || _op == null || _entry == "Error") return;
      final r = _apply(_acc!, _op!, _value);
      _expr = "${_fmt(_acc!)} $_op ${_fmt(_value)} =";
      _entry = r == null ? "Error" : _fmt(r).replaceAll(",", "");
      _acc = null;
      _op = null;
      _fresh = true;
    });
  }

  void _percent() {
    setState(() {
      if (_entry == "Error") return;
      // With + or − pending, % means percent of the first number.
      final v = (_acc != null && (_op == "+" || _op == "−"))
          ? _acc! * _value / 100
          : _value / 100;
      _entry = _fmt(v).replaceAll(",", "");
      _fresh = true;
    });
  }

  void _clear() {
    setState(() {
      _entry = "0";
      _expr = "";
      _acc = null;
      _op = null;
      _fresh = true;
    });
  }

  void _backspace() {
    setState(() {
      if (_fresh || _entry == "Error") return;
      _entry = _entry.length <= 1 ||
              (_entry.length == 2 && _entry.startsWith("-"))
          ? "0"
          : _entry.substring(0, _entry.length - 1);
    });
  }

  void _negate() {
    setState(() {
      if (_entry == "0" || _entry == "Error") return;
      _entry = _entry.startsWith("-") ? _entry.substring(1) : "-$_entry";
    });
  }

  Widget _btn(String label, VoidCallback onTap,
      {Color? bg, Color? fg, int flex = 1, double fontSize = 26}) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Material(
          color: bg ?? scheme.surface,
          borderRadius: BorderRadius.circular(18),
          child: InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: onTap,
            child: Container(
              height: 68,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Text(label,
                  style: TextStyle(
                      fontSize: fontSize,
                      fontWeight: FontWeight.w800,
                      color: fg ?? scheme.onSurface)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _helperField(TextEditingController c, String label) {
    return TextField(
      controller: c,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        isDense: true,
      ),
      onChanged: (_) => setState(() {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final kg = double.tryParse(_kgCtrl.text.trim());
    final maund = double.tryParse(_maundCtrl.text.trim());
    final bags = double.tryParse(_bagsCtrl.text.trim());
    final kgPerBag = double.tryParse(_kgPerBagCtrl.text.trim());
    final bagsKg =
        (bags != null && kgPerBag != null) ? bags * kgPerBag : null;

    Widget resultLine(String text) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(text,
              style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: AppColors.green)),
        );

    return ListView(padding: const EdgeInsets.all(16), children: [
      // Display: expression on top, big number below (always LTR digits).
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(_expr.isEmpty ? " " : _expr,
                    style: const TextStyle(
                        fontSize: 17, color: AppColors.muted),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    _entry == "Error"
                        ? _entry
                        : _fmt(double.tryParse(_entry) ?? 0) +
                            (_entry.endsWith(".") ? "." : ""),
                    style: const TextStyle(
                        fontSize: 44, fontWeight: FontWeight.w900),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      // Big-button keypad (LTR order like a real calculator).
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(children: [
          Row(children: [
            _btn("C", _clear, bg: AppColors.red, fg: Colors.white),
            _btn("⌫", _backspace, bg: AppColors.mint, fg: AppColors.green),
            _btn("%", _percent, bg: AppColors.mint, fg: AppColors.green),
            _btn("÷", () => _operator("÷"),
                bg: AppColors.deep, fg: AppColors.gold, fontSize: 30),
          ]),
          Row(children: [
            _btn("7", () => _digit("7")),
            _btn("8", () => _digit("8")),
            _btn("9", () => _digit("9")),
            _btn("×", () => _operator("×"),
                bg: AppColors.deep, fg: AppColors.gold, fontSize: 30),
          ]),
          Row(children: [
            _btn("4", () => _digit("4")),
            _btn("5", () => _digit("5")),
            _btn("6", () => _digit("6")),
            _btn("−", () => _operator("−"),
                bg: AppColors.deep, fg: AppColors.gold, fontSize: 30),
          ]),
          Row(children: [
            _btn("1", () => _digit("1")),
            _btn("2", () => _digit("2")),
            _btn("3", () => _digit("3")),
            _btn("+", () => _operator("+"),
                bg: AppColors.deep, fg: AppColors.gold, fontSize: 30),
          ]),
          Row(children: [
            _btn("±", _negate),
            _btn("0", () => _digit("0")),
            _btn(".", () => _digit(".")),
            _btn("=", _equals,
                bg: AppColors.green, fg: Colors.white, fontSize: 30),
          ]),
        ]),
      ),
      const SizedBox(height: 18),
      // Maund / kg helper: 1 maund = 40 kg.
      Text(s.t("maundHelper"), style: urduHeading(20)),
      const SizedBox(height: 10),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _helperField(_kgCtrl, "${s.t("kg")} (kg)"),
                if (kg != null)
                  resultLine(
                      "= ${_fmt(kg / 40)} ${s.t("maund")}  (${s.t("kg")} ÷ 40)"),
                const SizedBox(height: 14),
                _helperField(_maundCtrl, s.t("maund")),
                if (maund != null)
                  resultLine(
                      "= ${_fmt(maund * 40)} ${s.t("kg")}  (${s.t("maund")} × 40)"),
              ]),
        ),
      ),
      const SizedBox(height: 14),
      // Bags helper: bags × kg per bag = total kg / maund.
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t("bagsHelper"),
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: _helperField(_bagsCtrl, s.t("bags"))),
                  const SizedBox(width: 12),
                  Expanded(
                      child: _helperField(
                          _kgPerBagCtrl, "${s.t("kgPerBag")} (kg)")),
                ]),
                if (bagsKg != null)
                  resultLine(
                      "${s.t("total")}: ${_fmt(bagsKg)} ${s.t("kg")}  =  ${_fmt(bagsKg / 40)} ${s.t("maund")}"),
              ]),
        ),
      ),
      const SizedBox(height: 16),
    ]);
  }
}
