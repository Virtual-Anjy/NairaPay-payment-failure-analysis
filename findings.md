# NairaPay: Findings

Simulated data, June to November 2026. Full queries are in `sql/analysis.sql`.

## Q1: Revenue leakage

Technical failures cost NairaPay ₦854,362 in fees over six months, about 8.18% of potential fee revenue. 3,295 transactions failed for technical reasons, versus 2,119 user-caused failures.

## Q2a: Channel bottlenecks

USSD has a technical failure rate of 14.46%, roughly 2.5x POS (5.95%) and Bank Transfer (5.48%). It handles only 12% of transactions but accounts for about a quarter of all technical failures, making it the highest-priority channel to fix.

## Q2b: Bank bottlenecks

Zenith has the highest technical failure rate at 7.84%, driven by Issuer Timeouts: 3.8% of its transactions time out, versus about 2.3-2.6% at other banks (roughly 1.6x higher). OPay has the highest total failure rate (12.22%), but mostly from user errors, so it is not an integration problem.

## Q3a: Peak-hour stress test

Technical failure rates are highest on weekends (17 of the top 20 weekday-hour slots are Saturday or Sunday, 9.6-11.6%), consistent with the weekend USSD problem. Friday 17:00-19:00 also ranks in the top 20 and, because Friday evening is the busiest period (540-760 transactions per hour), it produces the most technical failures in absolute terms: roughly 209 in those three hours. Slots under 150 transactions were excluded because small samples give unreliable rates.

## Q3b: Salary-week effect

Between the 25th and 30th, daily volume jumps 57% (356 vs 227 transactions per day) and the technical failure rate rises from 6.15% to 9.7%. The platform is under most strain exactly when merchants and customers are paid, so capacity should be reinforced during that window.

## Q3c: Zenith Friday-evening timeouts

Zenith's Issuer Timeout rate is 31.42% between 17:00 and 20:59 on Fridays, versus 2.27% at all other times (about 14x higher). This window is only 5.2% of Zenith traffic but causes 43% of its timeouts.

Recommendation: escalate to Zenith's integration team and route Friday-evening traffic through an alternative provider.

## Q4: Merchant churn risk

19 Enterprise merchants cut their volume by 61-86% in October, right after a September in which 12-29% of their transactions failed for technical reasons (the platform average is about 7%). Together they fell from 2,162 transactions in September to 592 in October, a 73% drop. These accounts should go to the account-management team for immediate outreach.

## Q5: Support ticket impact

Merchants whose tickets were mostly slow or unresolved were far more likely to cut volume by over 40% between September and November (40.4% vs 1.5% for merchants with fast resolution). Slow support and technical failures overlap in the same merchants, so both likely contribute to churn; fixing resolution times for at-risk accounts is a low-cost first step.
