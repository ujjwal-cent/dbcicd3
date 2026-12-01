-- DROP FUNCTION public.default_value_001_data_type_single_line_text(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.default_value_001_data_type_single_line_text(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_default_value text;
    v_relation      regclass;
    v_column_type   regtype;
    v_sql           text;
    v_lock_key      bigint;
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

    SELECT a.atttypid::regtype
    INTO v_column_type
    FROM pg_attribute AS a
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
     * 4. Validate JSON configuration before changing the table
     * ============================================================
     *
     * NULL, {}, and JSON null mean:
     * remove the existing default.
     */

    IF p_default_value IS NOT NULL
       AND p_default_value <> '{}'::jsonb
       AND p_default_value <> 'null'::jsonb
       AND jsonb_typeof(p_default_value) <> 'string' THEN

        RAISE EXCEPTION
            'Invalid default value for %.%.%. '
            'Expected a JSON string, received JSON type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            jsonb_typeof(p_default_value)
            USING
                ERRCODE = '22023',
                HINT = 'Use a JSON string such as "Unknown", {}, or NULL.';
    END IF;

    /*
     * ============================================================
     * 5. Extract and validate default value
     * ============================================================
     */

    IF p_default_value IS NOT NULL
       AND p_default_value <> '{}'::jsonb
       AND p_default_value <> 'null'::jsonb THEN

        v_default_value := p_default_value #>> '{}';

        IF v_default_value IS NULL THEN
            RAISE EXCEPTION
                'Unable to extract default value for %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING
                    ERRCODE = '22023';
        END IF;

        IF btrim(v_default_value) = '' THEN
            RAISE EXCEPTION
                'Default value for %.%.% cannot be an empty string.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING
                    ERRCODE = '22023',
                    HINT = 'Provide a non-empty JSON string or use {} / NULL to remove the default.';
        END IF;
    END IF;

    /*
     * ============================================================
     * 6. Acquire transaction-level advisory lock
     * ============================================================
     *
     * Prevents concurrent default-value operations on the same
     * table and column.
     */

    v_lock_key := hashtextextended(
        format(
            '%s.%s.%s',
            v_relation::text,
            p_node_api_name,
            'default_value'
        ),
        0
    );

    PERFORM pg_advisory_xact_lock(v_lock_key);

    /*
     * ============================================================
     * 7. Remove existing default
     * ============================================================
     */

    EXECUTE format(
        'ALTER TABLE %s
         ALTER COLUMN %I DROP DEFAULT',
        v_relation,
        p_node_api_name
    );

    /*
     * ============================================================
     * 8. Stop when no default is configured
     * ============================================================
     */

    IF p_default_value IS NULL
       OR p_default_value = '{}'::jsonb
       OR p_default_value = 'null'::jsonb THEN

        RETURN;
    END IF;

    /*
     * ============================================================
     * 9. Apply validated default as a literal
     *
     * %L safely quotes the value and prevents SQL injection.
     * ============================================================
     */

    v_sql := format(
        'ALTER TABLE %s
         ALTER COLUMN %I SET DEFAULT %L',
        v_relation,
        p_node_api_name,
        v_default_value
    );

    EXECUTE v_sql;

EXCEPTION
    WHEN OTHERS THEN
        /*
         * Preserve the original PostgreSQL SQLSTATE and diagnostics.
         */
        RAISE;
END;
$function$
;
