-- Grain: one row per 11-digit NDC.

with ndcs as (

    select * from {{ ref('stg_drug_reference__ndcs') }}

),

measures as (

    select * from {{ ref('adherence_measures') }}

)

select
    ndcs.ndc11,
    ndcs.generic_name,
    ndcs.strength,
    ndcs.generic_name || ' ' || ndcs.strength       as drug_label,
    ndcs.therapeutic_class,
    ndcs.is_brand,
    not ndcs.is_brand                               as is_generic,
    ndcs.is_specialty,
    ndcs.is_maintenance,
    ndcs.therapeutic_class = 'glp1_agonist'         as is_glp1,
    measures.measure_id                             as adherence_measure_id
from ndcs
left join measures using (therapeutic_class)
