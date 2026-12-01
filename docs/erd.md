# Modelo relacional de origen

```mermaid
erDiagram
    customers ||..o| contracts : "holds"
    customers ||--o| customer_services : "subscribes"
    customers {
        varchar customer_id PK
        varchar gender
        int senior_citizen
        boolean partner
        boolean dependents
    }
    contracts {
        serial contract_id PK
        varchar customer_id FK, UK
        int tenure_months
        varchar contract_type
        boolean paperless_billing
        varchar payment_method
        numeric monthly_charges "numeric(8,2)"
        varchar total_charges_raw
        boolean churn
    }
    customer_services {
        varchar customer_id PK, FK
        varchar phone_service
        varchar multiple_lines
        varchar internet_service
        varchar online_security
        varchar online_backup
        varchar device_protection
        varchar tech_support
        varchar streaming_tv
        varchar streaming_movies
    }
```

Un suscriptor tiene como máximo un contrato y una instantánea del servicio. El cargador proporciona ambos para cada suscriptor en la demostración.
