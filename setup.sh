#!/bin/bash
# Prepares the Xcode project on a Mac.
#   1. Put GoogleService-Info.plist (Firebase console → iOS app) into ios/AbuCargo/
#   2. Run:  ./setup.sh YOUR_TEAM_ID
set -euo pipefail
cd "$(dirname "$0")"

TEAM="${1:-}"
PLIST="AbuCargo/GoogleService-Info.plist"

if [ ! -f "$PLIST" ]; then
  echo "❌ $PLIST topilmadi. Firebase console → Project settings → iOS app → GoogleService-Info.plist ni yuklab, shu joyga qo'ying."
  exit 1
fi
BUNDLE=$(/usr/libexec/PlistBuddy -c "Print :BUNDLE_ID" "$PLIST")
if [ "$BUNDLE" != "kz.abucargo.app" ]; then
  echo "❌ GoogleService-Info.plist boshqa ilova uchun ($BUNDLE). Firebase'da iOS ilova Bundle ID = kz.abucargo.app bo'lishi kerak."
  exit 1
fi
REVERSED=$(/usr/libexec/PlistBuddy -c "Print :REVERSED_CLIENT_ID" "$PLIST" 2>/dev/null || true)
if [ -z "$REVERSED" ]; then
  echo "❌ REVERSED_CLIENT_ID yo'q. Firebase'da Google sign-in yoqilganidan keyin GoogleService-Info.plist ni qayta yuklab oling."
  exit 1
fi

if [ -n "$TEAM" ]; then
  sed -i '' "s/^ABU_TEAM_ID =.*/ABU_TEAM_ID = $TEAM/" Config.xcconfig
fi
sed -i '' "s/^GOOGLE_REVERSED_CLIENT_ID =.*/GOOGLE_REVERSED_CLIENT_ID = $REVERSED/" Config.xcconfig

if ! command -v xcodegen >/dev/null; then
  if command -v brew >/dev/null; then brew install xcodegen; else
    echo "❌ Homebrew yo'q. https://brew.sh dan o'rnating, keyin qayta ishga tushiring."; exit 1; fi
fi
xcodegen generate
echo "✅ Tayyor. AbuCargo.xcodeproj ni oching:  open AbuCargo.xcodeproj"
