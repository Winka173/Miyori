# Miyori

**Our little world.** A private relationship space. Create a space without an account and use the camera, memories, calendar, letters and creative tools offline. On a configured Android build, **Settings → Our cloud space** connects two accounts for shared plans, photos, daily rituals and Love Pings. **Settings → Backup & transfer** saves encrypted device backups and authorized cloud exports.

See the [V3 implementation and release status](docs/v3-status.md) for the current Supabase scope and staging setup.

- [Features and release status](docs/features.md)
- [Architecture and data formats](docs/architecture.md)
- [Build, native configuration and verification](docs/release.md)
- [Dependency and service audit](docs/dependency-audit.md)
- [Verification results](docs/verification.md)
- [Artwork generation](docs/art-direction.md)
- [Đối chiếu các app cặp đôi](docs/product-research.vi.md)

The [V3 backend prompt](docs/MOMIRI_V3_SUPABASE_BACKEND_MASTER_PROMPT.md) authorizes Supabase and extends the [V2 prompt](docs/MOMIRI_V2_FEATURE_EXPANSION_UI_UX_MASTER_PROMPT.md), [original Master Prompt](master_prompt.md), [complete feature spec](docs/MOMIRI_COMPLETE_FEATURE_SPEC.md) and [platform spec](docs/MOMIRI_PLATFORM_FEATURES_SPEC.md). Miyori is a provisional name. Store, domain and trademark availability remain unverified.

## Development

Use Flutter 3.50.2 with its bundled Dart SDK, JDK 21, Android SDK Platform 37 and NDK 28.2.13676358. Android starts at API 24. The iOS app and WidgetKit extension target iOS 15.

```sh
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter run
flutter build apk --debug
```

