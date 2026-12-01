-- DROP FUNCTION public.default_value_017_data_type_multi_select_dropdown(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_017_data_type_multi_select_dropdown(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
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

    v_actual_data_type      text;
    v_base_data_type        text;

    ------------------------------------------------------------------
    -- Master metadata
    ------------------------------------------------------------------
    v_master_table_id       bigint;
    v_master_node_id        bigint;
    v_node_data_type        text;

    v_dropdown_values       text[];
    v_default_values        text[];

    ------------------------------------------------------------------
    -- SQL / locking
    ------------------------------------------------------------------
    v_sql                   text;
    v_lock_key              bigint;

    ------------------------------------------------------------------
    -- Default parsing
    ------------------------------------------------------------------
    v_default_value         text;
    v_default_value_count   integer;

    v_default_value_item    text;

BEGIN

    ------------------------------------------------------------------
    -- 1. Resolve physical table
    ------------------------------------------------------------------

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    ------------------------------------------------------------------
    -- 2. Resolve physical column
    ------------------------------------------------------------------

    SELECT
        a.atttypid
    INTO STRICT
        v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    ------------------------------------------------------------------
    -- 3. Resolve actual physical datatype
    ------------------------------------------------------------------

    SELECT
        pg_catalog.format_type(
            v_column_type_oid,
            NULL
        )
    INTO
        v_actual_data_type;


    ------------------------------------------------------------------
    -- 4. Resolve base datatype
    --
    -- Supports domains over arrays.
    ------------------------------------------------------------------

    WITH RECURSIVE type_chain AS
    (
        SELECT
            t.oid,
            t.typtype,
            t.typbasetype
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid

        UNION ALL

        SELECT
            bt.oid,
            bt.typtype,
            bt.typbasetype
        FROM type_chain AS tc
        INNER JOIN pg_catalog.pg_type AS bt
            ON bt.oid = tc.typbasetype
        WHERE tc.typbasetype <> 0
    )
    SELECT
        tc.oid
    INTO
        v_column_type_oid
    FROM type_chain AS tc
    WHERE tc.typbasetype = 0
    ORDER BY tc.oid
    LIMIT 1;


    ------------------------------------------------------------------
    -- 5. Resolve master metadata
    ------------------------------------------------------------------

    SELECT
        mt.in_record_id,
        mn.in_record_id,
        mn.node_data_type::text
    INTO STRICT
        v_master_table_id,
        v_master_node_id,
        v_node_data_type
    FROM public.master_table AS mt
    INNER JOIN public.master_node AS mn
        ON mn.ref_master_table_in_record_id =
           mt.in_record_id
    WHERE mt."schema"::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name
      AND mn.node_api_name::text = p_node_api_name;


    ------------------------------------------------------------------
    -- 6. Validate metadata datatype
    ------------------------------------------------------------------

    IF lower(btrim(v_node_data_type))
       <> 'multi-select dropdown'
    THEN

        RAISE EXCEPTION
            'Invalid master_node data type for %.%.%. '
            'Expected Multi-Select Dropdown, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_node_data_type
        USING ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 7. Validate physical datatype
    --
    -- Multi-Select Dropdown must ultimately be an array datatype.
    ------------------------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_column_type_oid
          AND t.typelem <> 0
    )
    THEN

        RAISE EXCEPTION
            'Invalid physical datatype for Multi-Select Dropdown at %.%.%. '
            'Expected an array-compatible datatype/domain, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING
            ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 8. Load current master_node.dropdown_values
    ------------------------------------------------------------------

    SELECT
        ARRAY
        (
            SELECT
                dv::text
            FROM unnest(mn.dropdown_values) AS dv
        )
    INTO
        v_dropdown_values
    FROM public.master_node AS mn
    WHERE mn.in_record_id = v_master_node_id;


    ------------------------------------------------------------------
    -- 9. dropdown_values is mandatory
    ------------------------------------------------------------------

    IF v_dropdown_values IS NULL THEN

        RAISE EXCEPTION
            'dropdown_values cannot be NULL for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 10. dropdown_values cannot be empty
    ------------------------------------------------------------------

    IF cardinality(v_dropdown_values) = 0 THEN

        RAISE EXCEPTION
            'dropdown_values cannot be empty for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 11. Normalize default
    ------------------------------------------------------------------

    v_default_value :=
        NULLIF(
            btrim(p_default_value),
            ''
        );


    ------------------------------------------------------------------
    -- 12. NULL / empty default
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
    -- 13. Parse default as PostgreSQL array
    --
    -- Example:
    --
    --   {"Option 1","Option 2"}
    --
    -- becomes:
    --
    --   ARRAY['Option 1','Option 2']
    ------------------------------------------------------------------

    BEGIN

        EXECUTE
            'SELECT $1::text[]'
        INTO
            v_default_values
        USING
            v_default_value;

    EXCEPTION
        WHEN SQLSTATE '22P02' THEN

            RAISE EXCEPTION
                'Invalid Multi-Select Dropdown default value "%". '
                'Expected a PostgreSQL text-array representation, '
                'for example {"Option 1","Option 2"}.',
                p_default_value
            USING ERRCODE = '22023';

    END;


    ------------------------------------------------------------------
    -- 14. Default array cannot be empty
    ------------------------------------------------------------------

    IF cardinality(v_default_values) = 0 THEN

        RAISE EXCEPTION
            'Multi-Select Dropdown default value cannot be an empty array for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 15. Validate every default option
    --
    -- Exact case-sensitive membership is intentional.
    ------------------------------------------------------------------

    FOREACH v_default_value_item
    IN ARRAY v_default_values
    LOOP

        IF v_default_value_item IS NULL THEN

            RAISE EXCEPTION
                'Multi-Select Dropdown default value cannot contain NULL. '
                'Column %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23514';

        END IF;


        IF NOT (
            v_default_value_item = ANY(v_dropdown_values)
        )
        THEN

            RAISE EXCEPTION
                'Invalid default value "%". '
                'Every Multi-Select Dropdown default option must exactly '
                'match one of master_node.dropdown_values: %.',
                v_default_value_item,
                v_dropdown_values
            USING ERRCODE = '22023';

        END IF;

    END LOOP;


    ------------------------------------------------------------------
    -- 16. Acquire transaction-level advisory lock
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
    -- 17. Validate physical assignment
    ------------------------------------------------------------------

    BEGIN

        EXECUTE format(
            'SELECT ($1::text)::%s',
            pg_catalog.format_type(
                v_column_type_oid,
                NULL
            )
        )
        USING v_default_value;

    EXCEPTION
        WHEN SQLSTATE '22P02'
          OR SQLSTATE '22001'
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
    -- 18. Set physical DEFAULT
    ------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I SET DEFAULT (%L)::%s',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_default_value,
            pg_catalog.format_type(
                v_column_type_oid,
                NULL
            )
        );

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- 19. Success
    ------------------------------------------------------------------

    RETURN;


EXCEPTION

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Unable to resolve master metadata for Multi-Select Dropdown %.%.%. '
            'Ensure exactly one master_table, master_node, physical table, '
            'and physical column exists.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23503';


    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple master metadata or physical records found for '
            'Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;

$function$
;
