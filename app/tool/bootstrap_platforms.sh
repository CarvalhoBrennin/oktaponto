#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! command -v flutter >/dev/null 2>&1; then
  echo "Flutter SDK não encontrado. Instale Flutter 3.47.2 e execute novamente." >&2
  exit 127
fi

version_line="$(flutter --version | head -n 1)"
if [[ "$version_line" != *"Flutter 3.47.2"* && "${OKTAPONTO_ALLOW_OTHER_FLUTTER:-0}" != "1" ]]; then
  echo "Este projeto foi congelado para Flutter 3.47.2. Encontrado: $version_line" >&2
  echo "Use 3.47.2 ou defina OKTAPONTO_ALLOW_OTHER_FLUTTER=1 conscientemente." >&2
  exit 65
fi

if [[ ! -d android || ! -d ios ]]; then
  had_widget_test=0
  if [[ -f test/widget_test.dart ]]; then
    had_widget_test=1
  fi
  flutter create --platforms=android,ios --org com.oktaponto --project-name oktaponto .
  # `flutter create` adds its counter-app widget test to existing projects too.
  # This project has its own app_widget_test.dart and no MyApp class, so discard
  # only that newly generated template when it did not exist before bootstrap.
  if [[ "$had_widget_test" == "0" && -f test/widget_test.dart ]] && \
    grep -q 'const MyApp()' test/widget_test.dart; then
    rm -- test/widget_test.dart
  fi
fi
flutter pub get
python3 tool/configure_platforms.py
dart run flutter_launcher_icons
