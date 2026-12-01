-- DROP FUNCTION public.configuration_validate_017_multi_select_dropdown_data_type(jsonb, text, text, text, text, _text);

CREATE OR REPLACE FUNCTION public.configuration_validate_017_multi_select_dropdown_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text, p_dropdown_values text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE

    ------------------------------------------------------------------
    -- Validation configuration
    ------------------------------------------------------------------
    v_min_length       bigint;
    v_max_length       bigint;

    ------------------------------------------------------------------
    -- Physical metadata
    ------------------------------------------------------------------
    v_relation_oid     oid;
    v_column_type_oid  oid;
    v_array_element_oid oid;

    v_actual_data_type text;
    v_element_data_type text;

    ------------------------------------------------------------------
    -- Master metadata
    ------------------------------------------------------------------
    v_master_table_id  bigint;
    v_master_node_id   bigint;
    v_node_data_type   text;

    ------------------------------------------------------------------
    -- Default value
    ------------------------------------------------------------------
    v_default_value    text;
    v_default_values   text[];
    v_default_item     text;

    ------------------------------------------------------------------
    -- Dropdown validation
    ------------------------------------------------------------------
    v_dropdown_value   text;
    v_index            integer;
    v_duplicate_count  integer;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate validation_config itself
    ------------------------------------------------------------------

    IF p_validation_config IS NULL THEN

        RAISE EXCEPTION
            'validation_config cannot be NULL for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    IF jsonb_typeof(p_validation_config) <> 'object' THEN

        RAISE EXCEPTION
            'validation_config must be a JSON object for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 2. Validate allowed validation_config keys
    --
    -- Supported:
    --     min_length
    --     max_length
    ------------------------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM jsonb_object_keys(p_validation_config) AS k(key)
        WHERE k.key NOT IN (
            'min_length',
            'max_length'
        )
    )
    THEN

        RAISE EXCEPTION
            'Unsupported validation_config key for Multi-Select Dropdown %.%.%. '
            'Allowed keys are: min_length, max_length.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 3. Resolve min_length
    ------------------------------------------------------------------

    IF p_validation_config ? 'min_length' THEN

        IF jsonb_typeof(
            p_validation_config -> 'min_length'
        ) <> 'number'
        THEN

            RAISE EXCEPTION
                'validation_config.min_length must be numeric for Multi-Select Dropdown %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;

        BEGIN

            v_min_length :=
                (p_validation_config ->> 'min_length')::bigint;

        EXCEPTION
            WHEN invalid_text_representation THEN

                RAISE EXCEPTION
                    'validation_config.min_length must be a valid integer for Multi-Select Dropdown %.%.%.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING ERRCODE = '22023';

        END;

        IF v_min_length < 0 THEN

            RAISE EXCEPTION
                'validation_config.min_length cannot be negative. Found %.',
                v_min_length
            USING ERRCODE = '22023';

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 4. Resolve max_length
    ------------------------------------------------------------------

    IF p_validation_config ? 'max_length' THEN

        IF jsonb_typeof(
            p_validation_config -> 'max_length'
        ) <> 'number'
        THEN

            RAISE EXCEPTION
                'validation_config.max_length must be numeric for Multi-Select Dropdown %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;

        BEGIN

            v_max_length :=
                (p_validation_config ->> 'max_length')::bigint;

        EXCEPTION
            WHEN invalid_text_representation THEN

                RAISE EXCEPTION
                    'validation_config.max_length must be a valid integer for Multi-Select Dropdown %.%.%.',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING ERRCODE = '22023';

        END;

        IF v_max_length < 0 THEN

            RAISE EXCEPTION
                'validation_config.max_length cannot be negative. Found %.',
                v_max_length
            USING ERRCODE = '22023';

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 5. Validate min_length <= max_length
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
    -- 6. Resolve physical table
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
    -- 7. Resolve physical column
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
    -- 8. Resolve physical datatype
    ------------------------------------------------------------------

    SELECT
        pg_catalog.format_type(
            v_column_type_oid,
            NULL
        )
    INTO
        v_actual_data_type;


    ------------------------------------------------------------------
    -- 9. Resolve array element type
    --
    -- A Multi-Select Dropdown must ultimately be array-compatible.
    ------------------------------------------------------------------

    SELECT
        t.typelem
    INTO
        v_array_element_oid
    FROM pg_catalog.pg_type AS t
    WHERE t.oid = v_column_type_oid;


    IF v_array_element_oid = 0 THEN

        RAISE EXCEPTION
            'Invalid physical datatype for Multi-Select Dropdown %.%.%. '
            'Expected an array-compatible datatype, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING
            ERRCODE = '42804',
            HINT = 'Use a PostgreSQL array type or an array-based domain for Multi-Select Dropdown.';

    END IF;


    ------------------------------------------------------------------
    -- 10. Resolve array element datatype
    ------------------------------------------------------------------

    SELECT
        pg_catalog.format_type(
            v_array_element_oid,
            NULL
        )
    INTO
        v_element_data_type;


    ------------------------------------------------------------------
    -- 11. Validate element datatype
    --
    -- Multi-Select Dropdown options must ultimately be
    -- text-compatible.
    --
    -- This supports:
    --     text[]
    --     varchar[]
    --     bpchar[]
    --     domains over these types
    ------------------------------------------------------------------

    IF NOT EXISTS
    (
        WITH RECURSIVE type_chain AS
        (
            SELECT
                t.oid,
                t.typbasetype
            FROM pg_catalog.pg_type AS t
            WHERE t.oid = v_array_element_oid

            UNION ALL

            SELECT
                bt.oid,
                bt.typbasetype
            FROM type_chain AS tc
            INNER JOIN pg_catalog.pg_type AS bt
                ON bt.oid = tc.typbasetype
            WHERE tc.typbasetype <> 0
        )
        SELECT 1
        FROM type_chain AS tc
        WHERE tc.oid IN (
            'text'::regtype,
            'varchar'::regtype,
            'bpchar'::regtype
        )
    )
    THEN

        RAISE EXCEPTION
            'Invalid array element datatype for Multi-Select Dropdown %.%.%. '
            'Expected text-compatible elements, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_element_data_type
        USING
            ERRCODE = '42804',
            HINT = 'Use text[], varchar[], bpchar[], or a compatible domain.';

    END IF;


    ------------------------------------------------------------------
    -- 12. Resolve master metadata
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
    -- 13. Validate metadata datatype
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
    -- 14. Validate dropdown_values is supplied
    --
    -- IMPORTANT:
    -- p_dropdown_values represents NEW/candidate metadata.
    -- Do NOT read master_node.dropdown_values here.
    ------------------------------------------------------------------

    IF p_dropdown_values IS NULL THEN

        RAISE EXCEPTION
            'dropdown_values cannot be NULL for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 15. At least one dropdown option must exist
    ------------------------------------------------------------------

    IF cardinality(p_dropdown_values) = 0 THEN

        RAISE EXCEPTION
            'dropdown_values cannot be empty for Multi-Select Dropdown %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 16. Validate every dropdown option
    --
    -- Rules:
    --     1. NULL is not allowed
    --     2. min_length applies
    --     3. max_length applies
    --     4. duplicate values are not allowed
    ------------------------------------------------------------------

    v_index := 0;

    FOREACH v_dropdown_value
    IN ARRAY p_dropdown_values
    LOOP

        v_index := v_index + 1;


        IF v_dropdown_value IS NULL THEN

            RAISE EXCEPTION
                'dropdown_values[%] cannot be NULL for Multi-Select Dropdown %.%.%.',
                v_index,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23514';

        END IF;


        IF v_min_length IS NOT NULL
           AND char_length(v_dropdown_value) < v_min_length
        THEN

            RAISE EXCEPTION
                'dropdown_values[%] "%" violates min_length %. '
                'Multi-Select Dropdown %.%.%.',
                v_index,
                v_dropdown_value,
                v_min_length,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;


        IF v_max_length IS NOT NULL
           AND char_length(v_dropdown_value) > v_max_length
        THEN

            RAISE EXCEPTION
                'dropdown_values[%] "%" violates max_length %. '
                'Multi-Select Dropdown %.%.%.',
                v_index,
                v_dropdown_value,
                v_max_length,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- Duplicate detection
        --
        -- Exact/case-sensitive comparison is intentional.
        ------------------------------------------------------------------

        SELECT count(*)
        INTO v_duplicate_count
        FROM unnest(p_dropdown_values) AS dv
        WHERE dv = v_dropdown_value;


        IF v_duplicate_count > 1 THEN

            RAISE EXCEPTION
                'Duplicate dropdown value "%" is not allowed in '
                'Multi-Select Dropdown %.%.%.',
                v_dropdown_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23505';

        END IF;

    END LOOP;


    ------------------------------------------------------------------
    -- 17. Normalize default value
    ------------------------------------------------------------------

    v_default_value :=
        NULLIF(
            btrim(p_default_value),
            ''
        );


    ------------------------------------------------------------------
    -- 18. NULL default is allowed
    --
    -- is_nullable is handled independently.
    --
    -- No default-value membership validation is required when
    -- there is no default.
    ------------------------------------------------------------------

    IF v_default_value IS NULL THEN

        RETURN;

    END IF;


    ------------------------------------------------------------------
    -- 19. Parse default value as text[]
    --
    -- Expected:
    --
    --     {"Option 1","Option 3"}
    --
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
                'for example {"Option 1","Option 3"}.',
                p_default_value
            USING ERRCODE = '22023';

    END;


    ------------------------------------------------------------------
    -- 20. Default array cannot be empty
    ------------------------------------------------------------------

    IF v_default_values IS NULL
       OR cardinality(v_default_values) = 0
    THEN

        RAISE EXCEPTION
            'Multi-Select Dropdown default value cannot be an empty array '
            'for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23514';

    END IF;


    ------------------------------------------------------------------
    -- 21. Validate every default option
    --
    -- Every default option must:
    --
    --     1. Not be NULL
    --     2. Exist in NEW.dropdown_values
    --     3. Satisfy min_length
    --     4. Satisfy max_length
    ------------------------------------------------------------------

    FOREACH v_default_item
    IN ARRAY v_default_values
    LOOP

        IF v_default_item IS NULL THEN

            RAISE EXCEPTION
                'Multi-Select Dropdown default value cannot contain NULL. '
                'Column %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23514';

        END IF;


        ------------------------------------------------------------------
        -- Exact membership
        ------------------------------------------------------------------

        IF NOT (
            v_default_item = ANY(p_dropdown_values)
        )
        THEN

            RAISE EXCEPTION
                'Invalid default value "%". '
                'Every Multi-Select Dropdown default option must exactly '
                'match one of the configured dropdown values: %.',
                v_default_item,
                p_dropdown_values
            USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- min_length
        ------------------------------------------------------------------

        IF v_min_length IS NOT NULL
           AND char_length(v_default_item) < v_min_length
        THEN

            RAISE EXCEPTION
                'Default value "%" violates min_length % for '
                'Multi-Select Dropdown %.%.%.',
                v_default_item,
                v_min_length,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;


        ------------------------------------------------------------------
        -- max_length
        ------------------------------------------------------------------

        IF v_max_length IS NOT NULL
           AND char_length(v_default_item) > v_max_length
        THEN

            RAISE EXCEPTION
                'Default value "%" violates max_length % for '
                'Multi-Select Dropdown %.%.%.',
                v_default_item,
                v_max_length,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22023';

        END IF;

    END LOOP;


    ------------------------------------------------------------------
    -- 22. Duplicate default options are not allowed
    ------------------------------------------------------------------

    IF EXISTS
    (
        SELECT 1
        FROM
        (
            SELECT
                value,
                count(*) AS value_count
            FROM unnest(v_default_values) AS value
            GROUP BY value
            HAVING count(*) > 1
        ) AS duplicates
    )
    THEN

        RAISE EXCEPTION
            'Duplicate values are not allowed in the '
            'Multi-Select Dropdown default value "%".',
            p_default_value
        USING ERRCODE = '23505';

    END IF;


    ------------------------------------------------------------------
    -- 23. Configuration validation completed
    --
    -- Physical DEFAULT is intentionally NOT created here.
    --
    -- default_value_017_data_type_multi_select_dropdown()
    -- is responsible for applying the physical DEFAULT.
    ------------------------------------------------------------------

    RETURN;


EXCEPTION

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Unable to resolve metadata for Multi-Select Dropdown %.%.%. '
            'Ensure exactly one master_table, master_node, physical table, '
            'and physical column exists.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '23503';


    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple metadata records found for Multi-Select Dropdown %.%.%. '
            'Expected exactly one master_table and master_node record.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;

$function$
;
