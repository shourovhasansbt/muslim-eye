# Muslim Eye

Package: `com.shourov.muslimeye`

Features:
- Prayer times (Fajr, Sunrise, Dhuhr, Asr, Maghrib, Isha)
- Sehri end time (Imsak) and Iftar time
- Live Iftar countdown (after Iftar, counts down to next Sehri end)
- Location by GPS, or manual Bangladesh > Division > District (64) > Upazila (495)
- Data: Aladhan API (keyless), method Karachi, school Hanafi
- No Dua, no Asma ul Husna, no Ruqyah (as requested)

Note: IslamicAPI key is NOT embedded in the app. A secret key in a mobile
app can be extracted by anyone, so the app uses the keyless Aladhan API.

## First run in VS Code
1. Open this folder in VS Code.
2. If android/ scaffolding is incomplete, run in VS Code terminal:
   `flutter create --org com.shourov --project-name muslim_eye --platforms=android .`
   then restore lib/, pubspec.yaml and AndroidManifest.xml from the zip,
   and set applicationId/namespace to `com.shourov.muslimeye` in
   android/app/build.gradle.kts.
3. `flutter pub get`
4. `flutter analyze`
5. `flutter run` (needs Android SDK / device or emulator)
