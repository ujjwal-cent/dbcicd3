-- DROP FUNCTION public.default_value_007_data_type_percentage(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_007_data_type_percentage(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    ------------------------------------------------------------------
    -- Parsed default
    ------------------------------------------------------------------
    v_default_percentage    numeric;

    ------------------------------------------------------------------
    -- PostgreSQL catalog metadata
    ------------------------------------------------------------------
    v_relation_oid          oid;
    v_column_type_oid      oid;
    v_base_type_oid        oid;

    v_actual_data_type      text;
    v_base_data_type        text;

    ------------------------------------------------------------------
    -- Generated SQL
    ------------------------------------------------------------------
    v_default_expression    text;
    v_sql                   text;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate function inputs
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
    -- 2. Resolve target table
    --
    -- Supported relations:
    --   r = ordinary table
    --   p = partitioned table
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
    -- 3. Resolve target column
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
    -- 4. Resolve the underlying base data type
    --
    -- Supports:
    --   smallint
    --   integer
    --   bigint
    --   real
    --   double precision
    --   numeric
    --
    -- Also supports:
    --   custom domains based on numeric types
    --   nested numeric domains
    --
    -- PostgreSQL type OIDs:
    --   20   bigint
    --   21   smallint
    --   23   integer
    --   700  real
    --   701  double precision
    --   1700 numeric
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typbasetype,
            0 AS depth
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            parent_type.oid,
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
    -- 5. Validate target data type
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        '20'::oid,       -- bigint
        '21'::oid,       -- smallint
        '23'::oid,       -- integer
        '700'::oid,      -- real
        '701'::oid,      -- double precision
        '1700'::oid      -- numeric
    )
    THEN
        RAISE EXCEPTION
            'Invalid target data type for %.%.%. '
            'Expected a numeric data type or a domain based on a numeric '
            'data type, but found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;


    ------------------------------------------------------------------
    -- 6. NULL / empty default
    --
    -- NULL or empty string means:
    -- remove the physical PostgreSQL default.
    ------------------------------------------------------------------

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN

        ----------------------------------------------------------------
        -- Serialize default changes for this physical column.
        ----------------------------------------------------------------

        PERFORM pg_catalog.pg_advisory_xact_lock(
            pg_catalog.hashtextextended(
                format(
                    '%s.%s.%s',
                    v_relation_oid::text,
                    p_node_api_name,
                    'default_value'
                ),
                0
            )
        );

        v_sql := format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I
             DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );

        EXECUTE v_sql;

        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- 7. Parse default value
    --
    -- Numeric strings are intentionally accepted here because
    -- p_default_value is a text parameter.
    --
    -- Examples:
    --   50
    --   -50
    --   110
    --   -50.55
    --   110.55
    --   12.3456
    ------------------------------------------------------------------

    BEGIN

        v_default_percentage :=
            btrim(p_default_value)::numeric;

    EXCEPTION
        WHEN SQLSTATE '22P02'
          OR SQLSTATE '22003'
        THEN

            RAISE EXCEPTION
                'Invalid default percentage "%" for %.%.%. '
                'Expected a valid numeric value.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22P02';

    END;


    ------------------------------------------------------------------
    -- 8. Reject non-finite numeric values
    --
    -- PostgreSQL numeric can represent special values such as NaN
    -- and, depending on PostgreSQL version, Infinity values.
    --
    -- These are not valid business percentage defaults.
    ------------------------------------------------------------------

    IF v_default_percentage::text IN
    (
        'NaN',
        'Infinity',
        '-Infinity'
    )
    THEN

        RAISE EXCEPTION
            'Invalid default percentage "%" for %.%.%. '
            'NaN and Infinity values are not allowed.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 9. Integer target validation
    --
    -- PostgreSQL may round a numeric value when assigning it to an
    -- integer column.
    --
    -- Example:
    --   numeric 12.50 -> integer 13
    --
    -- We explicitly reject this behavior so that the configured
    -- metadata value is never silently changed.
    ------------------------------------------------------------------

    IF v_base_type_oid IN
    (
        '20'::oid,       -- bigint
        '21'::oid,       -- smallint
        '23'::oid        -- integer
    )
    AND v_default_percentage <> trunc(v_default_percentage)
    THEN

        RAISE EXCEPTION
            'Default percentage % cannot be assigned to integer data type '
            '% for %.%.%. Integer percentage defaults must be whole numbers.',
            v_default_percentage,
            v_base_data_type,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 10. Build safely quoted numeric expression
    ------------------------------------------------------------------
    --
    -- %L safely quotes the generated numeric text as a SQL literal.
    --
    -- Example:
    --   -50.55
    --
    -- becomes:
    --   '-50.55'::numeric
    ------------------------------------------------------------------

    v_default_expression := format(
        '%L::numeric',
        v_default_percentage::text
    );


    ------------------------------------------------------------------
    -- 11. Serialize physical default modification
    ------------------------------------------------------------------

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            format(
                '%s.%s.%s',
                v_relation_oid::text,
                p_node_api_name,
                'default_value'
            ),
            0
        )
    );


    ------------------------------------------------------------------
    -- 12. Apply physical PostgreSQL default
    --
    -- v_actual_data_type comes directly from PostgreSQL catalogs.
    --
    -- Examples:
    --   numeric
    --   integer
    --   bigint
    --   public.some_numeric_domain
    ------------------------------------------------------------------

    BEGIN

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

    EXCEPTION
        WHEN SQLSTATE '22003'
          OR SQLSTATE '22P02'
          OR SQLSTATE '23514'
          OR SQLSTATE '42804'
        THEN

            RAISE EXCEPTION
                'Default percentage "%" cannot be assigned to %.%.% '
                'of data type %.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_data_type
                USING ERRCODE = '42804';

    END;


    ------------------------------------------------------------------
    -- 13. Successful completion
    ------------------------------------------------------------------

    RETURN;

END;

$function$
;
