select
    trim(npi)                                   as pharmacy_npi,
    trim(pharmacy_name)                         as pharmacy_name,
    {{ clean_string('pharmacy_type') }}         as pharmacy_type,
    coalesce(nullif(trim(chain_name), ''), 'Independent')
                                                as chain_name,
    upper(trim(state))                          as state

from {{ source('pbm', 'pharmacies') }}
