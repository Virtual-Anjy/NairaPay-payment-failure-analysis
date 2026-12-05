-- 1. Row counts
SELECT COUNT(*) FROM merchants;
-- 2. Date range of the data
SELECT MIN(timestamp), MAX(timestamp) FROM transactions;
-- 3. Status breakdown
SELECT status, COUNT(*) AS n
FROM transactions
GROUP BY status;
-- 4. Failure reasons
SELECT failure_reason, COUNT(*) AS n
FROM transactions
GROUP BY failure_reason
ORDER BY n DESC;
-- ============================================================
-- Q1: Overall Health & Revenue Leakage
-- Business question: How much fee revenue is NairaPay losing
-- to technical failures (not user errors)?
-- Approach: Sum fees on Failed transactions where the reason is
-- Issuer Timeout or Network Error. Exclude Insufficient Funds
-- and Invalid PIN, because those are customer-side problems.
-- Result: (fill this in after running the query)
-- ============================================================
-- Q1: Overall health & revenue leakage
-- GTV = value of successful transactions only.
-- Revenue lost = fees on transactions that failed for technical reasons.
WITH summary AS (
    SELECT
        COUNT(*) AS total_txns,
        SUM(CASE WHEN status = 'Success' THEN 1 ELSE 0 END) AS successful_txns,
        SUM(CASE WHEN status = 'Success' THEN amount_ngn ELSE 0 END) AS gtv_ngn,
        SUM(CASE WHEN status = 'Success' THEN fee_ngn ELSE 0 END) AS fee_revenue_ngn,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failures,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Insufficient Funds', 'Invalid PIN')
                 THEN 1 ELSE 0 END) AS user_failures,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN fee_ngn ELSE 0 END) AS fee_lost_tech_ngn
    FROM transactions
)
SELECT
    total_txns,
    successful_txns,
    ROUND(100.0 * successful_txns / total_txns, 2) AS success_rate_pct,
    gtv_ngn,
    fee_revenue_ngn,
    tech_failures,
    user_failures,
    fee_lost_tech_ngn,
    ROUND(100.0 * fee_lost_tech_ngn / (fee_revenue_ngn + fee_lost_tech_ngn), 2) AS pct_of_potential_fees_lost
FROM summary;

-- ============================================================
-- Q2a: Channel Bottlenecks
-- Business question: Which payment channels fail most often,
-- and how much of that is technical (fixable) vs user error?
-- Approach: Failure rate per channel, ranked with RANK().
-- Result: (fill in after running)
-- ============================================================
WITH channel_stats AS (
    SELECT
        channel,
        COUNT(*) AS total_txns,
        SUM(CASE WHEN status = 'Failed' THEN 1 ELSE 0 END) AS failed_txns,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failed_txns
    FROM transactions
    GROUP BY channel
)
SELECT
    channel,
    total_txns,
    ROUND(100.0 * failed_txns / total_txns, 2) AS failure_rate_pct,
    ROUND(100.0 * tech_failed_txns / total_txns, 2) AS tech_failure_rate_pct,
    RANK() OVER (ORDER BY 1.0 * tech_failed_txns / total_txns DESC) AS tech_failure_rank
FROM channel_stats
ORDER BY tech_failure_rank;
-- ============================================================
-- Q2a: Channel Bottlenecks
-- Business question: Which payment channels fail most often,
-- and how much of that is technical (fixable) vs user error?
-- Approach: Failure rate per channel, ranked with RANK().
-- Result: (fill in after running)
-- ============================================================
WITH channel_stats AS (
    SELECT
        channel,
        COUNT(*) AS total_txns,
        SUM(CASE WHEN status = 'Failed' THEN 1 ELSE 0 END) AS failed_txns,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failed_txns
    FROM transactions
    GROUP BY channel
)
SELECT
    channel,
    total_txns,
    ROUND(100.0 * failed_txns / total_txns, 2) AS failure_rate_pct,
    ROUND(100.0 * tech_failed_txns / total_txns, 2) AS tech_failure_rate_pct,
    RANK() OVER (ORDER BY 1.0 * tech_failed_txns / total_txns DESC) AS tech_failure_rank
FROM channel_stats
ORDER BY tech_failure_rank;
-- ============================================================
-- Q2b: Bank Bottlenecks
-- Business question: Which partner bank integration is dropping
-- the most transactions because of technical failures?
-- Approach: Same as Q2a, grouped by bank_provider.
-- Result: (fill in after running)
-- ============================================================
WITH bank_stats AS (
    SELECT
        bank_provider,
        COUNT(*) AS total_txns,
        SUM(CASE WHEN status = 'Failed' THEN 1 ELSE 0 END) AS failed_txns,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason = 'Issuer Timeout'
                 THEN 1 ELSE 0 END) AS timeouts,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failed_txns
    FROM transactions
    GROUP BY bank_provider
)
SELECT
    bank_provider,
    total_txns,
    ROUND(100.0 * failed_txns / total_txns, 2) AS failure_rate_pct,
    ROUND(100.0 * tech_failed_txns / total_txns, 2) AS tech_failure_rate_pct,
    timeouts,
    RANK() OVER (ORDER BY 1.0 * tech_failed_txns / total_txns DESC) AS tech_failure_rank
FROM bank_stats
ORDER BY tech_failure_rank;
-- ============================================================
-- Q3a: Peak-Hour Stress Test
-- Business question: Do technical failures spike at particular
-- hours or days (e.g. Friday rush)?
-- Approach: Technical failure rate per weekday-hour slot, ranked
-- with RANK(). Slots under 30 transactions are excluded because
-- tiny samples give unreliable rates.
-- Result: (fill in after running)
-- ============================================================
WITH slots AS (
    SELECT
        CAST(strftime('%w', timestamp) AS INTEGER) AS dow_num,
        CASE strftime('%w', timestamp)
            WHEN '0' THEN 'Sun' WHEN '1' THEN 'Mon' WHEN '2' THEN 'Tue'
            WHEN '3' THEN 'Wed' WHEN '4' THEN 'Thu' WHEN '5' THEN 'Fri'
            ELSE 'Sat' END AS day_name,
        CAST(strftime('%H', timestamp) AS INTEGER) AS hour_of_day,
        COUNT(*) AS total_txns,
        SUM(CASE WHEN status = 'Failed'
                  AND failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failed
    FROM transactions
    GROUP BY dow_num, day_name, hour_of_day
)
SELECT
    day_name,
    hour_of_day,
    total_txns,
    ROUND(100.0 * tech_failed / total_txns, 2) AS tech_failure_rate_pct,
    RANK() OVER (ORDER BY 1.0 * tech_failed / total_txns DESC) AS worst_rank
FROM slots
WHERE total_txns >= 150
ORDER BY worst_rank
LIMIT 20;

-- ============================================================
-- Q3b: Salary-Week Effect
-- Business question: Does the 25th-30th put extra stress on
-- the platform?
-- Approach: Compare daily volume and failure rates for the
-- 25th-30th against all other days.
-- Result: (fill in after running)
-- ============================================================
SELECT
    CASE WHEN CAST(strftime('%d', timestamp) AS INTEGER) BETWEEN 25 AND 30
         THEN 'Salary week (25th-30th)' ELSE 'Rest of month' END AS period,
    COUNT(*) AS total_txns,
    ROUND(1.0 * COUNT(*) / COUNT(DISTINCT date(timestamp)), 0) AS avg_txns_per_day,
    ROUND(100.0 * SUM(CASE WHEN status = 'Failed' THEN 1 ELSE 0 END) / COUNT(*), 2) AS failure_rate_pct,
    ROUND(100.0 * SUM(CASE WHEN status = 'Failed'
                            AND failure_reason IN ('Issuer Timeout', 'Network Error')
                           THEN 1 ELSE 0 END) / COUNT(*), 2) AS tech_failure_rate_pct
FROM transactions
GROUP BY period;
-- ============================================================
-- Q3c: Zenith Friday-Evening Timeouts
-- Business question: Is Zenith's timeout problem concentrated
-- in Friday evenings?
-- Approach: Compare Zenith's timeout rate in Fri 17:00-20:59
-- against all other Zenith traffic.
-- Result: (fill in after running)
-- ============================================================
SELECT
    CASE WHEN strftime('%w', timestamp) = '5'
          AND CAST(strftime('%H', timestamp) AS INTEGER) BETWEEN 17 AND 20
         THEN 'Friday 17:00-20:59' ELSE 'All other times' END AS window,
    COUNT(*) AS total_txns,
    SUM(CASE WHEN failure_reason = 'Issuer Timeout' THEN 1 ELSE 0 END) AS timeouts,
    ROUND(100.0 * SUM(CASE WHEN failure_reason = 'Issuer Timeout' THEN 1 ELSE 0 END)
          / COUNT(*), 2) AS timeout_rate_pct
FROM transactions
WHERE bank_provider = 'Zenith'
GROUP BY window;

-- ============================================================
-- Q4: Merchant Churn Risk
-- Business question: Which Enterprise merchants cut their volume
-- sharply after a period of repeated technical failures?
-- Approach: Monthly transactions and technical failures per
-- Enterprise merchant. LAG() fetches the previous month so we can
-- compute month-over-month change. Flag merchants where volume
-- fell more than 40% AND the previous month's technical failure
-- rate was 12% or more. Merchants with under 50 transactions in
-- the previous month are excluded (too small to judge).
-- Result: (fill in after running)
-- ============================================================
WITH monthly AS (
    SELECT
        t.merchant_id,
        strftime('%Y-%m', t.timestamp) AS month,
        COUNT(*) AS txns,
        SUM(CASE WHEN t.status = 'Failed'
                  AND t.failure_reason IN ('Issuer Timeout', 'Network Error')
                 THEN 1 ELSE 0 END) AS tech_failed
    FROM transactions t
    JOIN merchants m ON m.merchant_id = t.merchant_id
    WHERE m.tier = 'Enterprise'
    GROUP BY t.merchant_id, month
),
with_lag AS (
    SELECT
        merchant_id, month, txns, tech_failed,
        LAG(txns) OVER (PARTITION BY merchant_id ORDER BY month) AS prev_txns,
        LAG(tech_failed) OVER (PARTITION BY merchant_id ORDER BY month) AS prev_tech_failed
    FROM monthly
)
SELECT
    w.merchant_id,
    m.business_name,
    w.month,
    w.prev_txns,
    w.txns,
    ROUND(100.0 * (w.txns - w.prev_txns) / w.prev_txns, 1) AS volume_change_pct,
    w.prev_tech_failed,
    ROUND(100.0 * w.prev_tech_failed / w.prev_txns, 1) AS prev_tech_fail_rate_pct
FROM with_lag w
JOIN merchants m ON m.merchant_id = w.merchant_id
WHERE w.prev_txns >= 50
  AND 1.0 * (w.txns - w.prev_txns) / w.prev_txns < -0.40
  AND 1.0 * w.prev_tech_failed / w.prev_txns >= 0.12
ORDER BY volume_change_pct;

-- ============================================================
-- Q5: Support Ticket Impact
-- Business question: Do merchants who experience slow ticket
-- resolution (>24 hours or unresolved) stop transacting more
-- often than merchants who get fast support?
-- Approach: Group merchants by the share of their pre-October
-- tickets that were slow or unresolved. Compare each merchant's
-- November volume against September. Merchants with under 20
-- September transactions are excluded (too small to judge).
-- Result: (fill in after running)
-- ============================================================
WITH ticket_flag AS (
    SELECT merchant_id,
           COUNT(*) AS tickets,
           AVG(CASE WHEN is_resolved = 0 OR resolution_hours > 24
                    THEN 1.0 ELSE 0 END) AS slow_share
    FROM merchant_support_tickets
    WHERE created_at < '2026-10-01'
    GROUP BY merchant_id
),
vol AS (
    SELECT merchant_id,
           SUM(CASE WHEN timestamp >= '2026-09-01' AND timestamp < '2026-10-01'
                    THEN 1 ELSE 0 END) AS sep_txns,
           SUM(CASE WHEN timestamp >= '2026-11-01' THEN 1 ELSE 0 END) AS nov_txns
    FROM transactions
    GROUP BY merchant_id
),
merchant_view AS (
    SELECT m.merchant_id, v.sep_txns, v.nov_txns,
           1.0 * (v.nov_txns - v.sep_txns) / v.sep_txns AS change,
           CASE WHEN tf.merchant_id IS NULL THEN '1. No tickets'
                WHEN tf.slow_share < 0.5 THEN '2. Mostly resolved within 24h'
                ELSE '3. Mostly slow or unresolved' END AS ticket_experience
    FROM merchants m
    JOIN vol v ON v.merchant_id = m.merchant_id
    LEFT JOIN ticket_flag tf ON tf.merchant_id = m.merchant_id
    WHERE v.sep_txns >= 20
)
SELECT ticket_experience,
       COUNT(*) AS merchants,
       ROUND(100.0 * AVG(change), 1) AS avg_volume_change_pct,
       ROUND(100.0 * AVG(CASE WHEN change < -0.40 THEN 1.0 ELSE 0 END), 1)
           AS pct_merchants_dropped_over_40
FROM merchant_view
GROUP BY ticket_experience
ORDER BY ticket_experience;