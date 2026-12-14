# Ledgerly (Flutter)

Manual entries, offline + Gemini statement parsing, and PDF import (including password-protected PDFs), stored locally in SQLite.

```sh
flutter pub get
flutter run --dart-define=GEMINI_API_KEY=<your key>   # key is optional; offline parsing works without it
flutter test
flutter build apk --dart-define=GEMINI_API_KEY=<your key>
```

Note: the key is compiled into the app binary (same as the Android version's BuildConfig), so don't ship a build with a key you can't rotate.
