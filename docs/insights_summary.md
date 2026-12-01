# Información empresarial extraída de la demostración sintética de Telco

PostgreSQL 16.16, semilla 42, 80,000 suscriptores. Estos son resultados de consultas observados a partir de datos sintéticos. Los importes utilizan las unidades monetarias de la demostración. El MRR perdido es la suma de los cargos mensuales facturados por suscriptores cancelados. El modelo no tiene marcas de tiempo de abandono, por lo que se trata de una aproximación de la pérdida de ingresos basada en una instantánea.

|Análisis|Resultado medido|Interpretación|
| --- | --- | --- |
|Q1 · Contrato y antigüedad|Los clientes de mes a mes de 0 a 6 meses registraron 44.77% de abandono (5,336 de 11,920) y perdieron 347,952.53 de MRR, equivalente a 24.54% de la fuga total.|El mayor grupo observado de pérdidas de antigüedad/contratos es un punto de partida útil para la priorización.|
|Q2 · Combinaciones de servicios|La rotación de fibra fue del 33.99% sin soporte técnico frente al 24.90% con soporte. Para la seguridad en línea, las tasas fueron del 33.84% sin y del 25.94% con.|Los grupos de soporte y seguridad se superponen. Estas comparaciones no identifican un efecto causal.|
| Q3 · Posición de precio | El cliente T000002 pagó 92.94 por un contrato de fibra de dos años, 6.64 más que la media del segmento (86.30), y quedó en el percentil 78.39 (cuartil 4). | La comparación con clientes del mismo servicio y contrato controla descriptivamente la mezcla de planes. Los empates comparten percentil y pueden abarcar varios cuartiles. |
| Q4 · Supervivencia según antigüedad | La retención estimada fue 89.89% en el mes 12, 72.90% en el 48 y 40.50% en el 72 (1,161 clientes en riesgo en el mes 72). | Una estimación de tipo Kaplan–Meier toma la antigüedad de quienes abandonaron como tiempo hasta el evento y la de los activos como censura por la derecha. La instantánea sintética no sigue una cohorte longitudinal; la cola depende del grupo que sigue en riesgo. |
| Q5 · Pago automático | Entre 0 y 6 meses de antigüedad, el pago manual registró 45.43% de abandono y 168.45 de cargos históricos medios; el automático, 39.16% y 171.61. | Los cargos históricos aproximan el valor de vida observado (LTV). Los grupos pueden diferir en contrato, servicio y composición de clientes. |
| Q6 · Pareto de ingresos | 11 de 36 segmentos (30.56%) concentraron 81.62% del MRR perdido. La fibra mensual con cheque electrónico lideró con 386,559.21 (27.27% del total) y 46.67% de abandono. | Se incluye el segmento que supera el umbral del 80%. La concentración refleja los factores simulados. |
| Q7 · Servicios adicionales | Con un servicio adicional, la media fue 69.61 al mes y la retención 66.53%; con seis, 94.78 y 87.60%, entre 492 clientes. Sin servicios adicionales, la retención fue 74.39%. | La relación no es monótona y los grupos difieren en acceso a internet. No constituye una estimación causal. |
|Q8 · Puntuación de riesgo|El decil superior contenía 3,678 de 20,848 abandonos (captación del 17.64%), una tasa de abandono del 45.98% frente al 26.06% en general. El decil más bajo tuvo una tasa de abandono del 7.50%|La regla utiliza plan, pago, antigüedad y precio, nunca la etiqueta en su puntuación. Las etiquetas miden la captura después de la clasificación. Debido a que la puntuación y la evaluación utilizan la misma instantánea sintética y factores similares, esta es una demostración en la muestra.|

## Verificaciones cruzadas

- Q1, la fila general Q2 y Q6 conciliaron **1,417,669.72** en MRR perdido total. Q1, Q2 y Q8 conciliaron **20,848 abandonos**.
- Q3 devolvió **80,000 suscriptores únicos** y **5,232,667.54** en cargos mensuales. Q1, Q5, Q7 y Q8 conciliaron cada uno **80,000** clientes en sus grupos.
- Q4 arrojó 73 meses (0–72) y una curva de supervivencia estimada no creciente. Q8 arrojó diez deciles de 8,000 clientes cada uno, con todas las puntuaciones entre 0 y 100.
