#!/usr/bin/env bash
# بناء نسخة الويب على Vercel (Flutter مش متثبت هناك، فبننزّله وقت البناء)
set -euo pipefail

FLUTTER_VERSION="3.50.1"
FLUTTER_DIR="$(mktemp -d)/flutter"

git clone --quiet --depth 1 --branch "$FLUTTER_VERSION" https://github.com/flutter/flutter.git "$FLUTTER_DIR"
git config --global --add safe.directory "$FLUTTER_DIR"
export PATH="$FLUTTER_DIR/bin:$PATH"

flutter config --no-analytics --enable-web
flutter --version

flutter create . --platforms=web --project-name khalifa_pos
cp -r platform_assets/web/. web/
sed -i 's|<title>.*</title>|<title>العز للدخان</title>|' web/index.html
sed -i 's|</head>|<script src="notify.js"></script></head>|' web/index.html
sed -i 's|"name": "khalifa_pos"|"name": "العز للدخان"|; s|"short_name": "khalifa_pos"|"short_name": "العز للدخان"|' web/manifest.json

flutter pub get
# الافتراضي: نسخة أونلاين + أوفلاين (Firebase للدخول والمزامنة، وبتشتغل من غير نت بعد أول دخول).
# لو عاوز نسخة أوفلاين بالكامل من غير Firebase حط متغيّر POS_OFFLINE=true في إعدادات Vercel.
flutter build web --release --no-web-resources-cdn --dart-define=OFFLINE="${POS_OFFLINE:-false}"
