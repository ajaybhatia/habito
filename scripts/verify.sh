#!/usr/bin/env bash
set -euo pipefail

PROJECT="habito.xcodeproj"
SCHEME="habito"
SIM_DESTINATION="platform=iOS Simulator,name=iPhone 18 Pro,OS=27.3"
RUN_UI=0
RUN_SUPABASE=0

for arg in "$@"; do
  case "$arg" in
    --ui)
      RUN_UI=1
      ;;
    --supabase)
      RUN_SUPABASE=1
      ;;
    *)
      echo "Unknown argument: $arg" >&2
      echo "Usage: $0 [--ui] [--supabase]" >&2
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

if [[ "$RUN_SUPABASE" -eq 1 ]]; then
  echo "==> Running Supabase DB reset and pgTAP tests"
  if ! command -v docker >/dev/null 2>&1 || ! docker info >/dev/null 2>&1; then
    echo "Supabase verification requires Docker to be installed and running." >&2
    exit 1
  fi
  if ! command -v npx >/dev/null 2>&1; then
    echo "Supabase verification requires npx (Node.js) to be installed." >&2
    exit 1
  fi
  npx supabase db reset && npx supabase test db
fi
