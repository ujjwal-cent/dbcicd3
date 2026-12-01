-- DROP FUNCTION public.constraints_001_data_type_single_line_text(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_001_data_type_single_line_text(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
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
     * This function is intended for text-compatible columns.
     * The explicit cast to text also supports domains and custom
     * text-based data types.
     */

    /*
     * ============================================================
     * 4. Validate JSON configuration
     * ============================================================
     */

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object' THEN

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
     * 5. Read min_length and max_length
     * ============================================================
     */

    BEGIN
        v_min_length := NULLIF(
            btrim(
                COALESCE(p_validation_config, '{}'::jsonb)
                ->> 'min_length'
            ),
            ''
        )::integer;

        v_max_length := NULLIF(
            btrim(
                COALESCE(p_validation_config, '{}'::jsonb)
                ->> 'max_length'
            ),
            ''
        )::integer;

    EXCEPTION
        WHEN invalid_text_representation THEN
            RAISE EXCEPTION
                'Invalid length configuration for %.%.%. '
                'min_length and max_length must be integers.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING
                    ERRCODE = '22P02',
                    DETAIL = format(
                        'Received validation_config: %s',
                        COALESCE(p_validation_config, '{}'::jsonb)
                    ),
                    HINT = 'Use values such as {"min_length":3,"max_length":150}.';
    END;

    /*
     * ============================================================
     * 6. Validate length values
     * ============================================================
     */

    IF v_min_length IS NOT NULL AND v_min_length < 0 THEN
        RAISE EXCEPTION
            'Invalid min_length % for %.%.%. '
            'The value cannot be negative.',
            v_min_length,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;

    IF v_max_length IS NOT NULL AND v_max_length < 0 THEN
        RAISE EXCEPTION
            'Invalid max_length % for %.%.%. '
            'The value cannot be negative.',
            v_max_length,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;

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
            USING ERRCODE = '22023';
    END IF;

    /*
     * ============================================================
     * 7. Generate constraint name
     * ============================================================
     */

    v_constraint_name := format(
        'chk_%s_%s_length_validation',
        p_table_api_name,
        p_node_api_name
    );

    /*
     * ============================================================
     * 8. Build CHECK expression
     *
     * COALESCE is essential here. Without it, a max-only
     * configuration produces NULL because NULL || text = NULL.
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
     * 9. Serialize changes per target table
     *
     * Prevents concurrent executions from dropping/creating the
     * same generated constraint at the same time.
     * ============================================================
     */

    PERFORM pg_advisory_xact_lock(
        hashtextextended(
            format('%s.%s', v_relation::text, v_constraint_name),
            0
        )
    );

    /*
     * ============================================================
     * 10. Drop current generated constraint
     *
     * Empty JSON {} or NULL removes the validation constraint.
     * ============================================================
     */

    EXECUTE format(
        'ALTER TABLE %s DROP CONSTRAINT IF EXISTS %I',
        v_relation,
        v_constraint_name
    );

    /*
     * ============================================================
     * 11. Stop when no validation is configured
     * ============================================================
     */

    IF v_check_expression IS NULL THEN
        RETURN;
    END IF;

    /*
     * ============================================================
     * 12. Create generated CHECK constraint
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

EXCEPTION
    WHEN OTHERS THEN
        /*
         * Preserve the original PostgreSQL SQLSTATE and error
         * context instead of masking the original exception.
         */
        RAISE;
END;
$function$
;
