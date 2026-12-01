> 🌐 **Idioma / Language:** [🇪🇸 Español](README.md) | [🇺🇸 English](README.en.md)

# Análisis de abandono de clientes y pérdida de ingresos en telecomunicaciones

Un proyecto de portafolio en PostgreSQL 16 inspirado en el conjunto de datos Telco Customer Churn de IBM. Identifica dónde se concentra la pérdida de suscriptores, la traduce en una métrica de exposición de ingresos mensual y evalúa una puntuación de riesgo transparente. La demostración generada con la semilla 42 contiene 80,000 suscriptores sintéticos. Los resultados describen la simulación.

## Problema de negocio y arquitectura de datos

Los equipos de retención de telecomunicaciones deben decidir qué segmentos de contratos, facturación y servicios merecen investigación. El cargador Python envía un CSV plano de telecomunicaciones o una simulación reproducible en tres tablas relacionales usando PostgreSQL COPY en una transacción. La capa de preparación estandariza los cargos históricos, agrupa la antigüedad y cuenta con seis complementos de Internet. La capa de análisis expone una fila de hechos por suscriptor.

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

El diagrama muestra claves lógicas de vistas. PostgreSQL aplica claves primarias y foráneas en las [tablas relacionales](docs/erd.md). Las claves de plan y paquete se derivan de combinaciones de atributos restringidos y permanecen estables entre cargas. El MRR perdido suma el último cargo mensual de suscriptores que abandonaron el servicio. Mide la exposición en una instantánea, ya que la fuente no tiene marcas de tiempo de eventos. Los cargos totales miden la facturación histórica y sirven como una aproximación del valor de vida observado (LTV).

## Reconciliación

|Control|Resultado PostgreSQL|
| --- | ---: |
|Clientes/contratos/instantáneas de servicios| 80,000 / 80,000 / 80,000 |
|Totales de cuentas nuevas en blanco convertidos a cero| 400 |
|Totales limpios nulos| 0 |
|Filas de hechos antes y después de unir todas las dimensiones| 80,000 / 80,000 |
|Suscriptores duplicados o claves de dimensión faltantes| 0 |
| Cargos mensuales en preparación y modelo estrella | 5,232,667.54 en ambos |
| MRR perdido en preparación y modelo estrella | 1,417,669.72 en ambos |
| Suscriptores que abandonaron el servicio | 20,848 (26.06%) |

Las [verificaciones de carga](sql/checks/02_mock_counts.sql) y las [verificaciones dimensionales](sql/checks/03_reconciliation.sql) generan un error en los controles fallidos.

## Hallazgos clave

|Análisis|Resultado de los datos sintéticos|
| --- | --- |
| Q1 · Pérdida de ingresos | Los clientes con contrato mensual y 0–6 meses de antigüedad registraron 44.77% de abandono y aportaron 24.54% del MRR perdido. |
|Q2 · Combinaciones de servicios|Los clientes de fibra sin soporte técnico tuvieron un 33.99% de abandono frente al 24.90% con soporte.|
|Q3 · Precios relativos|El suscriptor T000002 pagó 92.94 por un contrato de fibra a dos años, 6.64 por encima de la media de sus pares, en el percentil 78.39|
|Q4 · Estimación de supervivencia|La retención estimada fue del 89.89% al mes 12 y del 40.50% al mes 72.|
| Q5 · Pago automático | Entre 0 y 6 meses de antigüedad, el abandono fue 39.16% con pago automático frente a 45.43% con pago manual. |
| Q6 · Pareto | 11 de 36 segmentos concentraron 81.62% del MRR perdido. Solo la fibra con contrato mensual y cheque electrónico representó 27.27%. |
| Q7 · Servicios adicionales | Con un servicio adicional, la media mensual fue 69.61 y la retención 66.53%; con seis, 94.78 y 87.60%, respectivamente. |
| Q8 · Puntuación de riesgo | El decil superior incluyó 3,678 de los 20,848 clientes que abandonaron (17.64%) y tuvo una tasa de abandono del 45.98%. |

El [resumen ejecutivo](docs/insights_summary.md) proporciona recuentos de muestra y advertencias. La estimación de supervivencia se basa en la antigüedad registrada como tiempo de rotación o censura. La regla de riesgo utiliza cada entrada antes de consultar la etiqueta y su rendimiento informado está dentro de la muestra. Las comparaciones de precios, servicios y pagos son descriptivas.

## Ajuste de rendimiento SQL

Una evaluación de las ocho consultas identificó a Q3, Q8 y Q6 como las de mayor costo de ejecución. El benchmark emparejado utilizó un calentamiento y tres ejecuciones medidas por fase en PostgreSQL 16.16. Los tiempos a continuación son medianas.

|Consulta|Base|Consulta original + índices|Consulta reescrita + índices|Reducción frente al valor inicial|
| --- | ---: | ---: | ---: | ---: |
|Q3 · Posición de precio| 1,446.273 ms | 1,672.988 ms | 402.753 ms | 72.15% |
|Q6 · Ingresos Pareto| 488.981 ms | 526.956 ms | 63.095 ms | 87.10% |
|Q8 · Puntuación de abandono| 1,493.173 ms | 1,510.460 ms | 237.199 ms | 84.11% |

Las reescrituras unen contratos y atributos de servicio una vez en la clave del cliente, eliminando uniones repetidas en estrella y cálculos de claves. Las consultas amplias retuvieron escaneos secuenciales de ambas tablas base; Agregar índices por sí solo no proporcionó una aceleración. Q6 eliminó la E/S temporal, mientras que Q3 y Q8 la redujeron. Las lecturas compartidas de referencia principales fueron cero en un caché precalentada. Una consulta de abandono selectiva separada utilizó el índice de cobertura parcial con cero accesos a la tabla. El [script de referencia](sql/05_performance.sql) registra los recuentos de búfer reales y confirma resultados iguales utilizando `EXCEPT ALL` bidireccional. Ejecútelo en la demostración local; recrea los dos índices que posee.

## Inicio rápido (3 comandos)

Utilice Docker Compose v2 y Python 3 con venv en Linux, macOS o WSL. Ejecútelo desde la raíz del repositorio con un volumen de proyecto local nuevo.

```sh
docker compose up -d --wait
sh scripts/bootstrap.sh
docker compose exec -T db psql -X -U telco -d telco -v ON_ERROR_STOP=1 -f - < sql/04_business_queries.sql
```

Bootstrap instala psycopg, aplica el esquema, carga el conjunto de datos simulado predeterminado y crea vistas de preparación y análisis. PostgreSQL escucha en `127.0.0.1:5434`. Exporte `POSTGRES_PORT` y `POSTGRES_PASSWORD` antes de iniciar Compose si cambia los valores predeterminados. `docker compose down` detiene el servicio y conserva el volumen nombrado.

Para ejecutar los controles de demostración y el benchmark:

```sh
for file in sql/checks/02_mock_counts.sql sql/checks/03_reconciliation.sql sql/05_performance.sql; do
  docker compose exec -T db psql -X -U telco -d telco -v ON_ERROR_STOP=1 -f - < "$file" || break
done
```

Para cargar datos reales, utilice una base de datos nueva con el esquema base e instale `requirements.txt`. Coloque el UTF-8 CSV de estilo IBM en `data/raw/` y ejecute `python scripts/load_data.py --csv`, o pase una ruta explícita usando `--csv PATH`. El cargador conserva los valores vacíos de cargos totales originales y rechaza importes no vacíos inválidos o fuera de rango. Si se inserta texto no válido que no esté en blanco directamente en la base de datos, la preparación devuelve NULL para esa fila en lugar de fallar o tratarla como cero. Aplique los scripts de preparación y dimensiones después de la importación. Utilice `DATABASE_URL` para anular la conexión. Los datos originales están excluidos de Git.
