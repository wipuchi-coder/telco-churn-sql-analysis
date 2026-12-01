# Business insights from the synthetic Telco demo

PostgreSQL 16.16, seed 42, 80,000 subscribers. These are observed query outputs from synthetic data. Amounts use the demo's currency units. Lost MRR is the sum of billed monthly charges for churned subscribers. The model has no churn timestamps, so this is a snapshot proxy for revenue leakage.

| Analysis | Measured result | Interpretation |
| --- | --- | --- |
| Q1 · Contract and tenure | Month-to-month customers at 0–6 months had 44.77% churn (5,336 of 11,920) and lost 347,952.53 in MRR, 24.54% of total leakage. | The largest observed tenure/contract loss group is a useful starting point for prioritization. |
| Q2 · Service combinations | Fiber churn was 33.99% without technical support versus 24.90% with support. For online security the rates were 33.84% without and 25.94% with. | Support and security slices overlap. These comparisons do not identify a causal effect. |
| Q3 · Price position | Subscriber T000002 paid 92.94 on a two-year fiber contract, 6.64 above the 86.30 segment mean, at the 78.39th percentile (quartile 4). | Rank within internet/contract peers controls for plan mix descriptively. Ties share their percentile and may span quartiles. |
| Q4 · Tenure survival | Estimated retention was 89.89% at month 12, 72.90% at month 48 and 40.50% at month 72 (1,161 at risk at month 72). | A Kaplan–Meier-style estimate treats recorded churn tenure as an event and active tenure as right-censoring. The synthetic snapshot is not a longitudinal cohort; the tail is sensitive to its risk set. |
| Q5 · Autopay | At 0–6 months, manual pay showed 45.43% churn and average historical charges of 168.45; autopay showed 39.16% churn and 171.61. | Historical charges proxy observed LTV. Contract, service and customer mix can differ even within tenure bands. |
| Q6 · Revenue Pareto | 11 of 36 segments (30.56%) contributed 81.62% of lost MRR. Month-to-month fiber with electronic checks led with 386,559.21 (27.27% of the total) and 46.67% churn. | The segment that crosses 80% is included. Concentration reflects the simulated drivers. |
| Q7 · Add-ons | Subscribers with one add-on averaged 69.61 per month and 66.53% retained; six add-ons averaged 94.78 and 87.60% retained, with 492 customers. The zero-add-on group retained 74.39%. | The pattern starts non-monotonically and the groups differ in internet availability. It is not a causal elasticity estimate. |
| Q8 · Risk scoring | The top decile contained 3,678 of 20,848 churners (17.64% capture), a 45.98% churn rate versus 26.06% overall. The lowest decile had 7.50% churn. | The rule uses plan, payment, tenure and price, never the label in its score. Labels measure capture after ranking. Because scoring and evaluation use the same synthetic snapshot and similar drivers, this is an in-sample demonstration. |

## Cross-checks

- Q1, the Q2 overall row and Q6 reconciled **1,417,669.72** in total lost MRR. Q1, Q2 and Q8 reconciled **20,848 churners**.
- Q3 returned **80,000 unique subscribers** and **5,232,667.54** in monthly charges. Q1, Q5, Q7 and Q8 each reconciled **80,000** customers across their groups.
- Q4 returned 73 months (0–72) and a non-increasing estimated survival curve. Q8 returned ten deciles of 8,000 customers each, with all scores between 0 and 100.
