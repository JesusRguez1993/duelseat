#!/usr/bin/env bash
# Ejecuta flutter analyze y publica errores y avisos como anotaciones de GitHub.
set -u
flutter analyze --no-fatal-infos --no-fatal-warnings --format=machine > analyze.txt 2>&1
status=$?
root="${GITHUB_WORKSPACE:-$PWD}/"
grep -E '^(ERROR|WARNING)\|' analyze.txt | while IFS='|' read -r sev type code file line col len msg; do
  level=$([ "$sev" = "ERROR" ] && echo error || echo warning)
  echo "::${level} file=${file#$root},line=${line},col=${col}::${code}: ${msg}"
done
cat analyze.txt
exit $status
