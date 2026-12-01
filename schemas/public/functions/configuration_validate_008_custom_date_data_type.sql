-- DROP FUNCTION public.configuration_validate_008_custom_date_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_008_custom_date_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_earliest_allowed_date  date;
    v_latest_allowed_date   date;
    v_default_date           date;

    v_config_key             text;
    v_config_value           text;

    v_relation_oid           oid;
    v_column_type_oid        oid;
    v_base_type_oid          oid;

    v_actual_data_type       text;
    v_base_data_type         text;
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
    -- Resolve the underlying base type.
    --
    -- Supports:
    --   date
    --   custom domains based on date
    --   nested domains based on date domains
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
    -- Validate target data type
    ------------------------------------------------------------------

    IF v_base_type_oid <> '1082'::oid THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. Expected date or a '
            'domain based on date, but found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- NULL or empty configuration means no configuration to validate.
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
            'Invalid custom date validation configuration for %.%.%. '
            'Expected a JSON object, received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate supported configuration keys.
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
                'Unsupported custom date validation key "%" for %.%.%. '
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
    -- Validate earliest_allowed_date
    ------------------------------------------------------------------

    v_config_value := NULLIF(
        btrim(p_validation_config ->> 'earliest_allowed_date'),
        ''
    );

    IF v_config_value IS NOT NULL THEN
        BEGIN
            v_earliest_allowed_date := v_config_value::date;
        EXCEPTION
            WHEN SQLSTATE '22007'
              OR SQLSTATE '22008'
        THEN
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
    -- Validate latest_allowed_date
    ------------------------------------------------------------------

    v_config_value := NULLIF(
        btrim(p_validation_config ->> 'latest_allowed_date'),
        ''
    );

    IF v_config_value IS NOT NULL THEN
        BEGIN
            v_latest_allowed_date := v_config_value::date;
        EXCEPTION
            WHEN SQLSTATE '22007'
              OR SQLSTATE '22008'
        THEN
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
            'Invalid custom date configuration for %.%.%. '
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
    -- NULL or empty default does not require default-date validation.
    ------------------------------------------------------------------

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Validate default value format
    ------------------------------------------------------------------

    BEGIN
        v_default_date := btrim(p_default_value)::date;
    EXCEPTION
        WHEN SQLSTATE '22007'
          OR SQLSTATE '22008'
    THEN
        RAISE EXCEPTION
            'Invalid default date "%" for %.%.%. '
            'Expected a valid date in YYYY-MM-DD format.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22007';
    END;

    ------------------------------------------------------------------
    -- Validate default against earliest_allowed_date
    ------------------------------------------------------------------

    IF v_earliest_allowed_date IS NOT NULL
       AND v_default_date < v_earliest_allowed_date
    THEN
        RAISE EXCEPTION
            'Invalid default date "%" for %.%.%. '
            'Default date cannot be earlier than earliest_allowed_date "%".',
            v_default_date,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_earliest_allowed_date
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate default against latest_allowed_date
    ------------------------------------------------------------------

    IF v_latest_allowed_date IS NOT NULL
       AND v_default_date > v_latest_allowed_date
    THEN
        RAISE EXCEPTION
            'Invalid default date "%" for %.%.%. '
            'Default date cannot be later than latest_allowed_date "%".',
            v_default_date,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_latest_allowed_date
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Final validation:
    -- Confirm that the default can be cast to the actual target type.
    -- This supports date domains and nested date domains.
    ------------------------------------------------------------------

    BEGIN
        EXECUTE format(
            'SELECT ($1::date)::%s',
            v_actual_data_type
        )
        USING v_default_date;
    EXCEPTION
        WHEN OTHERS THEN
            RAISE EXCEPTION
                'Default date "%" cannot be assigned to %.%.% '
                'of data type %.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_data_type
                USING ERRCODE = '42804';
    END;

    RETURN;
END;
$function$
;
