import "package:flutter/material.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";

/// fix63: account switcher (Windows/desktop plus-account, works on
/// phone too). Lists every signed-in account side by side, tap to
/// switch, + to sign in another account with its own password.
/// Returns the now-active user when it changed, else null.
Future<AppUser?> showAccountSwitcher(BuildContext context) async {
  final state = AppScope.of(context);
  var accounts = await Api.instance.savedAccounts();
  if (!context.mounted) return null;
  return showDialog<AppUser>(
    context: context,
    builder: (dialogContext) {
      final s = state.s;
      return StatefulBuilder(builder: (context, setLocal) {
        final active = Api.instance.user?.username;
        return AlertDialog(
          title: Text(s.t("switchAccount"),
              style: const TextStyle(fontSize: 17)),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              for (final a in accounts)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: a.username == active
                        ? AppColors.green
                        : AppColors.green.withValues(alpha: 0.15),
                    child: Icon(Icons.person,
                        color: a.username == active
                            ? Colors.white
                            : AppColors.green),
                  ),
                  title: Text(a.name.isEmpty ? a.username : a.name,
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text("${a.username} • ${a.role}"),
                  trailing: a.username == active
                      ? const Icon(Icons.check_circle,
                          color: AppColors.green)
                      : null,
                  onTap: () async {
                    final u =
                        await Api.instance.switchAccount(a.username);
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop(u);
                    }
                  },
                ),
              const Divider(),
              ListTile(
                leading: const CircleAvatar(
                  backgroundColor: AppColors.green,
                  child: Icon(Icons.add, color: Colors.white),
                ),
                title: Text(s.t("addAccount"),
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                onTap: () async {
                  final added = await _addAccountForm(dialogContext);
                  if (added != null) {
                    accounts = await Api.instance.savedAccounts();
                    setLocal(() {});
                    if (dialogContext.mounted) {
                      Navigator.of(dialogContext).pop(added);
                    }
                  }
                },
              ),
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(s.t("cancel")),
            ),
          ],
        );
      });
    },
  );
}

Future<AppUser?> _addAccountForm(BuildContext context) async {
  final state = AppScope.of(context);
  final userCtl = TextEditingController();
  final passCtl = TextEditingController();
  var busy = false;
  String? error;
  return showDialog<AppUser>(
    context: context,
    builder: (dialogContext) {
      final s = state.s;
      return StatefulBuilder(builder: (context, setLocal) {
        return AlertDialog(
          title: Text(s.t("addAccount"),
              style: const TextStyle(fontSize: 17)),
          content: SizedBox(
            width: 420,
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextField(
                controller: userCtl,
                decoration: InputDecoration(labelText: s.t("username")),
              ),
              TextField(
                controller: passCtl,
                obscureText: true,
                decoration: InputDecoration(labelText: s.t("password")),
              ),
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(error!,
                    style: const TextStyle(color: Colors.red, fontSize: 13)),
              ],
            ]),
          ),
          actions: [
            TextButton(
              onPressed:
                  busy ? null : () => Navigator.of(dialogContext).pop(),
              child: Text(s.t("cancel")),
            ),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      setLocal(() {
                        busy = true;
                        error = null;
                      });
                      try {
                        final u = await Api.instance.addAccount(
                          userCtl.text,
                          passCtl.text,
                          server: Api.defaultBaseUrl,
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(u);
                        }
                      } catch (e) {
                        setLocal(() {
                          busy = false;
                          error = "$e";
                        });
                      }
                    },
              child: Text(busy ? "..." : s.t("login")),
            ),
          ],
        );
      });
    },
  );
}
