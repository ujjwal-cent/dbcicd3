-- DROP FUNCTION public.default_value_016_data_type_single_select_dropdown(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_016_data_type_single_select_dropdown(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    ------------------------------------------------------------------
    -- Physical metadata
    ------------------------------------------------------------------
    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_base_type_oid         oid;
    v_actual_data_type      text;
    v_base_data_type        text;

    ------------------------------------------------------------------
    -- Master metadata
    ------------------------------------------------------------------
    v_master_table_id       bigint;
    v_master_node_id       bigint;
    v_node_data_type        text;
    v_dropdown_values       text[];

    ------------------------------------------------------------------
    -- Default handling
    ------------------------------------------------------------------
    v_default_value         text;

    ------------------------------------------------------------------
    -- Dynamic SQL
    ------------------------------------------------------------------
    v_sql                   text;

    ------------------------------------------------------------------
    -- Concurrency
    ------------------------------------------------------------------
    v_lock_key              bigint;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate identifiers are present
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
    -- 2. Validate identifier format
    --
    -- Only lowercase PostgreSQL-style API identifiers are accepted.
    ------------------------------------------------------------------

    IF p_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
            USING ERRCODE = '42602';
    END IF;

    IF p_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
            USING ERRCODE = '42602';
    END IF;

    IF p_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
            USING ERRCODE = '42602';
    END IF;


    ------------------------------------------------------------------
    -- 3. Normalize default value
    --
    -- NULL / empty / whitespace means:
    -- remove the physical DEFAULT.
    ------------------------------------------------------------------

    v_default_value :=
        NULLIF(
            btrim(p_default_value),
            ''
        );


    ------------------------------------------------------------------
    -- 4. Resolve physical table
    ------------------------------------------------------------------

    SELECT
        c.oid
    INTO
        v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');

    IF v_relation_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist or is not a regular/partitioned table.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42P01';
    END IF;


    ------------------------------------------------------------------
    -- 5. Resolve physical column
    ------------------------------------------------------------------

    SELECT
        a.atttypid
    INTO
        v_column_type_oid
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
    -- 6. Resolve physical domain/base type
    --
    -- Supports:
    --   text
    --   varchar
    --   char
    --   domains over these types
    --   nested domains
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typbasetype
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            bt.oid,
            bt.typbasetype
        FROM type_chain AS tc
        INNER JOIN pg_catalog.pg_type AS bt
            ON bt.oid = tc.typbasetype
        WHERE tc.typbasetype <> 0
    )
    SELECT
        tc.oid
    INTO
        v_base_type_oid
    FROM type_chain AS tc
    WHERE tc.typbasetype = 0
    LIMIT 1;


    IF v_base_type_oid IS NULL THEN
        RAISE EXCEPTION
            'Unable to resolve base datatype for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42804';
    END IF;


    SELECT
        pg_catalog.format_type(v_column_type_oid, NULL),
        pg_catalog.format_type(v_base_type_oid, NULL)
    INTO
        v_actual_data_type,
        v_base_data_type;


    ------------------------------------------------------------------
    -- 7. Validate physical datatype
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        'text'::regtype,
        'varchar'::regtype,
        'bpchar'::regtype
    )
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Single Select Dropdown at %.%.%. '
            'Expected a text-compatible datatype/domain, but found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING
                ERRCODE = '42804',
                HINT =
                    'Use public.dropdown or a domain based on a text-compatible PostgreSQL type.';
    END IF;


    ------------------------------------------------------------------
    -- 8. Resolve master_table
    ------------------------------------------------------------------

    SELECT
        mt.in_record_id
    INTO STRICT
        v_master_table_id
    FROM public.master_table AS mt
    WHERE mt."schema"::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name;


    ------------------------------------------------------------------
    -- 9. Resolve master_node
    ------------------------------------------------------------------

    SELECT
        mn.in_record_id,
        mn.node_data_type::text,
        mn.dropdown_values::text[]
    INTO STRICT
        v_master_node_id,
        v_node_data_type,
        v_dropdown_values
    FROM public.master_node AS mn
    WHERE mn.ref_master_table_in_record_id = v_master_table_id
      AND mn.node_api_name::text = p_node_api_name;


    ------------------------------------------------------------------
    -- 10. Validate master-node datatype
    --
    -- IMPORTANT:
    -- Metadata may contain:
    --
    --     Single-Select Dropdown
    --
    -- while the canonical comparison value is:
    --
    --     single-select dropdown
    --
    -- Therefore comparison is normalized using lower() + btrim().
    ------------------------------------------------------------------

    IF lower(btrim(v_node_data_type)) <> 'single-select dropdown' THEN

        RAISE EXCEPTION
            'Master node %.%.% is not configured as Single Select Dropdown. '
            'Current node_data_type is "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_node_data_type
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 11. Validate dropdown_values exists
    ------------------------------------------------------------------

    IF v_dropdown_values IS NULL THEN

        RAISE EXCEPTION
            'Single Select Dropdown %.%.% does not have dropdown_values '
            'configured in master_node.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '22023',
                HINT =
                    'Populate master_node.dropdown_values before setting a default value.';

    END IF;


    ------------------------------------------------------------------
    -- 12. Validate dropdown_values is not empty
    ------------------------------------------------------------------

    IF cardinality(v_dropdown_values) = 0 THEN

        RAISE EXCEPTION
            'Single Select Dropdown %.%.% has an empty dropdown_values list.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '22023',
                HINT =
                    'At least one dropdown value is required before setting a default value.';

    END IF;


    ------------------------------------------------------------------
    -- 13. Reject NULL elements
    ------------------------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM unnest(v_dropdown_values) AS x(value)
        WHERE value IS NULL
    )
    THEN

        RAISE EXCEPTION
            'Single Select Dropdown %.%.% contains NULL in dropdown_values.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 14. Reject duplicate dropdown values
    --
    -- Exact, case-sensitive comparison is intentional.
    --
    -- Therefore:
    --
    --   Active
    --   active
    --
    -- are treated as different values.
    ------------------------------------------------------------------

    IF
    (
        SELECT count(*)
        FROM unnest(v_dropdown_values) AS x(value)
    )
    <>
    (
        SELECT count(DISTINCT value)
        FROM unnest(v_dropdown_values) AS x(value)
    )
    THEN

        RAISE EXCEPTION
            'Single Select Dropdown %.%.% contains duplicate dropdown_values.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 15. NULL / empty default
    --
    -- Remove the physical DEFAULT.
    ------------------------------------------------------------------

    IF v_default_value IS NULL THEN

        v_lock_key :=
            pg_catalog.hashtextextended(
                format(
                    '%s.%s.%s',
                    v_relation_oid::text,
                    p_node_api_name,
                    'default_value'
                ),
                0
            );

        PERFORM pg_catalog.pg_advisory_xact_lock(v_lock_key);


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


    ------------------------------------------------------------------
    -- 16. Validate default against dropdown_values
    --
    -- Exact value comparison is intentional.
    --
    -- Example:
    --
    --   dropdown_values = {'Active','Inactive'}
    --
    --   'Active'    -> valid
    --   'Inactive'  -> valid
    --   'active'    -> invalid
    ------------------------------------------------------------------

    IF NOT
    (
        v_default_value = ANY(v_dropdown_values)
    )
    THEN

        RAISE EXCEPTION
            'Invalid default value "%" for Single Select Dropdown %.%.%. '
            'The default value must exactly match one of master_node.dropdown_values: %.',
            v_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_dropdown_values
            USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 17. Acquire transaction-level advisory lock
    --
    -- The lock is taken before validating/applying the physical
    -- DEFAULT so concurrent metadata operations for the same
    -- physical column are serialized.
    ------------------------------------------------------------------

    v_lock_key :=
        pg_catalog.hashtextextended(
            format(
                '%s.%s.%s',
                v_relation_oid::text,
                p_node_api_name,
                'default_value'
            ),
            0
        );

    PERFORM pg_catalog.pg_advisory_xact_lock(v_lock_key);


    ------------------------------------------------------------------
    -- 18. Validate physical assignment
    --
    -- Explicitly cast through text and then to the actual datatype.
    --
    -- This preserves validation for:
    --
    --   * domains
    --   * domain CHECK constraints
    --   * domain typmods
    --   * varchar length
    --   * char length
    --   * other physical datatype restrictions
    ------------------------------------------------------------------

    BEGIN

        EXECUTE format(
            'SELECT ($1::text)::%s',
            v_actual_data_type
        )
        USING v_default_value;

    EXCEPTION

        WHEN SQLSTATE '22001'
          OR SQLSTATE '22P02'
          OR SQLSTATE '23514'
          OR SQLSTATE '42804'
        THEN

            RAISE EXCEPTION
                'Default value "%" cannot be assigned to %.%.% '
                'of data type %.',
                v_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_actual_data_type
                USING ERRCODE = '42804';

    END;


    ------------------------------------------------------------------
    -- 19. Build physical DEFAULT
    --
    -- %L safely quotes the value.
    --
    -- Explicit cast ensures PostgreSQL stores the intended
    -- physical datatype/domain.
    ------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I SET DEFAULT (%L)::%s',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_default_value,
            v_actual_data_type
        );

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- 20. Success
    ------------------------------------------------------------------

    RETURN;


EXCEPTION

    ------------------------------------------------------------------
    -- Master metadata not found
    ------------------------------------------------------------------

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Unable to resolve master metadata for Single Select Dropdown %.%.%. '
            'Ensure exactly one master_table and one master_node record exists.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23503';


    ------------------------------------------------------------------
    -- Duplicate master metadata
    ------------------------------------------------------------------

    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple master metadata records found for Single Select Dropdown %.%.%. '
            'Expected exactly one master_table and one master_node record.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '21000';

END;

$function$
;
