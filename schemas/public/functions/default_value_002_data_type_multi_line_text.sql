-- DROP FUNCTION public.default_value_002_data_type_multi_line_text(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.default_value_002_data_type_multi_line_text(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_default_value       text;
    v_relation            regclass;
    v_column_type_oid     oid;
    v_column_type         regtype;
    v_sql                 text;
    v_lock_key            bigint;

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
        format(
            '%I.%I',
            p_schema_name,
            p_table_api_name
        )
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
     * 3. Validate target relation type
     *
     * Supported:
     *   r = ordinary table
     *   p = partitioned table
     *   f = foreign table
     * ============================================================
     */

    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_class AS c
        WHERE c.oid = v_relation
          AND c.relkind IN ('r', 'p', 'f')
    ) THEN

        RAISE EXCEPTION
            'Relation %.% is not a supported table relation.',
            p_schema_name,
            p_table_api_name
        USING
            ERRCODE = '42809',
            HINT = 'Provide an ordinary, partitioned, or foreign table.';

    END IF;


    /*
     * ============================================================
     * 4. Validate target column
     * ============================================================
     */

    SELECT
        a.atttypid,
        a.atttypid::regtype
    INTO
        v_column_type_oid,
        v_column_type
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
     * 5. Validate text-compatible column type
     *
     * Supported:
     *   text
     *   character varying
     *   character
     *   domains based on any of the above
     * ============================================================
     */

    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_type AS t
        WHERE t.oid = v_column_type_oid
          AND
          (
                t.oid IN
                (
                    'text'::regtype,
                    'varchar'::regtype,
                    'bpchar'::regtype
                )

                OR

                t.typbasetype IN
                (
                    'text'::regtype,
                    'varchar'::regtype,
                    'bpchar'::regtype
                )
          )
    ) THEN

        RAISE EXCEPTION
            'Column %.%.% has unsupported data type "%". '
            'Multiline Text defaults require text-compatible columns.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'Use text, varchar, char, or a domain based on one of these types.';

    END IF;


    /*
     * ============================================================
     * 6. Validate JSON default configuration
     *
     * NULL, {}, and JSON null mean:
     * remove the existing default.
     *
     * Otherwise, the value must be a JSON string.
     * ============================================================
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
     * 7. Extract and validate default value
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


        /*
         * Empty strings are rejected.
         *
         * Whitespace-only values are also rejected.
         */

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
     * 8. Acquire transaction-level advisory lock
     * ============================================================
     *
     * Prevents concurrent default-value operations on the same
     * relation and column.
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
     * 9. Remove existing default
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
     * 10. Stop when no default is configured
     * ============================================================
     */

    IF p_default_value IS NULL
       OR p_default_value = '{}'::jsonb
       OR p_default_value = 'null'::jsonb THEN

        RETURN;

    END IF;


    /*
     * ============================================================
     * 11. Apply validated default as a literal
     *
     * %I safely quotes the column identifier.
     * %L safely quotes the default literal.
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
