# Releases

Pushing a version tag builds the installable files and publishes them as a
GitHub release (`.github/workflows/release.yml`): the Android APK, named
`key-games-vX.Y.Z.apk`, and a Windows zip with the start and stop scripts
beside the exe. Bump `version` in `apps/key_games/pubspec.yaml` first (the
build number after `+` must grow, or Android refuses to install over the
last one; `lib/app/about.dart` carries the same version and a test checks
they match), then:

```bat
git tag v0.2.0
git push origin v0.2.0
```

The APK is signed with a release key, once made with
`scripts\make-android-key.ps1`. The script writes the keystore to
`private/keys/` and `apps/key_games/android/key.properties` (both ignored by
Git) and lists the four repository secrets the workflow needs
(`ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`,
`ANDROID_KEY_PASSWORD`) in `private/keys/github-secrets.txt`, with a
`set-github-secrets.ps1` that adds them through the GitHub CLI. Back up
`private/keys`: a build signed with any other key, including the debug key a
plain checkout uses, does not install over one signed with it. A local
`flutter build apk --release` is signed with the same key once
`key.properties` exists.
