IMPORTANT: .github/workflows/build-apk.yml in this zip MUST be put into the
GitHub repo via the web editor (unzip-import cannot change workflow files).
It contains: compileSdk/targetSdk 36 + Android SDK 36 install, fixed
applicationId com.example.al_ittefaq_app, stable signing key
(app/signing/al-ittefaq-release.jks), FlutterFragmentActivity patch for
fingerprint, and al_ittefaq/apk MethodChannel so Share App sends the whole
installed APK file. Without this workflow update, APK build fails
(file_picker compileSdk 36) and Share App falls back to text/link.
Note: first APK with the new stable key may need one last uninstall of the
old APK (old CI debug key differed); after that, new APKs install OVER the
old one without deleting, data preserved (versionCode bumped in pubspec).
