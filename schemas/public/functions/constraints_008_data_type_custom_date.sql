-- DROP FUNCTION public.constraints_008_data_type_custom_date(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_008_data_type_custom_date(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_earliest_allowed_date  date;
    v_latest_allowed_date   date;

    v_constraint_name       text;
    v_check_expression      text;
    v_sql                   text;

    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_base_type_oid         oid;

    v_actual_data_type      text;
    v_base_data_type        text;

    v_config_key            text;
    v_config_value          text;
BEGIN
    ------------------------------------------------------------------
    -- Validate function inputs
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
    -- Resolve target table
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
            USING ERRCODE = '42P01';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target column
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
            USING ERRCODE = '42703';
    END IF;

    ------------------------------------------------------------------
    -- Resolve the base type.
    --
    -- This supports:
    --   date
    --   custom_domain AS date
    --   domain based on another date domain
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typname,
            t.typnamespace,
            t.typbasetype,
            0 AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            parent_type.oid,
            parent_type.typname,
            parent_type.typnamespace,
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
        format_type(tc.oid, NULL),
        format_type(
            (
                SELECT tc2.oid
                FROM type_chain AS tc2
                WHERE tc2.typbasetype = 0
                ORDER BY tc2.depth DESC
                LIMIT 1
            ),
            NULL
        )
    INTO
        v_base_type_oid,
        v_actual_data_type,
        v_base_data_type
    FROM type_chain AS tc
    WHERE tc.typbasetype = 0
    ORDER BY tc.depth DESC
    LIMIT 1;

    ------------------------------------------------------------------
    -- Validate target column data type
    ------------------------------------------------------------------

    IF v_base_type_oid <> '1082'::oid THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. Expected date or a domain '
            'based on date, but found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Constraint name
    ------------------------------------------------------------------

    v_constraint_name := format(
        'chk_%s_%s_validation',
        p_table_api_name,
        p_node_api_name
    );

    ------------------------------------------------------------------
    -- Remove the previously generated constraint first.
    --
    -- This also allows the function to remove validation when the
    -- configuration is NULL, empty, or contains no effective rules.
    ------------------------------------------------------------------

    v_sql := format(
        'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );

    EXECUTE v_sql;

    ------------------------------------------------------------------
    -- No configuration means no generated validation constraint.
    ------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Configuration must be a JSON object.
    ------------------------------------------------------------------

    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'Expected a JSON object, received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate configuration keys.
    ------------------------------------------------------------------

    FOR v_config_key IN
        SELECT key
        FROM jsonb_object_keys(p_validation_config) AS key
    LOOP
        IF v_config_key NOT IN
        (
            'earliest_allowed_date',
            'latest_allowed_date'
        )
        THEN
            RAISE EXCEPTION
                'Unsupported validation configuration key "%" for %.%.%. '
                'Allowed keys are: earliest_allowed_date, '
                'latest_allowed_date.',
                v_config_key,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    ------------------------------------------------------------------
    -- Read and validate earliest_allowed_date
    ------------------------------------------------------------------

    v_config_value := NULLIF(
        btrim(p_validation_config ->> 'earliest_allowed_date'),
        ''
    );

    IF v_config_value IS NOT NULL THEN
        BEGIN
            v_earliest_allowed_date := v_config_value::date;
        EXCEPTION
            WHEN SQLSTATE '22007' OR SQLSTATE '22008' THEN
                RAISE EXCEPTION
                    'Invalid earliest_allowed_date "%" for %.%.%. '
                    'Expected a valid date in YYYY-MM-DD format.',
                    v_config_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22007';
        END;
    ELSE
        v_earliest_allowed_date := NULL;
    END IF;

    ------------------------------------------------------------------
    -- Read and validate latest_allowed_date
    ------------------------------------------------------------------

    v_config_value := NULLIF(
        btrim(p_validation_config ->> 'latest_allowed_date'),
        ''
    );

    IF v_config_value IS NOT NULL THEN
        BEGIN
            v_latest_allowed_date := v_config_value::date;
        EXCEPTION
            WHEN SQLSTATE '22007' OR SQLSTATE '22008' THEN
                RAISE EXCEPTION
                    'Invalid latest_allowed_date "%" for %.%.%. '
                    'Expected a valid date in YYYY-MM-DD format.',
                    v_config_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22007';
        END;
    ELSE
        v_latest_allowed_date := NULL;
    END IF;

    ------------------------------------------------------------------
    -- Validate date range
    ------------------------------------------------------------------

    IF v_earliest_allowed_date IS NOT NULL
       AND v_latest_allowed_date IS NOT NULL
       AND v_earliest_allowed_date > v_latest_allowed_date
    THEN
        RAISE EXCEPTION
            'Invalid date configuration for %.%.%. '
            'Earliest Allowed Date (%) cannot be later than '
            'Latest Allowed Date (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_earliest_allowed_date,
            v_latest_allowed_date
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Build CHECK expression
    ------------------------------------------------------------------

    v_check_expression := NULL;

    IF v_earliest_allowed_date IS NOT NULL THEN
        v_check_expression := format(
            '%I >= DATE %L',
            p_node_api_name,
            v_earliest_allowed_date::text
        );
    END IF;

    IF v_latest_allowed_date IS NOT NULL THEN
        IF v_check_expression IS NOT NULL THEN
            v_check_expression := v_check_expression || ' AND ';
        END IF;

        v_check_expression := v_check_expression || format(
            '%I <= DATE %L',
            p_node_api_name,
            v_latest_allowed_date::text
        );
    END IF;

    ------------------------------------------------------------------
    -- If no effective validation rule exists, do not create CHECK(NULL)
    ------------------------------------------------------------------

    IF v_check_expression IS NULL
       OR btrim(v_check_expression) = ''
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Create generated CHECK constraint.
    --
    -- NULL values pass a PostgreSQL CHECK constraint. If the column must
    -- also be mandatory, NOT NULL must be handled separately.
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
