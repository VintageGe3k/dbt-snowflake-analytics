-- Calendar table covering the analysis window plus a year either side,
-- so fills that start before or run past the window can still be expanded.

with days as (

    {{ date_spine('2023-01-01', '2027-12-31') }}

)

select
    date_day,
    cast({{ dbt.date_trunc('month', 'date_day') }} as date)    as month_start_date,
    extract(year from date_day)                                 as calendar_year,
    extract(month from date_day)                                as calendar_month,
    extract(day from date_day) = 1                              as is_month_start
from days
