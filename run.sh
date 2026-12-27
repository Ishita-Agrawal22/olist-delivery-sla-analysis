#!/usr/bin/env bash
# Downloads the data, builds the PostgreSQL model and writes the reports to output/.
# Connection comes from the usual PG variables (PGHOST, PGUSER, PGPASSWORD, PGDATABASE).
set -euo pipefail
cd "$(dirname "$0")"
export PGDATABASE="${PGDATABASE:-olist}"

base=https://raw.githubusercontent.com/olist/work-at-olist-data/master/datasets
mkdir -p data/raw
for f in olist_{orders,order_items,order_payments,order_reviews,customers,sellers,products}_dataset \
         product_category_name_translation; do
  [ -s "data/raw/$f.csv" ] || curl -fsSL -o "data/raw/$f.csv" "$base/$f.csv"
done

for f in sql/0*.sql; do
  echo "== $f"
  psql -v ON_ERROR_STOP=1 -q -f "$f"
done
python3 report.py
