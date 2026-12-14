# Build status

Status: **source prototype, not compiled, not signed, not installable yet**.

Completed checks:
- Info.plist and PrivacyInfo.xcprivacy XML/plist parsing.
- Asset-catalog filenames exist and all iPhone/marketing icon sizes included.
- Xcode project unique references, sources and shared test scheme checked.
- Static checks for HTTPS host restriction, app-bound WebKit store, JSON-safe QR input and explicit confirmation dialogs.
- Build helper shell syntax.

Pending on macOS/Xcode:
- `xcodebuild` compile, unit tests, Simulator run and real-device QR.
- Cookies / remembered login, all role interfaces, native permission handling, charging consent.
- Native downloads for file and blob exports, share sheet cleanup, connectivity interruption, rotation, Dynamic Type and VoiceOver.
- Signing, export and chosen installation channel.
- Privacy/support/account-deletion release requirements and App Store review.

No IPA or signing certificate is included. No backend deployment was performed.
