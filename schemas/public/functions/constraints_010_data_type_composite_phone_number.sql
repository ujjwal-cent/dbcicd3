-- DROP FUNCTION public.constraints_010_data_type_composite_phone_number(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_010_data_type_composite_phone_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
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

    v_constraint_name       text;
    v_constraint_definition text;
BEGIN

    -------------------------------------------------------------------------
    -- 1. Validate required identifiers
    -------------------------------------------------------------------------

    IF p_schema_name IS NULL
       OR btrim(p_schema_name) = ''
    THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
        USING ERRCODE = '22023';
    END IF;

    IF p_table_api_name IS NULL
       OR btrim(p_table_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
        USING ERRCODE = '22023';
    END IF;

    IF p_node_api_name IS NULL
       OR btrim(p_node_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 2. Validate validation_config
    -------------------------------------------------------------------------

    IF p_validation_config IS NULL THEN
        RAISE EXCEPTION
            'validation_config is required for Phone Number %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;

    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'validation_config for Phone Number %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 3. Validate supported validation_config keys
    --
    -- Expected:
    --
    -- {
    --     "Allowed country codes": ["+91", "+1"]
    -- }
    -------------------------------------------------------------------------

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_validation_config) AS k(key_name)
        WHERE k.key_name NOT IN (
            'Allowed country codes'
        )
    )
    THEN
        RAISE EXCEPTION
            'Unsupported validation_config key for Phone Number %.%.%. '
            'Supported key: "Allowed country codes". Received: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 4. "Allowed country codes" is mandatory
    -------------------------------------------------------------------------

    IF NOT (p_validation_config ? 'Allowed country codes') THEN
        RAISE EXCEPTION
            'validation_config for Phone Number %.%.% must contain '
            '"Allowed country codes".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;

    IF jsonb_typeof(
        p_validation_config -> 'Allowed country codes'
    ) <> 'array'
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" for Phone Number %.%.% '
            'must be a JSON array.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;

    IF jsonb_array_length(
        p_validation_config -> 'Allowed country codes'
    ) = 0
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" for Phone Number %.%.% '
            'cannot be empty.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 5. Convert configured country codes to text[]
    -------------------------------------------------------------------------

    SELECT array_agg(e.value ORDER BY e.ordinality)
    INTO v_allowed_country_codes
    FROM jsonb_array_elements_text(
        p_validation_config -> 'Allowed country codes'
    ) WITH ORDINALITY AS e(value, ordinality);


    -------------------------------------------------------------------------
    -- 6. Validate individual country codes
    -------------------------------------------------------------------------

    FOREACH v_country_code IN ARRAY v_allowed_country_codes
    LOOP

        IF v_country_code IS NULL
           OR btrim(v_country_code) = ''
        THEN
            RAISE EXCEPTION
                '"Allowed country codes" contains a NULL or empty value '
                'for Phone Number %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;


        ---------------------------------------------------------------------
        -- Country code format:
        --
        -- + followed by 1-3 digits
        --
        -- Examples:
        -- +1
        -- +44
        -- +91
        ---------------------------------------------------------------------

        IF v_country_code !~ '^\+[0-9]{1,3}$' THEN
            RAISE EXCEPTION
                'Invalid country code "%" in validation_config for '
                'Phone Number %.%.%. Expected format: + followed by '
                '1 to 3 digits, for example +1 or +91.',
                v_country_code,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';
        END IF;

    END LOOP;


    -------------------------------------------------------------------------
    -- 7. Reject duplicate country codes
    -------------------------------------------------------------------------

    IF (
        SELECT count(*)
        FROM unnest(v_allowed_country_codes)
    ) <> (
        SELECT count(DISTINCT x)
        FROM unnest(v_allowed_country_codes) AS t(x)
    )
    THEN
        RAISE EXCEPTION
            '"Allowed country codes" contains duplicate values '
            'for Phone Number %.%.%. Values: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_allowed_country_codes
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 8. Resolve physical table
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
    -- 9. Resolve physical column
    -------------------------------------------------------------------------

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    -------------------------------------------------------------------------
    -- 10. Validate physical datatype
    -------------------------------------------------------------------------

    SELECT pg_catalog.format_type(
        v_column_type_oid,
        NULL
    )
    INTO v_actual_data_type;


    IF v_column_type_oid <> 'public.composite_phone_number'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Phone Number %.%.%. '
            'Expected public.composite_phone_number, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    -------------------------------------------------------------------------
    -- 11. Generate deterministic constraint name
    -------------------------------------------------------------------------

    v_constraint_name :=
        format(
            'chk_%s_%s_phone_number_validation',
            p_table_api_name,
            p_node_api_name
        );


    -------------------------------------------------------------------------
    -- 12. Build CHECK constraint
    --
    -- IMPORTANT:
    -- PostgreSQL CHECK constraints cannot contain subqueries.
    --
    -- Therefore the configured country codes are converted into a literal
    -- ARRAY expression when the constraint is generated.
    -------------------------------------------------------------------------

    v_constraint_definition :=
        format(
            'CHECK (
                %1$I IS NULL
                OR (
                    NULLIF(
                        btrim((%1$I).country_code),
                        ''''
                    ) IS NOT NULL

                    AND NULLIF(
                        btrim((%1$I).mobile_number),
                        ''''
                    ) IS NOT NULL

                    AND (%1$I).country_code = ANY (%2$L::text[])
                )
            )',
            p_node_api_name,
            v_allowed_country_codes
        );


    -------------------------------------------------------------------------
    -- 13. Serialize DDL for this table/column
    -------------------------------------------------------------------------

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtext(
            format(
                '%I.%I.%I.phone_number_constraint',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            )
        )
    );


    -------------------------------------------------------------------------
    -- 14. Drop previous generated constraint
    -------------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );


    -------------------------------------------------------------------------
    -- 15. Create new CHECK constraint
    -------------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         ADD CONSTRAINT %I %s',
        p_schema_name,
        p_table_api_name,
        v_constraint_name,
        v_constraint_definition
    );


EXCEPTION

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Phone Number physical table or column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical tables or columns found while processing '
            'Phone Number. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
