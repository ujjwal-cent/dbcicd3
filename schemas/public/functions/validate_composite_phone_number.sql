-- DROP FUNCTION public.validate_composite_phone_number(composite_phone_number);

CREATE OR REPLACE FUNCTION public.validate_composite_phone_number(p_phone composite_phone_number)
 RETURNS boolean
 LANGUAGE plpgsql
 IMMUTABLE
AS $function$
DECLARE
    v_country_code   text;
    v_contact_number text;
BEGIN
    -- NULL composite is valid
    IF p_phone IS NULL THEN
        RETURN TRUE;
    END IF;

    v_country_code := p_phone.country_code::text;
    v_contact_number := p_phone.contact_number::text;

    -- Allow NULL values
    IF v_country_code IS NULL OR v_contact_number IS NULL THEN
        RETURN TRUE;
    END IF;

    -- Country code: + followed by 1 to 3 digits
    IF v_country_code !~ '^\+[0-9]{1,3}$' THEN
        RAISE EXCEPTION
            'Invalid country code: %. Expected format +C, +CC, or +CCC.',
            v_country_code;
    END IF;

    -- Contact number: exactly 10 digits
    IF v_contact_number !~ '^[0-9]{10}$' THEN
        RAISE EXCEPTION
            'Invalid contact number for country code %. Contact number must contain exactly 10 digits.',
            v_country_code;
    END IF;

    RETURN TRUE;
END;
$function$
;
