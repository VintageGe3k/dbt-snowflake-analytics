select
    upper(trim(plan_id)) || '|' || {{ normalize_ndc('ndc11') }} || '|' || effective_from
                                                        as formulary_entry_id,
    upper(trim(plan_id))                                as plan_id,
    {{ normalize_ndc('ndc11') }}                        as ndc11,
    cast(tier as integer)                               as formulary_tier,
    upper(trim(prior_auth_required)) = 'Y'              as requires_prior_auth,
    {{ parse_flexible_date('effective_from') }}         as effective_from,
    coalesce(
        {{ parse_flexible_date("nullif(trim(effective_to), '')") }},
        cast('9999-12-31' as date)
    )                                                   as effective_to

from {{ source('pbm', 'formulary') }}
