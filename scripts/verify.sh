#!/usr/bin/env bash
set -euo pipefail

PROJECT="habito.xcodeproj"
SCHEME="habito"
SIM_DESTINATION="platform=iOS Simulator,name=iPhone 18 Pro,OS=27.3"
RUN_UI=0

for arg in "$@"; do
  case "$arg" in
    --ui)
      RUN_UI=1
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [--ui]" >&2
      exit 2
      ;;
  esac
done

echo "==> Building $SCHEME (generic/platform=iOS Simulator)"
xcodebuild build \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGN_ALLOWED=NO

echo "==> Running HabitoCoreTests on $SIM_DESTINATION"
xcodebuild test \
  -project "$PROJECT" \
  -scheme "$SCHEME" \
  -destination "$SIM_DESTINATION" \
  -only-testing:HabitoCoreTests

if [[ "$RUN_UI" -eq 1 ]]; then
  echo "==> Running HabitoUITests on $SIM_DESTINATION"
  xcodebuild test \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -destination "$SIM_DESTINATION" \
    -only-testing:HabitoUITests
fi
