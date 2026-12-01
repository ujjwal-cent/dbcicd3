-- DROP FUNCTION public.constraints_007_data_type_percentage(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_007_data_type_percentage(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_min                  numeric;
    v_max                  numeric;

    v_constraint_name      text;
    v_check_expression     text;
    v_sql                  text;

    v_config_key           text;
    v_value                jsonb;

    v_relation_oid         oid;
    v_column_type_oid      oid;
    v_base_type_oid        oid;

    v_actual_data_type     text;
    v_base_data_type       text;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate function inputs
    ------------------------------------------------------------------

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid schema name.';
    END IF;


    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid table API name.';
    END IF;


    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid node API name.';
    END IF;


    ------------------------------------------------------------------
    -- 2. Resolve target table
    --
    -- Supported:
    --   r = ordinary table
    --   p = partitioned table
    ------------------------------------------------------------------

    SELECT c.oid
    INTO v_relation_oid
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
        USING
            ERRCODE = '42P01',
            HINT = 'Verify the schema, table API name, and relation type.';
    END IF;


    ------------------------------------------------------------------
    -- 3. Resolve target column
    ------------------------------------------------------------------

    SELECT a.atttypid
    INTO v_column_type_oid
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
        USING
            ERRCODE = '42703',
            HINT = 'Verify the node API name.';
    END IF;


    ------------------------------------------------------------------
    -- 4. Resolve underlying base datatype
    --
    -- Supports:
    --   smallint
    --   integer
    --   bigint
    --   real
    --   double precision
    --   numeric
    --
    -- Also supports domains based on the above, including nested
    -- numeric domains.
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typbasetype,
            0 AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            parent_type.oid,
            parent_type.typbasetype,
            tc.depth + 1
        FROM type_chain AS tc
        INNER JOIN pg_catalog.pg_type AS parent_type
            ON parent_type.oid = tc.typbasetype
        WHERE tc.typbasetype <> 0
          AND tc.depth < 32
    )
    SELECT
        tc.oid,
        format_type(v_column_type_oid, NULL),
        format_type(tc.oid, NULL)
    INTO
        v_base_type_oid,
        v_actual_data_type,
        v_base_data_type
    FROM type_chain AS tc
    WHERE tc.typbasetype = 0
    ORDER BY tc.depth DESC
    LIMIT 1;


    ------------------------------------------------------------------
    -- 5. Validate target column datatype
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        '20'::oid,       -- bigint
        '21'::oid,       -- smallint
        '23'::oid,       -- integer
        '700'::oid,      -- real
        '701'::oid,      -- double precision
        '1700'::oid      -- numeric
    )
    THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. '
            'Expected a numeric data type or a domain based on a numeric '
            'data type, but found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING
            ERRCODE = '42804',
            HINT = 'Percentage constraints require a numeric-compatible column.';
    END IF;


    ------------------------------------------------------------------
    -- 6. Validate validation configuration type
    --
    -- NULL and {} mean:
    --     remove the generated constraint.
    --
    -- JSON null is also treated as no configuration.
    ------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
       OR p_validation_config = 'null'::jsonb
    THEN

        v_constraint_name := format(
            'chk_%s_%s_validation',
            p_table_api_name,
            p_node_api_name
        );

        v_sql := format(
            'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
            p_schema_name,
            p_table_api_name,
            v_constraint_name
        );

        EXECUTE v_sql;

        RETURN;

    END IF;


    ------------------------------------------------------------------
    -- 7. Configuration must be a JSON object
    ------------------------------------------------------------------

    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'Invalid percentage validation configuration for %.%.%. '
            'Expected a JSON object, received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
        USING
            ERRCODE = '22023',
            HINT = 'Use {"min": number} and/or {"max": number}.';
    END IF;


    ------------------------------------------------------------------
    -- 8. Validate supported configuration keys
    --
    -- Allowed:
    --   min
    --   max
    ------------------------------------------------------------------

    FOR v_config_key IN
        SELECT key
        FROM jsonb_object_keys(p_validation_config) AS key
    LOOP

        IF v_config_key NOT IN ('min', 'max') THEN
            RAISE EXCEPTION
                'Unsupported percentage validation key "%" for %.%.%. '
                'Allowed keys are: min, max.',
                v_config_key,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Remove the unsupported configuration key.';
        END IF;

    END LOOP;


    ------------------------------------------------------------------
    -- 9. Validate MIN
    --
    -- Requirements:
    --   * Must be a JSON number.
    --   * Negative values are allowed.
    --   * Decimal values are allowed.
    --   * Values greater than 100 are allowed.
    ------------------------------------------------------------------

    IF p_validation_config ? 'min' THEN

        v_value := p_validation_config -> 'min';

        IF jsonb_typeof(v_value) <> 'number' THEN
            RAISE EXCEPTION
                'Invalid minimum percentage configuration for %.%.%. '
                'Expected a JSON number, received JSON type "%".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                jsonb_typeof(v_value)
            USING
                ERRCODE = '22023',
                HINT = 'Use a numeric JSON value such as -50, 0, 10.5, or 110.55.';
        END IF;


        BEGIN
            v_min := (v_value #>> '{}')::numeric;

        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
        THEN
            RAISE EXCEPTION
                'Invalid minimum percentage value "%" for %.%.%. '
                'Expected a valid PostgreSQL numeric value.',
                v_value #>> '{}',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22P02';
        END;

    ELSE
        v_min := NULL;
    END IF;


    ------------------------------------------------------------------
    -- 10. Validate MAX
    --
    -- Requirements:
    --   * Must be a JSON number.
    --   * Negative values are allowed.
    --   * Decimal values are allowed.
    --   * Values greater than 100 are allowed.
    ------------------------------------------------------------------

    IF p_validation_config ? 'max' THEN

        v_value := p_validation_config -> 'max';

        IF jsonb_typeof(v_value) <> 'number' THEN
            RAISE EXCEPTION
                'Invalid maximum percentage configuration for %.%.%. '
                'Expected a JSON number, received JSON type "%".',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                jsonb_typeof(v_value)
            USING
                ERRCODE = '22023',
                HINT = 'Use a numeric JSON value such as -50, 0, 10.5, or 110.55.';
        END IF;


        BEGIN
            v_max := (v_value #>> '{}')::numeric;

        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
        THEN
            RAISE EXCEPTION
                'Invalid maximum percentage value "%" for %.%.%. '
                'Expected a valid PostgreSQL numeric value.',
                v_value #>> '{}',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22P02';
        END;

    ELSE
        v_max := NULL;
    END IF;


    ------------------------------------------------------------------
    -- 11. Validate MIN <= MAX
    --
    -- No 0-100 restriction is applied.
    --
    -- Examples allowed:
    --   min = -50,    max = 110
    --   min = -50.55, max = 110.55
    --   min = -1000,  max = 5000
    ------------------------------------------------------------------

    IF v_min IS NOT NULL
       AND v_max IS NOT NULL
       AND v_min > v_max
    THEN
        RAISE EXCEPTION
            'Invalid percentage validation configuration for %.%.%. '
            'min (%) cannot be greater than max (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min,
            v_max
        USING
            ERRCODE = '22023',
            HINT = 'Set min less than or equal to max.';
    END IF;


    ------------------------------------------------------------------
    -- 12. Build CHECK expression
    --
    -- Examples:
    --
    -- min only:
    --     column >= -50
    --
    -- max only:
    --     column <= 110
    --
    -- both:
    --     column >= -50.55
    --     AND column <= 110.55
    ------------------------------------------------------------------

    v_check_expression := NULL;


    IF v_min IS NOT NULL THEN

        v_check_expression := format(
            '%I >= %L::numeric',
            p_node_api_name,
            v_min::text
        );

    END IF;


    IF v_max IS NOT NULL THEN

        IF v_check_expression IS NOT NULL THEN
            v_check_expression := v_check_expression || ' AND ';
        END IF;

        v_check_expression := v_check_expression || format(
            '%I <= %L::numeric',
            p_node_api_name,
            v_max::text
        );

    END IF;


    ------------------------------------------------------------------
    -- 13. Resolve generated constraint name
    ------------------------------------------------------------------

    v_constraint_name := format(
        'chk_%s_%s_validation',
        p_table_api_name,
        p_node_api_name
    );


    ------------------------------------------------------------------
    -- 14. Serialize concurrent operations
    --
    -- Prevents concurrent sessions from modifying the same generated
    -- constraint simultaneously.
    ------------------------------------------------------------------

    PERFORM pg_advisory_xact_lock(
        hashtextextended(
            format(
                '%s.%s',
                v_relation_oid::text,
                v_constraint_name
            ),
            0
        )
    );


    ------------------------------------------------------------------
    -- 15. Drop existing generated constraint
    ------------------------------------------------------------------

    v_sql := format(
        'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- 16. No effective rule
    --
    -- This protects against CHECK(NULL).
    ------------------------------------------------------------------

    IF v_check_expression IS NULL
       OR btrim(v_check_expression) = ''
    THEN
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- 17. Create generated CHECK constraint
    --
    -- PostgreSQL CHECK constraints allow NULL values.
    -- NOT NULL is intentionally handled separately.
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

    EXECUTE v_sql;


    RETURN;

END;
$function$
;
