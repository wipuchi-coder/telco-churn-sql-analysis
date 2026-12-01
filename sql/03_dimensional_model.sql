CREATE OR REPLACE VIEW public.dim_customer AS
SELECT customer_id, gender, senior_citizen, partner, dependents,
       CASE WHEN dependents THEN 'Family' WHEN partner THEN 'Couple' ELSE 'Single' END AS family_segment
FROM public.stg_customers;

-- The domains exclude the delimiter, so these natural composite keys are
-- deterministic and stay stable when new combinations appear in another load.
CREATE OR REPLACE VIEW public.contract_plan_features AS
SELECT *,
       concat_ws('|', contract_type, payment_method, paperless_billing) AS contract_plan_key,
       payment_method IN ('Bank transfer (automatic)', 'Credit card (automatic)') AS is_autopay
FROM public.stg_contracts;

CREATE OR REPLACE VIEW public.service_bundle_features AS
SELECT *,
       concat_ws('|', internet_service, phone_service, has_tech_support, has_online_security,
                 active_addons_count) AS service_bundle_key
FROM public.stg_customer_services;

CREATE OR REPLACE VIEW public.dim_contract_plan AS
SELECT DISTINCT contract_plan_key, contract_type, payment_method, paperless_billing, is_autopay
FROM public.contract_plan_features;

CREATE OR REPLACE VIEW public.dim_service_bundle AS
SELECT DISTINCT service_bundle_key, internet_service, phone_service, has_tech_support,
       has_online_security, active_addons_count
FROM public.service_bundle_features;

CREATE OR REPLACE VIEW public.fact_customer_churn AS
SELECT c.customer_id, p.contract_plan_key, s.service_bundle_key, p.tenure_months,
       p.tenure_cohort, p.monthly_charges, p.total_charges, p.churn, p.churn::int AS churn_flag,
       CASE WHEN p.churn THEN p.monthly_charges ELSE 0.00 END AS lost_mrr
FROM public.dim_customer AS c
JOIN public.contract_plan_features AS p USING (customer_id)
JOIN public.service_bundle_features AS s USING (customer_id);

COMMENT ON VIEW public.fact_customer_churn IS 'One row per subscriber with both a billing and service snapshot.';
COMMENT ON COLUMN public.fact_customer_churn.lost_mrr IS 'Monthly charge for churned subscribers. This is a snapshot proxy for recurring revenue leakage.';
COMMENT ON COLUMN public.dim_customer.family_segment IS 'Family when dependents are present; otherwise Couple if partnered or Single.';
