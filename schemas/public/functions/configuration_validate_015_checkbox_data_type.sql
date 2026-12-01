-- DROP FUNCTION public.configuration_validate_015_checkbox_data_type(jsonb, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_015_checkbox_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text)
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
    -- 2. Validate SQL identifier format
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
    -- 3. Checkbox does not support validation configuration
    --
    -- Allowed:
    --     NULL
    --     {}
    --     JSON null
    --
    -- Rejected:
    --     {"min_length": 1}
    --     {"required": true}
    --     {"allowed_values": [...]}
    --     any other configuration
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
       AND p_validation_config <> 'null'::jsonb
    THEN

        RAISE EXCEPTION
            'Validation configuration is not supported for Checkbox datatype '
            'on %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            DETAIL = format(
                'Received validation_config: %s.',
                p_validation_config::text
            ),
            HINT = 'Checkbox does not require validation_config. Use NULL or {}.';

    END IF;


    ----------------------------------------------------------------------
    -- 4. Resolve target table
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
    -- 5. Validate target relation
    --
    -- Supported:
    --     r = ordinary table
    --     p = partitioned table
    --     f = foreign table
    ----------------------------------------------------------------------

    IF NOT EXISTS (
        SELECT 1
        FROM pg_class AS c
        WHERE c.oid = v_table_oid
          AND c.relkind IN ('r', 'p', 'f')
    )
    THEN

        RAISE EXCEPTION
            'Target relation %.% is not a supported table relation.',
            p_schema_name,
            p_table_api_name
        USING
            ERRCODE = '42809',
            HINT = 'Provide an ordinary, partitioned, or foreign table.';

    END IF;


    ----------------------------------------------------------------------
    -- 6. Resolve target column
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
    -- 7. Validate Checkbox physical datatype
    --
    -- Supported:
    --
    --     boolean
    --
    -- or:
    --
    --     DOMAIN based on boolean
    --
    -- This allows:
    --
    --     public.checkbox
    --
    -- because:
    --
    --     public.checkbox
    --          -> boolean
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
    -- 8. Validation successful
    ----------------------------------------------------------------------

    RETURN;


EXCEPTION
    WHEN OTHERS THEN

        ------------------------------------------------------------------
        -- Preserve the original PostgreSQL exception.
        ------------------------------------------------------------------

        RAISE;

END;

$function$
;
