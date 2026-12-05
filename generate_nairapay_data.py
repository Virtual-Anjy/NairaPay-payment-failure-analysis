"""
NairaPay synthetic dataset generator
------------------------------------
Creates a SQLite database (nairapay.db) plus CSV exports with 3 tables:
  merchants, transactions, merchant_support_tickets

Planted patterns (so your SQL analysis has real findings to uncover):
  1. USSD fails ~35% of the time on weekends (mostly Network Error)
  2. Zenith has Issuer Timeouts spiking on Fridays 17:00-20:59
  3. Salary week (25th-30th): higher volume and higher failure rate
  4. ~20 Enterprise merchants suffer repeated technical failures, then their
     volume collapses after CHURN_DATE (churn-risk story)
  5. Churn-risk merchants raise more tickets, resolved much more slowly

Note on fee_ngn: it is the fee the transaction WOULD earn. Realised revenue
= fee_ngn where status = 'Success'. Revenue lost to tech errors = fee_ngn on
Failed rows with failure_reason IN ('Issuer Timeout', 'Network Error').

Requirements: pip install numpy pandas
Run:          python generate_nairapay_data.py
"""
import sqlite3
import numpy as np
import pandas as pd

SEED = 42
N_MERCHANTS = 500
N_TRANSACTIONS = 50_000
N_TICKETS = 2_000
START = pd.Timestamp("2026-06-01")
END = pd.Timestamp("2026-11-30")
CHURN_DATE = pd.Timestamp("2026-10-01")   # volume collapse for at-risk merchants
N_CHURNERS = 20

rng = np.random.default_rng(SEED)

# ---------------------------------------------------------------- merchants
industries = ["Retail", "Logistics", "Food", "Betting", "Healthcare"]
states = ["Lagos", "Abuja", "Rivers", "Oyo", "Kano"]
name_a = ["Bright", "Prime", "Royal", "Swift", "Golden", "Unity", "Ade", "Chuks",
          "Zion", "Kings", "Naija", "Eko", "Sapphire", "Grace", "Alpha", "Delta"]
name_b = {"Retail": ["Stores", "Mart", "Fashion", "Supermarket"],
          "Logistics": ["Logistics", "Freight", "Movers", "Express"],
          "Food": ["Kitchen", "Foods", "Restaurant", "Bakery"],
          "Betting": ["Bet", "Sports", "Games", "Lottery"],
          "Healthcare": ["Pharmacy", "Clinic", "Diagnostics", "Health"]}

m_industry = rng.choice(industries, N_MERCHANTS, p=[0.35, 0.15, 0.25, 0.10, 0.15])
m_state = rng.choice(states, N_MERCHANTS, p=[0.40, 0.20, 0.15, 0.13, 0.12])
m_tier = rng.choice(["SME", "Enterprise"], N_MERCHANTS, p=[0.85, 0.15])
m_names = [f"{rng.choice(name_a)} {rng.choice(name_b[i])} {k:03d}"
           for k, i in enumerate(m_industry)]
onboard = START - pd.to_timedelta(rng.integers(30, 1100, N_MERCHANTS), unit="D")

merchants = pd.DataFrame({
    "merchant_id": [f"M{str(i + 1).zfill(4)}" for i in range(N_MERCHANTS)],
    "business_name": m_names,
    "industry": m_industry,
    "state": m_state,
    "onboarding_date": onboard.date,
    "tier": m_tier,
})

# Merchant activity weights: Enterprise merchants transact far more
weight = rng.pareto(1.8, N_MERCHANTS) + 1
weight[m_tier == "Enterprise"] *= 6
ent_idx = np.where(m_tier == "Enterprise")[0]
top_ent = ent_idx[np.argsort(-weight[ent_idx])][:N_CHURNERS]
is_churner = np.zeros(N_MERCHANTS, dtype=bool)
is_churner[top_ent] = True
p_merchant = weight / weight.sum()

# ------------------------------------------------------------ transactions
days = pd.date_range(START, END, freq="D")
day_w = np.ones(len(days))
day_w *= np.linspace(0.85, 1.25, len(days))                 # volume growth
day_w *= np.where(days.dayofweek == 4, 1.35, 1.0)           # Friday rush
day_w *= np.where(days.dayofweek >= 5, 0.80, 1.0)           # quieter weekends
day_w *= np.where((days.day >= 25) & (days.day <= 30), 1.50, 1.0)  # salary week
day_w /= day_w.sum()

hour_w = np.array([1, 1, 1, 1, 1, 2, 3, 5, 7, 8, 8, 9, 10, 9, 8, 8, 9, 11,
                   11, 9, 6, 4, 2, 1], dtype=float)
hour_w /= hour_w.sum()

n = N_TRANSACTIONS
d = rng.choice(days, n, p=day_w)
h = rng.choice(24, n, p=hour_w)
ts = (pd.to_datetime(d) + pd.to_timedelta(h, unit="h")
      + pd.to_timedelta(rng.integers(0, 3600, n), unit="s"))

mi = rng.choice(N_MERCHANTS, n, p=p_merchant)

# Churn-risk merchants: volume collapses after CHURN_DATE (drop ~75% of rows)
drop = is_churner[mi] & (ts >= CHURN_DATE) & (rng.random(n) < 0.75)
ts, mi, h = ts[~drop], mi[~drop], h[~drop]
n = len(ts)

channel = rng.choice(["POS", "Bank Transfer", "Card", "USSD"], n,
                     p=[0.38, 0.30, 0.20, 0.12])
bank = rng.choice(["GTBank", "Access", "Zenith", "UBA", "OPay"], n,
                  p=[0.26, 0.22, 0.18, 0.16, 0.18])
dow = ts.dayofweek.to_numpy()
dom = ts.day.to_numpy()

# Probability of a technical failure
base_tech = pd.Series(channel).map(
    {"POS": 0.04, "Bank Transfer": 0.03, "Card": 0.05, "USSD": 0.06}).to_numpy()
ussd_weekend = (channel == "USSD") & (dow >= 5)
zenith_spike = (bank == "Zenith") & (dow == 4) & (h >= 17) & (h <= 20)
salary_week = (dom >= 25) & (dom <= 30)
churn_pain = (is_churner[mi] & (ts >= CHURN_DATE - pd.Timedelta(days=45))
              & (ts < CHURN_DATE))

p_tech = base_tech.copy()
p_tech[ussd_weekend] = 0.30
p_tech = p_tech + np.where(zenith_spike, 0.25, 0) \
                + np.where(salary_week, 0.03, 0) \
                + np.where(churn_pain, 0.15, 0)
p_user = np.where(salary_week, 0.03, 0.05)

u = rng.random(n)
is_tech = u < p_tech
is_user = (~is_tech) & (u < p_tech + p_user)
is_pending = (~is_tech) & (~is_user) & (rng.random(n) < 0.01)

status = np.where(is_tech | is_user, "Failed",
                  np.where(is_pending, "Pending", "Success"))

# Failure reasons
reason = np.full(n, None, dtype=object)
tech_type = np.where(rng.random(n) < 0.5, "Issuer Timeout", "Network Error")
tech_type[ussd_weekend | churn_pain] = "Network Error"
tech_type[zenith_spike] = "Issuer Timeout"
reason[is_tech] = tech_type[is_tech]
user_type = np.where(rng.random(n) < 0.6, "Insufficient Funds", "Invalid PIN")
user_type[channel == "Bank Transfer"] = "Insufficient Funds"  # no PIN on transfers
reason[is_user] = user_type[is_user]

# Amounts and fees
ind_mult = pd.Series(m_industry[mi]).map(
    {"Retail": 1.0, "Logistics": 2.2, "Food": 0.6, "Betting": 1.3,
     "Healthcare": 1.5}).to_numpy()
tier_mult = np.where(m_tier[mi] == "Enterprise", 2.0, 1.0)
amount = np.round(rng.lognormal(9.0, 1.0, n) * ind_mult * tier_mult / 50) * 50
amount = np.clip(amount, 200, 5_000_000)

fee = np.select(
    [np.isin(channel, ["POS", "Card"]), channel == "Bank Transfer", channel == "USSD"],
    [np.minimum(amount * 0.015, 2000), np.full(n, 50.0), np.minimum(amount * 0.01, 500)])
fee = np.round(fee, 2)

transactions = pd.DataFrame({
    "transaction_id": [f"T{str(i + 1).zfill(7)}" for i in range(n)],
    "merchant_id": merchants["merchant_id"].to_numpy()[mi],
    "timestamp": ts.strftime("%Y-%m-%d %H:%M:%S"),
    "channel": channel,
    "bank_provider": bank,
    "amount_ngn": amount,
    "fee_ngn": fee,
    "status": status,
    "failure_reason": reason,
}).sort_values("timestamp").reset_index(drop=True)

# ------------------------------------------------------------------ tickets
t_w = np.where(is_churner, 4.0, 1.0) * (weight ** 0.5)
t_w /= t_w.sum()
ti = rng.choice(N_MERCHANTS, N_TICKETS, p=t_w)
t_created = START + pd.to_timedelta(rng.integers(0, (END - START).days * 24, N_TICKETS), unit="h")
res_hours = np.where(is_churner[ti], rng.exponential(40, N_TICKETS),
                     rng.exponential(16, N_TICKETS)).round(1)
resolved = rng.random(N_TICKETS) < np.where(is_churner[ti], 0.75, 0.93)

tickets = pd.DataFrame({
    "ticket_id": [f"TK{str(i + 1).zfill(5)}" for i in range(N_TICKETS)],
    "merchant_id": merchants["merchant_id"].to_numpy()[ti],
    "created_at": t_created.strftime("%Y-%m-%d %H:%M:%S"),
    "issue_category": rng.choice(
        ["Failed Transaction", "Settlement Delay", "Chargeback", "POS Fault",
         "Fee Dispute", "Account Access"], N_TICKETS,
        p=[0.34, 0.22, 0.10, 0.14, 0.12, 0.08]),
    "resolution_hours": np.where(resolved, res_hours, np.nan),
    "is_resolved": resolved.astype(int),
}).sort_values("created_at").reset_index(drop=True)

# ------------------------------------------------------------------- output
con = sqlite3.connect("nairapay.db")
merchants.to_sql("merchants", con, if_exists="replace", index=False)
transactions.to_sql("transactions", con, if_exists="replace", index=False)
tickets.to_sql("merchant_support_tickets", con, if_exists="replace", index=False)
con.execute("CREATE INDEX IF NOT EXISTS ix_tx_merchant ON transactions(merchant_id)")
con.execute("CREATE INDEX IF NOT EXISTS ix_tk_merchant ON merchant_support_tickets(merchant_id)")
con.commit()
con.close()

merchants.to_csv("merchants.csv", index=False)
transactions.to_csv("transactions.csv", index=False)
tickets.to_csv("merchant_support_tickets.csv", index=False)

# Quick sanity summary
tx = transactions
print(f"merchants: {len(merchants)} | transactions: {len(tx)} | tickets: {len(tickets)}")
print(f"overall success rate: {(tx.status == 'Success').mean():.1%}")
wk = pd.to_datetime(tx.timestamp).dt.dayofweek >= 5
ussd = tx.channel == "USSD"
print(f"USSD failure rate weekend: {(tx[ussd & wk].status == 'Failed').mean():.1%} | "
      f"weekday: {(tx[ussd & ~wk].status == 'Failed').mean():.1%}")
lost = tx[(tx.status == "Failed") & tx.failure_reason.isin(["Issuer Timeout", "Network Error"])]
print(f"fee revenue lost to technical failures: NGN {lost.fee_ngn.sum():,.0f}")
