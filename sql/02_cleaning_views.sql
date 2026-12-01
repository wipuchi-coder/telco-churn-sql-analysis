CREATE OR REPLACE VIEW public.stg_customers AS
SELECT customer_id, gender, senior_citizen, partner, dependents
FROM public.customers;

CREATE OR REPLACE VIEW public.stg_contracts AS
SELECT contract_id, customer_id, tenure_months, contract_type, paperless_billing, payment_method, monthly_charges,
       CASE WHEN nullif(trim(total_charges_raw), '') IS NULL
                  OR (trim(total_charges_raw) ~ '^[0-9]+([.][0-9]+)?$'
                      AND pg_input_is_valid(trim(total_charges_raw), 'numeric(10,2)'))
            THEN coalesce(nullif(trim(total_charges_raw), '')::numeric(10,2), 0.00)
       END AS total_charges,
       CASE WHEN tenure_months <= 6 THEN '0-6 Months'
            WHEN tenure_months <= 12 THEN '7-12 Months'
            WHEN tenure_months <= 24 THEN '13-24 Months'
            WHEN tenure_months <= 48 THEN '25-48 Months'
            ELSE '49+ Months' END AS tenure_cohort,
       churn
FROM public.contracts;

CREATE OR REPLACE VIEW public.stg_customer_services AS
SELECT customer_id, phone_service, multiple_lines, internet_service, online_security, online_backup,
       device_protection, tech_support, streaming_tv, streaming_movies,
       tech_support = 'Yes' AS has_tech_support, online_security = 'Yes' AS has_online_security,
       (online_security = 'Yes')::int + (online_backup = 'Yes')::int
           + (device_protection = 'Yes')::int + (tech_support = 'Yes')::int
           + (streaming_tv = 'Yes')::int + (streaming_movies = 'Yes')::int AS active_addons_count
FROM public.customer_services;
