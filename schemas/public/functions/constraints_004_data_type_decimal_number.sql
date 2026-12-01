-- DROP FUNCTION public.constraints_004_data_type_decimal_number(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_004_data_type_decimal_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_min                    numeric;
    v_max                    numeric;
    v_decimal_digits         integer;

    v_constraint_name        text;
    v_check_expression       text;
    v_sql                    text;

    v_schema_name            text;
    v_table_api_name         text;
    v_node_api_name          text;

    v_relation_oid            oid;
    v_column_oid              oid;
    v_column_type            regtype;

    v_config_key              text;

    v_allowed_keys            constant text[] :=
        ARRAY[
            'min',
            'max',
            'decimal_digits'
        ];
BEGIN
    /*
     * ============================================================
     * 1. Normalize and validate identifiers
     * ============================================================
     */

    v_schema_name :=
        NULLIF(btrim(p_schema_name), '');

    v_table_api_name :=
        NULLIF(btrim(p_table_api_name), '');

    v_node_api_name :=
        NULLIF(btrim(p_node_api_name), '');

    IF v_schema_name IS NULL THEN
        RAISE EXCEPTION
            'Schema name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid schema name.';
    END IF;

    IF v_table_api_name IS NULL THEN
        RAISE EXCEPTION
            'Table API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid table API name.';
    END IF;

    IF v_node_api_name IS NULL THEN
        RAISE EXCEPTION
            'Node API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid node API name.';
    END IF;


    /*
     * ============================================================
     * 2. Validate identifier format
     * ============================================================
     */

    IF v_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name "%".',
            v_schema_name
        USING
            ERRCODE = '42602';
    END IF;

    IF v_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name "%".',
            v_table_api_name
        USING
            ERRCODE = '42602';
    END IF;

    IF v_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name "%".',
            v_node_api_name
        USING
            ERRCODE = '42602';
    END IF;


    /*
     * ============================================================
     * 3. Validate target table
     * ============================================================
     */

    SELECT c.oid
    INTO v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = v_schema_name
      AND c.relname = v_table_api_name
      AND c.relkind IN ('r', 'p');

    IF v_relation_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist or is not a regular/partitioned table.',
            v_schema_name,
            v_table_api_name
        USING
            ERRCODE = '42P01';
    END IF;


    /*
     * ============================================================
     * 4. Validate target column
     * ============================================================
     */

    SELECT
        a.attnum,
        a.atttypid,
        a.atttypid::regtype
    INTO
        v_column_oid,
        v_column_oid,
        v_column_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = v_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF v_column_oid IS NULL THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
        USING
            ERRCODE = '42703';
    END IF;


    /*
     * ============================================================
     * 5. Validate target column data type
     *
     * Supports:
     *   smallint
     *   integer
     *   bigint
     *   numeric
     *   real
     *   double precision
     *   numeric domains, e.g. public.decimal1
     *
     * A domain is validated using its base type category rather
     * than its visible domain name.
     * ============================================================
     */

    IF NOT EXISTS (
        SELECT 1
        FROM pg_catalog.pg_attribute AS a
        INNER JOIN pg_catalog.pg_type AS t
            ON t.oid = a.atttypid
        LEFT JOIN pg_catalog.pg_type AS base_type
            ON base_type.oid = t.typbasetype
        WHERE a.attrelid = v_relation_oid
          AND a.attname = v_node_api_name
          AND a.attnum > 0
          AND NOT a.attisdropped
          AND COALESCE(
                base_type.typcategory,
                t.typcategory
              ) = 'N'
    )
    THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported data type "%". '
            'Decimal Number validation requires a numeric data type or a domain based on a numeric type.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804';
    END IF;


    /*
     * ============================================================
     * 6. Validate validation configuration object
     * ============================================================
     */

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
    THEN
        v_min := NULL;
        v_max := NULL;
        v_decimal_digits := NULL;
    ELSE

        IF jsonb_typeof(p_validation_config) <> 'object' THEN
            RAISE EXCEPTION
                'Validation configuration for %.%.% must be a JSON object.',
                v_schema_name,
                v_table_api_name,
                v_node_api_name
            USING
                ERRCODE = '22023';
        END IF;


        /*
         * ========================================================
         * 7. Reject unsupported configuration keys
         * ========================================================
         */

        FOR v_config_key IN
            SELECT key
            FROM jsonb_object_keys(p_validation_config) AS key
        LOOP
            IF NOT (v_config_key = ANY (v_allowed_keys)) THEN
                RAISE EXCEPTION
                    'Unsupported validation configuration key "%" for %.%.%. '
                    'Allowed keys are: min, max, decimal_digits.',
                    v_config_key,
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                USING
                    ERRCODE = '22023';
            END IF;
        END LOOP;


        /*
         * ========================================================
         * 8. Validate min
         * ========================================================
         */

        IF p_validation_config ? 'min' THEN

            IF jsonb_typeof(p_validation_config -> 'min') <> 'number' THEN
                RAISE EXCEPTION
                    'Validation key "min" for %.%.% must be a JSON number.',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                USING
                    ERRCODE = '22023';
            END IF;

            BEGIN
                v_min :=
                    (p_validation_config ->> 'min')::numeric;
            EXCEPTION
                WHEN invalid_text_representation
                  OR numeric_value_out_of_range
                THEN
                    RAISE EXCEPTION
                        'Invalid numeric value for "min" in %.%.%.',
                        v_schema_name,
                        v_table_api_name,
                        v_node_api_name
                    USING
                        ERRCODE = '22023';
            END;

        ELSE
            v_min := NULL;
        END IF;


        /*
         * ========================================================
         * 9. Validate max
         * ========================================================
         */

        IF p_validation_config ? 'max' THEN

            IF jsonb_typeof(p_validation_config -> 'max') <> 'number' THEN
                RAISE EXCEPTION
                    'Validation key "max" for %.%.% must be a JSON number.',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                USING
                    ERRCODE = '22023';
            END IF;

            BEGIN
                v_max :=
                    (p_validation_config ->> 'max')::numeric;
            EXCEPTION
                WHEN invalid_text_representation
                  OR numeric_value_out_of_range
                THEN
                    RAISE EXCEPTION
                        'Invalid numeric value for "max" in %.%.%.',
                        v_schema_name,
                        v_table_api_name,
                        v_node_api_name
                    USING
                        ERRCODE = '22023';
            END;

        ELSE
            v_max := NULL;
        END IF;


        /*
         * ========================================================
         * 10. Validate decimal_digits
         * ========================================================
         */

        IF p_validation_config ? 'decimal_digits' THEN

            IF jsonb_typeof(
                p_validation_config -> 'decimal_digits'
            ) <> 'number'
            THEN
                RAISE EXCEPTION
                    'Validation key "decimal_digits" for %.%.% must be a JSON integer.',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                USING
                    ERRCODE = '22023';
            END IF;

            IF (p_validation_config ->> 'decimal_digits')
               !~ '^[0-9]+$'
            THEN
                RAISE EXCEPTION
                    'decimal_digits (%) must be a non-negative integer for %.%.%.',
                    p_validation_config ->> 'decimal_digits',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                USING
                    ERRCODE = '22023';
            END IF;

            BEGIN
                v_decimal_digits :=
                    (p_validation_config ->> 'decimal_digits')::integer;
            EXCEPTION
                WHEN invalid_text_representation
                  OR numeric_value_out_of_range
                THEN
                    RAISE EXCEPTION
                        'Invalid integer value for "decimal_digits" in %.%.%.',
                        v_schema_name,
                        v_table_api_name,
                        v_node_api_name
                    USING
                        ERRCODE = '22023';
            END;

        ELSE
            v_decimal_digits := NULL;
        END IF;

    END IF;


    /*
     * ============================================================
     * 11. Validate min/max relationship
     * ============================================================
     */

    IF v_min IS NOT NULL
       AND v_max IS NOT NULL
       AND v_min > v_max
    THEN
        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'min (%) cannot be greater than max (%).',
            v_schema_name,
            v_table_api_name,
            v_node_api_name,
            v_min,
            v_max
        USING
            ERRCODE = '22023';
    END IF;


    /*
     * ============================================================
     * 12. Build CHECK expression
     * ============================================================
     */

    v_check_expression := NULL;


    /*
     * Minimum value
     */

    IF v_min IS NOT NULL THEN
        v_check_expression :=
            format(
                '%I >= %L',
                v_node_api_name,
                v_min::text
            );
    END IF;


    /*
     * Maximum value
     */

    IF v_max IS NOT NULL THEN

        IF v_check_expression IS NOT NULL THEN
            v_check_expression :=
                v_check_expression || ' AND ';
        END IF;

        v_check_expression :=
            v_check_expression ||
            format(
                '%I <= %L',
                v_node_api_name,
                v_max::text
            );

    END IF;


    /*
     * Decimal digits
     *
     * trim_scale() removes trailing fractional zeroes.
     * scale() returns the number of fractional digits.
     */

    IF v_decimal_digits IS NOT NULL THEN

        IF v_check_expression IS NOT NULL THEN
            v_check_expression :=
                v_check_expression || ' AND ';
        END IF;

        v_check_expression :=
            v_check_expression ||
            format(
                'scale(trim_scale(%I)) <= %s',
                v_node_api_name,
                v_decimal_digits
            );

    END IF;


    /*
     * ============================================================
     * 13. Generate deterministic constraint name
     * ============================================================
     */

    v_constraint_name :=
        format(
            'chk_%s_%s_validation',
            v_table_api_name,
            v_node_api_name
        );


    /*
     * ============================================================
     * 14. Drop existing generated constraint
     * ============================================================
     */

    v_sql :=
        format(
            'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
            v_schema_name,
            v_table_api_name,
            v_constraint_name
        );

    EXECUTE v_sql;


    /*
     * ============================================================
     * 15. Stop when no validation is configured
     * ============================================================
     */

    IF v_check_expression IS NULL THEN
        RETURN;
    END IF;


    /*
     * ============================================================
     * 16. Create generated CHECK constraint
     *
     * No NOT VALID is used.
     * Existing rows are validated immediately.
     * ============================================================
     */

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ADD CONSTRAINT %I
             CHECK (%s)',
            v_schema_name,
            v_table_api_name,
            v_constraint_name,
            v_check_expression
        );

    EXECUTE v_sql;

END;
$function$
;
