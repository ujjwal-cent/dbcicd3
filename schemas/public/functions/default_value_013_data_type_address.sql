-- DROP FUNCTION public.default_value_013_data_type_address(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_013_data_type_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE

    ----------------------------------------------------------------------
    -- Target relation / column metadata
    ----------------------------------------------------------------------
    v_table_oid             oid;
    v_column_type_oid       oid;
    v_column_type           text;

    ----------------------------------------------------------------------
    -- Address composite type
    ----------------------------------------------------------------------
    v_address_type_oid      oid;
    v_address_type_schema   text;
    v_address_type_name     text;

    ----------------------------------------------------------------------
    -- Parsed JSON configuration
    ----------------------------------------------------------------------
    v_default_config        jsonb;

    ----------------------------------------------------------------------
    -- Address components
    ----------------------------------------------------------------------
    v_address_line_1        text;
    v_address_line_2        text;
    v_city                  text;
    v_state                 text;
    v_country               text;
    v_postal_code           text;

    ----------------------------------------------------------------------
    -- Default expression
    ----------------------------------------------------------------------
    v_default_expression    text;

    ----------------------------------------------------------------------
    -- Concurrency
    ----------------------------------------------------------------------
    v_lock_key              bigint;

    ----------------------------------------------------------------------
    -- Dynamic SQL
    ----------------------------------------------------------------------
    v_sql                   text;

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
    -- 4. Validate target relation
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
    -- 5. Resolve target column
    ----------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod)
    INTO
        v_column_type_oid,
        v_column_type
    FROM pg_attribute AS a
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
    -- 6. Resolve public.address composite type
    ----------------------------------------------------------------------

    SELECT
        t.oid,
        n.nspname,
        t.typname
    INTO
        v_address_type_oid,
        v_address_type_schema,
        v_address_type_name
    FROM pg_type AS t
    JOIN pg_namespace AS n
      ON n.oid = t.typnamespace
    WHERE n.nspname = 'public'
      AND t.typname = 'address'
      AND t.typtype = 'c';


    IF v_address_type_oid IS NULL THEN

        RAISE EXCEPTION
            'Address composite type public.address does not exist.'
        USING
            ERRCODE = '42704',
            HINT = 'Create public.address before configuring an Address default.';

    END IF;


    ----------------------------------------------------------------------
    -- 7. Validate target column datatype
    ----------------------------------------------------------------------

    IF v_column_type_oid <> v_address_type_oid THEN

        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". '
            'Expected public.address.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'The Address datatype must use the public.address composite type.';

    END IF;


    ----------------------------------------------------------------------
    -- 8. Acquire transaction-level advisory lock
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
    -- 9. NULL / empty default
    --
    -- NULL or empty text means:
    --
    --     Remove the existing physical default.
    ----------------------------------------------------------------------

    IF p_default_value IS NULL
       OR NULLIF(btrim(p_default_value), '') IS NULL
    THEN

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
    -- 10. Parse default_value as JSON
    ----------------------------------------------------------------------

    BEGIN

        v_default_config :=
            p_default_value::jsonb;

    EXCEPTION
        WHEN invalid_text_representation THEN

            RAISE EXCEPTION
                'Invalid Address default value for %.%.%. '
                'Expected a valid JSON object.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'Received: %s',
                    p_default_value
                ),
                HINT = 'Example: {"postal_code":"400001"}';

    END;


    ----------------------------------------------------------------------
    -- 11. JSON null means remove default
    ----------------------------------------------------------------------

    IF v_default_config = 'null'::jsonb THEN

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
    -- 12. Default must be a JSON object
    ----------------------------------------------------------------------

    IF jsonb_typeof(v_default_config) <> 'object' THEN

        RAISE EXCEPTION
            'Invalid Address default value for %.%.%. '
            'Expected a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            DETAIL = format(
                'Received JSON type: %s.',
                jsonb_typeof(v_default_config)
            ),
            HINT = 'Example: {"postal_code":"400001"}';

    END IF;


    ----------------------------------------------------------------------
    -- 13. Validate supported Address keys
    --
    -- Only the six Address components are supported.
    ----------------------------------------------------------------------

    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(v_default_config) AS k(key_name)
        WHERE k.key_name NOT IN (
            'address_line_1',
            'address_line_2',
            'city',
            'state',
            'country',
            'postal_code'
        )
    )
    THEN

        RAISE EXCEPTION
            'Unsupported Address default field for %.%.%. '
            'Allowed fields are address_line_1, address_line_2, city, '
            'state, country, postal_code.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            HINT = 'Remove unsupported fields from the Address default configuration.';

    END IF;


    ----------------------------------------------------------------------
    -- 14. Extract Address components
    --
    -- Missing fields become NULL.
    ----------------------------------------------------------------------

    v_address_line_1 :=
        v_default_config ->> 'address_line_1';

    v_address_line_2 :=
        v_default_config ->> 'address_line_2';

    v_city :=
        v_default_config ->> 'city';

    v_state :=
        v_default_config ->> 'state';

    v_country :=
        v_default_config ->> 'country';

    v_postal_code :=
        v_default_config ->> 'postal_code';


    ----------------------------------------------------------------------
    -- 15. Validate component JSON types
    --
    -- Every supplied component must be a JSON string or JSON null.
    ----------------------------------------------------------------------

    IF v_default_config ? 'address_line_1'
       AND v_default_config -> 'address_line_1' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'address_line_1') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "address_line_1" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    IF v_default_config ? 'address_line_2'
       AND v_default_config -> 'address_line_2' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'address_line_2') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "address_line_2" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    IF v_default_config ? 'city'
       AND v_default_config -> 'city' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'city') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "city" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    IF v_default_config ? 'state'
       AND v_default_config -> 'state' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'state') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "state" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    IF v_default_config ? 'country'
       AND v_default_config -> 'country' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'country') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "country" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    IF v_default_config ? 'postal_code'
       AND v_default_config -> 'postal_code' <> 'null'::jsonb
       AND jsonb_typeof(v_default_config -> 'postal_code') <> 'string'
    THEN

        RAISE EXCEPTION
            'Address default field "postal_code" must be a string or null.'
        USING
            ERRCODE = '22023';

    END IF;


    ----------------------------------------------------------------------
    -- 16. Build PostgreSQL composite default expression
    --
    -- Missing fields are explicitly represented as NULL.
    --
    -- Example:
    --
    --     {"postal_code":"400001"}
    --
    -- becomes:
    --
    --     ROW(
    --         NULL,
    --         NULL,
    --         NULL,
    --         NULL,
    --         NULL,
    --         '400001'
    --     )::public.address
    ----------------------------------------------------------------------

    v_default_expression :=
        format(
            'ROW(%L, %L, %L, %L, %L, %L)::%I.%I',
            v_address_line_1,
            v_address_line_2,
            v_city,
            v_state,
            v_country,
            v_postal_code,
            v_address_type_schema,
            v_address_type_name
        );


    ----------------------------------------------------------------------
    -- 17. Validate the complete composite expression BEFORE changing the
    --     existing default.
    ----------------------------------------------------------------------

    BEGIN

        EXECUTE format(
            'SELECT (%s)::%I.%I',
            v_default_expression,
            v_address_type_schema,
            v_address_type_name
        );

    EXCEPTION
        WHEN OTHERS THEN

            RAISE EXCEPTION
                'Invalid Address default value for %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                DETAIL = format(
                    'Generated expression: %s',
                    v_default_expression
                ),
                HINT = 'Verify the Address component values and the public.address type definition.';

    END;


    ----------------------------------------------------------------------
    -- 18. Drop existing default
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
    -- 19. Apply new Address default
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
    -- 20. Successful completion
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
