#!/usr/bin/env bash
# Ejecuta flutter analyze y publica errores y avisos como anotaciones de GitHub.
set -u
dart analyze --no-fatal-warnings --format=machine > analyze.txt 2>&1
status=$?
root="${GITHUB_WORKSPACE:-$PWD}/"
grep -E '^(ERROR|WARNING)\|' analyze.txt | while IFS='|' read -r sev type code file line col len msg; do
  level=$([ "$sev" = "ERROR" ] && echo error || echo warning)
  echo "::${level} file=${file#$root},line=${line},col=${col}::${code}: ${msg}"
done
# Resumen de todos los errores en una sola anotación (GitHub solo muestra 10 por paso).
all=$(grep -E '^ERROR\|' analyze.txt | awk -F'|' -v root="$root" '{f=$4; sub(root,"",f); printf "%s:%s %s; ", f, $5, $3}')
[ -n "$all" ] && echo "::error::TODOS: ${all:0:6000}"
cat analyze.txt
exit $status
