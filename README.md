# Summit Rx Analytics

An analytics engineering project for a **health plan's pharmacy benefit**: raw PBM claims, enrollment files and drug reference data → **Snowflake** → **dbt** → tested models for pharmacy cost (PMPM), GLP-1 trend, prior-authorization friction, and **CMS Star Ratings medication adherence (PDC)**.

Summit Health Plan is a fictional regional insurer with ~4,000 members across two commercial plans and a Medicare Advantage Part D plan, and ~73,000 pharmacy claim transactions from Jan 2024 to Nov 2026. All data is synthetic, and the generator builds in the problems real payer data has.

**[📖 Browse the dbt docs & lineage graph](https://vintagege3k.github.io/dbt-snowflake-analytics/)**

---

## Business questions this answers

| Question | Who asks | Model |
|---|---|---|
| What is our pharmacy cost per member per month, by plan? | Finance, actuarial | `fct_plan_monthly_pmpm` |
| How fast is GLP-1 spend growing? | Pharmacy director | `fct_therapeutic_class_monthly` |
| Did the July 2025 GLP-1 prior-auth requirement work, and how many members abandoned therapy? | Clinical pharmacy, UM | `fct_claim_rejections` |
| What share of members are adherent to statins, RAS antagonists and diabetes meds? | Medicare Stars / quality | `fct_adherence_measure_rates` |
| Which members are non-adherent and need outreach? | Care management | `fct_medication_adherence` |
| How much did we pay after members' coverage ended? | Payment integrity | `fct_pharmacy_claims.is_paid_outside_eligibility` |

### What the data shows

- **GLP-1 plan paid PMPM grew from ~$1 (H1 2024) to ~$52 (H2 2026)**, the fastest-growing cost line by far, despite the prior-auth requirement on commercial plans.
- **Generic dispensing rate is ~91%**, in line with industry benchmarks.
- **Adherence rates are 61-77%** depending on plan and measure, with Medicare members more adherent than commercial ones.
- **~30% of new commercial GLP-1 starts rejected for prior auth were never filled** within 30 days.

## Architecture

```mermaid
flowchart LR
    subgraph Sources
        E[(Enrollment system<br/>members, eligibility)]
        P[(PBM<br/>claims, pharmacies,<br/>formulary)]
        D[(Drug reference<br/>NDC file)]
    end
    subgraph RAW["Snowflake: RAW"]
        R[enrollment.* / pbm.* / drug_reference.*]
    end
    subgraph ANALYTICS["Snowflake: ANALYTICS (dbt)"]
        S[staging] --> I[intermediate]
        I --> C[core<br/>claims, members,<br/>eligibility, member months]
        C --> F[finance<br/>PMPM, class trend]
        C --> Q[quality<br/>PDC adherence]
    end
    E & P & D --> R --> S
    F & Q --> BI[Dashboards]
```

| Layer | Contents |
|---|---|
| **staging** | One model per source table: dedup, NDC normalisation, date and money parsing, status mapping |
| **intermediate** | Eligibility gaps-and-islands merge; claims netted against reversals |
| **marts/core** | `fct_pharmacy_claims` (incremental), `fct_eligibility_spans`, `fct_member_months`, `fct_claim_rejections`, `dim_members`, `dim_drugs`, `dim_pharmacies`, `dim_date` |
| **marts/finance** | `fct_plan_monthly_pmpm`, `fct_therapeutic_class_monthly` |
| **marts/quality** | `fct_medication_adherence`, `fct_adherence_measure_rates` |
| **seeds** | Plans, NCPDP reject codes, CMS adherence measure mapping |

## Healthcare data problems solved

| Problem | Solution |
|---|---|
| **NDCs in 4 formats** (11-digit, 5-4-2, 10-digit 4-4-2/5-3-2/5-4-1, leading zeros lost in Excel) | `normalize_ndc` macro pads each hyphenated segment to 5-4-2. A relationships test to the drug reference proves every claim NDC resolves; a unit test covers every format |
| **Reversals arrive weeks after the claim** | `int_claims__net_of_reversals` nets them out. `fct_pharmacy_claims` is incremental on *latest activity* (not fill date) with a 30-day lookback, so a late reversal updates the original row in place |
| **Enrollment records split by admin changes, overlapping, or repeated** | Gaps-and-islands merge into continuous spans; custom `no_overlapping_spans` test protects member months from double counting |
| **Open-ended coverage sent as NULL or 9999-12-31** | Standardised to 9999-12-31 so range joins work |
| **Formulary changes over time** | Point-in-time join on fill date picks the tier in force that day |
| **Retroactive terminations** | Claims paid outside coverage are flagged (warn-level test), not silently dropped, because they're recoverable money |
| **Mixed date formats, YYYYMMDD NCPDP dates, "$1,234.50" amounts** | `adapter.dispatch` macros with Snowflake and DuckDB implementations; `parse_money` macro |
| **"Reversed" and "Rejected" both start with R** | Explicit status mapping. A data test caught the first-letter shortcut during development |
| **PHI (names, dates of birth)** | Columns tagged `contains_phi` in YAML; a post-hook applies Snowflake masking policies on every prod build. Only `PHI_READER` sees real values |

## Key metrics, defined

- **Member months**: a member counts for a month if covered on its first day. The denominator for all PMPM metrics.
- **PMPM**: net plan paid ÷ member months.
- **Adjusted scripts**: 90-day fills count as 3, so mail-order and retail utilization are comparable.
- **Generic dispensing rate**: generic scripts ÷ all net scripts.
- **PDC (Proportion of Days Covered)**: distinct days with medication on hand ÷ days from first fill to year end (or coverage end). The basis of the CMS Part D Star Ratings adherence measures:
  - denominator: 2+ fills on different dates, first fill ≥ 91 days before period end
  - adherent: PDC ≥ 0.8
  - PDC-DR excludes insulin users
  - *Simplifications:* no shifting of overlapping same-drug fills, no hospice/ESRD exclusions (data not available). Both are documented in the model.

## Testing

**105 nodes on every build: 81 data tests and 2 unit tests.**

- **Reconciliation tests** (singular):
  - `assert_claims_reconcile_to_pbm_ledger`: net plan paid in the fact equals the sum of every PBM paid and reversal transaction, to the cent
  - `assert_pmpm_reconciles_to_claims`: the PMPM report accounts for every dollar of covered claims
- **Custom generic tests**: `no_overlapping_spans`, `expression_is_true` (column and model level), `non_negative`, `unique_combination`
- **Unit tests**: gaps-and-islands merging (contiguous, overlapping, gap and plan-change cases); NDC normalisation across all six input shapes
- **Source freshness** on every feed

**Proving the tests work.** I corrupted the raw data four ways:

| Corruption | Caught by |
|---|---|
| Overlapping coverage on two plans | `no_overlapping_spans` |
| An NDC not in the drug reference | relationships test on `ndc11` |
| The same claim reversed twice | ledger reconciliation |
| A reversal arriving after the claim was loaded | incremental run flipped the claim to reversed, $774.89 → $0 |

## Running it

**Locally, no accounts needed (2 minutes):**
```bash
python -m venv .venv && source .venv/bin/activate
pip install -r requirements.txt
python scripts/generate_data.py
python scripts/load_raw.py --target duckdb
dbt build --profiles-dir ci
dbt docs generate --profiles-dir ci && dbt docs serve --profiles-dir ci
```

**Snowflake:**
1. Run `setup/snowflake_setup.sql` as ACCOUNTADMIN (databases, roles incl. `PHI_READER`, warehouses, masking policies).
2. `export SNOWFLAKE_ACCOUNT=... SNOWFLAKE_USER=... SNOWFLAKE_PASSWORD=...`
3. ```bash
   python scripts/generate_data.py
   python scripts/load_raw.py --target snowflake
   cp profiles.example.yml ~/.dbt/profiles.yml
   dbt build                 # dev schemas
   dbt build --target prod   # prod, with PHI masking applied
   ```
4. Check masking: `use role reporter; select first_name, date_of_birth from analytics.core.dim_members limit 5;`

CI (`.github/workflows/ci.yml`) runs the full build against DuckDB on every pull request; `docs.yml` publishes the docs site to GitHub Pages on merge.

## Design decisions

- **Claims grain = original paid claim, net of reversals.** Analysts never have to remember to subtract reversals, and the ledger reconciliation proves nothing was lost.
- **Incremental on last activity, not fill date.** Payer data changes after the fact; the incremental key has to follow the latest change.
- **Flag, don't drop.** Retro-term claims and unresolved rejections are business signals, not noise.
- **Member months from merged spans.** Counting from raw enrollment records would double-count members with split records.
- **PHI governed by metadata.** Protecting a new column means adding one YAML line, which a reviewer can see in the PR.
- **Cross-warehouse SQL via `adapter.dispatch`.** Production runs on Snowflake; CI runs free on DuckDB with the same models.

## What I'd add next

- Full PQA PDC spec: overlap shifting and hospice/ESRD exclusions using medical claims
- Daily rebate and price feeds (WAC/AWP) for net-of-rebate cost
- Rebuild `fct_medication_adherence` as incremental by measurement year
- Semantic layer metrics for PMPM and adherence rate
- A dashboard: PMPM trend, GLP-1 spend, adherence by plan

---

*All data is synthetic, generated with a fixed seed by `scripts/generate_data.py`. No real members, NDCs or NPIs.*
