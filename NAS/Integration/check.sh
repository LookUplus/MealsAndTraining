#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
: "${MEALS_TEST_ENGINE:?Run ./build-engine.sh --local /path/to/planner and export MEALS_TEST_ENGINE}"
root="$(mktemp -d "${TMPDIR:-/tmp}/mt-integration.XXXXXXXX")"
trap 'rm -rf -- "$root"' EXIT
src="${MEALS_SOURCE:-..}/Sources"
# Only the test copy accepts the randomly allocated httptest loopback origin.
sed -e 's/^        origin = url$/        guard let local = SyncIntegration.loopback(for: url) else { return nil }; origin = local/' \
    -e 's/url.scheme == "https"/url.scheme == origin.scheme/' \
    -e 's/(url.port == nil || url.port == 443)/url.port == origin.port/' \
    "$src/NASProtocol.swift" > "$root/LocalProtocol.swift"
grep -q 'origin = local' "$root/LocalProtocol.swift"
grep -q 'url.scheme == origin.scheme' "$root/LocalProtocol.swift"
grep -q 'url.port == origin.port' "$root/LocalProtocol.swift"
sed 's/WKWebsiteDataStore(forIdentifier: storeID)/WKWebsiteDataStore.nonPersistent()/' "$src/NASWebBridge.swift" > "$root/Transport.swift"
sources=()
for n in PlanDay Meals TrainingPlan EveningForecast FoodCatalog PantryPlan CoffeePlan DayDetails LateSnack MealAlternatives NutritionProfile PersonalMealPlan SyncDocument; do sources+=("$src/$n.swift"); done
swiftc -swift-version 6 -parse-as-library -module-cache-path "${MEALS_CACHE:-$root}/native" "${sources[@]}" "$root"/*.swift Integration/TestClient.swift -o "$root/check"
if [[ -n "${MEALS_TEST_OUTPUT:-}" ]]; then cp "$root/check" "$MEALS_TEST_OUTPUT/webkit-test"; fi
cd gateway
MEALS_WEBKIT_TEST="$root/check" go test -count=1 -v -run TestWebKit .
