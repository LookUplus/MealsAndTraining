#!/bin/bash
set -euo pipefail

project_dir="$(cd "$(dirname "$0")" && pwd)"
output_dir="${1:-$project_dir/build}"
build_dir="$(mktemp -d "${TMPDIR:-/tmp}/meal-training.XXXXXXXX")"
trap 'rm -rf -- "$build_dir"' EXIT

if ! sdk_path="$(xcrun --sdk macosx26.5 --show-sdk-path 2>/dev/null)"; then
    sdk_path="$(xcrun --sdk macosx --show-sdk-path)"
fi
swiftc_path="$(xcrun --sdk macosx --find swiftc)"
sources="$project_dir/Sources"
bundle_name="Meals & Training.app"
bundle="$build_dir/$bundle_name"
host_target="$(uname -m)-apple-macosx14.0"
swift_options=(-sdk "$sdk_path" -swift-version 6 -module-cache-path "$build_dir/modules")

test_sources=(
    "$sources/PlanDay.swift" "$sources/Meals.swift" "$sources/TrainingPlan.swift"
    "$sources/EveningForecast.swift" "$sources/ForecastStore.swift" "$sources/WorkoutReminder.swift"
    "$sources/FoodCatalog.swift" "$sources/PantryPlan.swift" "$sources/PantryStore.swift" "$sources/CoffeePlan.swift" "$sources/CoffeeStore.swift"
    "$sources/DayDetails.swift" "$sources/LateSnack.swift" "$sources/LANHTTP.swift" "$sources/LANPage.swift"
    "$sources/CalendarStore.swift" "$sources/MealAlternatives.swift"
    "$sources/NutritionProfile.swift" "$sources/PersonalMealPlan.swift" "$sources/NutritionProfileStore.swift"
)
"$swiftc_path" "${swift_options[@]}" -target "$host_target" "${test_sources[@]}" \
    "$project_dir/Tests/PlanChecks.swift" -o "$build_dir/checks"
"$build_dir/checks"

"$swiftc_path" "${swift_options[@]}" -target "$host_target" "${test_sources[@]}" \
    "$sources/SyncDocument.swift" "$sources/NASProtocol.swift" "$sources/NASWebBridge.swift" \
    "$sources/PlannerSync.swift" "$project_dir/Tests/SyncChecks.swift" -o "$build_dir/sync-checks"
"$build_dir/sync-checks"

mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
for arch in arm64 x86_64; do
    # The standalone linker also needs SDKROOT to record the SDK, not the deployment target, for AppKit.
    SDKROOT="$sdk_path" "$swiftc_path" "${swift_options[@]}" -target "$arch-apple-macosx14.0" \
        -O -whole-module-optimization -parse-as-library "$sources"/*.swift -o "$build_dir/MealTraining-$arch"
done
xcrun lipo -create "$build_dir/MealTraining-arm64" "$build_dir/MealTraining-x86_64" \
    -output "$bundle/Contents/MacOS/MealTraining"

cp "$project_dir/Info.plist" "$bundle/Contents/Info.plist"
xcode_dir="${MEAL_TRAINING_XCODE_DIR:-/Applications/Xcode.app/Contents/Developer}"
icon_name=""
if [[ -n "${MEAL_TRAINING_ICON_BUNDLE:-}" ]]; then
    previous_contents="$MEAL_TRAINING_ICON_BUNDLE/Contents"
    icon_name=$(/usr/bin/plutil -extract CFBundleIconName raw "$previous_contents/Info.plist")
    cp "$previous_contents/Resources/Assets.car" "$previous_contents/Resources/AppIcon.icns" "$bundle/Contents/Resources/"
elif [[ -x "$xcode_dir/usr/bin/actool" ]] &&
    DEVELOPER_DIR="$xcode_dir" /usr/bin/xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    icon_resources="$build_dir/icon-resources"
    mkdir -p "$icon_resources"
    /usr/bin/ditto --norsrc --noextattr "$project_dir/Resources/AppIcon.icon" "$build_dir/AppIcon.icon"
    if DEVELOPER_DIR="$xcode_dir" /usr/bin/xcrun actool "$build_dir/AppIcon.icon" \
        --compile "$icon_resources" --platform macosx --target-device mac \
        --minimum-deployment-target 14.0 --app-icon AppIcon \
        --output-partial-info-plist "$build_dir/icon-info.plist" --output-format human-readable-text \
        >"$build_dir/icon-build.log" 2>&1 &&
        icon_name=$(/usr/bin/plutil -extract CFBundleIconName raw "$build_dir/icon-info.plist") &&
        [[ -n "$icon_name" && -f "$icon_resources/Assets.car" && -f "$icon_resources/AppIcon.icns" ]]; then
        /usr/bin/ditto "$icon_resources" "$bundle/Contents/Resources"
    else
        icon_name=""
        printf '%s\n' 'Layered icon export unavailable. Using the bundled fallback icon.' >&2
    fi
fi

if [[ -z "$icon_name" ]]; then
    "$swiftc_path" "${swift_options[@]}" -target "$host_target" \
        "$project_dir/Tools/MakeIcon.swift" -o "$build_dir/make-icon"
    "$build_dir/make-icon" "$project_dir/Resources/AppIcon-Default.png" "$bundle/Contents/Resources/AppIcon.icns"
else
    /usr/bin/plutil -insert CFBundleIconName -string "$icon_name" "$bundle/Contents/Info.plist"
fi

/usr/bin/codesign --force --sign - --timestamp=none "$bundle"
mkdir -p "$output_dir"
/usr/bin/ditto "$bundle" "$output_dir/$bundle_name"
/usr/bin/codesign --verify --strict "$output_dir/$bundle_name"
printf '%s\n' "App: $(cd "$output_dir" && pwd)/$bundle_name"
