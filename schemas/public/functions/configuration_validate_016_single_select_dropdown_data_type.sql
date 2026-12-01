-- DROP FUNCTION public.configuration_validate_016_single_select_dropdown_data_type(jsonb, text, text, text, text, _text);

CREATE OR REPLACE FUNCTION public.configuration_validate_016_single_select_dropdown_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text, p_dropdown_values text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE

    ------------------------------------------------------------------
    -- Validation configuration
    ------------------------------------------------------------------

    v_min_length            bigint;
    v_max_length            bigint;

    v_config_key            text;
    v_config_value          jsonb;
    v_config_value_type     text;

    ------------------------------------------------------------------
    -- Master-node metadata
    ------------------------------------------------------------------

    v_master_table_id       bigint;
    v_master_node_id        bigint;
    v_node_data_type        text;

    ------------------------------------------------------------------
    -- Dropdown validation
    ------------------------------------------------------------------

    v_dropdown_value        text;

    ------------------------------------------------------------------
    -- Default handling
    ------------------------------------------------------------------

    v_default_value         text;

    ------------------------------------------------------------------
    -- PostgreSQL catalog metadata
    ------------------------------------------------------------------

    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_base_type_oid         oid;

    v_actual_data_type      text;
    v_base_data_type        text;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate function inputs
    ------------------------------------------------------------------

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
            USING ERRCODE = '22023';

    END IF;


    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
            USING ERRCODE = '22023';

    END IF;


    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 2. Validate identifier format
    --
    -- API identifiers must follow the platform naming convention.
    ------------------------------------------------------------------

    IF p_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
            USING ERRCODE = '42602';

    END IF;


    IF p_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
            USING ERRCODE = '42602';

    END IF;


    IF p_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
            USING ERRCODE = '42602';

    END IF;


    ------------------------------------------------------------------
    -- 3. Validate dropdown_values input
    --
    -- IMPORTANT:
    -- p_dropdown_values represents the candidate NEW metadata value.
    --
    -- This is intentionally NOT read from master_node because this
    -- function can execute from a BEFORE trigger, where querying
    -- master_node would return the OLD persisted value.
    ------------------------------------------------------------------

    IF p_dropdown_values IS NULL THEN

        RAISE EXCEPTION
            'dropdown_values cannot be NULL for Single-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23514';

    END IF;


    IF cardinality(p_dropdown_values) = 0 THEN

        RAISE EXCEPTION
            'dropdown_values cannot be empty for Single-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 4. Validate validation_config structure
    --
    -- NULL and JSON null are accepted.
    -- Otherwise the value must be a JSON object.
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) NOT IN ('object', 'null')
    THEN

        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'Expected a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 5. Validate supported validation_config keys
    --
    -- Supported:
    --     min_length
    --     max_length
    --
    -- Values must be JSON numbers.
    -- Strings such as "2" are intentionally rejected.
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) = 'object'
    THEN

        FOR v_config_key, v_config_value IN
            SELECT
                key,
                value
            FROM jsonb_each(p_validation_config)
        LOOP

            ------------------------------------------------------------------
            -- Unsupported key
            ------------------------------------------------------------------

            IF v_config_key NOT IN ('min_length', 'max_length') THEN

                RAISE EXCEPTION
                    'Unsupported validation configuration key "%" '
                    'for %.%.%. Supported keys are: min_length, max_length.',
                    v_config_key,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22023';

            END IF;


            ------------------------------------------------------------------
            -- Configuration values must be JSON numbers
            ------------------------------------------------------------------

            v_config_value_type :=
                jsonb_typeof(v_config_value);


            IF v_config_value_type <> 'number' THEN

                RAISE EXCEPTION
                    'Invalid value for validation configuration key "%" '
                    'for %.%.%. Expected a JSON number.',
                    v_config_key,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22023';

            END IF;


            ------------------------------------------------------------------
            -- min_length
            ------------------------------------------------------------------

            IF v_config_key = 'min_length' THEN

                IF v_config_value::text !~ '^[0-9]+$' THEN

                    RAISE EXCEPTION
                        'Invalid min_length for %.%.%. '
                        'Expected a non-negative integer.',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING ERRCODE = '22023';

                END IF;


                BEGIN

                    v_min_length :=
                        v_config_value::text::bigint;

                EXCEPTION

                    WHEN numeric_value_out_of_range THEN

                        RAISE EXCEPTION
                            'Invalid min_length for %.%.%. '
                            'Value is outside the supported bigint range.',
                            p_schema_name,
                            p_table_api_name,
                            p_node_api_name
                            USING ERRCODE = '22023';

                END;

            END IF;


            ------------------------------------------------------------------
            -- max_length
            ------------------------------------------------------------------

            IF v_config_key = 'max_length' THEN

                IF v_config_value::text !~ '^[0-9]+$' THEN

                    RAISE EXCEPTION
                        'Invalid max_length for %.%.%. '
                        'Expected a non-negative integer.',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING ERRCODE = '22023';

                END IF;


                BEGIN

                    v_max_length :=
                        v_config_value::text::bigint;

                EXCEPTION

                    WHEN numeric_value_out_of_range THEN

                        RAISE EXCEPTION
                            'Invalid max_length for %.%.%. '
                            'Value is outside the supported bigint range.',
                            p_schema_name,
                            p_table_api_name,
                            p_node_api_name
                            USING ERRCODE = '22023';

                END;

            END IF;

        END LOOP;

    END IF;


    ------------------------------------------------------------------
    -- 6. Validate min_length <= max_length
    ------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN

        RAISE EXCEPTION
            'Invalid Single-Select Dropdown validation configuration '
            'for %.%.%. min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
            USING
                ERRCODE = '22023',
                HINT = 'Set min_length less than or equal to max_length.';

    END IF;


    ------------------------------------------------------------------
    -- 7. Resolve target physical table
    ------------------------------------------------------------------

    SELECT
        c.oid
    INTO
        v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    IF v_relation_oid IS NULL THEN

        RAISE EXCEPTION
            'Target table %.% does not exist or is not a supported table.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42P01';

    END IF;


    ------------------------------------------------------------------
    -- 8. Resolve target physical column
    ------------------------------------------------------------------

    SELECT
        a.atttypid
    INTO
        v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    IF v_column_type_oid IS NULL THEN

        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';

    END IF;


    ------------------------------------------------------------------
    -- 9. Resolve actual physical datatype
    --
    -- Supports:
    --     text
    --     varchar
    --     char
    --     domains
    --     nested domains
    ------------------------------------------------------------------

    v_actual_data_type :=
        pg_catalog.format_type(
            v_column_type_oid,
            NULL
        );


    v_base_type_oid :=
        v_column_type_oid;


    WHILE EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid
          AND t.typtype = 'd'
    )
    LOOP

        SELECT
            t.typbasetype
        INTO
            v_base_type_oid
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid;


        IF v_base_type_oid = 0 THEN
            EXIT;
        END IF;

    END LOOP;


    IF v_base_type_oid = 0
       OR v_base_type_oid IS NULL
    THEN

        RAISE EXCEPTION
            'Unable to resolve base datatype for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42804';

    END IF;


    v_base_data_type :=
        pg_catalog.format_type(
            v_base_type_oid,
            NULL
        );


    ------------------------------------------------------------------
    -- 10. Validate physical datatype
    --
    -- Single-Select Dropdown must ultimately resolve to:
    --
    --     text
    --     varchar
    --     char
    --
    -- Domains over these types are supported.
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        'text'::regtype::oid,
        'character varying'::regtype::oid,
        'character'::regtype::oid
    )
    THEN

        RAISE EXCEPTION
            'Invalid physical datatype for %.%.%. '
            'Expected text, varchar, char, or a domain based on one of these types. '
            'Actual type: %, base type: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type,
            v_base_data_type
            USING ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 11. Resolve master metadata
    --
    -- Resolve exactly the metadata belonging to the requested schema
    -- and table.
    ------------------------------------------------------------------

    SELECT
        mt.in_record_id,
        mn.in_record_id,
        mn.node_data_type::text
    INTO STRICT
        v_master_table_id,
        v_master_node_id,
        v_node_data_type
    FROM public.master_table AS mt
    INNER JOIN public.master_node AS mn
        ON mn.ref_master_table_in_record_id = mt.in_record_id
    WHERE mt."schema"::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name
      AND mn.node_api_name::text = p_node_api_name;


    ------------------------------------------------------------------
    -- 12. Validate metadata datatype
    ------------------------------------------------------------------

    IF lower(btrim(v_node_data_type))
       <> 'single-select dropdown'
    THEN

        RAISE EXCEPTION
            'Invalid master_node datatype for %.%.%. '
            'Expected Single-Select Dropdown, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_node_data_type
            USING ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 13. Validate every NEW dropdown option
    --
    -- IMPORTANT:
    -- These are the supplied candidate values, NOT the persisted
    -- master_node.dropdown_values.
    --
    -- Rules:
    --     1. NULL is not allowed
    --     2. min_length applies
    --     3. max_length applies
    ------------------------------------------------------------------

    FOREACH v_dropdown_value IN ARRAY p_dropdown_values
    LOOP

        IF v_dropdown_value IS NULL THEN

            RAISE EXCEPTION
                'dropdown_values contains NULL for %.%.%. '
                'Every dropdown option must contain a value.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '23514';

        END IF;


        ------------------------------------------------------------------
        -- min_length
        ------------------------------------------------------------------

        IF v_min_length IS NOT NULL
           AND char_length(v_dropdown_value) < v_min_length
        THEN

            RAISE EXCEPTION
                'Invalid dropdown value "%" for %.%.%. '
                'Length % is less than configured min_length %.',
                v_dropdown_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_dropdown_value),
                v_min_length
                USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- max_length
        ------------------------------------------------------------------

        IF v_max_length IS NOT NULL
           AND char_length(v_dropdown_value) > v_max_length
        THEN

            RAISE EXCEPTION
                'Invalid dropdown value "%" for %.%.%. '
                'Length % exceeds configured max_length %.',
                v_dropdown_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_dropdown_value),
                v_max_length
                USING ERRCODE = '22023';

        END IF;

    END LOOP;


    ------------------------------------------------------------------
    -- 14. Reject duplicate dropdown values
    --
    -- Comparison is exact and case-sensitive.
    --
    -- Therefore:
    --
    --     Option 1
    --     option 1
    --
    -- are considered different values.
    ------------------------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM unnest(p_dropdown_values) AS d(value)
        GROUP BY d.value
        HAVING count(*) > 1
    )
    THEN

        RAISE EXCEPTION
            'Duplicate values exist in dropdown_values for %.%.%. '
            'Dropdown options must be unique.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23505';

    END IF;


    ------------------------------------------------------------------
    -- 15. Normalize supplied default
    --
    -- NULL / empty / whitespace-only means no default.
    ------------------------------------------------------------------

    v_default_value :=
        NULLIF(
            btrim(p_default_value),
            ''
        );


    ------------------------------------------------------------------
    -- 16. Validate supplied NEW default
    --
    -- IMPORTANT:
    --
    -- Do NOT compare p_default_value with the existing
    -- master_node.default_value.
    --
    -- Do NOT read master_node.dropdown_values.
    --
    -- Both values supplied to this function represent the candidate
    -- NEW state.
    --
    -- Therefore:
    --
    --     p_default_value
    --             ↓
    --     p_dropdown_values
    --             ↓
    --     length validation
    --             ↓
    --     physical datatype validation
    ------------------------------------------------------------------

    IF v_default_value IS NOT NULL THEN


        ------------------------------------------------------------------
        -- Exact membership validation
        ------------------------------------------------------------------

        IF NOT (v_default_value = ANY(p_dropdown_values)) THEN

            RAISE EXCEPTION
                'Invalid default value "%" for %.%.%. '
                'The default value must exactly match one of the supplied '
                'dropdown_values: %.',
                v_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                p_dropdown_values
                USING
                    ERRCODE = '22023',
                    HINT =
                        'Use one of the configured dropdown_values as the default value.';

        END IF;


        ------------------------------------------------------------------
        -- min_length
        ------------------------------------------------------------------

        IF v_min_length IS NOT NULL
           AND char_length(v_default_value) < v_min_length
        THEN

            RAISE EXCEPTION
                'Invalid default value "%" for %.%.%. '
                'Length % is less than configured min_length %.',
                v_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_default_value),
                v_min_length
                USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- max_length
        ------------------------------------------------------------------

        IF v_max_length IS NOT NULL
           AND char_length(v_default_value) > v_max_length
        THEN

            RAISE EXCEPTION
                'Invalid default value "%" for %.%.%. '
                'Length % exceeds configured max_length %.',
                v_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                char_length(v_default_value),
                v_max_length
                USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- Validate assignment to physical datatype/domain.
        --
        -- This preserves:
        --     domain CHECK constraints
        --     domain typmods
        --     varchar length
        --     char length
        --     other physical datatype restrictions
        ------------------------------------------------------------------

        BEGIN

            EXECUTE format(
                'SELECT ($1::text)::%s',
                v_actual_data_type
            )
            USING v_default_value;

        EXCEPTION

            WHEN SQLSTATE '22001'
              OR SQLSTATE '22P02'
              OR SQLSTATE '23514'
              OR SQLSTATE '42804'
            THEN

                RAISE EXCEPTION
                    'Default value "%" cannot be assigned to %.%.% '
                    'of data type %.',
                    v_default_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_actual_data_type
                    USING ERRCODE = '42804';

        END;

    END IF;


    ------------------------------------------------------------------
    -- 17. Successful validation
    ------------------------------------------------------------------

    RETURN;


EXCEPTION

    ------------------------------------------------------------------
    -- No master metadata found
    ------------------------------------------------------------------

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Unable to resolve master metadata for Single-Select Dropdown %.%.%. '
            'Ensure exactly one master_table and one master_node record exists.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23503';


    ------------------------------------------------------------------
    -- Multiple master metadata records found
    ------------------------------------------------------------------

    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple master metadata records found for Single-Select Dropdown %.%.%. '
            'Expected exactly one master_table and one master_node record.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '21000';

END;

$function$
;
