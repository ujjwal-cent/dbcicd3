-- DROP FUNCTION public.configuration_validate_010_composite_phone_number_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_010_composite_phone_number_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_actual_data_type      text;

    v_allowed_country_codes text[];
    v_country_code          text;
    v_default_country_code  text;

    v_key_count             integer;

BEGIN

    -------------------------------------------------------------------------
    -- 1. Validate validation_config
    -------------------------------------------------------------------------

    IF p_validation_config IS NULL THEN
        RAISE EXCEPTION
            'validation_config is required for Composite Phone Number %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'validation_config for Composite Phone Number %.%.% '
            'must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 2. Validate supported configuration keys
    --
    -- Only:
    --
    -- {
    --     "Allowed country codes": ["+91", "+1"]
    -- }
    --
    -- is supported.
    -------------------------------------------------------------------------

    SELECT count(*)
    INTO v_key_count
    FROM jsonb_object_keys(p_validation_config) AS k(key_name)
    WHERE k.key_name NOT IN (
        'Allowed country codes'
    );


    IF v_key_count > 0 THEN
        RAISE EXCEPTION
            'Unsupported key found in validation_config for Composite '
            'Phone Number %.%.%. Only "Allowed country codes" is supported. '
            'Received configuration: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 3. Allowed country codes is mandatory
    -------------------------------------------------------------------------

    IF NOT (
        p_validation_config ? 'Allowed country codes'
    )
    THEN
        RAISE EXCEPTION
            'validation_config for Composite Phone Number %.%.% '
            'must contain "Allowed country codes".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 4. Allowed country codes must be a JSON array
    -------------------------------------------------------------------------

    IF jsonb_typeof(
        p_validation_config -> 'Allowed country codes'
    ) <> 'array'
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" for Composite Phone Number %.%.% '
            'must be a JSON array.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 5. Array cannot be empty
    -------------------------------------------------------------------------

    IF jsonb_array_length(
        p_validation_config -> 'Allowed country codes'
    ) = 0
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" for Composite Phone Number %.%.% '
            'cannot be empty.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 6. Convert JSON array to text[]
    -------------------------------------------------------------------------

    SELECT array_agg(
        e.value
        ORDER BY e.ordinality
    )
    INTO v_allowed_country_codes
    FROM jsonb_array_elements_text(
        p_validation_config -> 'Allowed country codes'
    ) WITH ORDINALITY AS e(value, ordinality);


    -------------------------------------------------------------------------
    -- 7. Validate every country code
    -------------------------------------------------------------------------

    FOREACH v_country_code IN ARRAY v_allowed_country_codes
    LOOP

        ---------------------------------------------------------------------
        -- NULL / empty / whitespace
        ---------------------------------------------------------------------

        IF v_country_code IS NULL
           OR btrim(v_country_code) = ''
        THEN
            RAISE EXCEPTION
                '"Allowed country codes" for Composite Phone Number %.%.% '
                'cannot contain NULL or empty values.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Normalize whitespace
        ---------------------------------------------------------------------

        IF v_country_code <> btrim(v_country_code) THEN
            RAISE EXCEPTION
                'Invalid country code "%" in validation_config for '
                'Composite Phone Number %.%.%. Country codes must not '
                'contain leading or trailing whitespace.',
                v_country_code,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Country code format
        --
        -- +1
        -- +44
        -- +91
        ---------------------------------------------------------------------

        IF v_country_code !~ '^\+[0-9]{1,3}$'
        THEN
            RAISE EXCEPTION
                'Invalid country code "%" in validation_config for '
                'Composite Phone Number %.%.%. Expected format: + '
                'followed by 1 to 3 digits, for example +1 or +91.',
                v_country_code,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

    END LOOP;


    -------------------------------------------------------------------------
    -- 8. Reject duplicate country codes
    -------------------------------------------------------------------------

    IF (
        SELECT count(*)
        FROM unnest(v_allowed_country_codes)
    )
    <>
    (
        SELECT count(DISTINCT x)
        FROM unnest(v_allowed_country_codes) AS t(x)
    )
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" for Composite Phone Number %.%.% '
            'contains duplicate values: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_allowed_country_codes
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 9. Resolve physical table
    -------------------------------------------------------------------------

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    -------------------------------------------------------------------------
    -- 10. Resolve physical column
    -------------------------------------------------------------------------

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    -------------------------------------------------------------------------
    -- 11. Validate physical datatype
    -------------------------------------------------------------------------

    SELECT pg_catalog.format_type(
        v_column_type_oid,
        NULL
    )
    INTO v_actual_data_type;


    IF v_column_type_oid <> 'public.composite_phone_number'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Composite Phone Number %.%.%. '
            'Expected public.composite_phone_number, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    -------------------------------------------------------------------------
    -- 12. Validate default value
    --
    -- The default_value represents ONLY country_code.
    --
    -- Example:
    --
    --     default_value = "+91"
    --
    -- Physical default:
    --
    --     ROW('+91', NULL)::public.composite_phone_number
    -------------------------------------------------------------------------

    IF p_default_value IS NOT NULL
       AND btrim(p_default_value) <> ''
    THEN

        v_default_country_code :=
            btrim(p_default_value);


        ---------------------------------------------------------------------
        -- Reject leading/trailing whitespace
        ---------------------------------------------------------------------

        IF p_default_value <> v_default_country_code THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Composite Phone Number %.%.%. '
                'Country code must not contain leading or trailing whitespace.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Validate country-code format
        ---------------------------------------------------------------------

        IF v_default_country_code !~ '^\+[0-9]{1,3}$'
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Composite Phone Number %.%.%. '
                'Expected a country code such as +1 or +91.',
                v_default_country_code,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Default country code must be configured
        ---------------------------------------------------------------------

        IF NOT (
            v_default_country_code =
            ANY(v_allowed_country_codes)
        )
        THEN
            RAISE EXCEPTION
                'Invalid default_value "%" for Composite Phone Number %.%.%. '
                'The default country code must exist in "Allowed country codes": %.',
                v_default_country_code,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_allowed_country_codes
            USING ERRCODE = '22023';
        END IF;

    END IF;


EXCEPTION

    -------------------------------------------------------------------------
    -- Physical table/column not found
    -------------------------------------------------------------------------

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Composite Phone Number physical table or column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';


    -------------------------------------------------------------------------
    -- Unexpected duplicate physical metadata
    -------------------------------------------------------------------------

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical tables or columns found while validating '
            'Composite Phone Number. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
