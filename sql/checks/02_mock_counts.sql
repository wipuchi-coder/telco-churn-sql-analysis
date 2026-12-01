CREATE TEMP VIEW load_control AS
SELECT 'customers' AS metric, count(*) AS actual, 80000 AS expected FROM public.stg_customers
UNION ALL SELECT 'contracts', count(*), 80000 FROM public.stg_contracts
UNION ALL SELECT 'customer_services', count(*), 80000 FROM public.stg_customer_services
UNION ALL SELECT 'null clean totals', count(*), 0 FROM public.stg_contracts WHERE total_charges IS NULL
UNION ALL SELECT 'new customers with blank raw and zero clean total', count(*), 400
    FROM public.contracts AS raw JOIN public.stg_contracts AS clean USING (customer_id)
    WHERE raw.tenure_months = 0 AND raw.total_charges_raw = ' ' AND clean.total_charges = 0;
TABLE load_control;
SELECT count(*) FILTER (WHERE churn) AS churned,
       round(100 * avg(churn::int), 2) AS churn_pct,
       round(100 * avg(c.churn::int) FILTER (WHERE c.contract_type = 'Month-to-month'
            AND c.payment_method = 'Electronic check' AND s.internet_service = 'Fiber optic'), 2) AS hotspot_pct
FROM public.stg_contracts AS c JOIN public.stg_customer_services AS s USING (customer_id);
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM load_control WHERE actual <> expected)
       OR (SELECT avg(churn::int) FROM public.stg_contracts) NOT BETWEEN 0.24 AND 0.28
       OR (SELECT avg(c.churn::int) FROM public.stg_contracts c JOIN public.stg_customer_services s USING (customer_id)
           WHERE c.contract_type = 'Month-to-month' AND c.payment_method = 'Electronic check'
             AND s.internet_service = 'Fiber optic') <= (SELECT avg(churn::int) FROM public.stg_contracts) THEN
        RAISE EXCEPTION 'Synthetic load validation failed';
    END IF;
END
$$;
