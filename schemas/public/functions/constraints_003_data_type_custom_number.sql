-- DROP FUNCTION public.constraints_003_data_type_custom_number(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_003_data_type_custom_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_table_oid            oid;
    v_column_type_oid      oid;
    v_column_type          text;
    v_base_type_name       text;
    v_type_schema_name     text;
    v_type_name            text;
    v_type_kind             "char";

    v_min                  numeric;
    v_max                  numeric;

    v_config               jsonb;
    v_config_key           text;
    v_config_value         jsonb;
    v_numeric_text         text;

    v_base_constraint_name text;
    v_constraint_name      text;
    v_check_expression     text;
    v_lock_key             bigint;

    v_allowed_keys         CONSTANT text[] :=
        ARRAY['min', 'max'];
BEGIN
    ------------------------------------------------------------------
    -- Validate required arguments
    ------------------------------------------------------------------

    IF p_schema_name IS NULL
       OR p_table_api_name IS NULL
       OR p_node_api_name IS NULL
    THEN
        RAISE EXCEPTION
            'Schema name, table API name, and node API name are required.'
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate identifier format
    --
    -- This framework intentionally supports API-style identifiers only.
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
    -- Normalize validation configuration
    ------------------------------------------------------------------

    v_config := COALESCE(
        p_validation_config,
        '{}'::jsonb
    );

    ------------------------------------------------------------------
    -- Configuration must be a JSON object
    ------------------------------------------------------------------

    IF jsonb_typeof(v_config) <> 'object' THEN
        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Validate configuration keys
    ------------------------------------------------------------------

    FOR v_config_key IN
        SELECT jsonb_object_keys(v_config)
    LOOP
        IF NOT (v_config_key = ANY (v_allowed_keys)) THEN
            RAISE EXCEPTION
                'Unsupported validation key "%" for %.%.%. '
                'Allowed keys are: min, max.',
                v_config_key,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    ------------------------------------------------------------------
    -- Parse minimum
    ------------------------------------------------------------------

    v_min := NULL;

    IF v_config ? 'min' THEN

        v_config_value := v_config -> 'min';

        IF v_config_value = 'null'::jsonb THEN
            v_min := NULL;

        ELSIF jsonb_typeof(v_config_value) <> 'number' THEN
            RAISE EXCEPTION
                'Validation key "min" for %.%.% must be a JSON number or null.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';

        ELSE
            v_numeric_text := btrim(
                v_config ->> 'min'
            );

            /*
             * Only signed whole-number notation is accepted.
             *
             * Accepted:
             *   0
             *   10
             *   -10
             *
             * Rejected:
             *   10.0
             *   10.5
             *   1e2
             *   -2.75
             */
            IF v_numeric_text !~ '^-?[0-9]+$' THEN
                RAISE EXCEPTION
                    'Validation key "min" for %.%.% must be a whole number. '
                    'Decimal and exponent values are not allowed: %.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_numeric_text
                    USING ERRCODE = '22023';
            END IF;

            BEGIN
                v_min := v_numeric_text::numeric;

            EXCEPTION
                WHEN invalid_text_representation
                  OR numeric_value_out_of_range
                THEN
                    RAISE EXCEPTION
                        'Invalid whole-number value for "min" in %.%.%: "%".',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name,
                        v_numeric_text
                        USING ERRCODE = '22023';
            END;
        END IF;
    END IF;

    ------------------------------------------------------------------
    -- Parse maximum
    ------------------------------------------------------------------

    v_max := NULL;

    IF v_config ? 'max' THEN

        v_config_value := v_config -> 'max';

        IF v_config_value = 'null'::jsonb THEN
            v_max := NULL;

        ELSIF jsonb_typeof(v_config_value) <> 'number' THEN
            RAISE EXCEPTION
                'Validation key "max" for %.%.% must be a JSON number or null.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';

        ELSE
            v_numeric_text := btrim(
                v_config ->> 'max'
            );

            /*
             * Only signed whole-number notation is accepted.
             */
            IF v_numeric_text !~ '^-?[0-9]+$' THEN
                RAISE EXCEPTION
                    'Validation key "max" for %.%.% must be a whole number. '
                    'Decimal and exponent values are not allowed: %.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_numeric_text
                    USING ERRCODE = '22023';
            END IF;

            BEGIN
                v_max := v_numeric_text::numeric;

            EXCEPTION
                WHEN invalid_text_representation
                  OR numeric_value_out_of_range
                THEN
                    RAISE EXCEPTION
                        'Invalid whole-number value for "max" in %.%.%: "%".',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name,
                        v_numeric_text
                        USING ERRCODE = '22023';
            END;
        END IF;
    END IF;

    ------------------------------------------------------------------
    -- Validate minimum and maximum range
    ------------------------------------------------------------------

    IF v_min IS NOT NULL
       AND v_max IS NOT NULL
       AND v_min > v_max
    THEN
        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'min (%) cannot be greater than max (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min,
            v_max
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target table
    ------------------------------------------------------------------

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
            USING ERRCODE = '42P01';
    END IF;

    ------------------------------------------------------------------
    -- Validate relation type
    --
    -- r = ordinary table
    -- p = partitioned table
    ------------------------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_class AS c
        WHERE c.oid = v_table_oid
          AND c.relkind IN ('r', 'p')
    )
    THEN
        RAISE EXCEPTION
            'Target relation %.% is not a supported table.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42809';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target column and datatype
    ------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod),
        n.nspname,
        t.typname,
        t.typtype,
        CASE
            WHEN t.typtype = 'd'
                THEN format_type(t.typbasetype, NULL)
            ELSE
                format_type(t.oid, NULL)
        END
    INTO
        v_column_type_oid,
        v_column_type,
        v_type_schema_name,
        v_type_name,
        v_type_kind,
        v_base_type_name
    FROM pg_catalog.pg_attribute AS a
    JOIN pg_catalog.pg_type AS t
      ON t.oid = a.atttypid
    JOIN pg_catalog.pg_namespace AS n
      ON n.oid = t.typnamespace
    WHERE a.attrelid = v_table_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';
    END IF;

    ------------------------------------------------------------------
    -- Validate supported datatype
    --
    -- Allowed:
    --   smallint
    --   integer
    --   bigint
    --   public.custom_number domain
    --
    -- The custom_number domain is explicitly allowed even though its
    -- base datatype is numeric.
    --
    -- Ordinary numeric/decimal columns remain rejected.
    ------------------------------------------------------------------

    IF NOT
    (
        v_base_type_name IN
        (
            'smallint',
            'integer',
            'bigint'
        )

        OR

        (
            v_type_kind = 'd'
            AND v_type_schema_name = 'public'
            AND v_type_name = 'custom_number'
        )
    )
    THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". '
            'Resolved base datatype is "%". '
            'Expected smallint, integer, bigint, or public.custom_number. '
            'Decimal and floating-point datatypes are not allowed.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type,
            v_base_type_name
            USING ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Generate deterministic constraint name
    --
    -- PostgreSQL identifiers are limited to 63 bytes.
    ------------------------------------------------------------------

    v_base_constraint_name :=
        format(
            'chk_%s_%s_validation',
            p_table_api_name,
            p_node_api_name
        );

    v_constraint_name :=
        format(
            '%s_%s',
            left(
                regexp_replace(
                    v_base_constraint_name,
                    '[^a-zA-Z0-9_]+',
                    '_',
                    'g'
                ),
                63 - 1 - 12
            ),
            left(
                md5(v_base_constraint_name),
                12
            )
        );

    ------------------------------------------------------------------
    -- Serialize concurrent constraint operations
    ------------------------------------------------------------------

    v_lock_key :=
        hashtextextended(
            format(
                '%I.%I.%I',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            ),
            0
        );

    PERFORM pg_advisory_xact_lock(
        v_lock_key
    );

    ------------------------------------------------------------------
    -- Remove existing generated constraint
    ------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );

    ------------------------------------------------------------------
    -- No active validation configured
    ------------------------------------------------------------------

    IF v_min IS NULL
       AND v_max IS NULL
    THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Build CHECK expression
    ------------------------------------------------------------------

    v_check_expression := NULL;

    IF v_min IS NOT NULL THEN
        v_check_expression :=
            format(
                '%I >= %s',
                p_node_api_name,
                v_min
            );
    END IF;

    IF v_max IS NOT NULL THEN

        IF v_check_expression IS NULL THEN
            v_check_expression :=
                format(
                    '%I <= %s',
                    p_node_api_name,
                    v_max
                );
        ELSE
            v_check_expression :=
                v_check_expression
                || ' AND '
                || format(
                    '%I <= %s',
                    p_node_api_name,
                    v_max
                );
        END IF;

    END IF;

    ------------------------------------------------------------------
    -- Create generated CHECK constraint
    ------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         ADD CONSTRAINT %I
         CHECK (%s)',
        p_schema_name,
        p_table_api_name,
        v_constraint_name,
        v_check_expression
    );

    RETURN;
END;
$function$
;
