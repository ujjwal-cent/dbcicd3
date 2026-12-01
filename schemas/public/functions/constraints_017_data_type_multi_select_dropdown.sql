-- DROP FUNCTION public.constraints_017_data_type_multi_select_dropdown(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_017_data_type_multi_select_dropdown(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE

    v_relation_oid          oid;

    v_column_type_oid       oid;

    v_actual_data_type      text;

    v_min_length            bigint;
    v_max_length            bigint;

    v_constraint_name       text;

    v_constraint_definition text;

BEGIN

    ------------------------------------------------------------------
    -- 1. Resolve physical table
    ------------------------------------------------------------------

    SELECT
        c.oid
    INTO STRICT
        v_relation_oid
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
    -- 3. Resolve physical datatype
    ------------------------------------------------------------------

    SELECT
        pg_catalog.format_type(
            v_column_type_oid,
            NULL
        )
    INTO
        v_actual_data_type;


    ------------------------------------------------------------------
    -- 4. Resolve validation configuration
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config ? 'min_length'
    THEN

        v_min_length :=
            (p_validation_config ->> 'min_length')::bigint;

    END IF;


    IF p_validation_config IS NOT NULL
       AND p_validation_config ? 'max_length'
    THEN

        v_max_length :=
            (p_validation_config ->> 'max_length')::bigint;

    END IF;


    ------------------------------------------------------------------
    -- 5. Validate min/max relationship
    ------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN

        RAISE EXCEPTION
            'Invalid validation_config for Multi-Select Dropdown %.%.%. '
            'min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
        USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 6. Constraint name
    ------------------------------------------------------------------

    v_constraint_name :=
        format(
            'chk_%s_%s_multi_select_dropdown_validation',
            p_table_api_name,
            p_node_api_name
        );


    ------------------------------------------------------------------
    -- 7. Remove existing generated constraint
    ------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         DROP CONSTRAINT IF EXISTS %I',
        p_schema_name,
        p_table_api_name,
        v_constraint_name
    );


    ------------------------------------------------------------------
    -- 8. No min/max configuration
    --
    -- No physical validation constraint is required.
    ------------------------------------------------------------------

    IF v_min_length IS NULL
       AND v_max_length IS NULL
    THEN

        RETURN;

    END IF;


    ------------------------------------------------------------------
    -- 9. Build physical CHECK
    --
    -- IMPORTANT:
    --
    -- Do NOT use:
    --
    --     SELECT
    --     EXISTS
    --     NOT EXISTS
    --     subqueries
    --
    -- inside the CHECK constraint.
    --
    -- PostgreSQL does not permit subqueries in CHECK constraints.
    --
    -- Instead the CHECK calls an immutable helper function.
    ------------------------------------------------------------------

    v_constraint_definition :=
        format(
            'CHECK (
                public.helper_017_multi_select_dropdown_data_type(
                    %I::text[],
                    %s,
                    %s
                )
            )',
            p_node_api_name,
            COALESCE(v_min_length::text, 'NULL'),
            COALESCE(v_max_length::text, 'NULL')
        );


    ------------------------------------------------------------------
    -- 10. Create physical CHECK
    ------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         ADD CONSTRAINT %I %s',
        p_schema_name,
        p_table_api_name,
        v_constraint_name,
        v_constraint_definition
    );


EXCEPTION

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Multi-Select Dropdown physical table/column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';


    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple physical tables or columns found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;

$function$
;
