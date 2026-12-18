import "dart:convert";
import "dart:io";
import "dart:typed_data";

import "package:flutter/material.dart";
import "package:image_picker/image_picker.dart";
import "package:path_provider/path_provider.dart";
import "package:shared_preferences/shared_preferences.dart";
import "package:share_plus/share_plus.dart";

import "i18n.dart";
import "api.dart";
import "models.dart";
import "theme.dart";
import 'package:speech_to_text/speech_to_text.dart';

/// App-wide state: language (persisted) + signed-in user.
class AppState extends ChangeNotifier {
  bool isUrdu = true;
  bool darkMode = false;
  int themeIndex = 0; // fix83
  // fix85: quick theme — "green" (default) / "white" / "dark".
  String themeChoice = "green";
  bool get whiteTheme => themeChoice == "white";
  // fix85: admin-assigned theme lock (user cannot change it).
  bool themeLocked = false;
  // fix85: element style + chosen paddy/rice/stock elements.
  String elementStyle = "colour"; // classic | colour | simple
  int paddyElement = 0, riceElement = 0, stockElement = 0;
  IconData elementFor(String tabId, IconData fallback) => switch (tabId) {
        "paddy" || "paddyStock" =>
          paddyElements[paddyElement.clamp(0, paddyElements.length - 1)],
        "rice" =>
          riceElements[riceElement.clamp(0, riceElements.length - 1)],
        "store" =>
          stockElements[stockElement.clamp(0, stockElements.length - 1)],
        _ => fallback,
      };

  Future<void> setElement(String kind, int index) async {
    if (kind == "paddy") paddyElement = index;
    if (kind == "rice") riceElement = index;
    if (kind == "stock") stockElement = index;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt("element_$kind", index);
  }

  Future<void> setElementStyle(String style) async {
    elementStyle = style;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString("element_style", style);
  }
  AppThemeOption get themeOption =>
      appThemes[themeIndex.clamp(0, appThemes.length - 1)];
  AppUser? user;
  Strings get s => Strings(isUrdu);
  TextDirection get direction =>
      isUrdu ? TextDirection.rtl : TextDirection.ltr;

  Future<void> load() async {
    final p = await SharedPreferences.getInstance();
    isUrdu = (p.getString("lang") ?? "ur") == "ur";
    darkMode = p.getBool("dark_mode") ?? false;
    themeChoice = p.getString("theme_choice") ??
        (darkMode ? "dark" : "green");
    darkMode = themeOption.dark;
    themeIndex = p.getInt("theme_index") ?? 0;
    elementStyle = p.getString("element_style") ?? "colour";
    paddyElement = p.getInt("element_paddy") ?? 0;
    riceElement = p.getInt("element_rice") ?? 0;
    stockElement = p.getInt("element_stock") ?? 0;
  }

  Future<void> setDarkMode(bool dark) async {
    await setThemeChoice(dark ? "dark" : "green");
  }

  Future<void> setThemeChoice(String choice) async {
    await setTheme(
        choice == "white" ? 1 : choice == "dark" ? 2 : 0);
  }

  Future<void> setTheme(int i, {bool force = false}) async {
    if (themeLocked && !force && !(user?.isAdmin ?? false)) return;
    themeIndex = i.clamp(0, appThemes.length - 1);
    themeChoice = themeIndex == 1
        ? "white"
        : themeOption.dark
            ? "dark"
            : "green";
    darkMode = themeOption.dark;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setInt("theme_index", themeIndex);
    await p.setString("theme_choice", themeChoice);
    await p.setBool("dark_mode", darkMode);
  }
  Future<void> setLang(bool urdu) async {
    isUrdu = urdu;
    notifyListeners();
    final p = await SharedPreferences.getInstance();
    await p.setString("lang", urdu ? "ur" : "en");
  }

  void setUser(AppUser? u) {
    user = u;
    // fix85: admin-assigned theme applies on login; locked themes
    // cannot be changed by the user (admin controls it).
    themeLocked = u?.themeLocked ?? false;
    if (u?.theme != null) {
      themeIndex = u!.theme!.clamp(0, appThemes.length - 1);
      themeChoice = themeIndex == 1
          ? "white"
          : themeOption.dark
              ? "dark"
              : "green";
      darkMode = themeOption.dark;
      SharedPreferences.getInstance().then((p) {
        p.setInt("theme_index", themeIndex);
        p.setString("theme_choice", themeChoice);
      });
    }
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
      : super(notifier: state);
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}

/// اردو | English toggle shown at the top of splash/login/header.
class LangToggle extends StatelessWidget {
  const LangToggle({super.key, this.onDark = false});
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    Widget btn(String label, bool urdu) {
      final active = state.isUrdu == urdu;
      return InkWell(
        onTap: () => state.setLang(urdu),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            color: active
                ? (onDark ? Colors.white : AppColors.green)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(label,
              style: TextStyle(
                fontWeight: FontWeight.w800,
                color: active
                    ? (onDark ? AppColors.deep : Colors.white)
                    : (onDark ? Colors.white : AppColors.green),
              )),
        ),
      );
    }

    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: onDark
              ? Colors.white24
              : (Theme.of(context).brightness == Brightness.dark
                  ? AppColors.darkMint
                  : AppColors.mint),
          borderRadius: BorderRadius.circular(999),
        ),
        padding: const EdgeInsets.all(3),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          btn("اردو", true),
          btn("English", false),
        ]),
      ),
    );
  }
}

/// Deep dark-green gradient header, rounded bottom corners (demo v8 design).
class AppHeader extends StatelessWidget {
  const AppHeader({
    super.key,
    required this.pageTitle,
    this.showLang = true,
    this.trailing,
    this.onBack,
  });
  final String pageTitle;
  final bool showLang;
  final Widget? trailing;

  /// fix85: clear واپس button on every page except the dashboard.
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final user = state.user;
    final now = DateTime.now();
    // fix85: Windows/wide screens get a compact header (desktop
    // software feel); phone header stays exactly as approved.
    final wide = MediaQuery.of(context).size.width > 900;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        gradient: state.themeOption.headerGradient,
        borderRadius:
            const BorderRadius.vertical(bottom: Radius.circular(36)),
      ),
      child: Stack(children: [
        // fix71: gold curve lines like sample images.
        Positioned.fill(child: CustomPaint(painter: _GoldCurvePainter())),
        Padding(
          // fix73: compact header (~180dp) - title must never squeeze
          // into vertical letters beside the icon row.
          padding: EdgeInsets.fromLTRB(wide ? 24 : 16,
              MediaQuery.of(context).padding.top + (wide ? 10 : 8),
              wide ? 24 : 16, wide ? 10 : 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              if (onBack != null) ...[
                FilledButton.icon(
                  onPressed: onBack,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.14),
                    foregroundColor: Colors.white,
                    side: BorderSide(
                        color: AppColors.gold.withValues(alpha: 0.85)),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999)),
                  ),
                  icon: Icon(
                      state.isUrdu
                          ? Icons.arrow_forward
                          : Icons.arrow_back,
                      size: 19),
                  label: Text(s.t("back"),
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 12),
              ],
              Container(
                width: 44, height: 44,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: AppColors.gold, width: 2),
                  boxShadow: [BoxShadow(color: AppColors.gold.withValues(alpha: 0.7), blurRadius: 18, spreadRadius: 1)],
                ),
                child: ClipOval(child: Image.asset("assets/icon.png", fit: BoxFit.cover)),
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(text: "Al Ittefaq ", style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
                      TextSpan(text: "Pro", style: TextStyle(color: AppColors.gold, fontSize: 19, fontWeight: FontWeight.w800)),
                    ]), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
                    Text("Factory Management System", maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(color: Color(0xFFB9D8C8), fontSize: 11)),
                  ]),
                ),
              ),
              if (trailing != null)
                IconButtonTheme(
                  data: const IconButtonThemeData(style: ButtonStyle(
                    visualDensity: VisualDensity.compact,
                    padding: WidgetStatePropertyAll(EdgeInsets.all(4)),
                    minimumSize: WidgetStatePropertyAll(Size(36, 36)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  )),
                  child: trailing!,
                ),
            ]),
            SizedBox(height: wide ? 4 : 8),
            Row(children: [
              Expanded(child: Text(state.isUrdu ? "السلام علیکم" : "Assalam-o-Alaikum",
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: urduHeading(wide ? 19 : 24, color: Colors.white))),
              if (showLang) const LangToggle(onDark: true),
            ]),
            if (user != null)
              Text("${s.t("welcome")}، ${user.name} — ${s.t("factorySystem")}",
                  maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Color(0xFFD9EBE0), fontSize: 13)),
            const SizedBox(height: 8),
            Row(children: [
              if (user != null)
                Flexible(child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: AppColors.gold.withValues(alpha: 0.8)),
                  ),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.home_work_outlined, size: 16, color: Colors.white),
                    const SizedBox(width: 6),
                    Flexible(child: Text(s.role(user.role), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
                  ]),
                )),
              const SizedBox(width: 8),
              Flexible(child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: Colors.white38),
                ),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.calendar_month_outlined, size: 15, color: Colors.white),
                  const SizedBox(width: 5),
                  Flexible(child: Text("${s.t("weekday_${now.weekday}")}، ${now.day} ${s.t("month_${now.month}")} ${now.year}",
                      maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontSize: 12))),
                ]),
              )),
            ]),
            SizedBox(height: wide ? 4 : 8),
            Text(pageTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: urduHeading(wide ? 18 : 20, color: Colors.white)),
          ]),
        ),
      ]),
    );
  }
}

class _GoldCurvePainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = AppColors.gold.withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final path = Path()
      ..moveTo(0, size.height - 26)
      ..quadraticBezierTo(size.width * 0.55, size.height + 18, size.width, size.height - 64);
    canvas.drawPath(path, p);
    final p2 = Paint()
      ..color = AppColors.gold.withValues(alpha: 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    canvas.drawPath(Path()..moveTo(size.width * 0.45, 0)..quadraticBezierTo(size.width * 0.8, size.height * 0.35, size.width, size.height * 0.2), p2);
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Section title with gold bar, like sample images.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 14, 4, 10),
        child: Row(children: [
          Container(width: 4, height: 24, decoration: BoxDecoration(color: AppColors.gold, borderRadius: BorderRadius.circular(99))),
          const SizedBox(width: 8),
          Text(text, style: urduHeading(20)),
        ]),
      );
}

/// White rounded card: small label + huge bold number.
class StatCard extends StatelessWidget {
  const StatCard({super.key, required this.label, required this.value, this.onTap, this.icon, this.sub});
  final String label;
  final String value;
  final VoidCallback? onTap;
  final IconData? icon;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            if (icon != null) ...[
              CircleAvatar(radius: 26, backgroundColor: AppColors.mint,
                  child: Icon(icon, color: AppColors.green, size: 27)),
              const SizedBox(height: 8),
            ],
            Text(label, textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 15, fontWeight: FontWeight.w700)),
            Text(value, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 34, height: 1.15, fontWeight: FontWeight.w900, color: AppColors.green)),
            if (sub != null)
              Container(
                margin: const EdgeInsets.only(top: 6),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(color: AppColors.mint, borderRadius: BorderRadius.circular(999)),
                child: Text(sub!, style: const TextStyle(fontSize: 12.5, color: AppColors.green, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
      ),
    );
  }
}

/// Mint '+ نیا اندراج' pill.
class NewEntryButton extends StatelessWidget {
  const NewEntryButton({super.key, required this.onPressed, this.label});
  final VoidCallback onPressed;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor:
            Theme.of(context).brightness == Brightness.dark
                ? AppColors.darkMint
                : AppColors.mint2,
        foregroundColor: Theme.of(context).brightness == Brightness.dark
            ? const Color(0xFFB9E4CC)
            : AppColors.green,
      ),
      child: Text(label ?? s.t("newEntry")),
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, this.message});
  final String? message;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Center(
            child: Text(message ?? s.t("noRecords"),
                style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontSize: 16))),
      ),
    );
  }
}

class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(children: [
          Text("$error", textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(onPressed: onRetry, child: Text(s.t("retry"))),
        ]),
      ),
    );
  }
}

void showSnack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));

Future<bool> confirmDialog(BuildContext context, String message) async {
  final s = AppScope.of(context).s;
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      content: Text(message, style: const TextStyle(fontSize: 17)),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: Text(s.t("cancel"))),
        FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: Text(s.t("delete"))),
      ],
    ),
  );
  return ok ?? false;
}

/// Pick an image (camera/gallery), return a base64 data-URI for the API.
Future<String?> pickImageDataUri(BuildContext context) async {
  final s = AppScope.of(context).s;
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (c) => SafeArea(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(
          leading: const Icon(Icons.photo_camera_outlined),
          title: Text(s.t("camera")),
          onTap: () => Navigator.pop(c, ImageSource.camera),
        ),
        ListTile(
          leading: const Icon(Icons.photo_library_outlined),
          title: Text(s.t("gallery")),
          onTap: () => Navigator.pop(c, ImageSource.gallery),
        ),
      ]),
    ),
  );
  if (source == null) return null;
  final file = await ImagePicker()
      .pickImage(source: source, maxWidth: 1280, imageQuality: 70);
  if (file == null) return null;
  final bytes = await file.readAsBytes();
  return "data:image/jpeg;base64,${base64Encode(bytes)}";
}

Widget dataUriImage(String? uri, {double height = 160}) {
  if (uri == null || uri.isEmpty) return const SizedBox.shrink();
  try {
    final b64 = uri.contains(",") ? uri.split(",").last : uri;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Image.memory(base64Decode(b64),
          height: height, width: double.infinity, fit: BoxFit.cover),
    );
  } catch (_) {
    return const SizedBox.shrink();
  }
}

/// Share text as a file (report print/PDF path on phones, CSV export).
/// Share/download a binary file (Excel .xlsx) — APK, Windows and web
/// all use the same share sheet / download path.
Future<void> shareBytesFile(String fileName, List<int> bytes) async {
  await Share.shareXFiles([
    XFile.fromData(Uint8List.fromList(bytes), name: fileName,
        mimeType:
            'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')
  ], text: fileName);
}

Future<void> shareTextFile(String fileName, String content) async {
  final dir = await getTemporaryDirectory();
  final file = File("${dir.path}/$fileName");
  await file.writeAsString(content);
  await Share.shareXFiles([XFile(file.path)], text: fileName);
}

// ---- Generic record form ---------------------------------------------------

enum FieldType { text, number, date, dropdown, textarea, photo, choiceCustom }

class FieldSpec {
  const FieldSpec(this.name, this.label,
      {this.type = FieldType.text,
      this.required = false,
      this.options = const [],
      this.defaultValue});
  final String name;
  final String label;
  final FieldType type;
  final bool required;
  final List<(String, String)> options; // (value, label)
  final String? defaultValue;
}

/// Full-screen form built from [FieldSpec]s; returns the values map or null.
Future<Json?> showRecordForm(
  BuildContext context, {
  required String title,
  required List<FieldSpec> fields,
  Json? initial,
  bool showNotifyOwners = false,
}) {
  return Navigator.of(context).push<Json>(MaterialPageRoute(
    builder: (_) => _RecordFormPage(
        title: title,
        fields: fields,
        initial: initial,
        showNotifyOwners: showNotifyOwners),
  ));
}

class _RecordFormPage extends StatefulWidget {
  const _RecordFormPage(
      {required this.title,
      required this.fields,
      this.initial,
      this.showNotifyOwners = false});
  final String title;
  final List<FieldSpec> fields;
  final Json? initial;

  /// Per-change choice: notify company owners about this save.
  final bool showNotifyOwners;
  @override
  State<_RecordFormPage> createState() => _RecordFormPageState();
}

class _RecordFormPageState extends State<_RecordFormPage> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{};
  final _values = <String, String>{};
  bool _notifyOwners = true;

  @override
  void initState() {
    super.initState();
    for (final f in widget.fields) {
      final v = widget.initial?[f.name]?.toString() ?? f.defaultValue ?? "";
      _values[f.name] = v;
      _controllers[f.name] = TextEditingController(text: v);
    }
    if (widget.showNotifyOwners) {
      // Default follows the admin's global notification switch.
      Api.instance.notificationSettings().then((cfg) {
        if (mounted) setState(() => _notifyOwners = cfg["enabled"] != false);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(FieldSpec f) async {
    final current = DateTime.tryParse(_values[f.name] ?? "") ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null) {
      setState(() {
        _values[f.name] = isoOf(picked);
        _controllers[f.name]!.text = isoOf(picked);
      });
    }
  }

  Widget _field(FieldSpec f, Strings s) {
    switch (f.type) {
      case FieldType.dropdown:
        final valid = f.options.any((o) => o.$1 == _values[f.name]);
        return DropdownButtonFormField<String>(
          value: valid ? _values[f.name] : null,
          decoration: InputDecoration(labelText: f.label),
          items: [
            for (final o in f.options)
              DropdownMenuItem(value: o.$1, child: Text(o.$2)),
          ],
          onChanged: (v) => setState(() => _values[f.name] = v ?? ""),
          validator: (v) =>
              f.required && (v == null || v.isEmpty) ? s.t("required") : null,
        );
      case FieldType.choiceCustom:
        final cur = _values[f.name] ?? "";
        final isCustom = cur.isNotEmpty && !f.options.any((o) => o.$1 == cur);
        return Column(children: [
          DropdownButtonFormField<String>(
            value: isCustom ? "__new__" : (cur.isEmpty ? null : cur),
            decoration: InputDecoration(labelText: f.label),
            items: [
              for (final o in f.options)
                DropdownMenuItem(value: o.$1, child: Text(o.$2)),
              DropdownMenuItem(value: "__new__", child: Text(s.t("addNewBox"))),
            ],
            onChanged: (v) => setState(() {
              if (v == "__new__") {
                _values["${f.name}__custom"] = "1";
                if (!isCustom) _values[f.name] = "";
              } else {
                _values.remove("${f.name}__custom");
                _values[f.name] = v ?? "";
              }
            }),
            validator: (v) =>
                f.required && (v == null || v.isEmpty) ? s.t("required") : null,
          ),
          if (isCustom || _values.containsKey("${f.name}__custom")) ...[
            const SizedBox(height: 10),
            TextFormField(
              initialValue: isCustom ? cur : "",
              decoration: InputDecoration(labelText: s.t("newNameWrite")),
              onChanged: (v) => _values[f.name] = v.trim(),
            ),
          ],
        ]);
      case FieldType.photo:
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(f.label, style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if ((_values[f.name] ?? "").isNotEmpty) ...[
            dataUriImage(_values[f.name]),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            icon: const Icon(Icons.add_a_photo_outlined),
            label: Text(s.t("goodsPhoto")),
            onPressed: () async {
              final uri = await pickImageDataUri(context);
              if (uri != null) setState(() => _values[f.name] = uri);
            },
          ),
        ]);
      case FieldType.date:
        return TextFormField(
          controller: _controllers[f.name],
          readOnly: true,
          decoration: InputDecoration(
              labelText: f.label,
              suffixIcon: const Icon(Icons.calendar_month_outlined)),
          onTap: () => _pickDate(f),
          validator: (v) =>
              f.required && (v == null || v.isEmpty) ? s.t("required") : null,
        );
      case FieldType.text:
      case FieldType.number:
      case FieldType.textarea:
        return TextFormField(
          controller: _controllers[f.name],
          maxLines: f.type == FieldType.textarea ? 4 : 1,
          keyboardType: f.type == FieldType.number
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(labelText: f.label),
          validator: (v) =>
              f.required && (v == null || v.trim().isEmpty)
                  ? s.t("required")
                  : null,
          onChanged: (v) => _values[f.name] = v,
        );
    }
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final out = <String, dynamic>{};
    for (final f in widget.fields) {
      final raw = (_values[f.name] ?? "").trim();
      if (f.type == FieldType.number) {
        out[f.name] = num.tryParse(raw) ?? 0;
      } else if (raw.isNotEmpty || widget.initial != null) {
        out[f.name] = raw;
      }
    }
    if (widget.showNotifyOwners) out["notifyOwners"] = _notifyOwners;
    Navigator.pop(context, out);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: widget.title),
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(children: [
                      for (final f in widget.fields) ...[
                        _field(f, s),
                        const SizedBox(height: 16),
                      ],
                      if (widget.showNotifyOwners) ...[
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(s.t("notifyOwners"),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w800)),
                          subtitle: Text(s.t("notifyOwnersHint")),
                          value: _notifyOwners,
                          onChanged: (v) =>
                              setState(() => _notifyOwners = v),
                        ),
                        const SizedBox(height: 16),
                      ],
                      Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(s.t("cancel")),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: _submit,
                            child: Text(s.t("save")),
                          ),
                        ),
                      ]),
                    ]),
                  ),
                ),
              ],
            ),
          ),
        ),
      ]),
    );
  }
}

// ---- Phase 2 shared widgets ------------------------------------------------

/// Push a full page with the standard deep-green header.
Future<T?> pushAppPage<T>(BuildContext context, String title, Widget child) {
  return Navigator.of(context).push<T>(MaterialPageRoute(
    builder: (pageContext) => Scaffold(
      body: Column(children: [
        // fix85: every opened page has a clear واپس button.
        AppHeader(
            pageTitle: title,
            onBack: () => Navigator.of(pageContext).maybePop()),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                  maxWidth: MediaQuery.of(pageContext).size.width > 900
                      ? 1600
                      : double.infinity),
              child: child,
            ),
          ),
        ),
      ]),
    ),
  ));
}

/// Today / previous / total card (bags, money or counts — [unit] labels it).
class TripleCard extends StatelessWidget {
  const TripleCard({super.key, required this.label, required this.values, this.unit});
  final String label;
  final Json values;
  final String? unit;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label,
              style: const TextStyle(
                  color: AppColors.muted, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Row(children: [
            for (final (k, lbl) in [
              ("today", s.t("today")),
              ("previous", s.t("previous")),
              ("total", s.t("total")),
            ])
              Expanded(
                child: Column(children: [
                  Text(lbl, style: const TextStyle(color: AppColors.muted)),
                  Text(fmtNum(numOf(values, [k])),
                      style: const TextStyle(
                          fontSize: 26, fontWeight: FontWeight.w900)),
                  if (unit != null)
                    Text(unit!,
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12)),
                ]),
              ),
          ]),
        ]),
      ),
    );
  }
}

/// Two-column grid of label/value stat cards.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.stats});
  final List<(String, String)> stats;

  @override
  Widget build(BuildContext context) {
    if (stats.isEmpty) return const SizedBox.shrink();
    // fix85: cards spread across a wide (Windows) screen.
    final width = MediaQuery.of(context).size.width;
    return GridView.count(
      crossAxisCount: width >= 1500 ? 5 : (width > 1100 ? 4 : (width > 700 ? 3 : 2)),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: width > 900 ? 1.6 : 1.35,
      children: [
        for (final (label, value) in stats)
          StatCard(label: label, value: value),
      ],
    );
  }
}

/// Module x action tick matrix used for roles/departments and per-user
/// permission overrides. Mutates [permissions] through [onChanged].
class PermissionMatrix extends StatelessWidget {
  const PermissionMatrix({
    super.key,
    required this.permissions,
    required this.onChanged,
  });
  final PermMap permissions;
  final void Function(PermMap) onChanged;

  void _toggle(String module, String action, bool on) {
    final next = clonePermissions(permissions);
    final actions = next.putIfAbsent(module, () => []);
    if (on) {
      if (!actions.contains(action)) actions.add(action);
      // Any other action implies the module can be opened.
      if (action != "view" && !actions.contains("view")) actions.add("view");
    } else {
      actions.remove(action);
      if (action == "view") actions.clear();
    }
    if (actions.isEmpty) next.remove(module);
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    Widget headerCell(String label) => SizedBox(
          width: 52,
          child: Text(label,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: AppColors.muted)),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        const Expanded(child: SizedBox.shrink()),
        for (final a in actionNames) headerCell(s.action(a)),
      ]),
      const Divider(),
      for (final m in moduleNames)
        Row(children: [
          Expanded(
            child: Text(s.module(m),
                style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
          for (final a in actionNames)
            SizedBox(
              width: 52,
              child: Checkbox(
                value: permissions[m]?.contains(a) ?? false,
                activeColor: AppColors.green,
                visualDensity: VisualDensity.compact,
                onChanged: (v) => _toggle(m, a, v == true),
              ),
            ),
        ]),
    ]);
  }
}

/// ریکارڈ بار (Record Bar): beautiful deep-green bar with a gold top
/// border and slightly bigger bold text, summing the gate record:
/// کل گیٹ: X • کل وزن: Y کلو • کل من: Z. Used sticky at the bottom of
/// the gate list and at the end of the stock gate-wise list.
class RecordBar extends StatelessWidget {
  const RecordBar(
      {super.key,
      required this.gates,
      required this.totalKg,
      required this.totalMaund});
  final int gates;
  final num totalKg;
  final num totalMaund;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    Widget cell(String label, String value) => Expanded(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(value,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    height: 1.15,
                    fontWeight: FontWeight.w900)),
            Text(label,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    color: AppColors.gold,
                    fontSize: 14,
                    fontWeight: FontWeight.w800)),
          ]),
        );
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
            colors: [AppColors.deep, AppColors.green],
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd),
        border: Border(top: BorderSide(color: AppColors.gold, width: 3)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Text(s.t("recordBar"),
            style: const TextStyle(
                color: Colors.white70,
                fontSize: 13,
                fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Row(children: [
          cell(s.t("totalGates"), fmtNum(gates)),
          cell("${s.t("totalWeight")} (kg)", fmtNum(totalKg)),
          cell(s.t("totalMaund"), fmtNum(totalMaund)),
        ]),
      ]),
    );
  }
}


/// ✦ Shan ✦ logo mark with a repeating golden-light shimmer sweep
/// glowing over the name (splash bottom + login bottom).
class ShanGoldenMark extends StatefulWidget {
  const ShanGoldenMark({super.key, this.dark = true});
  final bool dark;
  @override
  State<ShanGoldenMark> createState() => _ShanGoldenMarkState();
}

class _ShanGoldenMarkState extends State<ShanGoldenMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 2600))
    ..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _c,
      builder: (context, _) {
        final t = _c.value;
        // Sweep band travels left→right, then rests before repeating.
        final sweep = (t / 0.62).clamp(0.0, 1.0);
        final glow = 0.35 + 0.65 * (0.5 - (t - 0.5).abs()) * 2;
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: widget.dark ? null : AppColors.deep,
            border: Border.all(
                color: AppColors.gold.withValues(alpha: 0.55 + 0.45 * glow)),
            gradient: widget.dark
                ? LinearGradient(colors: [
                    AppColors.gold.withValues(alpha: 0.16),
                    Colors.white.withValues(alpha: 0.05),
                    AppColors.gold.withValues(alpha: 0.16),
                  ])
                : null,
            boxShadow: [
              BoxShadow(
                  color: AppColors.gold.withValues(alpha: 0.25 + 0.45 * glow),
                  blurRadius: 14 + 16 * glow,
                  spreadRadius: 1),
            ],
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.star,
                  color: AppColors.gold.withValues(alpha: 0.6 + 0.4 * glow),
                  size: 8),
              const SizedBox(width: 6),
              ShaderMask(
                shaderCallback: (bounds) {
                  final x = -bounds.width + (bounds.width * 2) * sweep;
                  return LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    colors: const [
                      Color(0xFFC9A45C),
                      Color(0xFFF3D98B),
                      Colors.white,
                      Color(0xFFF3D98B),
                      Color(0xFFC9A45C),
                    ],
                    stops: const [0, 0.35, 0.5, 0.65, 1],
                    transform: _SlideGradient(x / bounds.width),
                  ).createShader(bounds);
                },
                child: const Text(
                  "Shan",
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    decoration: TextDecoration.none,
                    fontStyle: FontStyle.italic,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.8,
                    fontFamilyFallback: ["Georgia", "Times New Roman", "serif"],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Icon(Icons.star,
                  color: AppColors.gold.withValues(alpha: 0.6 + 0.4 * glow),
                  size: 11),
            ]),
          ),
        );
      },
    );
  }
}

class _SlideGradient extends GradientTransform {
  const _SlideGradient(this.dx);
  final double dx;
  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.translationValues(bounds.width * dx, 0, 0);
}


/// Voice entry: tap mic, speak (Urdu/English), text fills the field.
/// Typing always stays available; if speech is unavailable on this
/// device/browser, a message says so and typing continues.
class VoiceButton extends StatefulWidget {
  final TextEditingController controller;
  final bool autoStart;
  final void Function(String text)? onFinal;
  const VoiceButton(
      {super.key,
      required this.controller,
      this.autoStart = false,
      this.onFinal});
  @override
  State<VoiceButton> createState() => _VoiceButtonState();
}

class _VoiceButtonState extends State<VoiceButton> {
  final _speech = SpeechToText();
  bool _listening = false;

  @override
  void initState() {
    super.initState();
    if (widget.autoStart) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) { if (mounted) _toggle(); });
    }
  }

  Future<void> _toggle() async {
    final s = AppScope.of(context).s;
    if (_listening) {
      await _speech.stop();
      if (mounted) setState(() => _listening = false);
      return;
    }
    bool ok = false;
    try {
      ok = await _speech.initialize(
          onError: (_) { if (mounted) setState(() => _listening = false); },
          onStatus: (st) {
            if (st == 'done' && mounted) setState(() => _listening = false);
          });
    } catch (_) { ok = false; }
    if (!ok) {
      if (mounted) showSnack(context, s.t("voiceUnavailable"));
      return;
    }
    if (mounted) {
      setState(() => _listening = true);
      showSnack(context, s.t("listening"));
    }
    await _speech.listen(
      localeId: s.isUrdu ? 'ur_PK' : 'en_US',
      onResult: (r) {
        if (r.recognizedWords.isNotEmpty) {
          widget.controller.text = r.recognizedWords;
          widget.controller.selection = TextSelection.fromPosition(
              TextPosition(offset: widget.controller.text.length));
        }
        if (r.finalResult) {
          if (mounted) setState(() => _listening = false);
          widget.onFinal?.call(r.recognizedWords);
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return IconButton(
      icon: Icon(_listening ? Icons.mic : Icons.mic_none_outlined,
          color: _listening ? AppColors.red : AppColors.green),
      tooltip: s.t("voiceEntry"),
      onPressed: _toggle,
    );
  }
}


/// fix58: whole strip blinks red (bardana low / qabli wapsi overdue).
class BlinkRed extends StatefulWidget {
  const BlinkRed({super.key, required this.child});
  final Widget child;
  @override
  State<BlinkRed> createState() => _BlinkRedState();
}

class _BlinkRedState extends State<BlinkRed>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 650))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        opacity: Tween(begin: 1.0, end: 0.35).animate(_c),
        child: Container(
          decoration: BoxDecoration(
            color: const Color(0xFFFFCDD2),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFFB00020), width: 2),
          ),
          child: widget.child,
        ),
      );
}
