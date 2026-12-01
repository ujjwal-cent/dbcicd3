-- DROP FUNCTION public.constraints_009_data_type_datetime(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_009_data_type_datetime(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_earliest_allowed_datetime  timestamptz;
    v_latest_allowed_datetime    timestamptz;

    v_constraint_name            text;
    v_check_expression            text;
    v_sql                         text;

    v_column_type_oid             oid;
    v_column_type                 regtype;
    v_base_type_oid               oid;
    v_base_type                   regtype;

    v_relation_oid                oid;
    v_relation_kind               "char";

    v_allowed_keys                text[] := ARRAY[
        'earliest_allowed_datetime',
        'latest_allowed_datetime'
    ];

    v_config_key                  text;
    v_unknown_keys                text[];
BEGIN
    ------------------------------------------------------------------
    -- Validate required identifiers
    ------------------------------------------------------------------
    IF p_schema_name IS NULL
       OR btrim(p_schema_name) = ''
    THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF p_table_api_name IS NULL
       OR btrim(p_table_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF p_node_api_name IS NULL
       OR btrim(p_node_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate JSON configuration type
    ------------------------------------------------------------------
    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'Invalid datetime validation configuration for %.%.%. '
            'Expected a JSON object, received %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
        USING
            ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Build deterministic constraint name
    ------------------------------------------------------------------
    v_constraint_name := format(
        'chk_%s_%s_validation',
        p_table_api_name,
        p_node_api_name
    );

    ------------------------------------------------------------------
    -- Resolve target relation
    ------------------------------------------------------------------
    SELECT
        c.oid,
        c.relkind
    INTO STRICT
        v_relation_oid,
        v_relation_kind
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');

    ------------------------------------------------------------------
    -- Resolve target column
    ------------------------------------------------------------------
    SELECT
        a.atttypid,
        a.atttypid::regtype
    INTO STRICT
        v_column_type_oid,
        v_column_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    ------------------------------------------------------------------
    -- Resolve the underlying base type.
    --
    -- This supports:
    --   timestamp with time zone
    --   custom domains based on timestamptz
    ------------------------------------------------------------------
    WITH RECURSIVE domain_chain AS
    (
        SELECT
            t.oid                    AS type_oid,
            t.typtype                AS type_kind,
            t.typbasetype            AS base_type_oid,
            0                        AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            base_type.oid            AS type_oid,
            base_type.typtype        AS type_kind,
            base_type.typbasetype    AS base_type_oid,
            dc.depth + 1             AS depth
        FROM domain_chain AS dc
        INNER JOIN pg_catalog.pg_type AS base_type
            ON base_type.oid = dc.base_type_oid
        WHERE dc.type_kind = 'd'
          AND dc.depth < 32
    )
    SELECT
        dc.type_oid,
        dc.type_oid::regtype
    INTO
        v_base_type_oid,
        v_base_type
    FROM domain_chain AS dc
    WHERE dc.type_kind <> 'd'
    ORDER BY dc.depth DESC
    LIMIT 1;

    ------------------------------------------------------------------
    -- Ensure target column is datetime-compatible
    ------------------------------------------------------------------
    IF v_base_type_oid <> 'pg_catalog.timestamptz'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid datetime target column %.%.%. '
            'Column type is %, but expected timestamp with time zone '
            'or a domain based on timestamp with time zone.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Validate supported configuration keys
    ------------------------------------------------------------------
    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
    THEN
        SELECT array_agg(key ORDER BY key)
        INTO v_unknown_keys
        FROM jsonb_object_keys(p_validation_config) AS key
        WHERE NOT (key = ANY (v_allowed_keys));

        IF v_unknown_keys IS NOT NULL
        THEN
            RAISE EXCEPTION
                'Unsupported datetime validation configuration key(s) '
                'for %.%.%: %.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                array_to_string(v_unknown_keys, ', ')
            USING
                ERRCODE = '22023',
                HINT = 'Allowed keys are earliest_allowed_datetime and latest_allowed_datetime.';
        END IF;
    END IF;

    ------------------------------------------------------------------
    -- Parse earliest allowed datetime
    ------------------------------------------------------------------
    BEGIN
        v_earliest_allowed_datetime :=
            NULLIF(
                btrim(
                    p_validation_config
                        ->> 'earliest_allowed_datetime'
                ),
                ''
            )::timestamptz;
    EXCEPTION
        WHEN invalid_datetime_format
          OR datetime_field_overflow
          OR data_exception
        THEN
            RAISE EXCEPTION
                'Invalid earliest_allowed_datetime "%" for %.%.%. '
                'Expected a valid timestamp with time zone value.',
                p_validation_config
                    ->> 'earliest_allowed_datetime',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22007';
    END;

    ------------------------------------------------------------------
    -- Parse latest allowed datetime
    ------------------------------------------------------------------
    BEGIN
        v_latest_allowed_datetime :=
            NULLIF(
                btrim(
                    p_validation_config
                        ->> 'latest_allowed_datetime'
                ),
                ''
            )::timestamptz;
    EXCEPTION
        WHEN invalid_datetime_format
          OR datetime_field_overflow
          OR data_exception
        THEN
            RAISE EXCEPTION
                'Invalid latest_allowed_datetime "%" for %.%.%. '
                'Expected a valid timestamp with time zone value.',
                p_validation_config
                    ->> 'latest_allowed_datetime',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22007';
    END;

    ------------------------------------------------------------------
    -- Validate datetime range
    ------------------------------------------------------------------
    IF v_earliest_allowed_datetime IS NOT NULL
       AND v_latest_allowed_datetime IS NOT NULL
       AND v_earliest_allowed_datetime >
           v_latest_allowed_datetime
    THEN
        RAISE EXCEPTION
            'Invalid datetime configuration for %.%.%. '
            'Earliest Allowed Date & Time (%) cannot be later than '
            'Latest Allowed Date & Time (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_earliest_allowed_datetime,
            v_latest_allowed_datetime
        USING
            ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Always remove the previously generated constraint first.
    ------------------------------------------------------------------
    v_sql := format(
        'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );

    EXECUTE v_sql;

    ------------------------------------------------------------------
    -- No active configuration: leave the generated constraint removed.
    ------------------------------------------------------------------
    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
       OR (
            v_earliest_allowed_datetime IS NULL
            AND v_latest_allowed_datetime IS NULL
          )
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Build CHECK expression
    ------------------------------------------------------------------
    v_check_expression := NULL;

    ------------------------------------------------------------------
    -- Earliest allowed datetime
    ------------------------------------------------------------------
    IF v_earliest_allowed_datetime IS NOT NULL
    THEN
        v_check_expression := format(
            '%I >= %L::timestamptz',
            p_node_api_name,
            v_earliest_allowed_datetime
        );
    END IF;

    ------------------------------------------------------------------
    -- Latest allowed datetime
    ------------------------------------------------------------------
    IF v_latest_allowed_datetime IS NOT NULL
    THEN
        IF v_check_expression IS NOT NULL
        THEN
            v_check_expression :=
                v_check_expression || ' AND ';
        END IF;

        v_check_expression := v_check_expression || format(
            '%I <= %L::timestamptz',
            p_node_api_name,
            v_latest_allowed_datetime
        );
    END IF;

    ------------------------------------------------------------------
    -- Defensive guard: never create CHECK (NULL)
    ------------------------------------------------------------------
    IF v_check_expression IS NULL
       OR btrim(v_check_expression) = ''
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Create validated CHECK constraint.
    --
    -- NOT VALID is intentionally not used. Existing data must also
    -- satisfy the datetime rule immediately.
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

EXCEPTION
    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Target datetime column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple metadata matches found for target datetime column %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '21000';
END;
$function$
;
