CREATE TEMP VIEW dimensional_checks AS
WITH joined AS (
    SELECT f.*, c.customer_id IS NULL OR p.contract_plan_key IS NULL OR s.service_bundle_key IS NULL AS orphan
    FROM public.fact_customer_churn AS f
    LEFT JOIN public.dim_customer AS c USING (customer_id)
    LEFT JOIN public.dim_contract_plan AS p USING (contract_plan_key)
    LEFT JOIN public.dim_service_bundle AS s USING (service_bundle_key)
),
control AS (
    SELECT sum(monthly_charges) AS mrr, sum(monthly_charges) FILTER (WHERE churn) AS lost
    FROM public.stg_contracts
)
SELECT 'fact rows' AS metric, count(*)::numeric AS actual, 80000::numeric AS expected FROM public.fact_customer_churn
UNION ALL SELECT 'joined rows', count(*), 80000 FROM joined
UNION ALL SELECT 'duplicate customer keys', count(*) - count(DISTINCT customer_id), 0 FROM joined
UNION ALL SELECT 'missing dimensions', count(*) FILTER (WHERE orphan), 0 FROM joined
UNION ALL SELECT 'monthly charges', sum(monthly_charges), (SELECT mrr FROM control) FROM joined
UNION ALL SELECT 'lost MRR', sum(lost_mrr), (SELECT lost FROM control) FROM joined;
TABLE dimensional_checks;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM dimensional_checks WHERE actual IS DISTINCT FROM expected) THEN
        RAISE EXCEPTION 'Dimensional reconciliation failed';
    END IF;
END
$$;
