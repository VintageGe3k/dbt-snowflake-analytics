with source as (

    select * from {{ source('enrollment', 'members') }}

)

select
    upper(trim(member_id))                          as member_id,
    trim(first_name)                                as first_name,
    trim(last_name)                                 as last_name,
    {{ parse_flexible_date('date_of_birth') }}      as date_of_birth,
    case upper(left(trim(gender), 1))
        when 'F' then 'F'
        when 'M' then 'M'
        else 'U'
    end                                             as gender,
    left(trim(zip_code), 5)                         as zip_code

from source
