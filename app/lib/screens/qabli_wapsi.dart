import "package:flutter/material.dart";
import "../widgets.dart";
import "repair.dart";
import "udhaar.dart";

/// قابلی واپسی کھاتہ (Shan): مرمت + ادھار ایک ہی نظام۔ جو چیز بھی
/// باہر جائے — مرمت کے لیے ہو یا ادھار — یہیں لکھی جائے گی۔
/// قسم منتخب کریں، باقی / واپس آ گئی الگ صفحے، واپسی گیٹ میچ۔
class QabliWapsiScreen extends StatelessWidget {
  const QabliWapsiScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return DefaultTabController(
      length: 2,
      child: Column(children: [
        Material(
          color: Theme.of(context).colorScheme.surface,
          child: TabBar(tabs: [
            Tab(icon: const Icon(Icons.build_circle_outlined),
                text: s.t("repair")),
            Tab(icon: const Icon(Icons.handshake_outlined),
                text: s.t("udhaar")),
          ]),
        ),
        const Expanded(
          child: TabBarView(children: [RepairScreen(), UdhaarScreen()]),
        ),
      ]),
    );
  }
}
