import "dart:convert";
import "dart:io";

import "package:flutter/material.dart";
import "package:flutter_test/flutter_test.dart";
import "package:al_ittefaq_rice_mill/api.dart";
import "package:al_ittefaq_rice_mill/models.dart";
import "package:al_ittefaq_rice_mill/screens/owner_dashboard.dart";
import "package:al_ittefaq_rice_mill/screens/shell.dart";
import "package:al_ittefaq_rice_mill/theme.dart";
import "package:al_ittefaq_rice_mill/widgets.dart";

class _RealHttp extends HttpOverrides {}

void main() {
  testWidgets("qa dashboard wide + mobile", (tester) async {
    HttpOverrides.global = _RealHttp();
    final login = jsonDecode(File("/tmp/qa85/login.json").readAsStringSync());
    Api.instance.baseUrl = "http://127.0.0.1:18080";
    Api.instance.token = login["token"];
    final user = AppUser.fromJson(
        (login["user"] as Map).cast<String, dynamic>());
    Api.instance.user = user;
    final state = AppState()..user = user;

    Future<void> pump(Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(
          theme: buildTheme(),
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: ShellScreen(onLogout: () {}),
          ),
        ),
      ));
      // let real HTTP + timers run
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(seconds: 4));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }

    await pump(const Size(1600, 1000));
    await expectLater(find.byType(ShellScreen),
        matchesGoldenFile("/tmp/qa85/dashboard-wide.png"));
    await pump(const Size(412, 915));
    await expectLater(find.byType(ShellScreen),
        matchesGoldenFile("/tmp/qa85/dashboard-mobile.png"));
    // back button: open paddy stock via sidebar/pill tap is covered
    // by code; here assert dashboard has no back button text.
    expect(find.text("واپس"), findsNothing);
    expect(find.byType(OwnerDashboard), findsOneWidget);
  });
}
