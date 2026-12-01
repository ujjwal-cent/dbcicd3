-- DROP FUNCTION public.default_value_009_data_type_datetime(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_009_data_type_datetime(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid       oid;
    v_relation_kind      "char";

    v_column_type_oid    oid;
    v_column_type        regtype;

    v_base_type_oid      oid;
    v_base_type          regtype;

    v_default_text       text;
    v_default_datetime   timestamptz;

    v_sql                text;
BEGIN
    ------------------------------------------------------------------
    -- Validate required identifiers
    ------------------------------------------------------------------
    IF p_schema_name IS NULL
       OR btrim(p_schema_name) = ''
    THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF p_table_api_name IS NULL
       OR btrim(p_table_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    IF p_node_api_name IS NULL
       OR btrim(p_node_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
        USING
            ERRCODE = '22023';
    END IF;

    ------------------------------------------------------------------
    -- Resolve target table
    ------------------------------------------------------------------
    SELECT
        c.oid,
        c.relkind
    INTO STRICT
        v_relation_oid,
        v_relation_kind
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');

    ------------------------------------------------------------------
    -- Resolve target column
    ------------------------------------------------------------------
    SELECT
        a.atttypid,
        a.atttypid::regtype
    INTO STRICT
        v_column_type_oid,
        v_column_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    ------------------------------------------------------------------
    -- Resolve underlying base type.
    --
    -- Supports:
    --   timestamp with time zone
    --   public.datetime
    --   domains based on public.datetime
    ------------------------------------------------------------------
    WITH RECURSIVE domain_chain AS
    (
        SELECT
            t.oid                 AS type_oid,
            t.typtype             AS type_kind,
            t.typbasetype         AS base_type_oid,
            0                     AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            base_type.oid         AS type_oid,
            base_type.typtype     AS type_kind,
            base_type.typbasetype AS base_type_oid,
            dc.depth + 1          AS depth
        FROM domain_chain AS dc
        INNER JOIN pg_catalog.pg_type AS base_type
            ON base_type.oid = dc.base_type_oid
        WHERE dc.type_kind = 'd'
          AND dc.depth < 32
    )
    SELECT
        dc.type_oid,
        dc.type_oid::regtype
    INTO
        v_base_type_oid,
        v_base_type
    FROM domain_chain AS dc
    WHERE dc.type_kind <> 'd'
    ORDER BY dc.depth DESC
    LIMIT 1;

    ------------------------------------------------------------------
    -- Validate datetime-compatible target type
    ------------------------------------------------------------------
    IF v_base_type_oid <> 'pg_catalog.timestamptz'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid Date & Time target column %.%.%. '
            'Column type is %, but expected timestamp with time zone '
            'or a domain based on timestamp with time zone.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804';
    END IF;

    ------------------------------------------------------------------
    -- Empty or NULL default:
    -- remove the existing column default.
    ------------------------------------------------------------------
    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN
        v_sql := format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );

        EXECUTE v_sql;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Normalize default value
    ------------------------------------------------------------------
    v_default_text := btrim(p_default_value);

    ------------------------------------------------------------------
    -- Validate default value as timestamptz
    ------------------------------------------------------------------
    BEGIN
        v_default_datetime := v_default_text::timestamptz;
    EXCEPTION
        WHEN invalid_datetime_format
          OR datetime_field_overflow
          OR data_exception
        THEN
            RAISE EXCEPTION
                'Invalid Date & Time default value "%" for %.%.%. '
                'Expected a valid timestamp with time zone value.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22007';
    END;

    ------------------------------------------------------------------
    -- Validate the value against the actual column type/domain.
    --
    -- This also executes domain constraints, if any.
    ------------------------------------------------------------------
    BEGIN
        EXECUTE format(
            'SELECT %L::%s',
            v_default_text,
            v_column_type
        );
    EXCEPTION
        WHEN OTHERS THEN
            RAISE EXCEPTION
                'Default value "%" is invalid for column %.%.% '
                'of type %.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_column_type
            USING
                ERRCODE = SQLSTATE;
    END;

    ------------------------------------------------------------------
    -- Apply column default.
    --
    -- The value is safely quoted as a literal and explicitly cast to
    -- the actual column type/domain.
    ------------------------------------------------------------------
    v_sql := format(
        'ALTER TABLE %I.%I
         ALTER COLUMN %I SET DEFAULT %L::%s',
        p_schema_name,
        p_table_api_name,
        p_node_api_name,
        v_default_text,
        v_column_type
    );

    EXECUTE v_sql;

    RETURN;

EXCEPTION
    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Target table or datetime column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '42703';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple metadata matches found for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '21000';
END;
$function$
;
