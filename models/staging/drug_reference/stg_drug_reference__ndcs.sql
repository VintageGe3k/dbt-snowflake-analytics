select
    {{ normalize_ndc('ndc11') }}                    as ndc11,
    lower(trim(generic_name))                       as generic_name,
    trim(strength)                                  as strength,
    lower(trim(therapeutic_class))                  as therapeutic_class,
    upper(trim(brand_generic_code)) = 'B'           as is_brand,
    upper(trim(specialty_flag)) = 'Y'               as is_specialty,
    upper(trim(maintenance_flag)) = 'Y'             as is_maintenance

from {{ source('drug_reference', 'ndc_reference') }}
