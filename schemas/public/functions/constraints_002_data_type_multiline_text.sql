-- DROP FUNCTION public.constraints_002_data_type_multiline_text(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_002_data_type_multiline_text(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_min_length       integer;
    v_max_length       integer;

    v_constraint_name  text;
    v_check_expression text;

    v_relation         regclass;
    v_column_type      regtype;

    v_sql              text;
    v_lock_key         bigint;

    v_key              text;
    v_value            jsonb;

BEGIN

    /*
     * ============================================================
     * 1. Validate input identifiers
     * ============================================================
     */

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


    /*
     * ============================================================
     * 2. Resolve target relation
     * ============================================================
     */

    v_relation := to_regclass(
        format('%I.%I', p_schema_name, p_table_api_name)
    );


    IF v_relation IS NULL THEN

        RAISE EXCEPTION
            'Target table %.% does not exist.',
            p_schema_name,
            p_table_api_name
        USING
            ERRCODE = '42P01',
            HINT = 'Verify the schema name and table API name.';

    END IF;


    /*
     * ============================================================
     * 3. Validate target column
     * ============================================================
     */

    SELECT
        a.atttypid::regtype

    INTO
        v_column_type

    FROM pg_catalog.pg_attribute AS a

    WHERE a.attrelid = v_relation
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703',
            HINT = 'Verify the node API name.';

    END IF;


    /*
     * ============================================================
     * 4. Validate target column datatype
     *
     * Multiline Text must be text-compatible.
     * Supports:
     *     text
     *     varchar
     *     bpchar
     *     text-based domains
     * ============================================================
     */

    IF NOT (
        v_column_type = 'text'::regtype
        OR v_column_type = 'character varying'::regtype
        OR v_column_type = 'character'::regtype
        OR EXISTS (
            SELECT 1
            FROM pg_catalog.pg_type AS t
            WHERE t.oid = v_column_type
              AND t.typbasetype IN (
                  'text'::regtype,
                  'character varying'::regtype,
                  'character'::regtype
              )
        )
    ) THEN

        RAISE EXCEPTION
            'Invalid target column %.%.%. '
            'Expected a text-compatible column, found data type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'Multiline Text requires a text-compatible column.';

    END IF;


    /*
     * ============================================================
     * 5. Validate JSON configuration type
     *
     * NULL, {} and JSON null:
     *     No validation rules.
     * ============================================================
     */

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN

        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            DETAIL = format(
                'Received JSON type: %s.',
                jsonb_typeof(p_validation_config)
            ),
            HINT = 'Use {} or an object containing min_length and/or max_length.';

    END IF;


    /*
     * ============================================================
     * 6. Validate supported configuration keys
     * ============================================================
     */

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) = 'object'
    THEN

        FOR v_key IN
            SELECT key
            FROM jsonb_object_keys(p_validation_config) AS key
        LOOP

            IF v_key NOT IN (
                'min_length',
                'max_length'
            )
            THEN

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

    END IF;


    /*
     * ============================================================
     * 7. Read and validate min_length
     *
     * Must be a JSON integer, not:
     *     - decimal
     *     - negative
     *     - string
     *     - boolean
     *     - null
     * ============================================================
     */

    IF p_validation_config ? 'min_length' THEN

        v_value := p_validation_config -> 'min_length';


        IF jsonb_typeof(v_value) <> 'number'
           OR (v_value #>> '{}') !~ '^[0-9]+$'
        THEN

            RAISE EXCEPTION
                'Invalid min_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a value such as 3.';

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
                    ERRCODE = '22003';

        END;

    END IF;


    /*
     * ============================================================
     * 8. Read and validate max_length
     * ============================================================
     */

    IF p_validation_config ? 'max_length' THEN

        v_value := p_validation_config -> 'max_length';


        IF jsonb_typeof(v_value) <> 'number'
           OR (v_value #>> '{}') !~ '^[0-9]+$'
        THEN

            RAISE EXCEPTION
                'Invalid max_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a value such as 5000.';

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
                    ERRCODE = '22003';

        END;

    END IF;


    /*
     * ============================================================
     * 9. Validate min_length <= max_length
     * ============================================================
     */

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN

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
     * 10. Generate constraint name
     * ============================================================
     */

    v_constraint_name := format(
        'chk_%s_%s_length_validation',
        p_table_api_name,
        p_node_api_name
    );


    /*
     * ============================================================
     * 11. Build CHECK expression
     *
     * char_length:
     *     Unicode character length
     *
     * ::text:
     *     Supports text-compatible columns and domains
     * ============================================================
     */

    v_check_expression := NULL;


    IF v_min_length IS NOT NULL THEN

        v_check_expression := format(
            'char_length(%I::text) >= %s',
            p_node_api_name,
            v_min_length
        );

    END IF;


    IF v_max_length IS NOT NULL THEN

        v_check_expression :=
            COALESCE(v_check_expression || ' AND ', '') ||
            format(
                'char_length(%I::text) <= %s',
                p_node_api_name,
                v_max_length
            );

    END IF;


    /*
     * ============================================================
     * 12. Acquire transaction-level advisory lock
     *
     * Prevents concurrent operations on the same generated
     * constraint.
     * ============================================================
     */

    v_lock_key := hashtextextended(
        format(
            '%s.%s',
            v_relation::text,
            v_constraint_name
        ),
        0
    );


    PERFORM pg_advisory_xact_lock(v_lock_key);


    /*
     * ============================================================
     * 13. Drop existing generated constraint
     * ============================================================
     */

    EXECUTE format(
        'ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I',
        v_relation,
        v_constraint_name
    );


    /*
     * ============================================================
     * 14. No validation configured
     * ============================================================
     */

    IF v_check_expression IS NULL THEN

        RETURN;

    END IF;


    /*
     * ============================================================
     * 15. Create generated CHECK constraint
     * ============================================================
     */

    v_sql := format(
        'ALTER TABLE %s
         ADD CONSTRAINT %I
         CHECK (%s)',
        v_relation,
        v_constraint_name,
        v_check_expression
    );


    EXECUTE v_sql;


    RETURN;

END;
$function$
;
