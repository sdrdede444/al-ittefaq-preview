import "package:flutter/material.dart";
import "package:share_plus/share_plus.dart";
import "package:url_launcher/url_launcher.dart";

import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// Shared pieces for the demo-settings screens (owner dashboard, gate
/// khata, staff, packing): closed boxes that open a new page on tap,
/// plain-text share/print and WhatsApp launching. Colours, fonts and
/// card shapes stay exactly the existing theme.

/// A closed box (بند خانہ): icon + label, tap opens its page.
/// When [newCount] > 0 (entries added since this user last opened
/// the box) a golden light slide sweeps across it twice and a
/// "نئی اپڈیٹ" badge shows, so the new update is seen at once.
class ClosedBox extends StatefulWidget {
  const ClosedBox({
    super.key,
    required this.label,
    required this.icon,
    required this.onTap,
    this.subtitle,
    this.newCount = 0,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final String? subtitle;
  final int newCount;
  @override
  State<ClosedBox> createState() => _ClosedBoxState();
}

class _ClosedBoxState extends State<ClosedBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shine = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1100));
  int _sweeps = 0;

  @override
  void initState() {
    super.initState();
    _shine.addStatusListener((st) {
      if (st == AnimationStatus.completed && _sweeps < 1) {
        _sweeps++;
        _shine.forward(from: 0);
      }
    });
    if (widget.newCount > 0) _shine.forward();
  }

  @override
  void didUpdateWidget(ClosedBox old) {
    super.didUpdateWidget(old);
    if (widget.newCount > 0 && old.newCount == 0) {
      _sweeps = 0;
      _shine.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _shine.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final isNew = widget.newCount > 0;
    return AnimatedBuilder(
      animation: _shine,
      builder: (context, child) {
        final t = _shine.value;
        final glow = isNew ? (1 - (t - 0.5).abs() * 2).clamp(0.0, 1.0) : 0.0;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            boxShadow: isNew
                ? [
                    BoxShadow(
                        color: AppColors.gold
                            .withValues(alpha: 0.25 + 0.45 * glow),
                        blurRadius: 10 + 16 * glow,
                        spreadRadius: 1 + 2 * glow),
                  ]
                : null,
          ),
          child: child,
        );
      },
      child: Card(
        shape: isNew
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: const BorderSide(color: AppColors.gold, width: 2))
            : null,
        child: InkWell(
          onTap: widget.onTap,
          borderRadius: BorderRadius.circular(24),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(24),
            child: Stack(children: [
              Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: AppColors.mint,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                            color: AppColors.gold.withValues(alpha: 0.55)),
                      ),
                      child: Icon(widget.icon,
                          color: AppColors.green, size: 24),
                    ),
                    const SizedBox(height: 8),
                    Text(widget.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w800)),
                    Text(widget.subtitle ?? s.t("tapToOpen"),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12.5)),
                  ],
                ),
              ),
              if (isNew) ...[
                // Golden light slide sweeping across the box.
                Positioned.fill(
                  child: IgnorePointer(
                    child: AnimatedBuilder(
                      animation: _shine,
                      builder: (context, _) => LayoutBuilder(
                        builder: (context, c) {
                          final x = -c.maxWidth +
                              _shine.value * c.maxWidth * 2.2;
                          return Stack(children: [
                            Positioned(
                              left: x,
                              top: -20,
                              bottom: -20,
                              width: c.maxWidth * 0.55,
                              child: Transform.rotate(
                                angle: 0.35,
                                child: Container(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(colors: [
                                      Colors.transparent,
                                      AppColors.gold
                                          .withValues(alpha: 0.05),
                                      const Color(0xFFFFE9A8)
                                          .withValues(alpha: 0.55),
                                      AppColors.gold
                                          .withValues(alpha: 0.05),
                                      Colors.transparent,
                                    ]),
                                  ),
                                ),
                              ),
                            ),
                          ]);
                        },
                      ),
                    ),
                  ),
                ),
                PositionedDirectional(
                  top: 8,
                  end: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppColors.gold,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      "✦ ${s.t("newUpdate")} ${widget.newCount}",
                      style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w900,
                          color: Color(0xFF3A2A00)),
                    ),
                  ),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}

/// Grid of closed boxes (2 columns on phones, more on wide screens).
class ClosedBoxGrid extends StatelessWidget {
  const ClosedBoxGrid({super.key, required this.boxes});
  final List<Widget> boxes;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    return GridView.count(
      crossAxisCount: width >= 1300 ? 5 : (width > 900 ? 4 : 2),
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: width > 900 ? 1.45 : 1.15,
      children: boxes,
    );
  }
}

/// Open [child] as a new page with the standard header.
Future<void> openBoxPage(BuildContext context, String title, Widget child) =>
    pushAppPage<void>(context, title, child);

/// Share plain text (WhatsApp / any app) — khata & proforma text.
Future<void> sharePlainText(String text) => Share.share(text);

/// Print/share as a text file through the existing share utility.
Future<void> printShareText(String fileName, String text) =>
    shareTextFile(fileName, text);

/// Launch a WhatsApp (or any) URL handed back by the server.
Future<bool> launchExternalUrl(String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return false;
  try {
    return await launchUrl(uri, mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// WhatsApp chat link for a mobile number, with optional prefilled text.
String whatsappUrlFor(String mobile, [String text = ""]) {
  var digits = mobile.replaceAll(RegExp(r"[^0-9]"), "");
  if (digits.startsWith("0")) digits = "92${digits.substring(1)}";
  final q = text.isEmpty ? "" : "?text=${Uri.encodeComponent(text)}";
  return "https://wa.me/$digits$q";
}

/// Label/value line used across detail pages.
Widget detailLine(String label, String value, {bool bold = false}) {
  if (value.trim().isEmpty) return const SizedBox.shrink();
  return Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Expanded(
        child: Text(label, style: const TextStyle(color: AppColors.muted)),
      ),
      const SizedBox(width: 10),
      Flexible(
        child: Text(value,
            textAlign: TextAlign.end,
            style: TextStyle(
                fontWeight: bold ? FontWeight.w900 : FontWeight.w700)),
      ),
    ]),
  );
}

/// First non-empty numeric value among [keys], else 0 (numOf alias kept
/// local so detail pages read clearly).
num pickNumOf(Json j, List<String> keys) => numOf(j, keys);

/// Blinking gold highlight while a box/pill is being dragged with
/// the finger (Shan fix59): light-like blink so the moving item is
/// clearly seen while sliding.
class DragBlink extends StatefulWidget {
  const DragBlink({super.key, required this.child});
  final Widget child;
  @override
  State<DragBlink> createState() => _DragBlinkState();
}

class _DragBlinkState extends State<DragBlink>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 420))
    ..repeat(reverse: true);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _c,
        builder: (_, child) {
          final t = _c.value;
          return Container(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(24),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  const Color(0xFFFFF3C4).withValues(alpha: 0.25 + 0.45 * t),
                  Colors.transparent,
                  AppColors.gold.withValues(alpha: 0.18 + 0.35 * t),
                ],
              ),
              border: Border.all(
                  color: const Color(0xFFFFD54F)
                      .withValues(alpha: 0.45 + 0.55 * t),
                  width: 3),
              boxShadow: [
                BoxShadow(
                    color: AppColors.gold
                        .withValues(alpha: 0.35 + 0.55 * t),
                    blurRadius: 16 + 26 * t,
                    spreadRadius: 2 + 3 * t),
                BoxShadow(
                    color: const Color(0xFFFFE9A8)
                        .withValues(alpha: 0.30 + 0.45 * t),
                    blurRadius: 34 + 30 * t,
                    spreadRadius: 1),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(24),
              child: Stack(children: [
                child!,
                // Golden light sweep flashing across while dragging.
                Positioned.fill(
                  child: IgnorePointer(
                    child: LayoutBuilder(
                      builder: (_, c) => Stack(children: [
                        Positioned(
                          left: -c.maxWidth + t * c.maxWidth * 2.4,
                          top: -30,
                          bottom: -30,
                          width: c.maxWidth * 0.5,
                          child: Transform.rotate(
                            angle: 0.35,
                            child: Container(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(colors: [
                                  Colors.transparent,
                                  const Color(0xFFFFE9A8)
                                      .withValues(alpha: 0.65),
                                  Colors.transparent,
                                ]),
                              ),
                            ),
                          ),
                        ),
                      ]),
                    ),
                  ),
                ),
              ]),
            ),
          );
        },
        child: widget.child,
      );
}
