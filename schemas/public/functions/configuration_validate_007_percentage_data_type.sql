-- DROP FUNCTION public.configuration_validate_007_percentage_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_007_percentage_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    ------------------------------------------------------------------
    -- Configuration values
    ------------------------------------------------------------------
    v_min                  numeric;
    v_max                  numeric;
    v_default_percentage   numeric;

    ------------------------------------------------------------------
    -- JSON validation
    ------------------------------------------------------------------
    v_config_key           text;
    v_config_value         jsonb;
    v_config_value_type    text;

    ------------------------------------------------------------------
    -- PostgreSQL catalog metadata
    ------------------------------------------------------------------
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
    -- 2. Resolve target table
    --
    -- Supported relation types:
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
            USING ERRCODE = '42P01';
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
            USING ERRCODE = '42703';
    END IF;


    ------------------------------------------------------------------
    -- 4. Resolve underlying base data type
    --
    -- Supports:
    --   smallint
    --   integer
    --   bigint
    --   real
    --   double precision
    --   numeric
    --
    -- Also supports:
    --   numeric domains
    --   nested numeric domains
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
    -- 5. Validate target data type
    --
    -- PostgreSQL type OIDs:
    --
    --   20   bigint
    --   21   smallint
    --   23   integer
    --   700  real
    --   701  double precision
    --   1700 numeric
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        '20'::oid,
        '21'::oid,
        '23'::oid,
        '700'::oid,
        '701'::oid,
        '1700'::oid
    )
    THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. '
            'Expected a numeric data type or a domain based on a numeric '
            'data type, but found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;


    ------------------------------------------------------------------
    -- 6. Validate configuration container
    --
    -- Accepted:
    --   NULL
    --   JSON null
    --   {}
    --   JSON object containing min/max
    --
    -- JSON null is treated as no configuration.
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> 'null'::jsonb
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'Invalid percentage validation configuration for %.%.%. '
            'Expected a JSON object, JSON null, or SQL NULL; received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 7. Initialize configuration
    ------------------------------------------------------------------

    v_min := NULL;
    v_max := NULL;


    ------------------------------------------------------------------
    -- 8. Validate configuration keys and values
    --
    -- Supported keys:
    --   min
    --   max
    --
    -- Values must be JSON numbers.
    --
    -- Examples accepted:
    --   -50
    --   110
    --   -50.55
    --   110.55
    --   1000.123456
    --
    -- Examples rejected:
    --   "50"
    --   true
    --   false
    --   []
    --   {}
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> 'null'::jsonb
       AND p_validation_config <> '{}'::jsonb
    THEN

        ----------------------------------------------------------------
        -- 8.1 Validate supported keys
        ----------------------------------------------------------------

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
                    USING ERRCODE = '22023';
            END IF;

        END LOOP;


        ----------------------------------------------------------------
        -- 8.2 Validate min
        ----------------------------------------------------------------

        IF p_validation_config ? 'min' THEN

            v_config_value :=
                p_validation_config -> 'min';

            v_config_value_type :=
                jsonb_typeof(v_config_value);

            IF v_config_value_type <> 'number' THEN
                RAISE EXCEPTION
                    'Invalid minimum percentage configuration for %.%.%. '
                    'Expected min to be a JSON number, received JSON type "%".',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_config_value_type
                    USING ERRCODE = '22023';
            END IF;

            BEGIN

                v_min :=
                    v_config_value #>> '{}';

                v_min :=
                    v_min::numeric;

            EXCEPTION
                WHEN SQLSTATE '22P02'
                  OR SQLSTATE '22003'
                THEN

                    RAISE EXCEPTION
                        'Invalid minimum percentage "%" for %.%.%. '
                        'Expected a valid numeric value.',
                        v_config_value #>> '{}',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING ERRCODE = '22P02';

            END;

        END IF;


        ----------------------------------------------------------------
        -- 8.3 Validate max
        ----------------------------------------------------------------

        IF p_validation_config ? 'max' THEN

            v_config_value :=
                p_validation_config -> 'max';

            v_config_value_type :=
                jsonb_typeof(v_config_value);

            IF v_config_value_type <> 'number' THEN
                RAISE EXCEPTION
                    'Invalid maximum percentage configuration for %.%.%. '
                    'Expected max to be a JSON number, received JSON type "%".',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_config_value_type
                    USING ERRCODE = '22023';
            END IF;

            BEGIN

                v_max :=
                    v_config_value #>> '{}';

                v_max :=
                    v_max::numeric;

            EXCEPTION
                WHEN SQLSTATE '22P02'
                  OR SQLSTATE '22003'
                THEN

                    RAISE EXCEPTION
                        'Invalid maximum percentage "%" for %.%.%. '
                        'Expected a valid numeric value.',
                        v_config_value #>> '{}',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING ERRCODE = '22P02';

            END;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 9. Reject non-finite configuration values
    ------------------------------------------------------------------

    IF v_min IS NOT NULL
       AND v_min::text IN ('NaN', 'Infinity', '-Infinity')
    THEN
        RAISE EXCEPTION
            'Invalid minimum percentage for %.%.%. '
            'NaN and Infinity values are not allowed.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;


    IF v_max IS NOT NULL
       AND v_max::text IN ('NaN', 'Infinity', '-Infinity')
    THEN
        RAISE EXCEPTION
            'Invalid maximum percentage for %.%.%. '
            'NaN and Infinity values are not allowed.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 10. Validate min <= max
    --
    -- There is intentionally NO 0–100 restriction.
    --
    -- Valid examples:
    --
    --   {"min": -50, "max": 110}
    --   {"min": -50.55, "max": 110.55}
    --   {"min": -1000, "max": 1000}
    --   {"min": 25, "max": 250}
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
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 11. No default value to validate
    ------------------------------------------------------------------

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- 12. Parse default percentage
    ------------------------------------------------------------------

    BEGIN

        v_default_percentage :=
            btrim(p_default_value)::numeric;

    EXCEPTION
        WHEN SQLSTATE '22P02'
          OR SQLSTATE '22003'
        THEN

            RAISE EXCEPTION
                'Invalid default percentage "%" for %.%.%. '
                'Expected a valid numeric value.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22P02';

    END;


    ------------------------------------------------------------------
    -- 13. Reject non-finite default values
    ------------------------------------------------------------------

    IF v_default_percentage::text IN
    (
        'NaN',
        'Infinity',
        '-Infinity'
    )
    THEN
        RAISE EXCEPTION
            'Invalid default percentage "%" for %.%.%. '
            'NaN and Infinity values are not allowed.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 14. Validate default against configured minimum
    ------------------------------------------------------------------

    IF v_min IS NOT NULL
       AND v_default_percentage < v_min
    THEN
        RAISE EXCEPTION
            'Invalid default percentage % for %.%.%. '
            'Default percentage cannot be less than configured min %.',
            v_default_percentage,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 15. Validate default against configured maximum
    ------------------------------------------------------------------

    IF v_max IS NOT NULL
       AND v_default_percentage > v_max
    THEN
        RAISE EXCEPTION
            'Invalid default percentage % for %.%.%. '
            'Default percentage cannot be greater than configured max %.',
            v_default_percentage,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_max
            USING ERRCODE = '22023';
    END IF;


    ------------------------------------------------------------------
    -- 16. Integer target validation
    --
    -- Reject decimal defaults for:
    --   smallint
    --   integer
    --   bigint
    --
    -- This prevents PostgreSQL from silently rounding the configured
    -- metadata value.
    ------------------------------------------------------------------

    IF v_base_type_oid IN
    (
        '20'::oid,
        '21'::oid,
        '23'::oid
    )
    AND v_default_percentage <> trunc(v_default_percentage)
    THEN

        RAISE EXCEPTION
            'Default percentage % cannot be assigned to integer data type '
            '% for %.%.%. Integer percentage defaults must be whole numbers.',
            v_default_percentage,
            v_base_data_type,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 17. Confirm assignment to actual target type/domain
    --
    -- This is especially important for custom numeric domains because
    -- the domain itself may contain additional CHECK constraints.
    ------------------------------------------------------------------

    BEGIN

        EXECUTE format(
            'SELECT ($1::numeric)::%s',
            v_actual_data_type
        )
        USING v_default_percentage;

    EXCEPTION
        WHEN SQLSTATE '22003'
          OR SQLSTATE '22P02'
          OR SQLSTATE '23514'
          OR SQLSTATE '42804'
        THEN

            RAISE EXCEPTION
                'Default percentage % cannot be assigned to %.%.% '
                'of data type %.',
                v_default_percentage,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_data_type
                USING ERRCODE = '42804';

    END;


    ------------------------------------------------------------------
    -- 18. Successful validation
    ------------------------------------------------------------------

    RETURN;

END;

$function$
;
