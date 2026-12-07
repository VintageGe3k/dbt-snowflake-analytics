{#
    Normalise a National Drug Code to the 11-digit 5-4-2 format used by drug
    reference files and CMS.

    NDCs reach us in several shapes:
      00002143380      11-digit, no hyphens               -> as is
      00002-1433-80    11-digit, 5-4-2                    -> strip hyphens
      0002-1433-80     10-digit 4-4-2  (labeler short)    -> pad labeler
      12345-678-90     10-digit 5-3-2  (product short)    -> pad product
      12345-6789-0     10-digit 5-4-1  (package short)    -> pad package
      2143380          11-digit with leading zeros eaten by a spreadsheet

    With hyphens, padding each segment to 5/4/2 is always correct. Without
    hyphens, a 10-digit code is ambiguous (we can't know which segment is
    short), so we assume the zeros were lost from the front, which is how
    spreadsheets mangle them. Anything that still doesn't match the drug
    reference is caught by a relationships test in staging.
#}
{% macro normalize_ndc(column_name) -%}
    case
        when {{ column_name }} like '%-%' then
            lpad({{ dbt.split_part('trim(' ~ column_name ~ ')', "'-'", 1) }}, 5, '0')
            || lpad({{ dbt.split_part('trim(' ~ column_name ~ ')', "'-'", 2) }}, 4, '0')
            || lpad({{ dbt.split_part('trim(' ~ column_name ~ ')', "'-'", 3) }}, 2, '0')
        else lpad(trim({{ column_name }}), 11, '0')
    end
{%- endmacro %}
