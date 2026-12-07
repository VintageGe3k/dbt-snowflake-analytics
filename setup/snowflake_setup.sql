-- =====================================================================
-- Summit Rx Analytics: one-time Snowflake setup
-- Run as ACCOUNTADMIN in a worksheet.
--
--   RAW         landing zone, written only by LOADER
--   ANALYTICS   built by dbt, owned by TRANSFORMER
--   REPORTER    read-only for BI tools; sees PHI masked
--   PHI_READER  read-only, sees PHI in the clear (care management, audit)
--
-- PHI handling follows HIPAA's "minimum necessary" idea: analysts and
-- dashboards get everything they need (age, plan, claims) without names
-- or dates of birth.
-- =====================================================================

use role sysadmin;

create warehouse if not exists loading_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;
create warehouse if not exists transforming_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;
create warehouse if not exists reporting_wh
  warehouse_size = xsmall auto_suspend = 60 auto_resume = true initially_suspended = true;

create database if not exists raw;
create database if not exists analytics;
create schema if not exists analytics.governance;

use role securityadmin;

create role if not exists loader;
create role if not exists transformer;
create role if not exists reporter;
create role if not exists phi_reader;

grant role loader      to role sysadmin;
grant role transformer to role sysadmin;
grant role reporter    to role sysadmin;
grant role phi_reader  to role sysadmin;

grant usage on warehouse loading_wh to role loader;
grant all on database raw to role loader;

grant usage on warehouse transforming_wh to role transformer;
grant usage on database raw to role transformer;
grant usage on future schemas in database raw to role transformer;
grant select on future tables in database raw to role transformer;
grant all on database analytics to role transformer;

grant usage on warehouse reporting_wh to role reporter;
grant usage on database analytics to role reporter;
grant usage on future schemas in database analytics to role reporter;
grant select on future tables in database analytics to role reporter;
grant select on future views in database analytics to role reporter;

grant role reporter to role phi_reader;   -- PHI readers can do everything reporters can

-- Replace <your_user> with your Snowflake username
grant role loader      to user <your_user>;
grant role transformer to user <your_user>;
grant role reporter    to user <your_user>;
grant role phi_reader  to user <your_user>;


-- =====================================================================
-- PHI masking (Dynamic Data Masking; Enterprise edition and above,
-- which includes Snowflake trial accounts).
-- Run this section once, before the first `dbt build --target prod`.
-- =====================================================================

use role sysadmin;
grant create masking policy on schema analytics.governance to role transformer;

use role transformer;
use schema analytics.governance;

create masking policy if not exists phi_string as (val string) returns string ->
  case when is_role_in_session('PHI_READER') then val else '***MASKED***' end;

-- dates of birth: non-PHI roles see only the year (Jan 1), enough for age analysis
create masking policy if not exists phi_date as (val date) returns date ->
  case when is_role_in_session('PHI_READER') then val
       else date_from_parts(year(val), 1, 1) end;

-- You don't attach the policies here: dbt does it on every prod run via the
-- apply_phi_masking post-hook, for every column tagged `contains_phi` in YAML.

-- Check it works:
--   use role reporter;   select first_name, date_of_birth from analytics.core.dim_members limit 5;  -- masked
--   use role phi_reader; select first_name, date_of_birth from analytics.core.dim_members limit 5;  -- clear
