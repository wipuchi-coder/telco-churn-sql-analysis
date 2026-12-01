-- Q1. Recurring revenue loss by contract and tenure
-- Business question: Where are churn and monthly revenue leakage concentrated?
-- SQL techniques: grouped SUM and AVG, followed by a grand-total window.
-- Expected interpretation: the share denominator is total lost MRR, across all groups.
WITH grouped AS (
    SELECT p.contract_type, f.tenure_cohort, count(*) AS customers, sum(f.churn_flag) AS churned,
           sum(f.lost_mrr) AS lost_mrr, min(f.tenure_months) AS first_month
    FROM public.fact_customer_churn AS f
    JOIN public.dim_contract_plan AS p USING (contract_plan_key)
    GROUP BY p.contract_type, f.tenure_cohort
)
SELECT contract_type, tenure_cohort, customers, churned, round(100.0 * churned / customers, 2) AS churn_pct,
       lost_mrr, round(100.0 * lost_mrr / nullif(sum(lost_mrr) OVER (), 0), 2) AS lost_mrr_share_pct
FROM grouped ORDER BY contract_type, first_month;

-- Q2. Service combinations and churn
-- Business question: Which internet and support/security combinations exhibit elevated churn?
-- SQL techniques: GROUPING SETS and GROUPING to label nonadditive slices.
-- Expected interpretation: support and security slices each cover the same population.
-- Compare rows within the same slice; the overall row should be counted only once.
SELECT CASE WHEN grouping(s.internet_service) = 1 THEN 'Overall'
            WHEN grouping(s.has_tech_support) = 0 THEN 'Tech support'
            ELSE 'Online security' END AS slice,
       s.internet_service, s.has_tech_support, s.has_online_security,
       count(*) AS customers, sum(f.churn_flag) AS churned,
       round(100.0 * avg(f.churn_flag), 2) AS churn_pct, sum(f.lost_mrr) AS lost_mrr
FROM public.fact_customer_churn AS f
JOIN public.dim_service_bundle AS s USING (service_bundle_key)
GROUP BY GROUPING SETS ((s.internet_service, s.has_tech_support),
                       (s.internet_service, s.has_online_security), ())
ORDER BY slice, s.internet_service, s.has_tech_support, s.has_online_security;

-- Q3. Customer price position within comparable plan segments
-- Business question: How much does each subscriber pay relative to comparable customers?
-- SQL techniques: partitioned AVG, PERCENT_RANK and NTILE(4).
-- Expected interpretation: quartile 4 has the highest charges. Equal prices share
-- percentile, but ties may span quartiles. The result is descriptive, not elasticity.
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

-- Q4. Month-by-month survival estimate
-- Business question: What does retention look like by elapsed tenure?
-- SQL techniques: complete month spine, reverse cumulative SUM and the Kaplan–Meier product.
-- Expected interpretation: churn is treated as an event at recorded tenure; active rows
-- are right-censored at that tenure. Treat this as a snapshot estimate, not cohort history.
WITH observed AS (
    SELECT least(tenure_months, 73) AS tenure_months, count(*) AS observed_customers,
           count(*) FILTER (WHERE churn AND tenure_months <= 72) AS events
    FROM public.fact_customer_churn GROUP BY 1
),
risk AS (
    SELECT m.tenure_months, coalesce(o.events, 0) AS events,
           sum(coalesce(o.observed_customers, 0)) OVER (ORDER BY m.tenure_months DESC
                 ROWS UNBOUNDED PRECEDING) AS at_risk
    FROM generate_series(0, 73) AS m(tenure_months)
    LEFT JOIN observed AS o USING (tenure_months)
),
factors AS (
    SELECT *, 1 - events / nullif(at_risk, 0) AS survivor_factor FROM risk
),
curve AS (
    SELECT *, min(survivor_factor) OVER tenure_order AS min_factor,
           sum(ln(nullif(survivor_factor, 0))) OVER tenure_order AS log_survival
    FROM factors WINDOW tenure_order AS (ORDER BY tenure_months ROWS UNBOUNDED PRECEDING)
)
SELECT tenure_months, at_risk, events,
       CASE WHEN at_risk = 0 THEN NULL WHEN min_factor = 0 THEN 0.00
            ELSE round(100.0 * exp(log_survival), 2) END AS retention_pct
FROM curve WHERE tenure_months <= 72 ORDER BY tenure_months;

-- Q5. Autopay and retention within tenure segments
-- Business question: How do churn and historical collected charges differ by autopay?
-- SQL techniques: tenure stratification, conditional counts and averages.
-- Expected interpretation: historical total charges are an observed LTV proxy,
-- not a future LTV forecast. Associations do not isolate the effect of autopay.
SELECT f.tenure_cohort, p.is_autopay, count(*) AS customers,
       round(100.0 * avg(f.churn_flag), 2) AS churn_pct,
       count(f.total_charges) AS valid_charge_records,
       round(avg(f.total_charges), 2) AS avg_observed_ltv
FROM public.fact_customer_churn AS f
JOIN public.dim_contract_plan AS p USING (contract_plan_key)
GROUP BY f.tenure_cohort, p.is_autopay
ORDER BY min(f.tenure_months), p.is_autopay;

-- Q6. Pareto concentration of monthly revenue leakage
-- Business question: What fraction of micro-segments reaches 80% of lost MRR?
-- SQL techniques: grouped loss, deterministic cumulative SUM and threshold crossing.
-- Expected interpretation: include the segment that crosses 80%. The denominator
-- includes all observed segments, even if they have no loss.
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

-- Q7. Add-on adoption, average bill and retention
-- Business question: How do monthly bills and retained share vary with add-on count?
-- SQL techniques: aggregation and a complete 0–6 count spine.
-- Expected interpretation: retention is the observed non-churn share, not a causal
-- price elasticity. The add-on count covers six internet extras and excludes phone lines.
WITH adoption AS (
    SELECT s.active_addons_count, count(*) AS customers, round(avg(f.monthly_charges), 2) AS avg_bill,
           round(100.0 * (1 - avg(f.churn_flag)), 2) AS retained_pct
    FROM public.fact_customer_churn AS f
    JOIN public.dim_service_bundle AS s USING (service_bundle_key)
    GROUP BY s.active_addons_count
)
SELECT n.active_addons_count, coalesce(a.customers, 0) AS customers, a.avg_bill, a.retained_pct
FROM generate_series(0, 6) AS n(active_addons_count) LEFT JOIN adoption AS a USING (active_addons_count)
ORDER BY n.active_addons_count;

-- Q8. Rule-based churn risk score
-- Business question: What share of actual churn sits in the highest-scored 10%?
-- SQL techniques: partitioned benchmark, weighted CASE, NTILE(10), decile aggregation.
-- Expected interpretation: 100 maximum points across term (35), payment (25),
-- tenure (25) and price premium (15). Churn labels evaluate the score after
-- ranking. This is in-sample, especially because the simulation embeds similar drivers.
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
