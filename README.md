# Delivery SLA analysis: why orders arrive late, and what it does to reviews

**[Open the live dashboard](https://ishita-agrawal22.github.io/olist-delivery-sla-analysis/output/dashboard.html)**

An end-to-end analysis of about 99,000 orders from Olist, a Brazilian online marketplace, using PostgreSQL, Python and Excel. This is a personal portfolio project on a public dataset. It is not client or employer work.

**The question:** which late deliveries should an operations team fix first?

## Findings

Orders placed January 2017 to August 2018. Late means delivered after the date promised to the customer.

1. **6.8% of delivered orders were late** (6,531 of 96,203).
2. **Late orders get much worse reviews.** The average score is 4.29 when an order is on time and 2.27 when it is late. It is 3.29 for orders 1 to 3 days late, and 2.10 at 4 to 7 days.
3. **Most delays happen after the seller has done their part.** In 72% of late orders the seller handed the parcel to the carrier before the shipping deadline. Late seller handover accounts for the other 28%.
4. **Three months hold 48% of all late orders:** November 2017, February 2018 and March 2018. They hold 22% of delivered orders.
5. **Rio de Janeiro (RJ) is the largest regional gap.** It has 13% of delivered orders but 23% of late ones. Sellers take about as long to dispatch to RJ as to São Paulo (3.3 and 3.2 days), but transit takes 12.1 days against 5.6.
6. **Late handover is concentrated.** 50 of 2,925 sellers account for 43% of late handovers.

![Late rate by month](output/images/monthly_late_rate.png)
![Review score by delay](output/images/review_by_delay.png)
![State share of orders and late orders](output/images/state_share.png)

## Recommendations

| Priority | Action | Basis |
|---|---|---|
| 1 | Review carrier performance on the RJ route, starting with peak months | If RJ had matched the late rate of neighbouring Minas Gerais (4.6%), there would have been about 930 fewer late orders, 14% of the total. This is a what-if calculation, not a forecast. |
| 2 | Plan carrier capacity, or promise longer dates, ahead of demand peaks | Finding 4 |
| 3 | Contact customers before an order reaches 4 days late | Finding 2 |
| 4 | Set a handover target for the 50 sellers with the most late handovers | Finding 6; the list is in the Excel report |

## Outputs

- [`output/dashboard.html`](output/dashboard.html): interactive dashboard with a state filter ([open it live](https://ishita-agrawal22.github.io/olist-delivery-sla-analysis/output/dashboard.html)).
- [`output/data_profile.csv`](output/data_profile.csv): fill rate, distinct values and range of every source column.
- [`output/delivery_sla_mis_report.xlsx`](output/delivery_sla_mis_report.xlsx): Excel MIS report with a formula-driven summary, monthly, state and seller sheets, and the data quality log.

## How it works

| File | What it does |
|---|---|
| `sql/01_schema.sql`, `02_load.sql` | Load seven source tables and a category translation table unchanged |
| `sql/03_quality_checks.sql` | 13 checks: duplicates, nulls, referential integrity, date logic and payment reconciliation |
| `sql/04_model.sql` | Star schema: orders and order items, with customer, seller, product and date dimensions |
| `sql/05_report_views.sql` | Report views, using CTEs and window functions |
| `sql/06_profile.sql` | Profiles every source column and writes `output/data_profile.csv` |
| `sql/07_mapping_check.sql` | Compares the model with [`docs/source_to_target.csv`](docs/source_to_target.csv), then checks that no rows or money were lost between source and model |
| `sql/08_row_level_security.sql` | Limits regional users to their own states, and tests it for two example roles |
| `report.py` | Checks that all report totals agree, then writes the Excel report, charts and dashboard |

To run it you need PostgreSQL 15 or later and Python 3. Your database user must be able to create roles.

```bash
pip install -r requirements.txt
createdb olist
./run.sh
```

`run.sh` downloads the data and rebuilds the `raw` and `mart` schemas in the `olist` database. It also creates two roles that cannot log in, `olist_rj_analyst` and `olist_south_manager`.

Two more SQL files run on their own:

- **SLA report for any period and state.** Dates and state are parameters, so the SQL never changes:
  ```bash
  psql -d olist -v date_from=2018-01-01 -v date_to=2018-03-31 -v state=RJ -f sql/report_by_period.sql
  ```
- **Query tuning.** `sql/query_tuning.sql` times two slow queries before and after a fix. One went from 5.6 seconds to 0.02. See [`docs/query_tuning.md`](docs/query_tuning.md).

## KPI definitions

- **Late rate:** late orders ÷ delivered orders that have a delivery date. Dates are compared by calendar day.
- **Seller handed over late:** a late order the carrier received after the seller's shipping deadline. If an order has several items, the latest deadline is used.
- **Late in transit:** any other late order.
- **Sales value:** sum of item prices, excluding freight.
- **Review score:** the latest review for each order.

## Limits

- The link between lateness and reviews is a correlation. Late orders may differ in other ways, such as distance or product type.
- The data has no carrier names, so delays cannot be traced to a specific carrier.
- "Late in transit" does not prove the carrier was at fault. The promised date may have been too short for the route.
- The data covers 2017 and 2018 only.
- For a restricted user, the shares in the report views are shares of the rows they can see, not of the whole company.

## Data

Public dataset released by Olist, downloaded from [olist/work-at-olist-data](https://github.com/olist/work-at-olist-data). The raw files are not included in this repository.
