#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
./build-engine.sh
(cd gateway && GOOS=linux GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -buildvcs=false -ldflags='-s -w' -o ../meals/app/mealsd .)
version="$(awk '$1 == "version" { print $3 }' meals/manifest)"
(cd meals && fnpack build --nosign)
python3 verify-package.py meals/meals.fpk --export "meals-$version.fpk"
python3 verify-package.py "meals-$version.fpk"
