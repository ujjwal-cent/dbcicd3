-- DROP FUNCTION public.default_value_008_data_type_custom_date(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_008_data_type_custom_date(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid       oid;
    v_column_type_oid    oid;
    v_base_type_oid      oid;

    v_actual_data_type   text;
    v_base_data_type     text;

    v_default_date       date;
    v_default_expression text;
    v_sql                text;
BEGIN
    ------------------------------------------------------------------
    -- Validate function inputs
    ------------------------------------------------------------------

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target table
    ------------------------------------------------------------------

    SELECT c.oid
    INTO v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');

    IF v_relation_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist or is not a supported table.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42P01';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target column
    ------------------------------------------------------------------

    SELECT a.atttypid
    INTO v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF v_column_type_oid IS NULL THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';
    END IF;

    ------------------------------------------------------------------
    -- Resolve base data type.
    --
    -- Supports:
    --   date
    --   custom domains based on date
    --   nested domains based on date domains
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typname,
            t.typnamespace,
            t.typbasetype,
            0 AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            parent_type.oid,
            parent_type.typname,
            parent_type.typnamespace,
            parent_type.typbasetype,
            tc.depth + 1
        FROM type_chain AS tc
        INNER JOIN pg_catalog.pg_type AS parent_type
            ON parent_type.oid = tc.typbasetype
        WHERE tc.typbasetype <> 0
          AND tc.depth < 32
    )
    SELECT
        tc.oid,
        format_type(v_column_type_oid, NULL),
        format_type(tc.oid, NULL)
    INTO
        v_base_type_oid,
        v_actual_data_type,
        v_base_data_type
    FROM type_chain AS tc
    WHERE tc.typbasetype = 0
    ORDER BY tc.depth DESC
    LIMIT 1;

    ------------------------------------------------------------------
    -- Validate target data type
    ------------------------------------------------------------------

    IF v_base_type_oid <> '1082'::oid THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. Expected date or a '
            'domain based on date, but found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Remove existing default when value is NULL or empty.
    --
    -- This is important because an old default must not remain active
    -- after the metadata default value is cleared.
    ------------------------------------------------------------------

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN
        v_sql := format(
            'ALTER TABLE %I.%I ALTER COLUMN %I DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );

        EXECUTE v_sql;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Parse and validate default date
    ------------------------------------------------------------------

    BEGIN
        v_default_date := btrim(p_default_value)::date;
    EXCEPTION
        WHEN SQLSTATE '22007'
          OR SQLSTATE '22008'
    THEN
        RAISE EXCEPTION
            'Invalid default date "%" for %.%.%. '
            'Expected a valid date in YYYY-MM-DD format.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22007';
    END;

    ------------------------------------------------------------------
    -- Build a safely quoted date expression.
    --
    -- DATE literal is used instead of embedding an untyped string.
    ------------------------------------------------------------------

    v_default_expression := format(
        'DATE %L',
        v_default_date::text
    );

    ------------------------------------------------------------------
    -- Apply default to the target column.
    --
    -- The explicit cast to the actual column type supports both the
    -- native date type and custom domains based on date.
    ------------------------------------------------------------------

    v_sql := format(
        'ALTER TABLE %I.%I
         ALTER COLUMN %I
         SET DEFAULT (%s)::%s',
        p_schema_name,
        p_table_api_name,
        p_node_api_name,
        v_default_expression,
        v_actual_data_type
    );

    EXECUTE v_sql;

    RETURN;
END;
$function$
;
