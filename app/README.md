# Al Ittefaq Rice Mill — Flutter app (Phase 1 source)

Urdu/English factory management app matching demo v8 design: deep dark-green
gradient header, rotating surah splash, permission-gated pill navigation,
today/previous/total summaries, stock categories, guard attendance + gate
photo entries, owner messages (text/photo/voice) to admin, notifications,
contractor work-request approvals, admin account/permission management,
date-range reports with print/share, and Excel CSV export/import.

## Status / honesty note

Phase 1 is **source only**. The build environment had no Flutter/Dart/Android
SDK, so this code has **not been compiled or run yet**. It was written
carefully against the backend API contract and checked statically (balanced
braces, no placeholder screens), but the first real `flutter analyze` /
`flutter run` happens in the next phase and may surface small fixes.

## Regenerating platform folders (next phase)

This folder intentionally contains only `pubspec.yaml`, `analysis_options.yaml`
and `lib/`. On a machine with Flutter installed:

```bash
cd app
flutter create . --project-name al_ittefaq_rice_mill --org com.alittefaq
flutter pub get
flutter analyze
flutter run
```

`flutter create .` generates `android/`, `ios/`, etc. without overwriting
`lib/` or `pubspec.yaml` (verify `pubspec.yaml` afterwards; keep the
dependencies and SDK constraints from this repo).

### Android permissions to add after generation

In `android/app/src/main/AndroidManifest.xml` add:

```xml
<uses-permission android:name="android.permission.INTERNET"/>
<uses-permission android:name="android.permission.CAMERA"/>
<uses-permission android:name="android.permission.RECORD_AUDIO"/>
```

And, while the backend is plain HTTP on a LAN/emulator during development,
add `android:usesCleartextTraffic="true"` to the `<application>` tag.
Remove cleartext and use HTTPS for production.

### Fonts (Urdu typography)

Download Noto Naskh Arabic + Noto Nastaliq Urdu TTFs into `assets/fonts/`,
then uncomment the `fonts:` block in `pubspec.yaml`. Until then the app uses
platform Naskh/Nastaliq fallback fonts.

## Backend connection

Base URL is configurable on the login screen (gear/settings row) and stored
in `shared_preferences`. Default: `http://10.0.2.2:8080` (Android emulator
alias for the host machine). On a real phone, set it to the server's LAN or
public HTTPS address.

API contract used (see `lib/api.dart`): `POST /api/login`, Bearer token auth,
`GET /api/me`, admin user CRUD + activate/deactivate, CRUD for
`stock|work|contractors|bills|payments|attendance|gate`, contractor
`POST /api/requests` + admin approve/reject, `messages`, `notifications`
(+ `read-all`), `announcements`, `summary`, `report?from=&to=`,
`export/<module>.csv`, `import/<module>` with preview/confirm.
Permissions: `stock, work, contractors, bills, payments, reports, attendance,
gate, messages`. Roles: `admin, owner, contractor, guard, staff`.

## Notes / known limits

- Photos and voice notes are sent as base64 data URIs in JSON (`photo`,
  `image`, `audio` fields), matching the demo approach. If the backend later
  prefers multipart uploads, only `lib/api.dart` + the pickers need changing.
- CSV import is paste-based (no file-picker dependency in Phase 1): download
  the template, fill it in Excel, Save As CSV, paste the text, preview
  (valid entries / bad rows), then confirm.
- Report "print" shares a text file via the system share sheet (phones offer
  Print / Save as PDF from there). A dedicated printing package can replace
  this later without changing screens.
- Push notifications are not in Phase 1; notifications are in-app with a
  badge count. Real push (FCM) is a later phase.
- First-login `mustChangePassword` prompts for a new password and sends it
  via `PUT /api/users/:id`; the backend must allow a user to change their
  own password through that route (or add a dedicated endpoint and update
  `lib/screens/login.dart`).

## Layout

```
lib/
  main.dart        splash -> login -> shell, locale/RTL wiring
  api.dart         backend client (configurable base URL, Bearer token)
  models.dart      AppUser, permission/role presets, JSON helpers
  i18n.dart        Urdu/English UI strings
  theme.dart       demo v8 colours/typography
  widgets.dart     AppState, header, lang toggle, cards, generic record form
  screens/         splash, login, shell+dashboard, stock, work, contractors,
                   bills, payments, attendance, gate, messages,
                   notifications, reports, admin_users, module_screen
```
