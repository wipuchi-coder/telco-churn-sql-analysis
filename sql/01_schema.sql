CREATE TABLE public.customers (
    customer_id varchar PRIMARY KEY,
    gender varchar CHECK (gender IN ('Male', 'Female')),
    senior_citizen int CHECK (senior_citizen IN (0, 1)),
    partner boolean NOT NULL,
    dependents boolean NOT NULL
);
COMMENT ON TABLE public.customers IS 'Demographic attributes for one subscriber.';
COMMENT ON COLUMN public.customers.customer_id IS 'Subscriber identifier.';
COMMENT ON COLUMN public.customers.gender IS 'Recorded gender.';
COMMENT ON COLUMN public.customers.senior_citizen IS 'Source indicator for a senior subscriber.';
COMMENT ON COLUMN public.customers.partner IS 'Whether the subscriber has a partner.';
COMMENT ON COLUMN public.customers.dependents IS 'Whether the subscriber has dependents.';

CREATE TABLE public.contracts (
    contract_id serial PRIMARY KEY,
    customer_id varchar NOT NULL UNIQUE REFERENCES public.customers(customer_id),
    tenure_months int NOT NULL CHECK (tenure_months >= 0),
    contract_type varchar NOT NULL CHECK (contract_type IN ('Month-to-month', 'One year', 'Two year')),
    paperless_billing boolean NOT NULL,
    payment_method varchar NOT NULL CHECK (payment_method IN ('Electronic check', 'Mailed check', 'Bank transfer (automatic)', 'Credit card (automatic)')),
    monthly_charges numeric(8,2) NOT NULL CHECK (monthly_charges >= 0 AND monthly_charges <> 'NaN'::numeric),
    total_charges_raw varchar,
    churn boolean NOT NULL
);
COMMENT ON TABLE public.contracts IS 'One billing and churn snapshot per subscriber.';
COMMENT ON COLUMN public.contracts.contract_id IS 'Generated contract identifier.';
COMMENT ON COLUMN public.contracts.customer_id IS 'Subscriber associated with this contract.';
COMMENT ON COLUMN public.contracts.tenure_months IS 'Elapsed tenure in whole months at snapshot or exit.';
COMMENT ON COLUMN public.contracts.contract_type IS 'Contract commitment term.';
COMMENT ON COLUMN public.contracts.paperless_billing IS 'Whether invoices are paperless.';
COMMENT ON COLUMN public.contracts.payment_method IS 'Billing payment method.';
COMMENT ON COLUMN public.contracts.monthly_charges IS 'Monthly charge in currency units.';
COMMENT ON COLUMN public.contracts.total_charges_raw IS 'Original lifetime billing text, including blank new-account values.';
COMMENT ON COLUMN public.contracts.churn IS 'Whether the subscriber left during the source observation period.';

CREATE TABLE public.customer_services (
    customer_id varchar PRIMARY KEY REFERENCES public.customers(customer_id),
    phone_service varchar NOT NULL CHECK (phone_service IN ('Yes', 'No')),
    multiple_lines varchar NOT NULL CHECK (multiple_lines IN ('Yes', 'No', 'No phone service')),
    internet_service varchar NOT NULL CHECK (internet_service IN ('DSL', 'Fiber optic', 'No')),
    online_security varchar NOT NULL CHECK (online_security IN ('Yes', 'No', 'No internet service')),
    online_backup varchar NOT NULL CHECK (online_backup IN ('Yes', 'No', 'No internet service')),
    device_protection varchar NOT NULL CHECK (device_protection IN ('Yes', 'No', 'No internet service')),
    tech_support varchar NOT NULL CHECK (tech_support IN ('Yes', 'No', 'No internet service')),
    streaming_tv varchar NOT NULL CHECK (streaming_tv IN ('Yes', 'No', 'No internet service')),
    streaming_movies varchar NOT NULL CHECK (streaming_movies IN ('Yes', 'No', 'No internet service'))
);
COMMENT ON TABLE public.customer_services IS 'Base services and add-ons for one subscriber.';
COMMENT ON COLUMN public.customer_services.customer_id IS 'Subscriber associated with this bundle.';
COMMENT ON COLUMN public.customer_services.phone_service IS 'Whether phone service is active.';
COMMENT ON COLUMN public.customer_services.multiple_lines IS 'Additional phone lines, or not applicable without phone service.';
COMMENT ON COLUMN public.customer_services.internet_service IS 'Internet technology or absence of internet service.';
COMMENT ON COLUMN public.customer_services.online_security IS 'Online security subscription, or not applicable without internet service.';
COMMENT ON COLUMN public.customer_services.online_backup IS 'Online backup subscription, or not applicable without internet service.';
COMMENT ON COLUMN public.customer_services.device_protection IS 'Device protection subscription, or not applicable without internet service.';
COMMENT ON COLUMN public.customer_services.tech_support IS 'Technical support subscription, or not applicable without internet service.';
COMMENT ON COLUMN public.customer_services.streaming_tv IS 'TV streaming subscription, or not applicable without internet service.';
COMMENT ON COLUMN public.customer_services.streaming_movies IS 'Movie streaming subscription, or not applicable without internet service.';
