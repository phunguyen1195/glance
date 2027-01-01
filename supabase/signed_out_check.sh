#!/bin/bash
# Checks that someone who isn't signed in can't read the step 2 tables.
# Run it from anywhere, after the SQL files:  bash supabase/signed_out_check.sh
#
# It only reads. The project URL and publishable key come from Shared/SupabaseSecrets.swift
# and are never printed.
#
# PASS means Supabase found the table and refused the request (Postgres error 42501).
# Anything else is a FAIL, including a missing table, a wrong key, no internet, or an empty
# list: an empty list means signed-out requests are allowed in and only the lack of rows,
# or a rule, is hiding the data.

set -u
set +x  # Never echo the key, even if run with bash -x.

secrets="$(cd "$(dirname "$0")/.." && pwd)/Shared/SupabaseSecrets.swift"
tables=(profiles friendships messages)

if [ ! -f "$secrets" ]; then
  echo "FAIL  Shared/SupabaseSecrets.swift is missing. See the README."
  exit 1
fi

value() { sed -n "s/^[[:space:]]*static let $1 *= *\"\([^\"]*\)\".*/\1/p" "$secrets" | head -n 1; }
url="$(value projectURL)"
url="${url%/}"
key="$(value publishableKey)"

case "$url" in
  https://*|http://localhost*|http://127.0.0.1*) ;;
  *) echo "FAIL  The project URL in SupabaseSecrets.swift isn't valid."; exit 1 ;;
esac
case "$key" in
  ""|YOUR-*) echo "FAIL  SupabaseSecrets.swift has no publishable key yet."; exit 1 ;;
  sb_secret_*) echo "FAIL  SupabaseSecrets.swift holds a secret key. Use the publishable key."; exit 1 ;;
esac

# Sets $status and $body. The key goes through stdin so it doesn't show in the process list.
read_table() {
  local reply
  reply="$(printf 'url = "%s/rest/v1/%s?select=*&limit=1"\nheader = "apikey: %s"\n' "$url" "$1" "$key" \
    | curl --silent --max-time 20 --write-out '\n%{http_code}' --config -)"
  status="${reply##*$'\n'}"
  body="${reply%$'\n'*}"
}

failures=0
fail() { echo "FAIL  $1"; failures=$((failures + 1)); }

for table in "${tables[@]}"; do
  read_table "$table"
  code="$(printf '%s' "$body" | sed -n 's/.*"code" *: *"\([A-Za-z0-9]*\)".*/\1/p' | head -n 1)"

  if [ "$status" = 200 ] && [ "$(printf '%s' "$body" | tr -d '[:space:]')" = "[]" ]; then
    fail "$table: no rows came back, but signed-out requests are not refused"
  elif [ "$status" = 200 ] || [ "$status" = 206 ]; then
    fail "$table: signed-out requests can READ ROWS"
  elif [ "$code" = 42501 ]; then
    echo "PASS  $table: refused (HTTP $status, 42501)"
  elif [ "$code" = PGRST205 ] || [ "$code" = 42P01 ]; then
    fail "$table: the table doesn't exist yet (HTTP $status, $code)"
  elif [ "$status" = 000 ]; then
    fail "$table: couldn't reach Supabase"
  else
    fail "$table: unexpected answer (HTTP $status, ${code:-no code})"
  fi
done

if [ "$failures" -eq 0 ]; then
  echo "PASSED: signed-out requests are refused on all ${#tables[@]} tables."
else
  echo "FAILED: $failures of ${#tables[@]} tables."
  exit 1
fi
