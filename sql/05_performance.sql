\set ON_ERROR_STOP on
-- PostgreSQL 16.16, 80,000 subscribers, synthetic seed 42.
-- Eight-query survey medians (ms): Q3 1740.584, Q8 1557.170, Q6 689.188,
-- Q7 333.814, Q5 294.607, Q2 277.077, Q1 172.420, Q4 97.761.
-- The three slowest were selected. The paired experiment below used a new
-- series of one warm-up and three measured runs per query and phase.
-- Buffers are root-plan counters from the median sample (8 KiB blocks).
-- H/R = shared hit/read; R/W = temporary read/write. Times exclude planning.
--
-- Q3 price position     ms        shared H/R  temp R/W
--   baseline           1446.273    11720/0    3219/3224
--   indexes only       1672.988    11719/0    3767/3772
--   rewrite + indexes   402.753     1912/0    1136/1139
-- Expanding the star recomputes bundle and plan keys per worker, then sorts
-- all 80,000 customers for multiple price windows and result ordering.
-- Join the two base sources once by customer_id. Price and output sorts still
-- spill, but temp reads drop by 2,083 blocks. Time reduction: 72.15%.
--
-- Q6 loss Pareto        ms        shared H/R  temp R/W
--   baseline            488.981    11705/0    2491/2493
--   indexes only        526.956    11705/0    3086/3088
--   rewrite + indexes    63.095     1912/0        0/0
-- Baseline joins the expanded plan/bundle views and spills while grouping.
-- Group the needed attributes directly. Keep zero-loss segments in the
-- universe, then run the cumulative windows over 36 rows. Time reduction: 87.10%.
--
-- Q8 risk score         ms        shared H/R  temp R/W
--   baseline           1493.173     8844/0    3853/3859
--   indexes only       1510.460    11705/0    4393/4399
--   rewrite + indexes   237.199     1912/0      945/948
-- Baseline repeats key computation and joins before the benchmark and score
-- sorts. Remove that work while keeping the same rule and stable tie breaker.
-- Some sorting remains; temp reads drop by 2,908 blocks. Time reduction: 84.11%.
--
-- All three broad queries scanned contracts and customer_services sequentially
-- before and after indexing. The original
-- plans also used the existing customers primary-key index. The rewritten
-- plans no longer need that join: both input tables have unique customer IDs
-- and foreign keys to customers. The new indexes did not drive these speedups.
-- Shared reads were zero for all timed A/B/C samples in a warm cache.
-- EXCEPT ALL in both directions returned zero differing rows for Q3, Q6, Q8.

-- Local demo only. VACUUM sets visibility for index-only scans in both phases.
VACUUM (ANALYZE);
BEGIN;
-- Reset just the indexes owned by this benchmark for repeatable comparisons.
DROP INDEX IF EXISTS public.telco_perf_contract_tenure;
DROP INDEX IF EXISTS public.telco_perf_churn_cover;

-- BASELINE
CREATE TEMP VIEW benchmark_q3 AS
SELECT f.customer_id, s.internet_service, p.contract_type, f.monthly_charges,
       round(avg(f.monthly_charges) OVER segment, 2) AS segment_avg,
       round(f.monthly_charges - avg(f.monthly_charges) OVER segment, 2) AS premium_to_avg,
       round((100 * percent_rank() OVER (segment ORDER BY f.monthly_charges))::numeric, 2) AS price_percentile,
       ntile(4) OVER (segment ORDER BY f.monthly_charges, f.customer_id) AS price_quartile
FROM public.fact_customer_churn AS f
JOIN public.dim_contract_plan AS p USING (contract_plan_key)
JOIN public.dim_service_bundle AS s USING (service_bundle_key)
WINDOW segment AS (PARTITION BY s.internet_service, p.contract_type)
ORDER BY f.customer_id;

CREATE TEMP VIEW benchmark_q6 AS
WITH segments AS (
    SELECT p.contract_type, s.internet_service, p.payment_method, sum(f.lost_mrr) AS lost_mrr
    FROM public.fact_customer_churn AS f
    JOIN public.dim_contract_plan AS p USING (contract_plan_key)
    JOIN public.dim_service_bundle AS s USING (service_bundle_key)
    GROUP BY p.contract_type, s.internet_service, p.payment_method
),
running AS (
    SELECT *, row_number() OVER loss_order AS loss_rank,
           sum(lost_mrr) OVER (loss_order ROWS UNBOUNDED PRECEDING) AS cumulative_loss,
           sum(lost_mrr) OVER () AS total_loss
    FROM segments
    WINDOW loss_order AS (ORDER BY lost_mrr DESC, contract_type, internet_service, payment_method)
),
cutoff AS (
    SELECT *, total_loss > 0 AND cumulative_loss - lost_mrr < 0.8 * total_loss AS in_top_80
    FROM running
)
SELECT loss_rank, contract_type, internet_service, payment_method, lost_mrr,
       round(100.0 * cumulative_loss / nullif(total_loss, 0), 2) AS cumulative_loss_pct, in_top_80,
       count(*) FILTER (WHERE in_top_80) OVER () AS segments_for_80,
       round(100.0 * count(*) FILTER (WHERE in_top_80) OVER () / count(*) OVER (), 2) AS segment_share_pct
FROM cutoff ORDER BY loss_rank;

CREATE TEMP VIEW benchmark_q8 AS
WITH profiles AS (
    SELECT f.customer_id, f.churn_flag, f.tenure_months, f.monthly_charges, p.contract_type, p.payment_method,
           avg(f.monthly_charges) OVER (PARTITION BY p.contract_type, s.internet_service) AS segment_avg
    FROM public.fact_customer_churn AS f
    JOIN public.dim_contract_plan AS p USING (contract_plan_key)
    JOIN public.dim_service_bundle AS s USING (service_bundle_key)
),
scored AS (
    SELECT customer_id, churn_flag,
           CASE contract_type WHEN 'Month-to-month' THEN 35 WHEN 'One year' THEN 12 ELSE 0 END
           + CASE payment_method WHEN 'Electronic check' THEN 25 WHEN 'Mailed check' THEN 8 ELSE 0 END
           + CASE WHEN tenure_months <= 6 THEN 25 WHEN tenure_months <= 12 THEN 15
                  WHEN tenure_months <= 24 THEN 8 ELSE 0 END
           + CASE WHEN monthly_charges > segment_avg * 1.15 THEN 15
                  WHEN monthly_charges > segment_avg THEN 8 ELSE 0 END AS risk_score
    FROM profiles
),
ranked AS (
    SELECT *, ntile(10) OVER (ORDER BY risk_score DESC, customer_id) AS risk_decile FROM scored
),
metrics AS (
    SELECT risk_decile, count(*) AS customers, sum(churn_flag) AS actual_churn,
           min(risk_score) AS min_score, max(risk_score) AS max_score
    FROM ranked GROUP BY risk_decile
)
SELECT risk_decile, customers, actual_churn, min_score, max_score,
       round(100.0 * actual_churn / customers, 2) AS churn_pct,
       round(100.0 * actual_churn / nullif(sum(actual_churn) OVER (), 0), 2) AS capture_pct
FROM metrics ORDER BY risk_decile;

\o /dev/null
\echo baseline Q3 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\o
\echo baseline Q3 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\echo baseline Q3 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\echo baseline Q3 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\o /dev/null
\echo baseline Q6 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\o
\echo baseline Q6 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\echo baseline Q6 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\echo baseline Q6 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\o /dev/null
\echo baseline Q8 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\o
\echo baseline Q8 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\echo baseline Q8 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\echo baseline Q8 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;

-- INDEXED
CREATE INDEX telco_perf_contract_tenure ON public.contracts (contract_type, tenure_months);
CREATE INDEX telco_perf_churn_cover ON public.contracts (contract_type, tenure_months, customer_id)
    INCLUDE (monthly_charges, total_charges_raw)
    WHERE churn = TRUE;
ANALYZE;
\o /dev/null
\echo indexed Q3 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\o
\echo indexed Q3 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\echo indexed Q3 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\echo indexed Q3 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q3;
\o /dev/null
\echo indexed Q6 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\o
\echo indexed Q6 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\echo indexed Q6 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\echo indexed Q6 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q6;
\o /dev/null
\echo indexed Q8 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\o
\echo indexed Q8 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\echo indexed Q8 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;
\echo indexed Q8 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM benchmark_q8;

-- OPTIMIZED
CREATE TEMP VIEW optimized_q3 AS
SELECT c.customer_id, s.internet_service, c.contract_type, c.monthly_charges,
       round(avg(c.monthly_charges) OVER segment, 2) AS segment_avg,
       round(c.monthly_charges - avg(c.monthly_charges) OVER segment, 2) AS premium_to_avg,
       round((100 * percent_rank() OVER (segment ORDER BY c.monthly_charges))::numeric, 2) AS price_percentile,
       ntile(4) OVER (segment ORDER BY c.monthly_charges, c.customer_id) AS price_quartile
FROM public.contracts AS c
    JOIN public.customer_services AS s USING (customer_id)
WINDOW segment AS (PARTITION BY s.internet_service, c.contract_type)
ORDER BY c.customer_id;

CREATE TEMP VIEW optimized_q6 AS
WITH segments AS (
    SELECT c.contract_type, s.internet_service, c.payment_method, sum(CASE WHEN c.churn THEN c.monthly_charges ELSE 0.00 END) AS lost_mrr
    FROM public.contracts AS c
    JOIN public.customer_services AS s USING (customer_id)
    GROUP BY c.contract_type, s.internet_service, c.payment_method
),
running AS (
    SELECT *, row_number() OVER loss_order AS loss_rank,
           sum(lost_mrr) OVER (loss_order ROWS UNBOUNDED PRECEDING) AS cumulative_loss,
           sum(lost_mrr) OVER () AS total_loss
    FROM segments
    WINDOW loss_order AS (ORDER BY lost_mrr DESC, contract_type, internet_service, payment_method)
),
cutoff AS (
    SELECT *, total_loss > 0 AND cumulative_loss - lost_mrr < 0.8 * total_loss AS in_top_80
    FROM running
)
SELECT loss_rank, contract_type, internet_service, payment_method, lost_mrr,
       round(100.0 * cumulative_loss / nullif(total_loss, 0), 2) AS cumulative_loss_pct, in_top_80,
       count(*) FILTER (WHERE in_top_80) OVER () AS segments_for_80,
       round(100.0 * count(*) FILTER (WHERE in_top_80) OVER () / count(*) OVER (), 2) AS segment_share_pct
FROM cutoff ORDER BY loss_rank;

CREATE TEMP VIEW optimized_q8 AS
WITH profiles AS (
    SELECT c.customer_id, c.churn::int AS churn_flag, c.tenure_months, c.monthly_charges, c.contract_type, c.payment_method,
           avg(c.monthly_charges) OVER (PARTITION BY c.contract_type, s.internet_service) AS segment_avg
    FROM public.contracts AS c
    JOIN public.customer_services AS s USING (customer_id)
),
scored AS (
    SELECT customer_id, churn_flag,
           CASE contract_type WHEN 'Month-to-month' THEN 35 WHEN 'One year' THEN 12 ELSE 0 END
           + CASE payment_method WHEN 'Electronic check' THEN 25 WHEN 'Mailed check' THEN 8 ELSE 0 END
           + CASE WHEN tenure_months <= 6 THEN 25 WHEN tenure_months <= 12 THEN 15
                  WHEN tenure_months <= 24 THEN 8 ELSE 0 END
           + CASE WHEN monthly_charges > segment_avg * 1.15 THEN 15
                  WHEN monthly_charges > segment_avg THEN 8 ELSE 0 END AS risk_score
    FROM profiles
),
ranked AS (
    SELECT *, ntile(10) OVER (ORDER BY risk_score DESC, customer_id) AS risk_decile FROM scored
),
metrics AS (
    SELECT risk_decile, count(*) AS customers, sum(churn_flag) AS actual_churn,
           min(risk_score) AS min_score, max(risk_score) AS max_score
    FROM ranked GROUP BY risk_decile
)
SELECT risk_decile, customers, actual_churn, min_score, max_score,
       round(100.0 * actual_churn / customers, 2) AS churn_pct,
       round(100.0 * actual_churn / nullif(sum(actual_churn) OVER (), 0), 2) AS capture_pct
FROM metrics ORDER BY risk_decile;

\o /dev/null
\echo optimized Q3 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q3;
\o
\echo optimized Q3 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q3;
\echo optimized Q3 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q3;
\echo optimized Q3 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q3;
\o /dev/null
\echo optimized Q6 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q6;
\o
\echo optimized Q6 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q6;
\echo optimized Q6 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q6;
\echo optimized Q6 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q6;
\o /dev/null
\echo optimized Q8 0
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q8;
\o
\echo optimized Q8 1
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q8;
\echo optimized Q8 2
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q8;
\echo optimized Q8 3
EXPLAIN (ANALYZE, BUFFERS) SELECT * FROM optimized_q8;

-- Both directions are required because a rewrite could add or drop rows.
SELECT 'Q3' AS query, count(*) AS differing_rows FROM (
    (SELECT * FROM benchmark_q3 EXCEPT ALL SELECT * FROM optimized_q3)
    UNION ALL
    (SELECT * FROM optimized_q3 EXCEPT ALL SELECT * FROM benchmark_q3)
) AS differences;
SELECT 'Q6' AS query, count(*) AS differing_rows FROM (
    (SELECT * FROM benchmark_q6 EXCEPT ALL SELECT * FROM optimized_q6)
    UNION ALL
    (SELECT * FROM optimized_q6 EXCEPT ALL SELECT * FROM benchmark_q6)
) AS differences;
SELECT 'Q8' AS query, count(*) AS differing_rows FROM (
    (SELECT * FROM benchmark_q8 EXCEPT ALL SELECT * FROM optimized_q8)
    UNION ALL
    (SELECT * FROM optimized_q8 EXCEPT ALL SELECT * FROM benchmark_q8)
) AS differences;
COMMIT;

-- Selective churn investigation, outside the broad-query A/B/C comparison.
-- Observed: Index Only Scan using telco_perf_churn_cover, 5,336 rows, zero
-- heap fetches, shared hit/read 1/46, and execution time 1.437 ms.
EXPLAIN (ANALYZE, BUFFERS)
SELECT customer_id, monthly_charges, total_charges_raw
FROM public.contracts
WHERE churn = TRUE AND contract_type = 'Month-to-month' AND tenure_months BETWEEN 1 AND 6;
