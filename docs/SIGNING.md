# Release signing

Tagged APKs are signed with a persistent release key. The key is **not** in the
repository; it is stored in the maintainer's local `.signing/` directory and in
the repository's GitHub Actions secrets:

- `ANDROID_KEYSTORE_BASE64`
- `ANDROID_KEYSTORE_PASSWORD`
- `ANDROID_KEY_ALIAS`
- `ANDROID_KEY_PASSWORD`

`android/app/build.gradle.kts` reads `ANDROID_KEYSTORE_PATH`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` and `ANDROID_KEY_PASSWORD` from
the environment. If they are absent it falls back to the debug key locally; CI
prints a warning and produces a debug-signed APK when the secret is missing.

## One-time transition

v0.1.0 and v0.1.1 were debug-signed on CI, so each runner used a different
certificate. Android cannot update an app across signing keys. Uninstall the old
build once before installing v0.1.2 or newer (settings and radio configuration live on
the radio; the app's own settings are lost):

```bash
adb uninstall com.fluoroom.n76multiaprs
adb install n76-multi-aprs-v0.1.3.apk
```

After that, keep `.signing/release.keystore` backed up outside the repository.
Losing it makes future in-place updates impossible.

## Verifying a build

```bash
$ANDROID_HOME/build-tools/36.0.0/apksigner verify --print-certs app-release.apk
```

The certificate DN should be `CN=N76 Multi APRS, OU=Personal, O=fluoroom, C=AR`
and the SHA-256 digest should match across releases.
