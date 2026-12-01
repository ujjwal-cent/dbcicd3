-- DROP FUNCTION public.default_value_003_data_type_custom_number(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_003_data_type_custom_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_table_oid             oid;
    v_column_type_oid       oid;
    v_column_type_name      text;
    v_column_type_schema    text;
    v_column_type_kind      "char";
    v_base_type_name        text;

    v_default_text          text;
    v_default_numeric       numeric;

    v_sql                   text;
    v_lock_key              bigint;
BEGIN
    ------------------------------------------------------------------
    -- Validate required identifiers
    ------------------------------------------------------------------
    IF p_schema_name IS NULL
       OR btrim(p_schema_name) = ''
    THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty'
            USING ERRCODE = '22023';
    END IF;

    IF p_table_api_name IS NULL
       OR btrim(p_table_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty'
            USING ERRCODE = '22023';
    END IF;

    IF p_node_api_name IS NULL
       OR btrim(p_node_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty'
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Reject invalid PostgreSQL identifier formats
    ------------------------------------------------------------------
    IF p_schema_name !~ '^[A-Za-z_][A-Za-z0-9_$]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name: "%"', p_schema_name
            USING ERRCODE = '42602';
    END IF;

    IF p_table_api_name !~ '^[A-Za-z_][A-Za-z0-9_$]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name: "%"', p_table_api_name
            USING ERRCODE = '42602';
    END IF;

    IF p_node_api_name !~ '^[A-Za-z_][A-Za-z0-9_$]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name: "%"', p_node_api_name
            USING ERRCODE = '42602';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target relation
    ------------------------------------------------------------------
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
            'Target table does not exist: %.%',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42P01';
    END IF;

    ------------------------------------------------------------------
    -- Only ordinary and partitioned tables are supported
    ------------------------------------------------------------------
    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_class c
        WHERE c.oid = v_table_oid
          AND c.relkind IN ('r', 'p')
    )
    THEN
        RAISE EXCEPTION
            'Relation %.% is not a table or partitioned table',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42809';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target column and its declared data type
    ------------------------------------------------------------------
    SELECT
        a.atttypid,
        t.typname,
        n.nspname,
        t.typtype,
        CASE
            WHEN t.typtype = 'd'
                THEN format_type(t.typbasetype, NULL)
            ELSE
                format_type(t.oid, NULL)
        END
    INTO
        v_column_type_oid,
        v_column_type_name,
        v_column_type_schema,
        v_column_type_kind,
        v_base_type_name
    FROM pg_attribute a
    JOIN pg_type t
      ON t.oid = a.atttypid
    JOIN pg_namespace n
      ON n.oid = t.typnamespace
    WHERE a.attrelid = v_table_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Column %.%.% does not exist',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';
    END IF;

    ------------------------------------------------------------------
    -- Validate supported custom-number data types
    --
    -- Allowed:
    --   smallint
    --   integer
    --   bigint
    --   public.custom_number
    --
    -- Rejected:
    --   numeric
    --   decimal
    --   real
    --   double precision
    --   unrelated domains
    ------------------------------------------------------------------
    IF NOT
    (
        v_base_type_name IN
        (
            'smallint',
            'integer',
            'bigint'
        )
        OR
        (
            v_column_type_kind = 'd'
            AND v_column_type_schema = 'public'
            AND v_column_type_name = 'custom_number'
        )
    )
    THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported data type. '
            'Expected smallint, integer, bigint, or public.custom_number; found %',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            format_type(v_column_type_oid, NULL)
            USING ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Normalize default value
    ------------------------------------------------------------------
    v_default_text := NULLIF(btrim(p_default_value), '');

    ------------------------------------------------------------------
    -- Remove physical default when NULL or blank
    ------------------------------------------------------------------
    IF v_default_text IS NULL THEN
        v_sql :=
            format(
                'ALTER TABLE %I.%I ALTER COLUMN %I DROP DEFAULT',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            );

        EXECUTE v_sql;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Strict whole-number validation
    --
    -- Accepted:
    --   0
    --   180
    --   -25
    --
    -- Rejected:
    --   10.0
    --   10.5
    --   1e2
    --   +10
    --   NaN
    --   Infinity
    --   whitespace-only values
    ------------------------------------------------------------------
    IF v_default_text !~ '^-?[0-9]+$' THEN
        RAISE EXCEPTION
            'Invalid custom number default value "%". '
            'Only signed whole numbers are allowed; '
            'decimal, exponent, plus-sign, NaN, and Infinity values are rejected',
            p_default_value
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Convert validated text to numeric
    ------------------------------------------------------------------
    BEGIN
        v_default_numeric := v_default_text::numeric;
    EXCEPTION
        WHEN numeric_value_out_of_range THEN
            RAISE EXCEPTION
                'Custom number default value "%" is outside the supported numeric range',
                p_default_value
                USING ERRCODE = '22003';
        WHEN invalid_text_representation THEN
            RAISE EXCEPTION
                'Invalid custom number default value: "%"',
                p_default_value
                USING ERRCODE = '22023';
    END;

    ------------------------------------------------------------------
    -- Ensure the value is an integer
    ------------------------------------------------------------------
    IF v_default_numeric <> trunc(v_default_numeric) THEN
        RAISE EXCEPTION
            'Custom number default value "%" must be a whole number',
            p_default_value
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Serialize updates for the same target column
    ------------------------------------------------------------------
    v_lock_key :=
        hashtextextended(
            format(
                '%s.%s.%s',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            ),
            0
        );

    PERFORM pg_advisory_xact_lock(v_lock_key);

    ------------------------------------------------------------------
    -- Apply the physical default
    --
    -- %s is safe here because v_default_numeric is typed numeric,
    -- not raw user-controlled SQL text.
    ------------------------------------------------------------------
    v_sql :=
        format(
            'ALTER TABLE %I.%I ALTER COLUMN %I SET DEFAULT %s',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_default_numeric
        );

    EXECUTE v_sql;

EXCEPTION
    WHEN duplicate_object THEN
        RAISE EXCEPTION
            'A conflicting default or column definition exists for %.%.%',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42710';

    WHEN undefined_column THEN
        RAISE EXCEPTION
            'Column %.%.% does not exist',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';

    WHEN insufficient_privilege THEN
        RAISE EXCEPTION
            'Insufficient privilege to modify default for %.%.%',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42501';

    WHEN others THEN
        RAISE;
END;
$function$
;
