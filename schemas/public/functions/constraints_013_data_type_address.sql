-- DROP FUNCTION public.constraints_013_data_type_address(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_013_data_type_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_constraint_name text;
    v_check_expression text;
    v_sql text;
    v_rules text[] := ARRAY[]::text[];

    v_component jsonb;
    v_min integer;
    v_max integer;
    v_mandate boolean;
BEGIN

    ------------------------------------------------------------------
    -- Constraint name
    ------------------------------------------------------------------

    v_constraint_name := format(
        'chk_%s_%s_validation',
        p_table_api_name,
        p_node_api_name
    );


    ------------------------------------------------------------------
    -- Always drop previously generated constraint
    ------------------------------------------------------------------

    v_sql := format(
        'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );

    RAISE NOTICE 'Dropping old constraint: %', v_sql;

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- No configuration
    ------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
    THEN
        RAISE NOTICE 'No address validation configuration supplied.';
        RETURN;
    END IF;

    RAISE NOTICE 'Address validation config: %', p_validation_config;


    ------------------------------------------------------------------
    -- ================================================================
    -- STREET 1
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'street1';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'street1 min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'street1 max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'street1 min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        -- Mandatory
        IF v_mandate THEN
            v_rules := array_append(
                v_rules,
                format(
                    '((%I).address_line_1 IS NOT NULL
                      AND char_length(btrim((%I).address_line_1::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).address_line_1::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).address_line_1::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        -- Optional
        ELSE

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).address_line_1 IS NULL
                          OR char_length(btrim((%I).address_line_1::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).address_line_1 IS NULL
                          OR char_length(btrim((%I).address_line_1::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- ================================================================
    -- STREET 2
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'street2';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'street2 min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'street2 max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'street2 min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        IF v_mandate THEN

            v_rules := array_append(
                v_rules,
                format(
                    '((%I).address_line_2 IS NOT NULL
                      AND char_length(btrim((%I).address_line_2::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).address_line_2::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).address_line_2::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        ELSE

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).address_line_2 IS NULL
                          OR char_length(btrim((%I).address_line_2::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).address_line_2 IS NULL
                          OR char_length(btrim((%I).address_line_2::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- ================================================================
    -- CITY
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'city';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'city min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'city max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'city min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        IF v_mandate THEN

            v_rules := array_append(
                v_rules,
                format(
                    '((%I).city IS NOT NULL
                      AND char_length(btrim((%I).city::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).city::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).city::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        ELSE

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).city IS NULL
                          OR char_length(btrim((%I).city::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).city IS NULL
                          OR char_length(btrim((%I).city::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- ================================================================
    -- STATE
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'state';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'state min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'state max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'state min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        IF v_mandate THEN

            v_rules := array_append(
                v_rules,
                format(
                    '((%I).state IS NOT NULL
                      AND char_length(btrim((%I).state::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).state::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).state::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        ELSE

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).state IS NULL
                          OR char_length(btrim((%I).state::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).state IS NULL
                          OR char_length(btrim((%I).state::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- ================================================================
    -- COUNTRY
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'country';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'country min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'country max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'country min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        IF v_mandate THEN

            -- Mandatory country
            v_rules := array_append(
                v_rules,
                format(
                    '((%I).country IS NOT NULL
                      AND char_length(btrim((%I).country::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).country::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).country::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        ELSE

            -- Optional country
            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).country IS NULL
                          OR char_length(btrim((%I).country::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).country IS NULL
                          OR char_length(btrim((%I).country::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- ================================================================
    -- POSTAL CODE
    -- ================================================================
    ------------------------------------------------------------------

    v_component := p_validation_config -> 'postal_code';

    IF v_component IS NOT NULL
       AND v_component <> 'null'::jsonb
    THEN

        v_min := NULLIF(
            btrim(v_component ->> 'min_length'),
            ''
        )::integer;

        v_max := NULLIF(
            btrim(v_component ->> 'max_length'),
            ''
        )::integer;

        v_mandate := COALESCE(
            (v_component ->> 'is_mandate')::boolean,
            false
        );

        IF v_min IS NOT NULL AND v_min < 0 THEN
            RAISE EXCEPTION
                'postal_code min_length cannot be negative: %',
                v_min;
        END IF;

        IF v_max IS NOT NULL AND v_max < 0 THEN
            RAISE EXCEPTION
                'postal_code max_length cannot be negative: %',
                v_max;
        END IF;

        IF v_min IS NOT NULL
           AND v_max IS NOT NULL
           AND v_min > v_max
        THEN
            RAISE EXCEPTION
                'postal_code min_length (%) cannot be greater than max_length (%)',
                v_min,
                v_max;
        END IF;


        IF v_mandate THEN

            v_rules := array_append(
                v_rules,
                format(
                    '((%I).postal_code IS NOT NULL
                      AND char_length(btrim((%I).postal_code::text)) > 0)',
                    p_node_api_name,
                    p_node_api_name
                )
            );

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).postal_code::text)) >= %s',
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        'char_length(btrim((%I).postal_code::text)) <= %s',
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        ELSE

            IF v_min IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).postal_code IS NULL
                          OR char_length(btrim((%I).postal_code::text)) >= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_min
                    )
                );
            END IF;

            IF v_max IS NOT NULL THEN
                v_rules := array_append(
                    v_rules,
                    format(
                        '((%I).postal_code IS NULL
                          OR char_length(btrim((%I).postal_code::text)) <= %s)',
                        p_node_api_name,
                        p_node_api_name,
                        v_max
                    )
                );
            END IF;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- Verify rules
    ------------------------------------------------------------------

    IF COALESCE(array_length(v_rules, 1), 0) = 0 THEN
        RAISE NOTICE
            'No effective address validation rules generated from config: %',
            p_validation_config;
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Combine rules
    --
    -- IMPORTANT:
    -- Do NOT wrap with:
    --
    --     address IS NULL OR (...)
    --
    -- because address is a composite type and the column is NOT NULL.
    -- A composite containing all NULL attributes can satisfy
    -- address IS NULL and bypass the component validation.
    ------------------------------------------------------------------

    v_check_expression := array_to_string(
        v_rules,
        ' AND '
    );


    ------------------------------------------------------------------
    -- Create physical CHECK constraint
    ------------------------------------------------------------------

    v_sql := format(
        'ALTER TABLE %I.%I
         ADD CONSTRAINT %I
         CHECK (%s)',
        p_schema_name,
        p_table_api_name,
        v_constraint_name,
        v_check_expression
    );

    RAISE NOTICE 'Generated SQL: %', v_sql;

    EXECUTE v_sql;

    RAISE NOTICE
        'Successfully created constraint %',
        v_constraint_name;

END;
$function$
;
