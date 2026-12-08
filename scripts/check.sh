#!/usr/bin/env bash
# Lint e testes — rodar antes de cada commit
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

ERRORS=0

if [ -f "app/pubspec.yaml" ]; then
  echo "==> flutter analyze..."
  cd app
  fvm flutter analyze --fatal-infos || ERRORS=1

  echo "==> flutter test..."
  fvm flutter test || ERRORS=1
  cd "$ROOT"
else
  echo "⚠ app/pubspec.yaml não encontrado — pulando Flutter checks"
fi

if [ -f "scripts/validate_manifest.py" ]; then
  echo "==> validate manifest..."
  python3 scripts/validate_manifest.py || ERRORS=1
fi

if [ -f "manifest.json" ] && [ -f "app/assets/seed/manifest.json" ]; then
  echo "==> seed manifest (app/assets/seed)..."
  if ! diff -q manifest.json app/assets/seed/manifest.json >/dev/null 2>&1; then
    echo "✗ app/assets/seed/manifest.json desatualizado — rode: cp manifest.json app/assets/seed/manifest.json"
    ERRORS=1
  fi
fi

if [ -f "scripts/validate_quality.py" ]; then
  echo "==> validate quality..."
  python3 scripts/validate_quality.py --all || ERRORS=1
fi

if [ -f "scripts/audit_contrast.py" ]; then
  echo "==> audit contrast..."
  python3 scripts/audit_contrast.py || ERRORS=1
fi

# Gate E2E: valida Maestro IDs ↔ Dart semantics (só se .maestro/flows/ci/ existir)
if [ -d ".maestro/flows/ci" ] && [ -n "$(find .maestro/flows/ci -name '*.yaml' -type f 2>/dev/null)" ]; then
  echo "==> check e2e semantics..."
  python3 scripts/check_e2e_semantics.py || ERRORS=1
else
  echo "⚠ .maestro/flows/ci/ vazio ou ausente — pulando e2e semantics check"
fi

if [ -f "scripts/check_analytics_catalog.py" ]; then
  echo "==> analytics catalog..."
  python3 scripts/check_analytics_catalog.py || ERRORS=1
fi

if command -v python3 >/dev/null 2>&1; then
  echo "==> SDD gates (avisos)..."
  python3 scripts/check_feature_docs.py || true
  python3 scripts/check_spec_demand.py || true
  python3 scripts/check_doc_line_budget.py || true
fi

if [ "$ERRORS" -ne 0 ]; then
  echo "✗ check.sh falhou"
  exit 1
fi

echo "✓ check.sh OK"
