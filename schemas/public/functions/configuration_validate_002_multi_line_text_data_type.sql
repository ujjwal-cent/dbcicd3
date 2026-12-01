-- DROP FUNCTION public.configuration_validate_002_multi_line_text_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_002_multi_line_text_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_key                text;
    v_value              jsonb;

    v_min_length         integer;
    v_max_length         integer;
    v_default_length     integer;

    v_column_data_type   text;
    v_column_udt_name    text;

BEGIN

    /*
     * ============================================================
     * 1. Validate required identifiers
     * ============================================================
     */

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Schema name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid schema name.';

    END IF;


    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Table API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid table API name.';

    END IF;


    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Node API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid node API name.';

    END IF;


    /*
     * ============================================================
     * 2. Empty configuration means no validation rules
     * ============================================================
     *
     * NULL, {}, and JSON null are accepted.
     */

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
       OR p_validation_config = 'null'::jsonb THEN

        RETURN;

    END IF;


    /*
     * ============================================================
     * 3. Configuration must be a JSON object
     * ============================================================
     */

    IF jsonb_typeof(p_validation_config) <> 'object' THEN

        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'Expected a JSON object, received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_validation_config)
        USING
            ERRCODE = '22023',
            HINT = 'Use an object containing min_length and/or max_length.';

    END IF;


    /*
     * ============================================================
     * 4. Validate supported configuration keys
     * ============================================================
     */

    FOR v_key IN
        SELECT key
        FROM jsonb_object_keys(p_validation_config) AS key
    LOOP

        IF v_key NOT IN
        (
            'min_length',
            'max_length'
        ) THEN

            RAISE EXCEPTION
                'Unsupported validation configuration key "%" '
                'for %.%.%. '
                'Allowed keys are: min_length, max_length.',
                v_key,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Remove the unsupported key from the configuration.';

        END IF;

    END LOOP;


    /*
     * ============================================================
     * 5. Validate min_length
     * ============================================================
     */

    IF p_validation_config ? 'min_length' THEN

        v_value := p_validation_config -> 'min_length';


        IF jsonb_typeof(v_value) <> 'number'
           OR (v_value #>> '{}') !~ '^[0-9]+$' THEN

            RAISE EXCEPTION
                'Invalid min_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a JSON number such as 0, 10, or 255.';

        END IF;


        BEGIN

            v_min_length := (v_value #>> '{}')::integer;

        EXCEPTION

            WHEN numeric_value_out_of_range THEN

                RAISE EXCEPTION
                    'min_length is outside the valid integer range '
                    'for %.%.%.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING
                    ERRCODE = '22003',
                    HINT = 'Use a value between 0 and 2147483647.';

        END;

    END IF;


    /*
     * ============================================================
     * 6. Validate max_length
     * ============================================================
     */

    IF p_validation_config ? 'max_length' THEN

        v_value := p_validation_config -> 'max_length';


        IF jsonb_typeof(v_value) <> 'number'
           OR (v_value #>> '{}') !~ '^[0-9]+$' THEN

            RAISE EXCEPTION
                'Invalid max_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a JSON number such as 0, 10, or 255.';

        END IF;


        BEGIN

            v_max_length := (v_value #>> '{}')::integer;

        EXCEPTION

            WHEN numeric_value_out_of_range THEN

                RAISE EXCEPTION
                    'max_length is outside the valid integer range '
                    'for %.%.%.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING
                    ERRCODE = '22003',
                    HINT = 'Use a value between 0 and 2147483647.';

        END;

    END IF;


    /*
     * ============================================================
     * 7. Validate min_length <= max_length
     * ============================================================
     */

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length THEN

        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
        USING
            ERRCODE = '22023',
            HINT = 'Set min_length less than or equal to max_length.';

    END IF;


    /*
     * ============================================================
     * 8. Validate target column
     * ============================================================
     */

    SELECT
        c.data_type,
        c.udt_name
    INTO
        v_column_data_type,
        v_column_udt_name
    FROM information_schema.columns AS c
    WHERE c.table_schema = p_schema_name
      AND c.table_name   = p_table_api_name
      AND c.column_name  = p_node_api_name;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703',
            HINT = 'Verify the schema, table API name, and node API name.';

    END IF;


    /*
     * ============================================================
     * 9. Validate target column data type
     * ============================================================
     *
     * Supported:
     *   text
     *   character varying
     *   character
     *   text-compatible UDTs
     */

    IF v_column_data_type NOT IN
    (
        'text',
        'character varying',
        'character'
    )
    AND v_column_udt_name NOT IN
    (
        'text',
        'varchar',
        'bpchar'
    ) THEN

        RAISE EXCEPTION
            'Invalid target column %.%.%. '
            'Expected a text-compatible column, found data type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_data_type
        USING
            ERRCODE = '42804',
            HINT = 'Use text, varchar, char, or a domain based on one of these types.';

    END IF;


    /*
     * ============================================================
     * 10. Cross-validate incoming default value
     * ============================================================
     *
     * NULL means no default value was supplied.
     *
     * char_length() counts characters, including newline characters.
     * This is appropriate for Multiline Text.
     */

    IF p_default_value IS NOT NULL THEN

        v_default_length := char_length(p_default_value);


        IF v_min_length IS NOT NULL
           AND v_default_length < v_min_length THEN

            RAISE EXCEPTION
                'Invalid default value for %.%.%. '
                'Default value length (%) is less than min_length (%).',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_default_length,
                v_min_length
            USING
                ERRCODE = '22023',
                HINT = 'Provide a default value satisfying min_length.';

        END IF;


        IF v_max_length IS NOT NULL
           AND v_default_length > v_max_length THEN

            RAISE EXCEPTION
                'Invalid default value for %.%.%. '
                'Default value length (%) exceeds max_length (%).',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_default_length,
                v_max_length
            USING
                ERRCODE = '22023',
                HINT = 'Provide a default value satisfying max_length.';

        END IF;

    END IF;


    /*
     * ============================================================
     * 11. Validation completed successfully
     * ============================================================
     */

    RETURN;

END;

$function$
;
