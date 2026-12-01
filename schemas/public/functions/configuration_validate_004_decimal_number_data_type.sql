-- DROP FUNCTION public.configuration_validate_004_decimal_number_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_004_decimal_number_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    /*
     * Validation configuration
     */
    v_min numeric;
    v_max numeric;
    v_decimal_digits integer;
    v_config_value jsonb;

    /*
     * Default value
     */
    v_default_text text;
    v_default_numeric numeric;

    /*
     * Column metadata
     */
    v_column_oid oid;
    v_column_type regtype;

    /*
     * Domain/base-type metadata
     */
    v_base_type_oid oid;
    v_base_type regtype;

    /*
     * Decimal validation
     */
    v_fractional_part text;
    v_actual_decimal_digits integer;

    /*
     * Internal metadata validation
     */
    v_relation_kind "char";
BEGIN
    /*
     * ================================================================
     * 1. Validate input identifiers
     * ================================================================
     */

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Schema name is required for decimal-number validation.'
        USING
            ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Table API name is required for decimal-number validation.'
        USING
            ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Node API name is required for decimal-number validation.'
        USING
            ERRCODE = '22023';
    END IF;

    /*
     * ================================================================
     * 2. Normalize validation configuration
     * ================================================================
     */

    IF p_validation_config IS NULL THEN
        p_validation_config := '{}'::jsonb;
    END IF;

    IF jsonb_typeof(p_validation_config) <> 'object' THEN
        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object. Received: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_validation_config
        USING
            ERRCODE = '22023';
    END IF;

    /*
     * ================================================================
     * 3. Reject unsupported configuration keys
     * ================================================================
     */

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(p_validation_config) AS k(key_name)
        WHERE k.key_name NOT IN (
            'min',
            'max',
            'decimal_digits'
        )
    ) THEN
        RAISE EXCEPTION
            'Unsupported validation configuration key for %.%.%: %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            (
                SELECT string_agg(
                    k.key_name,
                    ', '
                    ORDER BY k.key_name
                )
                FROM jsonb_object_keys(p_validation_config) AS k(key_name)
                WHERE k.key_name NOT IN (
                    'min',
                    'max',
                    'decimal_digits'
                )
            )
        USING
            ERRCODE = '22023',
            HINT = 'Supported keys are min, max, and decimal_digits.';
    END IF;

    /*
     * ================================================================
     * 4. Validate min
     * ================================================================
     */

    v_config_value := p_validation_config -> 'min';

    IF v_config_value IS NOT NULL
       AND jsonb_typeof(v_config_value) <> 'null'
    THEN
        IF jsonb_typeof(v_config_value) NOT IN (
            'number',
            'string'
        ) THEN
            RAISE EXCEPTION
                'The "min" configuration for %.%.% must be numeric.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023';
        END IF;

        BEGIN
            v_min := (v_config_value #>> '{}')::numeric;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range
            THEN
                RAISE EXCEPTION
                    'Invalid numeric "min" value for %.%.%: %',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_config_value
                USING
                    ERRCODE = '22023';
        END;
    END IF;

    /*
     * ================================================================
     * 5. Validate max
     * ================================================================
     */

    v_config_value := p_validation_config -> 'max';

    IF v_config_value IS NOT NULL
       AND jsonb_typeof(v_config_value) <> 'null'
    THEN
        IF jsonb_typeof(v_config_value) NOT IN (
            'number',
            'string'
        ) THEN
            RAISE EXCEPTION
                'The "max" configuration for %.%.% must be numeric.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023';
        END IF;

        BEGIN
            v_max := (v_config_value #>> '{}')::numeric;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range
            THEN
                RAISE EXCEPTION
                    'Invalid numeric "max" value for %.%.%: %',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_config_value
                USING
                    ERRCODE = '22023';
        END;
    END IF;

    /*
     * ================================================================
     * 6. Validate decimal_digits
     * ================================================================
     */

    v_config_value := p_validation_config -> 'decimal_digits';

    IF v_config_value IS NOT NULL
       AND jsonb_typeof(v_config_value) <> 'null'
    THEN
        IF jsonb_typeof(v_config_value) NOT IN (
            'number',
            'string'
        ) THEN
            RAISE EXCEPTION
                'The "decimal_digits" configuration for %.%.% must be an integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023';
        END IF;

        /*
         * Reject values such as:
         *
         * 2.5
         * 2.01
         * -1
         */

        IF (v_config_value #>> '{}') !~ '^[0-9]+$' THEN
            RAISE EXCEPTION
                'The "decimal_digits" configuration for %.%.% must be a non-negative integer. Received: %',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_config_value
            USING
                ERRCODE = '22023';
        END IF;

        BEGIN
            v_decimal_digits := (v_config_value #>> '{}')::integer;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range
            THEN
                RAISE EXCEPTION
                    'Invalid integer "decimal_digits" value for %.%.%: %',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_config_value
                USING
                    ERRCODE = '22023';
        END;

        IF v_decimal_digits < 0 THEN
            RAISE EXCEPTION
                '"decimal_digits" for %.%.% cannot be negative. Received: %',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_decimal_digits
            USING
                ERRCODE = '22023';
        END IF;
    END IF;

    /*
     * ================================================================
     * 7. Validate min/max relationship
     * ================================================================
     */

    IF v_min IS NOT NULL
       AND v_max IS NOT NULL
       AND v_min > v_max
    THEN
        RAISE EXCEPTION
            'Invalid decimal-number validation configuration for %.%.%: min (%) cannot be greater than max (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min,
            v_max
        USING
            ERRCODE = '22023';
    END IF;

    /*
     * ================================================================
     * 8. Resolve the target column
     * ================================================================
     */

    SELECT
        a.atttypid,
        a.atttypid::regtype,
        c.relkind
    INTO
        v_column_oid,
        v_column_type,
        v_relation_kind
    FROM pg_catalog.pg_attribute AS a
    INNER JOIN pg_catalog.pg_class AS c
        ON c.oid = a.attrelid
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Column %.%.% does not exist for decimal-number validation.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703';
    END IF;

    /*
     * Only ordinary tables and partitioned tables are supported.
     */

    IF v_relation_kind NOT IN (
        'r',
        'p'
    ) THEN
        RAISE EXCEPTION
            'Relation %.% is not a supported table for decimal-number validation.',
            p_schema_name,
            p_table_api_name
        USING
            ERRCODE = '42809';
    END IF;

    /*
     * ================================================================
     * 9. Resolve the underlying base type
     *
     * Supports:
     *
     *   decimal1 -> numeric
     *
     * Also supports nested domains:
     *
     *   domain_a -> domain_b -> numeric
     * ================================================================
     */

    WITH RECURSIVE domain_chain AS (
        SELECT
            t.oid AS type_oid,
            t.typtype,
            t.typbasetype,
            0 AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_oid

        UNION ALL

        SELECT
            base_type.oid AS type_oid,
            base_type.typtype,
            base_type.typbasetype,
            dc.depth + 1
        FROM domain_chain AS dc
        INNER JOIN pg_catalog.pg_type AS base_type
            ON base_type.oid = dc.typbasetype
        WHERE dc.typtype = 'd'
          AND dc.depth < 32
    )
    SELECT
        dc.type_oid,
        dc.type_oid::regtype
    INTO
        v_base_type_oid,
        v_base_type
    FROM domain_chain AS dc
    WHERE dc.typtype <> 'd'
    ORDER BY dc.depth DESC
    LIMIT 1;

    IF v_base_type_oid IS NULL THEN
        RAISE EXCEPTION
            'Unable to resolve the underlying base type for column %.%.% of type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804';
    END IF;

    /*
     * ================================================================
     * 10. Validate numeric-compatible base type
     * ================================================================
     */

    IF v_base_type_oid NOT IN (
        'pg_catalog.int2'::regtype,
        'pg_catalog.int4'::regtype,
        'pg_catalog.int8'::regtype,
        'pg_catalog.numeric'::regtype,
        'pg_catalog.float4'::regtype,
        'pg_catalog.float8'::regtype
    ) THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported data type "%", with base type "%". Decimal-number validation requires a numeric-compatible column or domain.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type,
            v_base_type
        USING
            ERRCODE = '42804';
    END IF;

    /*
     * ================================================================
     * 11. Normalize default value
     * ================================================================
     */

    v_default_text := NULLIF(
        btrim(p_default_value),
        ''
    );

    /*
     * NULL or blank default values are not validated by this function.
     */

    IF v_default_text IS NULL THEN
        RETURN;
    END IF;

    /*
     * ================================================================
     * 12. Validate default numeric format
     * ================================================================
     */

    IF lower(v_default_text) IN (
        'nan',
        'infinity',
        '+infinity',
        '-infinity',
        'inf',
        '+inf',
        '-inf'
    ) THEN
        RAISE EXCEPTION
            'Default value "%" for %.%.% must be a finite decimal number.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023';
    END IF;

    BEGIN
        v_default_numeric := v_default_text::numeric;
    EXCEPTION
        WHEN invalid_text_representation
          OR numeric_value_out_of_range
        THEN
            RAISE EXCEPTION
                'Default value "%" for %.%.% must be a valid decimal number.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22P02';
    END;

    /*
     * ================================================================
     * 13. Validate default against min
     * ================================================================
     */

    IF v_min IS NOT NULL
       AND v_default_numeric < v_min
    THEN
        RAISE EXCEPTION
            'Default value "%" for %.%.% is below the configured minimum (%).',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min
        USING
            ERRCODE = '22023',
            HINT = format(
                'The default value must be greater than or equal to %s.',
                v_min
            );
    END IF;

    /*
     * ================================================================
     * 14. Validate default against max
     * ================================================================
     */

    IF v_max IS NOT NULL
       AND v_default_numeric > v_max
    THEN
        RAISE EXCEPTION
            'Default value "%" for %.%.% exceeds the configured maximum (%).',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_max
        USING
            ERRCODE = '22023',
            HINT = format(
                'The default value must be less than or equal to %s.',
                v_max
            );
    END IF;

    /*
     * ================================================================
     * 15. Validate fractional digits
     *
     * Examples:
     *
     *   2.01   with decimal_digits = 2 -> valid
     *   2.011  with decimal_digits = 2 -> invalid
     *   2      with decimal_digits = 2 -> valid
     * ================================================================
     */

    IF v_decimal_digits IS NOT NULL THEN

        IF strpos(v_default_text, '.') > 0 THEN

            v_fractional_part :=
                split_part(
                    v_default_text,
                    '.',
                    2
                );

            /*
             * Remove scientific-notation exponent.
             *
             * Example:
             *
             * 2.011e2 -> fractional part 011
             */

            v_fractional_part :=
                split_part(
                    split_part(
                        v_fractional_part,
                        'e',
                        1
                    ),
                    'E',
                    1
                );

            /*
             * Count only decimal digits.
             */

            v_actual_decimal_digits :=
                length(
                    regexp_replace(
                        v_fractional_part,
                        '[^0-9]',
                        '',
                        'g'
                    )
                );
        ELSE
            v_actual_decimal_digits := 0;
        END IF;

        IF v_actual_decimal_digits > v_decimal_digits THEN
            RAISE EXCEPTION
                'Default value "%" for %.%.% contains % fractional digit(s), but decimal_digits is configured as %.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_decimal_digits,
                v_decimal_digits
            USING
                ERRCODE = '22023',
                HINT = format(
                    'The default value may contain at most %s fractional digit(s).',
                    v_decimal_digits
                );
        END IF;
    END IF;

    /*
     * ================================================================
     * 16. Validate against the actual column/domain type
     *
     * This preserves constraints defined on public.decimal1.
     *
     * Example:
     *
     * SELECT '2.0111'::public.decimal1;
     *
     * ================================================================
     */

    EXECUTE format(
        'SELECT %L::%s',
        v_default_text,
        v_column_type
    );

    /*
     * ================================================================
     * 17. Validation successful
     * ================================================================
     */

    RETURN;
END;
$function$
;
