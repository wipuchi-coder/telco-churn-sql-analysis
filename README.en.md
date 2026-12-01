> 🌐 **Language / Idioma:** [🇪🇸 Español](README.md) | [🇺🇸 English](README.en.md)

# Telecom Customer Churn & Revenue Leakage Analysis

A PostgreSQL 16 portfolio project inspired by IBM's Telco Customer Churn dataset. It identifies where subscriber churn concentrates, translates churn into a monthly revenue exposure metric, and evaluates a transparent risk score. The seeded demo contains 80,000 synthetic subscribers. Results describe the simulation.

## Business problem and data architecture

Telecom retention teams need to decide which contract, billing and service segments deserve investigation. The Python loader sends a flat Telco CSV or a reproducible simulation into three relational tables using PostgreSQL COPY in one transaction. Staging standardizes historical charges, groups tenure and counts six internet add-ons. The analytics layer exposes one fact row per subscriber.

```mermaid
erDiagram
    dim_customer ||..o| fact_customer_churn : "describes"
    dim_contract_plan ||..o{ fact_customer_churn : "classifies"
    dim_service_bundle ||..o{ fact_customer_churn : "groups"

    dim_customer {
        varchar customer_id PK
        varchar gender
        int senior_citizen
        boolean partner
        boolean dependents
        text family_segment
    }
    dim_contract_plan {
        text contract_plan_key PK
        varchar contract_type
        varchar payment_method
        boolean paperless_billing
        boolean is_autopay
    }
    dim_service_bundle {
        text service_bundle_key PK
        varchar internet_service
        varchar phone_service
        boolean has_tech_support
        boolean has_online_security
        int active_addons_count
    }
    fact_customer_churn {
        varchar customer_id PK, FK
        text contract_plan_key FK
        text service_bundle_key FK
        int tenure_months
        text tenure_cohort
        numeric monthly_charges
        numeric total_charges
        boolean churn
        int churn_flag
        numeric lost_mrr
    }
```

The diagram shows logical keys of views. PostgreSQL enforces primary and foreign keys on the [relational tables](docs/erd.en.md). Plan and bundle keys derive from constrained attribute combinations and remain stable across loads. Lost MRR sums the last monthly charge of churned subscribers. It measures exposure in a snapshot since the source has no event timestamps. Total charges measure historical billing and serve as an observed LTV proxy.

## Reconciliation

| Control | PostgreSQL result |
| --- | ---: |
| Customers / contracts / service snapshots | 80,000 / 80,000 / 80,000 |
| Blank new-account totals converted to zero | 400 |
| Null cleaned totals | 0 |
| Fact rows before and after joining all dimensions | 80,000 / 80,000 |
| Duplicate subscribers or missing dimension keys | 0 |
| Monthly charges, staging and star | 5,232,667.54 each |
| Lost MRR, staging and star | 1,417,669.72 each |
| Churned subscribers | 20,848 (26.06%) |

The [load checks](sql/checks/02_mock_counts.sql) and [dimensional checks](sql/checks/03_reconciliation.sql) raise an error on failed controls.

## Key findings

| Analysis | Result from the synthetic data |
| --- | --- |
| Q1 · Revenue leakage | Month-to-month customers at 0–6 months had 44.77% churn and accounted for 24.54% of lost MRR. |
| Q2 · Service combinations | Fiber customers without technical support had 33.99% churn versus 24.90% with support. |
| Q3 · Relative pricing | Subscriber T000002 paid 92.94 on a two-year fiber contract, 6.64 above the peer mean, at the 78.39th percentile. |
| Q4 · Survival estimate | Estimated retention was 89.89% at month 12 and 40.50% at month 72. |
| Q5 · Autopay | At 0–6 months, churn was 39.16% for autopay versus 45.43% for manual payment. |
| Q6 · Pareto | 11 of 36 segments accounted for 81.62% of lost MRR. Month-to-month fiber with electronic checks alone accounted for 27.27%. |
| Q7 · Add-ons | One add-on averaged 69.61 per month and 66.53% retained; six averaged 94.78 and 87.60%. |
| Q8 · Risk scoring | The top decile captured 3,678 of 20,848 churners (17.64%) and had 45.98% churn. |

The [executive summary](docs/insights_summary.en.md) provides sample counts and caveats. The survival estimate relies on recorded tenure as time to churn or censoring. The risk rule uses each input before consulting the label, and its reported performance is in-sample. Price, service and payment comparisons are descriptive.

## SQL performance tuning

A survey of all eight queries identified Q3, Q8 and Q6 as the most expensive. The paired benchmark used a warm-up and three measured executions per phase on PostgreSQL 16.16. Times below are medians.

| Query | Baseline | Original + indexes | Rewrite + indexes | Reduction vs. baseline |
| --- | ---: | ---: | ---: | ---: |
| Q3 · Price position | 1,446.273 ms | 1,672.988 ms | 402.753 ms | 72.15% |
| Q6 · Revenue Pareto | 488.981 ms | 526.956 ms | 63.095 ms | 87.10% |
| Q8 · Churn score | 1,493.173 ms | 1,510.460 ms | 237.199 ms | 84.11% |

The rewrites join contracts and service attributes once on the customer key, eliminating repeated star-view joins and key computation. The broad queries retained sequential scans of both base tables; adding indexes alone did not provide a speedup. Q6 eliminated temporary I/O, while Q3 and Q8 reduced it. Main benchmark shared reads were zero on a warm cache. A separate selective churn query used the partial covering index with zero heap fetches. The [benchmark script](sql/05_performance.sql) records actual buffer counts and confirms equal results using two-way `EXCEPT ALL`. Run it on the local demo; it recreates the two indexes it owns.

## Quickstart (3 commands)

Use Docker Compose v2 and Python 3 with venv on Linux, macOS or WSL. Run from the repository root with a fresh local project volume.

```sh
docker compose up -d --wait
sh scripts/bootstrap.sh
docker compose exec -T db psql -X -U telco -d telco -v ON_ERROR_STOP=1 -f - < sql/04_business_queries.sql
```

Bootstrap installs psycopg, applies the schema, loads the default mock dataset, and creates staging and analytics views. PostgreSQL listens on `127.0.0.1:5434`. Export `POSTGRES_PORT` and `POSTGRES_PASSWORD` before starting Compose if you change the defaults. `docker compose down` stops the service and preserves the named volume.

To run the demo controls and the benchmark:

```sh
for file in sql/checks/02_mock_counts.sql sql/checks/03_reconciliation.sql sql/05_performance.sql; do
  docker compose exec -T db psql -X -U telco -d telco -v ON_ERROR_STOP=1 -f - < "$file" || break
done
```

To load real data instead, use a fresh database with the base schema and install `requirements.txt`. Put the IBM-style UTF-8 CSV in `data/raw/` and run `python scripts/load_data.py --csv`, or pass an explicit path using `--csv PATH`. The loader preserves raw total charge blanks and rejects invalid or out-of-range nonblank amounts. If invalid nonblank text is inserted directly into the database, staging returns NULL for that row instead of crashing or treating it as zero. Apply the staging and dimensional scripts after the import. Use `DATABASE_URL` to override the connection. Raw data is excluded from Git.
