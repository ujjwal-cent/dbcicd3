-- DROP FUNCTION public.configuration_validate_013_address_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_013_address_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    ----------------------------------------------------------------------
    -- Target relation / column metadata
    ----------------------------------------------------------------------
    v_table_oid              oid;
    v_column_type_oid        oid;
    v_column_type            text;

    ----------------------------------------------------------------------
    -- Address composite type
    ----------------------------------------------------------------------
    v_address_type_oid       oid;

    ----------------------------------------------------------------------
    -- Validation configuration
    ----------------------------------------------------------------------
    v_component              jsonb;
    v_component_name        text;
    v_invalid_key            text;

    v_min_length             integer;
    v_max_length             integer;
    v_is_mandate             boolean;

    ----------------------------------------------------------------------
    -- Default value
    ----------------------------------------------------------------------
    v_default_config         jsonb;
    v_default_value          text;
    v_default_field_name     text;

    ----------------------------------------------------------------------
    -- Allowed configuration
    ----------------------------------------------------------------------
    v_allowed_components text[] := ARRAY[
        'street1',
        'street2',
        'city',
        'state',
        'country',
        'postal_code'
    ];

    v_allowed_component_keys text[] := ARRAY[
        'min_length',
        'max_length',
        'is_mandate'
    ];

    ----------------------------------------------------------------------
    -- Mapping between validation component and Address default field
    ----------------------------------------------------------------------
    v_default_field_map text[];

BEGIN

    ----------------------------------------------------------------------
    -- 1. Validate required identifiers
    ----------------------------------------------------------------------

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;


    ----------------------------------------------------------------------
    -- 2. Validate SQL identifier format
    ----------------------------------------------------------------------

    IF p_schema_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
        USING
            ERRCODE = '42602';
    END IF;

    IF p_table_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
        USING
            ERRCODE = '42602';
    END IF;

    IF p_node_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
        USING
            ERRCODE = '42602';
    END IF;


    ----------------------------------------------------------------------
    -- 3. Resolve target table
    ----------------------------------------------------------------------

    v_table_oid :=
        to_regclass(
            format(
                '%I.%I',
                p_schema_name,
                p_table_api_name
            )
        )::oid;

    IF v_table_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist.',
            p_schema_name,
            p_table_api_name
        USING
            ERRCODE = '42P01';
    END IF;


    ----------------------------------------------------------------------
    -- 4. Resolve target column
    ----------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod)
    INTO
        v_column_type_oid,
        v_column_type
    FROM pg_attribute AS a
    WHERE a.attrelid = v_table_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703';
    END IF;


    ----------------------------------------------------------------------
    -- 5. Resolve public.address composite type
    ----------------------------------------------------------------------

    SELECT
        t.oid
    INTO
        v_address_type_oid
    FROM pg_type AS t
    JOIN pg_namespace AS n
      ON n.oid = t.typnamespace
    WHERE n.nspname = 'public'
      AND t.typname = 'address'
      AND t.typtype = 'c';

    IF v_address_type_oid IS NULL THEN
        RAISE EXCEPTION
            'Address composite type public.address does not exist.'
        USING
            ERRCODE = '42704';
    END IF;


    ----------------------------------------------------------------------
    -- 6. Validate target datatype
    ----------------------------------------------------------------------

    IF v_column_type_oid <> v_address_type_oid THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". '
            'Expected public.address.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'The Address datatype must use the public.address composite type.';
    END IF;


    ----------------------------------------------------------------------
    -- 7. Validate validation_config
    --
    -- Address validation_config is optional.
    --
    -- Accepted:
    --     NULL
    --     {}
    --     JSON null
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
       AND p_validation_config <> 'null'::jsonb
    THEN

        ------------------------------------------------------------------
        -- Configuration must be an object
        ------------------------------------------------------------------

        IF jsonb_typeof(p_validation_config) <> 'object' THEN
            RAISE EXCEPTION
                'Validation configuration for Address %.%.% '
                'must be a JSON object.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023';
        END IF;


        ------------------------------------------------------------------
        -- Validate component names
        ------------------------------------------------------------------

        SELECT k.key
        INTO v_invalid_key
        FROM jsonb_object_keys(p_validation_config) AS k(key)
        WHERE NOT (k.key = ANY(v_allowed_components))
        LIMIT 1;

        IF v_invalid_key IS NOT NULL THEN
            RAISE EXCEPTION
                'Unsupported Address validation component "%". '
                'Allowed components are: street1, street2, city, state, '
                'country, postal_code.',
                v_invalid_key
            USING
                ERRCODE = '22023';
        END IF;


        ------------------------------------------------------------------
        -- Validate every configured component
        ------------------------------------------------------------------

        FOREACH v_component_name IN ARRAY v_allowed_components
        LOOP

            v_component :=
                p_validation_config -> v_component_name;

            IF v_component IS NULL
               OR v_component = 'null'::jsonb
            THEN
                CONTINUE;
            END IF;


            ----------------------------------------------------------------
            -- Component must be an object
            ----------------------------------------------------------------

            IF jsonb_typeof(v_component) <> 'object' THEN
                RAISE EXCEPTION
                    'Address validation configuration for component "%" '
                    'must be a JSON object.',
                    v_component_name
                USING
                    ERRCODE = '22023';
            END IF;


            ----------------------------------------------------------------
            -- Validate component keys
            ----------------------------------------------------------------

            SELECT k.key
            INTO v_invalid_key
            FROM jsonb_object_keys(v_component) AS k(key)
            WHERE NOT (k.key = ANY(v_allowed_component_keys))
            LIMIT 1;

            IF v_invalid_key IS NOT NULL THEN
                RAISE EXCEPTION
                    'Unsupported validation key "%" in Address component "%".',
                    v_invalid_key,
                    v_component_name
                USING
                    ERRCODE = '22023',
                    HINT = 'Allowed keys are min_length, max_length, and is_mandate.';
            END IF;


            ----------------------------------------------------------------
            -- Reset component values
            ----------------------------------------------------------------

            v_min_length := NULL;
            v_max_length := NULL;
            v_is_mandate := FALSE;


            ----------------------------------------------------------------
            -- min_length
            ----------------------------------------------------------------

            IF v_component ? 'min_length' THEN

                IF v_component -> 'min_length' = 'null'::jsonb THEN
                    v_min_length := NULL;

                ELSIF jsonb_typeof(v_component -> 'min_length') <> 'number'
                   OR (v_component ->> 'min_length') !~ '^[0-9]+$'
                THEN
                    RAISE EXCEPTION
                        'Address component "%" has invalid min_length. '
                        'Expected a non-negative integer.',
                        v_component_name
                    USING
                        ERRCODE = '22023';

                ELSE
                    BEGIN
                        v_min_length :=
                            (v_component ->> 'min_length')::integer;
                    EXCEPTION
                        WHEN numeric_value_out_of_range
                          OR invalid_text_representation
                        THEN
                            RAISE EXCEPTION
                                'Address component "%" has min_length '
                                'outside the supported integer range.',
                                v_component_name
                            USING
                                ERRCODE = '22003';
                    END;
                END IF;

            END IF;


            ----------------------------------------------------------------
            -- max_length
            ----------------------------------------------------------------

            IF v_component ? 'max_length' THEN

                IF v_component -> 'max_length' = 'null'::jsonb THEN
                    v_max_length := NULL;

                ELSIF jsonb_typeof(v_component -> 'max_length') <> 'number'
                   OR (v_component ->> 'max_length') !~ '^[0-9]+$'
                THEN
                    RAISE EXCEPTION
                        'Address component "%" has invalid max_length. '
                        'Expected a non-negative integer.',
                        v_component_name
                    USING
                        ERRCODE = '22023';

                ELSE
                    BEGIN
                        v_max_length :=
                            (v_component ->> 'max_length')::integer;
                    EXCEPTION
                        WHEN numeric_value_out_of_range
                          OR invalid_text_representation
                        THEN
                            RAISE EXCEPTION
                                'Address component "%" has max_length '
                                'outside the supported integer range.',
                                v_component_name
                            USING
                                ERRCODE = '22003';
                    END;
                END IF;

            END IF;


            ----------------------------------------------------------------
            -- Validate min <= max
            ----------------------------------------------------------------

            IF v_min_length IS NOT NULL
               AND v_max_length IS NOT NULL
               AND v_min_length > v_max_length
            THEN
                RAISE EXCEPTION
                    'Address component "%" has min_length (%) greater '
                    'than max_length (%).',
                    v_component_name,
                    v_min_length,
                    v_max_length
                USING
                    ERRCODE = '22023',
                    HINT = 'Set min_length less than or equal to max_length.';
            END IF;


            ----------------------------------------------------------------
            -- is_mandate
            ----------------------------------------------------------------

            IF v_component ? 'is_mandate' THEN

                IF v_component -> 'is_mandate' = 'null'::jsonb THEN
                    v_is_mandate := FALSE;

                ELSIF jsonb_typeof(v_component -> 'is_mandate')
                      <> 'boolean'
                THEN
                    RAISE EXCEPTION
                        'Address component "%" has invalid is_mandate. '
                        'Expected true or false.',
                        v_component_name
                    USING
                        ERRCODE = '22023';

                ELSE
                    v_is_mandate :=
                        (v_component ->> 'is_mandate')::boolean;
                END IF;

            END IF;

        END LOOP;

    END IF;


    ----------------------------------------------------------------------
    -- 8. Validate default_value
    --
    -- Address defaults use JSON text.
    --
    -- Example:
    --     {"postal_code":"400001"}
    --
    -- NULL / empty / JSON null means no default.
    ----------------------------------------------------------------------

    IF p_default_value IS NULL
       OR NULLIF(btrim(p_default_value), '') IS NULL
    THEN
        RETURN;
    END IF;


    ----------------------------------------------------------------------
    -- Parse JSON default
    ----------------------------------------------------------------------

    BEGIN
        v_default_config :=
            p_default_value::jsonb;

    EXCEPTION
        WHEN invalid_text_representation THEN
            RAISE EXCEPTION
                'Invalid default value for Address %.%.%. '
                'Expected a valid JSON object.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'Received: %s',
                    p_default_value
                ),
                HINT = 'Example: {"postal_code":"400001"}';
    END;


    ----------------------------------------------------------------------
    -- JSON null means no default
    ----------------------------------------------------------------------

    IF v_default_config = 'null'::jsonb THEN
        RETURN;
    END IF;


    ----------------------------------------------------------------------
    -- Default must be an object
    ----------------------------------------------------------------------

    IF jsonb_typeof(v_default_config) <> 'object' THEN
        RAISE EXCEPTION
            'Invalid default value for Address %.%.%. '
            'Expected a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            HINT = 'Example: {"postal_code":"400001"}';
    END IF;


    ----------------------------------------------------------------------
    -- 9. Validate default-value keys
    ----------------------------------------------------------------------

    SELECT k.key
    INTO v_invalid_key
    FROM jsonb_object_keys(v_default_config) AS k(key)
    WHERE NOT (
        k.key = ANY(
            ARRAY[
                'address_line_1',
                'address_line_2',
                'city',
                'state',
                'country',
                'postal_code'
            ]
        )
    )
    LIMIT 1;

    IF v_invalid_key IS NOT NULL THEN
        RAISE EXCEPTION
            'Unsupported Address default field "%". '
            'Allowed fields are address_line_1, address_line_2, city, '
            'state, country, postal_code.',
            v_invalid_key
        USING
            ERRCODE = '22023';
    END IF;


    ----------------------------------------------------------------------
    -- 10. Validate default component datatypes
    ----------------------------------------------------------------------

    FOREACH v_default_field_name IN ARRAY ARRAY[
        'address_line_1',
        'address_line_2',
        'city',
        'state',
        'country',
        'postal_code'
    ]
    LOOP

        IF v_default_config ? v_default_field_name
           AND v_default_config -> v_default_field_name <> 'null'::jsonb
           AND jsonb_typeof(
                   v_default_config -> v_default_field_name
               ) <> 'string'
        THEN
            RAISE EXCEPTION
                'Address default field "%" must be a string or null.',
                v_default_field_name
            USING
                ERRCODE = '22023';
        END IF;

    END LOOP;


    ----------------------------------------------------------------------
    -- 11. Cross-check default_value against validation_config
    --
    -- Mapping:
    --
    -- validation_config.street1  -> default.address_line_1
    -- validation_config.street2  -> default.address_line_2
    -- validation_config.city     -> default.city
    -- validation_config.state    -> default.state
    -- validation_config.country  -> default.country
    -- validation_config.postal_code -> default.postal_code
    --
    -- Rules:
    --
    -- 1. is_mandate = true:
    --      default must contain a non-null, non-empty value.
    --
    -- 2. min_length:
    --      supplied default must satisfy minimum length.
    --
    -- 3. max_length:
    --      supplied default must satisfy maximum length.
    --
    -- 4. If component is not mandatory and no default is supplied:
    --      valid.
    ----------------------------------------------------------------------

    FOREACH v_component_name IN ARRAY v_allowed_components
    LOOP

        ------------------------------------------------------------------
        -- Resolve validation component -> default JSON field
        ------------------------------------------------------------------

        CASE v_component_name

            WHEN 'street1' THEN
                v_default_field_name := 'address_line_1';

            WHEN 'street2' THEN
                v_default_field_name := 'address_line_2';

            WHEN 'city' THEN
                v_default_field_name := 'city';

            WHEN 'state' THEN
                v_default_field_name := 'state';

            WHEN 'country' THEN
                v_default_field_name := 'country';

            WHEN 'postal_code' THEN
                v_default_field_name := 'postal_code';

        END CASE;


        ------------------------------------------------------------------
        -- If validation component is not configured, nothing to cross-check
        ------------------------------------------------------------------

        v_component :=
            COALESCE(
                p_validation_config -> v_component_name,
                '{}'::jsonb
            );

        IF v_component = '{}'::jsonb
           OR v_component = 'null'::jsonb
        THEN
            CONTINUE;
        END IF;


        ------------------------------------------------------------------
        -- Read validation rules
        ------------------------------------------------------------------

        v_min_length := NULL;
        v_max_length := NULL;
        v_is_mandate := FALSE;

        IF v_component ? 'min_length'
           AND v_component -> 'min_length' <> 'null'::jsonb
        THEN
            v_min_length :=
                (v_component ->> 'min_length')::integer;
        END IF;

        IF v_component ? 'max_length'
           AND v_component -> 'max_length' <> 'null'::jsonb
        THEN
            v_max_length :=
                (v_component ->> 'max_length')::integer;
        END IF;

        IF v_component ? 'is_mandate'
           AND v_component -> 'is_mandate' <> 'null'::jsonb
        THEN
            v_is_mandate :=
                (v_component ->> 'is_mandate')::boolean;
        END IF;


        ------------------------------------------------------------------
        -- Determine whether a default was supplied
        ------------------------------------------------------------------

        IF v_default_config ? v_default_field_name
           AND v_default_config -> v_default_field_name <> 'null'::jsonb
        THEN

            v_default_value :=
                v_default_config ->> v_default_field_name;

        ELSE
            v_default_value := NULL;
        END IF;


        ------------------------------------------------------------------
        -- Mandatory validation
        ------------------------------------------------------------------

        IF v_is_mandate = TRUE
           AND NULLIF(btrim(v_default_value), '') IS NULL
        THEN
            RAISE EXCEPTION
                'Address default value for component "%" is mandatory '
                'but no valid default value was supplied.',
                v_component_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'validation_config.%s.is_mandate = true, '
                    'but default_value.%s is NULL, empty, or missing.',
                    v_component_name,
                    v_default_field_name
                ),
                HINT = format(
                    'Provide a non-empty "%s" in the Address default value.',
                    v_default_field_name
                );
        END IF;


        ------------------------------------------------------------------
        -- If no default exists and component is optional,
        -- min/max cannot be evaluated against the default.
        ------------------------------------------------------------------

        IF v_default_value IS NULL THEN
            CONTINUE;
        END IF;


        ------------------------------------------------------------------
        -- Minimum length validation
        ------------------------------------------------------------------

        IF v_min_length IS NOT NULL
           AND length(v_default_value) < v_min_length
        THEN
            RAISE EXCEPTION
                'Address default value for component "%" violates '
                'min_length.',
                v_component_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'Default field "%s" has length %s, '
                    'but min_length is %s.',
                    v_default_field_name,
                    length(v_default_value),
                    v_min_length
                ),
                HINT = format(
                    'Provide a value with at least %s characters.',
                    v_min_length
                );
        END IF;


        ------------------------------------------------------------------
        -- Maximum length validation
        ------------------------------------------------------------------

        IF v_max_length IS NOT NULL
           AND length(v_default_value) > v_max_length
        THEN
            RAISE EXCEPTION
                'Address default value for component "%" violates '
                'max_length.',
                v_component_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'Default field "%s" has length %s, '
                    'but max_length is %s.',
                    v_default_field_name,
                    length(v_default_value),
                    v_max_length
                ),
                HINT = format(
                    'Provide a value with no more than %s characters.',
                    v_max_length
                );
        END IF;

    END LOOP;


    ----------------------------------------------------------------------
    -- 12. Successful validation
    ----------------------------------------------------------------------

    RETURN;


EXCEPTION
    WHEN OTHERS THEN

        ------------------------------------------------------------------
        -- Preserve original PostgreSQL exception.
        ------------------------------------------------------------------

        RAISE;

END;

$function$
;
