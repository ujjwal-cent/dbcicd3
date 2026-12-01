-- DROP FUNCTION public.helper_017_multi_select_dropdown_data_type(_text, int8, int8);

CREATE OR REPLACE FUNCTION public.helper_017_multi_select_dropdown_data_type(p_values text[], p_min_length bigint, p_max_length bigint)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE PARALLEL SAFE
AS $function$
DECLARE
    v_value text;
BEGIN

    -- NULL array is valid.
    IF p_values IS NULL THEN
        RETURN TRUE;
    END IF;

    -- Empty array is valid.
    IF cardinality(p_values) = 0 THEN
        RETURN TRUE;
    END IF;

    -- Validate every selected value.
    FOREACH v_value IN ARRAY p_values
    LOOP

        -- NULL elements are invalid.
        IF v_value IS NULL THEN
            RETURN FALSE;
        END IF;

        -- Minimum length.
        IF p_min_length IS NOT NULL
           AND char_length(v_value) < p_min_length
        THEN
            RETURN FALSE;
        END IF;

        -- Maximum length.
        IF p_max_length IS NOT NULL
           AND char_length(v_value) > p_max_length
        THEN
            RETURN FALSE;
        END IF;

    END LOOP;

    RETURN TRUE;

END;
$function$
;
