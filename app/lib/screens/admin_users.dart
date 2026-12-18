import "dart:convert";

import "package:flutter/material.dart";
import "package:shared_preferences/shared_preferences.dart";

import "../api.dart";
import "../models.dart";
import "../theme.dart";
import "../widgets.dart";
import "admin_tools.dart";
import "generic_screens.dart";

/// Admin panel: accounts (create / edit / deactivate / delete, role
/// picker with preset + custom roles, per-user permission matrix
/// overrides, linked contractor/labour/bori person), roles/departments
/// with their own permission matrix, and backup export/restore.
/// Permissions stay silent — a user simply never sees what is not ticked.
class AdminUsersScreen extends StatefulWidget {
  const AdminUsersScreen({super.key});
  @override
  State<AdminUsersScreen> createState() => _AdminUsersScreenState();
}

class _AdminUsersScreenState extends State<AdminUsersScreen> {
  late Future<({List<AppUser> users, List<AppRole> roles})> _future = _load();

  Future<({List<AppUser> users, List<AppRole> roles})> _load() async {
    final users = await Api.instance.users();
    var roles = presetRoles();
    try {
      final fetched = await Api.instance.roles();
      if (fetched.isNotEmpty) roles = fetched;
    } catch (_) {
      // Presets still let the admin work; server enforces on save.
    }
    return (users: users, roles: roles);
  }

  void _reload() => setState(() => _future = _load());

  String _roleLabel(AppRole? role, String key) {
    final state = AppScope.of(context);
    final name = role?.name(state.isUrdu) ?? "";
    return name.isNotEmpty ? name : state.s.role(key);
  }

  Future<void> _openUserForm(List<AppRole> roles, [AppUser? existing]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _UserFormPage(roles: roles, existing: existing),
    ));
    if (saved == true && mounted) _reload();
  }

  Future<void> _openRoleForm([AppRole? existing]) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _RoleFormPage(existing: existing),
    ));
    if (saved == true && mounted) _reload();
  }

  Future<void> _toggleActive(AppUser u) async {
    try {
      if (u.active) {
        await Api.instance.deactivateUser(u.id);
      } else {
        await Api.instance.activateUser(u.id);
      }
      if (mounted) _reload();
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _deleteUser(AppUser u) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDeleteAccount"))) return;
    try {
      await Api.instance.deleteUser(u.id);
      if (mounted) {
        showSnack(context, s.t("deleted"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _deleteRole(AppRole role) async {
    final s = AppScope.of(context).s;
    if (!await confirmDialog(context, s.t("confirmDeleteRole"))) return;
    try {
      await Api.instance.deleteRole(role.id);
      if (mounted) {
        showSnack(context, s.t("deleted"));
        _reload();
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _exportBackup() async {
    try {
      final backup = await Api.instance.backup();
      await shareTextFile(
        "al-ittefaq-backup-${todayIso()}.json",
        const JsonEncoder.withIndent("  ").convert(backup),
      );
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
          "last_backup_at", DateTime.now().toIso8601String());
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    }
  }

  Future<void> _restoreBackup() async {
    final restored = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => const _RestorePage(),
    ));
    if (restored == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return FutureBuilder<({List<AppUser> users, List<AppRole> roles})>(
      future: _future,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snap.hasError) {
          return Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorRetry(error: snap.error!, onRetry: _reload));
        }
        final users = snap.data!.users;
        final roles = snap.data!.roles;
        AppRole? roleOf(String key) {
          for (final r in roles) {
            if (r.key == key) return r;
          }
          return null;
        }

        return RefreshIndicator(
          onRefresh: () async => _reload(),
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              child: ListTile(
                leading: const Icon(Icons.tune_outlined,
                    color: AppColors.green),
                title: Text(s.t("adminTools"),
                    style: const TextStyle(fontWeight: FontWeight.w800)),
                subtitle: Text(s.t("auditHint")),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => const AdminToolsScreen())),
              ),
            ),
            const SizedBox(height: 16),
            // ---- Accounts ----
            Row(children: [
              Expanded(child: Text(s.t("adminUsers"), style: urduHeading(21))),
              NewEntryButton(
                  onPressed: () => _openUserForm(roles),
                  label: s.t("newAccount")),
            ]),
            const SizedBox(height: 12),
            if (users.isEmpty) const EmptyState(),
            for (final u in users)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Text(u.name,
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800)),
                            ),
                            Chip(label: Text(_roleLabel(roleOf(u.role), u.role))),
                          ]),
                          Text(
                            "@${u.username}"
                            "${u.active ? "" : "  •  ${s.t("disabledAccount")}"}"
                            "${u.linkedName != null && u.linkedName!.isNotEmpty ? "  •  ${s.t("linkedPerson")}: ${u.linkedName}" : ""}",
                            style: const TextStyle(color: AppColors.muted),
                          ),
                          const SizedBox(height: 8),
                          Wrap(spacing: 6, runSpacing: 6, children: [
                            for (final m in u.viewModules)
                              Chip(
                                label: Text(s.module(m)),
                                visualDensity: VisualDensity.compact,
                              ),
                          ]),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, children: [
                            OutlinedButton.icon(
                              onPressed: () => _openUserForm(roles, u),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: Text(s.t("edit")),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _toggleActive(u),
                              icon: Icon(
                                  u.active
                                      ? Icons.block_outlined
                                      : Icons.check_circle_outline,
                                  size: 18),
                              label: Text(u.active
                                  ? s.t("disableAccount")
                                  : s.t("enableAccount")),
                            ),
                            OutlinedButton.icon(
                              onPressed: () => _deleteUser(u),
                              style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.red),
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: Text(s.t("delete")),
                            ),
                          ]),
                        ]),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            // ---- Roles / departments ----
            Row(children: [
              Expanded(
                  child: Text(s.t("rolesDepartments"), style: urduHeading(21))),
              NewEntryButton(
                  onPressed: () => _openRoleForm(), label: s.t("newRole")),
            ]),
            const SizedBox(height: 12),
            for (final role in roles)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(children: [
                            Expanded(
                              child: Text(_roleLabel(role, role.key),
                                  style: const TextStyle(
                                      fontSize: 19,
                                      fontWeight: FontWeight.w800)),
                            ),
                            Chip(
                              label: Text(role.custom
                                  ? s.t("customRole")
                                  : s.t("presetRole")),
                              visualDensity: VisualDensity.compact,
                            ),
                          ]),
                          Text(
                            [
                              for (final m in moduleNames)
                                if (role.permissions[m]?.contains("view") ??
                                    false)
                                  s.module(m),
                            ].join("، "),
                            style: const TextStyle(color: AppColors.muted),
                          ),
                          const SizedBox(height: 8),
                          Wrap(spacing: 8, children: [
                            OutlinedButton.icon(
                              onPressed: () => _openRoleForm(role),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              label: Text(s.t("edit")),
                            ),
                            if (role.custom)
                              OutlinedButton.icon(
                                onPressed: () => _deleteRole(role),
                                style: OutlinedButton.styleFrom(
                                    foregroundColor: AppColors.red),
                                icon:
                                    const Icon(Icons.delete_outline, size: 18),
                                label: Text(s.t("delete")),
                              ),
                          ]),
                        ]),
                  ),
                ),
              ),
            const SizedBox(height: 18),
            // ---- Backup / restore ----
            Text(s.t("backup"), style: urduHeading(21)),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.t("backupHint"),
                          style: const TextStyle(color: AppColors.muted)),
                      const SizedBox(height: 12),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        FilledButton.icon(
                          onPressed: _exportBackup,
                          icon: const Icon(Icons.download_outlined, size: 18),
                          label: Text(s.t("backupExport")),
                        ),
                        OutlinedButton.icon(
                          onPressed: _restoreBackup,
                          style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.red),
                          icon: const Icon(Icons.restore_outlined, size: 18),
                          label: Text(s.t("backupRestore")),
                        ),
                      ]),
                    ]),
              ),
            ),
          ]),
        );
      },
    );
  }
}

/// Create / edit a role or department with its permission matrix.
class _RoleFormPage extends StatefulWidget {
  const _RoleFormPage({this.existing});
  final AppRole? existing;
  @override
  State<_RoleFormPage> createState() => _RoleFormPageState();
}

class _RoleFormPageState extends State<_RoleFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final _nameUr =
      TextEditingController(text: widget.existing?.nameUr ?? "");
  late final _nameEn =
      TextEditingController(text: widget.existing?.nameEn ?? "");
  final _key = TextEditingController();
  late PermMap _permissions =
      clonePermissions(widget.existing?.permissions ?? const {});
  bool _busy = false;

  @override
  void dispose() {
    _nameUr.dispose();
    _nameEn.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    final data = <String, dynamic>{
      "nameUr": _nameUr.text.trim(),
      "nameEn": _nameEn.text.trim(),
      "permissions": permissionsToJson(_permissions),
      if (widget.existing == null && _key.text.trim().isNotEmpty)
        "key": _key.text.trim(),
    };
    try {
      if (widget.existing == null) {
        await Api.instance.createRole(data);
      } else {
        await Api.instance.updateRole(widget.existing!.id, data);
      }
      if (mounted) {
        showSnack(context, s.t("roleSaved"));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    final isNew = widget.existing == null;
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: isNew ? s.t("newRole") : s.t("rolesDepartments")),
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _nameUr,
                          decoration:
                              InputDecoration(labelText: s.t("roleNameUr")),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) &&
                                      _nameEn.text.trim().isEmpty
                                  ? s.t("required")
                                  : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _nameEn,
                          decoration:
                              InputDecoration(labelText: s.t("roleNameEn")),
                        ),
                        if (isNew) ...[
                          const SizedBox(height: 14),
                          TextFormField(
                            controller: _key,
                            autocorrect: false,
                            decoration:
                                InputDecoration(labelText: s.t("roleKey")),
                          ),
                        ],
                        const SizedBox(height: 18),
                        Text(s.t("permissionMatrix"), style: urduHeading(20)),
                        Text(s.t("permissionMatrixHint"),
                            style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 10),
                        PermissionMatrix(
                          permissions: _permissions,
                          onChanged: (p) => setState(() => _permissions = p),
                        ),
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: Text(s.t("cancel")),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy ? null : _save,
                              child: Text(s.t("save")),
                            ),
                          ),
                        ]),
                      ]),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Restore: paste backup text, confirm the destructive warning, restore.
class _RestorePage extends StatefulWidget {
  const _RestorePage();
  @override
  State<_RestorePage> createState() => _RestorePageState();
}

class _RestorePageState extends State<_RestorePage> {
  final _text = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _restore() async {
    final s = AppScope.of(context).s;
    Json backup;
    try {
      final decoded = jsonDecode(_text.text.trim());
      if (decoded is! Map) throw const FormatException("not an object");
      backup = decoded.cast<String, dynamic>();
      // Accept a wrapper {"backup": {...}} as well as the raw backup.
      if (backup["backup"] is Map && backup.length == 1) {
        backup = (backup["backup"] as Map).cast<String, dynamic>();
      }
    } catch (_) {
      showSnack(context, s.t("invalidBackup"));
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        content: Text(s.t("restoreWarning"),
            style: const TextStyle(fontSize: 17)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t("cancel"))),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            style: FilledButton.styleFrom(backgroundColor: AppColors.red),
            child: Text(s.t("restore")),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await Api.instance.restoreBackup(backup);
      if (mounted) {
        showSnack(context, s.t("backupRestored"));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context).s;
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: s.t("backupRestore")),
        Expanded(
          child: ListView(padding: const EdgeInsets.all(16), children: [
            Card(
              color: const Color(0xFFF9E8E6),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  const Icon(Icons.warning_amber_outlined,
                      color: AppColors.red),
                  const SizedBox(width: 10),
                  Expanded(child: Text(s.t("restoreWarning"))),
                ]),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(children: [
                  TextField(
                    controller: _text,
                    maxLines: 10,
                    decoration: InputDecoration(hintText: s.t("pasteBackup")),
                  ),
                  const SizedBox(height: 14),
                  Row(children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.pop(context, false),
                        child: Text(s.t("cancel")),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy ? null : _restore,
                        style: FilledButton.styleFrom(
                            backgroundColor: AppColors.red),
                        child: Text(s.t("restore")),
                      ),
                    ),
                  ]),
                ]),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

/// Create / edit an account: role picker (preset + custom), permission
/// matrix overrides starting from the role, linked person type + picker.
class _UserFormPage extends StatefulWidget {
  const _UserFormPage({required this.roles, this.existing});
  final List<AppRole> roles;
  final AppUser? existing;
  @override
  State<_UserFormPage> createState() => _UserFormPageState();
}

class _UserFormPageState extends State<_UserFormPage> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? "");
  late final _username =
      TextEditingController(text: widget.existing?.username ?? "");
  final _password = TextEditingController();
  late final _linkedId =
      TextEditingController(text: widget.existing?.linkedId ?? "");
  late String _role = widget.existing?.role ?? "owner";
  late PermMap _permissions = clonePermissions(
      widget.existing?.permissions ?? _rolePermissions("owner"));
  late String _linkedType = widget.existing?.linkedType ??
      (widget.existing?.role == "contractor" ? "contractor" : "");
  String? _linkedName = null;
  // fix85: admin-assigned theme for this user + lock
  late int? _theme = widget.existing?.theme;
  late bool _themeLocked = widget.existing?.themeLocked ?? false;
  List<Json> _linkedPeople = const [];
  bool _busy = false;

  PermMap _rolePermissions(String key) {
    for (final r in widget.roles) {
      if (r.key == key && r.permissions.isNotEmpty) {
        return clonePermissions(r.permissions);
      }
    }
    return rolePresetPermissions(key);
  }

  @override
  void initState() {
    super.initState();
    _linkedName = widget.existing?.linkedName;
    if (_linkedType.isNotEmpty) _loadLinkedPeople();
  }

  @override
  void dispose() {
    _name.dispose();
    _username.dispose();
    _password.dispose();
    _linkedId.dispose();
    super.dispose();
  }

  String get _linkedModule => switch (_linkedType) {
        "contractor" => "contractors",
        "labour" => "labourers",
        "bori" => "boriworkers",
        // Worker/staff user linked to his staff record: his own
        // dashboard then shows his hazri/salary/advance.
        "staff" => "staff",
        _ => "",
      };

  Future<void> _loadLinkedPeople() async {
    if (_linkedModule.isEmpty) return;
    final people = await loadDefs(_linkedModule);
    if (mounted) setState(() => _linkedPeople = people);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final s = AppScope.of(context).s;
    setState(() => _busy = true);
    final linkedId = _linkedId.text.trim();
    final data = <String, dynamic>{
      "name": _name.text.trim(),
      "username": _username.text.trim(),
      "role": _role,
      "permissions": permissionsToJson(_permissions),
      if (_password.text.isNotEmpty) "password": _password.text,
      "theme": _theme,
      "themeLocked": _themeLocked,
      "linkedType": _linkedType.isEmpty ? null : _linkedType,
      "linkedId": _linkedType.isEmpty || linkedId.isEmpty ? null : linkedId,
      if (_linkedType.isNotEmpty)
        "linkedName": (_linkedName == null || _linkedName!.isEmpty)
            ? _name.text.trim()
            : _linkedName,
    };
    try {
      if (widget.existing == null) {
        await Api.instance.createUser(data);
      } else {
        await Api.instance.updateUser(widget.existing!.id, data);
      }
      if (mounted) {
        showSnack(context, s.t("accountSaved"));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) showSnack(context, "$e");
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final s = state.s;
    final isNew = widget.existing == null;
    String roleLabel(AppRole r) {
      final name = r.name(state.isUrdu);
      return name.isNotEmpty ? name : s.role(r.key);
    }

    final roleKeys = [for (final r in widget.roles) r.key];
    return Scaffold(
      body: Column(children: [
        AppHeader(pageTitle: isNew ? s.t("newAccount") : s.t("adminUsers")),
        Expanded(
          child: Form(
            key: _formKey,
            child: ListView(padding: const EdgeInsets.all(16), children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(18),
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        TextFormField(
                          controller: _name,
                          decoration: InputDecoration(labelText: s.t("name")),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? s.t("required")
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _username,
                          autocorrect: false,
                          decoration:
                              InputDecoration(labelText: s.t("username")),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? s.t("required")
                              : null,
                        ),
                        const SizedBox(height: 14),
                        TextFormField(
                          controller: _password,
                          obscureText: true,
                          decoration: InputDecoration(
                            labelText: s.t("password"),
                            helperText: isNew ? null : s.t("passwordKeep"),
                          ),
                          validator: (v) => isNew && (v == null || v.isEmpty)
                              ? s.t("required")
                              : null,
                        ),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: roleKeys.contains(_role) ? _role : null,
                          decoration: InputDecoration(labelText: s.t("role")),
                          items: [
                            for (final r in widget.roles)
                              DropdownMenuItem(
                                  value: r.key, child: Text(roleLabel(r))),
                          ],
                          onChanged: (v) => setState(() {
                            _role = v ?? "staff";
                            // Role preset; admin may tick/untick after.
                            _permissions = _rolePermissions(_role);
                            if (_role == "contractor" ||
                                _role == "labour" ||
                                _role == "bori") {
                              _linkedType = _role;
                              _loadLinkedPeople();
                            } else if (_role == "worker" ||
                                _role == "staff") {
                              _linkedType = "staff";
                              _loadLinkedPeople();
                            }
                          }),
                        ),
                        const SizedBox(height: 14),
                        // fix85: theme for this person (admin decides)
                        DropdownButtonFormField<int?>(
                          value: _theme,
                          decoration: InputDecoration(
                              labelText: s.isUrdu
                                  ? "اس بندے کی تھیم"
                                  : "Theme for this user"),
                          items: [
                            DropdownMenuItem<int?>(
                                value: null,
                                child: Text(s.isUrdu
                                    ? "اپنی پسند (خود بدلے)"
                                    : "Own choice")),
                            for (var i = 0; i < appThemes.length; i++)
                              DropdownMenuItem<int?>(
                                value: i,
                                child: Row(children: [
                                  Container(
                                    width: 18,
                                    height: 18,
                                    decoration: BoxDecoration(
                                      color: appThemes[i].seed,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                          color: appThemes[i].accent,
                                          width: 2),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(s.isUrdu
                                      ? appThemes[i].nameUr
                                      : appThemes[i].nameEn),
                                ]),
                              ),
                          ],
                          onChanged: (v) => setState(() => _theme = v),
                        ),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(s.isUrdu
                              ? "تھیم لاک — بندہ خود نہ بدل سکے"
                              : "Lock theme (user cannot change)"),
                          value: _themeLocked,
                          onChanged: _theme == null
                              ? null
                              : (v) =>
                                  setState(() => _themeLocked = v),
                        ),
                        const SizedBox(height: 8),
                        Text(s.t("presetHint"),
                            style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String>(
                          value: _linkedType,
                          decoration:
                              InputDecoration(labelText: s.t("linkedType")),
                          items: [
                            DropdownMenuItem(
                                value: "", child: Text(s.t("linkedNone"))),
                            DropdownMenuItem(
                                value: "contractor",
                                child: Text(s.t("contractors"))),
                            DropdownMenuItem(
                                value: "labour", child: Text(s.t("labourer"))),
                            DropdownMenuItem(
                                value: "bori",
                                child: Text(s.t("boriWorker"))),
                            DropdownMenuItem(
                                value: "staff", child: Text(s.t("staff"))),
                          ],
                          onChanged: (v) => setState(() {
                            _linkedType = v ?? "";
                            _linkedPeople = const [];
                            _linkedName = null;
                            _linkedId.clear();
                            _loadLinkedPeople();
                          }),
                        ),
                        if (_linkedType.isNotEmpty) ...[
                          const SizedBox(height: 14),
                          if (_linkedPeople.isNotEmpty)
                            DropdownButtonFormField<String>(
                              value: _linkedPeople.any((p) =>
                                      "${p["id"]}" == _linkedId.text.trim())
                                  ? _linkedId.text.trim()
                                  : null,
                              decoration: InputDecoration(
                                  labelText: s.t("linkedPerson")),
                              items: [
                                for (final p in _linkedPeople)
                                  DropdownMenuItem(
                                      value: "${p["id"]}",
                                      child: Text(strOf(p, ["name"]))),
                              ],
                              onChanged: (v) => setState(() {
                                _linkedId.text = v ?? "";
                                for (final p in _linkedPeople) {
                                  if ("${p["id"]}" == v) {
                                    _linkedName = strOf(p, ["name"]);
                                  }
                                }
                              }),
                            )
                          else
                            TextFormField(
                              controller: _linkedId,
                              decoration: InputDecoration(
                                  labelText: s.t("linkedIdManual")),
                            ),
                        ],
                        const SizedBox(height: 18),
                        Text(s.t("permissionMatrix"), style: urduHeading(20)),
                        Text(s.t("permissionsHint"),
                            style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(height: 10),
                        PermissionMatrix(
                          permissions: _permissions,
                          onChanged: (p) => setState(() => _permissions = p),
                        ),
                        const SizedBox(height: 14),
                        Row(children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context, false),
                              child: Text(s.t("cancel")),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: FilledButton(
                              onPressed: _busy ? null : _save,
                              child: Text(s.t("save")),
                            ),
                          ),
                        ]),
                      ]),
                ),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}
