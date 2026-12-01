-- DROP FUNCTION public.default_value_015_data_type_checkbox(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_015_data_type_checkbox(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE
    ----------------------------------------------------------------------
    -- Target relation / column metadata
    ----------------------------------------------------------------------
    v_table_oid          oid;
    v_column_type_oid    oid;
    v_column_type        text;
    v_column_udt_name    text;

    ----------------------------------------------------------------------
    -- Default value
    ----------------------------------------------------------------------
    v_default_value      boolean;
    v_default_expression text;

    ----------------------------------------------------------------------
    -- Concurrency
    ----------------------------------------------------------------------
    v_lock_key           bigint;

    ----------------------------------------------------------------------
    -- Dynamic SQL
    ----------------------------------------------------------------------
    v_sql                text;

BEGIN

    ----------------------------------------------------------------------
    -- 1. Validate required identifiers
    ----------------------------------------------------------------------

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


    ----------------------------------------------------------------------
    -- 2. Validate identifier format
    ----------------------------------------------------------------------

    IF p_schema_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
        USING
            ERRCODE = '42602';

    END IF;


    IF p_table_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
        USING
            ERRCODE = '42602';

    END IF;


    IF p_node_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
        USING
            ERRCODE = '42602';

    END IF;


    ----------------------------------------------------------------------
    -- 3. Resolve target table
    ----------------------------------------------------------------------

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
        USING
            ERRCODE = '42P01',
            HINT = 'Verify the schema name and table API name.';

    END IF;


    ----------------------------------------------------------------------
    -- 4. Resolve target column
    ----------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod),
        t.typname
    INTO
        v_column_type_oid,
        v_column_type,
        v_column_udt_name
    FROM pg_attribute AS a
    JOIN pg_type AS t
      ON t.oid = a.atttypid
    WHERE a.attrelid = v_table_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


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


    ----------------------------------------------------------------------
    -- 5. Validate Checkbox datatype
    --
    -- Supported:
    --
    --     boolean
    --
    --     domain based on boolean
    --
    -- This includes:
    --
    --     public.checkbox
    ----------------------------------------------------------------------

    IF NOT EXISTS (
        SELECT 1
        FROM pg_type AS t
        WHERE t.oid = v_column_type_oid
          AND (
                t.oid = 'boolean'::regtype
                OR t.typbasetype = 'boolean'::regtype
              )
    )
    THEN

        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". '
            'Expected boolean or a domain based on boolean.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'Use the public.checkbox domain or PostgreSQL boolean.';

    END IF;


    ----------------------------------------------------------------------
    -- 6. NULL / empty default means remove the physical default
    --
    -- This follows the convention used by the existing default-value
    -- framework where default_value is stored as text.
    ----------------------------------------------------------------------

    IF p_default_value IS NULL
       OR NULLIF(btrim(p_default_value), '') IS NULL
    THEN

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


        PERFORM pg_advisory_xact_lock(v_lock_key);


        v_sql :=
            format(
                'ALTER TABLE %I.%I
                 ALTER COLUMN %I DROP DEFAULT',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            );


        EXECUTE v_sql;

        RETURN;

    END IF;


    ----------------------------------------------------------------------
    -- 7. Validate Checkbox default value
    --
    -- Since the framework passes default_value as TEXT, accept only the
    -- canonical textual boolean representations:
    --
    --     true
    --     false
    --
    -- Case-insensitive matching is intentionally supported.
    --
    -- Do NOT silently accept:
    --
    --     1
    --     0
    --     yes
    --     no
    --     y
    --     n
    --     "true"
    --     "false"
    ----------------------------------------------------------------------

    IF lower(btrim(p_default_value)) NOT IN ('true', 'false') THEN

        RAISE EXCEPTION
            'Invalid default value "%" for Checkbox %.%.%. '
            'Expected true or false.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            HINT = 'Provide the default value as true or false.';

    END IF;


    ----------------------------------------------------------------------
    -- 8. Convert validated text to boolean
    ----------------------------------------------------------------------

    v_default_value :=
        lower(btrim(p_default_value))::boolean;


    ----------------------------------------------------------------------
    -- 9. Acquire transaction-level advisory lock
    ----------------------------------------------------------------------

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


    PERFORM pg_advisory_xact_lock(v_lock_key);


    ----------------------------------------------------------------------
    -- 10. Remove existing default first
    ----------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );


    EXECUTE v_sql;


    ----------------------------------------------------------------------
    -- 11. Generate typed PostgreSQL expression
    ----------------------------------------------------------------------

    v_default_expression :=
        CASE
            WHEN v_default_value IS TRUE
                THEN 'TRUE'
            ELSE
                'FALSE'
        END;


    ----------------------------------------------------------------------
    -- 12. Apply physical default
    ----------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I SET DEFAULT %s',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_default_expression
        );


    EXECUTE v_sql;


    ----------------------------------------------------------------------
    -- 13. Successful completion
    ----------------------------------------------------------------------

    RETURN;


EXCEPTION
    WHEN OTHERS THEN

        ------------------------------------------------------------------
        -- Preserve the original PostgreSQL error.
        ------------------------------------------------------------------

        RAISE;

END;

$function$
;
