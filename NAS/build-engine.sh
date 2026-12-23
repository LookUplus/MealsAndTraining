#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
base="${MEALS_SOURCE:-..}/Sources"
names=(PlanDay Meals TrainingPlan FoodCatalog PantryPlan CoffeePlan DayDetails LateSnack MealAlternatives NutritionProfile PersonalMealPlan SyncDocument)
files=()
for name in "${names[@]}"; do files+=("$base/$name.swift"); done
stage="$(mktemp -d "${TMPDIR:-/tmp}/meals-engine.XXXXXXXX")"
trap 'rm -rf -- "$stage"' EXIT
# No remote weather client, location provider or device defaults on the NAS.
sed '/^enum OpenMeteo {/,$d' "$base/EveningForecast.swift" > "$stage/EveningForecast.swift"
files+=("$stage/EveningForecast.swift" engine/*.swift)
if [[ "${1:-}" == "--local" ]]; then
    swiftc -module-cache-path "${MEALS_CACHE:-$stage}/native" -swift-version 6 -O -whole-module-optimization "${files[@]}" -o "$2"
else
    : "${SWIFT_LINUX_BIN:?Set SWIFT_LINUX_BIN to the Swift.org toolchain usr/bin}"
    : "${SWIFT_LINUX_SDK:?Set SWIFT_LINUX_SDK to the extracted static Linux SDK musl root for x86_64}"
    export PATH="$SWIFT_LINUX_BIN:$PATH"
    export SWIFT_LINUX_CACHE="${SWIFT_LINUX_CACHE:-$stage/module-cache}"
    swiftc -target x86_64-swift-linux-musl -sdk "$SWIFT_LINUX_SDK" -resource-dir "$SWIFT_LINUX_SDK/usr/lib/swift_static" -module-cache-path "$SWIFT_LINUX_CACHE" -static-executable -static-stdlib -Xclang-linker "-resource-dir=$SWIFT_LINUX_SDK/usr/lib/swift/clang" \
      -swift-version 6 -O -whole-module-optimization -Xlinker --strip-all -Xlinker --gc-sections \
      -file-prefix-map "$PWD=." -file-prefix-map "$stage=." "${files[@]}" -o meals/app/planner
    file meals/app/planner | grep 'x86-64.*statically linked'
fi
