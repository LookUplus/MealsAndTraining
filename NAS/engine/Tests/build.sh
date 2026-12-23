#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
src="${MEALS_SOURCE:-../..}/Sources"
out="${1:-Tests/.local}"
mkdir -p "$out"
modules=(PlanDay Meals TrainingPlan EveningForecast FoodCatalog PantryPlan CoffeePlan DayDetails LateSnack MealAlternatives NutritionProfile PersonalMealPlan SyncDocument)
sources=()
for module in "${modules[@]}"; do sources+=("$src/$module.swift"); done
swiftc -O -module-cache-path "$out/cache" -swift-version 6 -parse-as-library "${sources[@]}" *.swift -o "$out/engine"
