-- DROP FUNCTION public.constraints_016_data_type_single_select_dropdown(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_016_data_type_single_select_dropdown(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    ------------------------------------------------------------------
    -- Physical metadata
    ------------------------------------------------------------------
    v_relation_oid              oid;
    v_column_type_oid           oid;
    v_base_type_oid             oid;

    v_actual_data_type          text;
    v_base_data_type            text;

    ------------------------------------------------------------------
    -- Master metadata
    ------------------------------------------------------------------
    v_master_table_id           bigint;
    v_master_node_id            bigint;
    v_node_data_type            text;

    ------------------------------------------------------------------
    -- Validation configuration
    ------------------------------------------------------------------
    v_min_length                bigint;
    v_max_length                bigint;

    v_config_key                text;
    v_config_value              jsonb;
    v_config_value_type         text;

    ------------------------------------------------------------------
    -- Constraint metadata
    ------------------------------------------------------------------
    v_constraint_name           text;
    v_check_expression          text;
    v_expected_constraint_def   text;
    v_existing_constraint_def   text;
    v_existing_constraint_oid   oid;

    ------------------------------------------------------------------
    -- Dynamic SQL
    ------------------------------------------------------------------
    v_sql                       text;

    ------------------------------------------------------------------
    -- Concurrency
    ------------------------------------------------------------------
    v_lock_key                  bigint;

BEGIN

    ------------------------------------------------------------------
    -- 1. Validate input parameters
    ------------------------------------------------------------------

    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
            USING
                ERRCODE = '22023';

    END IF;


    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
            USING
                ERRCODE = '22023';

    END IF;


    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN

        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
            USING
                ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 2. Validate identifier format
    ------------------------------------------------------------------

    IF p_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
            USING
                ERRCODE = '42602';

    END IF;


    IF p_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
            USING
                ERRCODE = '42602';

    END IF;


    IF p_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN

        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
            USING
                ERRCODE = '42602';

    END IF;


    ------------------------------------------------------------------
    -- 3. Resolve physical table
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
            'Target table %.% does not exist or is not a supported table.',
            p_schema_name,
            p_table_api_name
            USING
                ERRCODE = '42P01';

    END IF;


    ------------------------------------------------------------------
    -- 4. Acquire transaction-level advisory lock
    --
    -- The lock serializes metadata-driven constraint changes for the
    -- same physical table/node.
    ------------------------------------------------------------------

    v_lock_key :=
        pg_catalog.hashtextextended(
            format(
                'constraints_016_single_select_dropdown:%s:%s:%s',
                v_relation_oid::text,
                p_node_api_name,
                'validation'
            ),
            0
        );

    PERFORM pg_catalog.pg_advisory_xact_lock(v_lock_key);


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
            USING
                ERRCODE = '42703';

    END IF;


    ------------------------------------------------------------------
    -- 6. Resolve nested domain base type
    ------------------------------------------------------------------

    v_base_type_oid := v_column_type_oid;


    WHILE EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid
          AND t.typtype = 'd'
    )
    LOOP

        SELECT
            t.typbasetype
        INTO
            v_base_type_oid
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid;

        IF v_base_type_oid = 0 THEN
            EXIT;
        END IF;

    END LOOP;


    IF v_base_type_oid IS NULL
       OR v_base_type_oid = 0
    THEN

        RAISE EXCEPTION
            'Unable to resolve base datatype for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '42804';

    END IF;


    SELECT
        pg_catalog.format_type(v_column_type_oid, NULL),
        pg_catalog.format_type(v_base_type_oid, NULL)
    INTO
        v_actual_data_type,
        v_base_data_type;


    ------------------------------------------------------------------
    -- 7. Validate physical datatype
    --
    -- Supported physical types:
    --
    --     text
    --     varchar
    --     char
    --
    -- Domains over these types are also supported.
    ------------------------------------------------------------------

    IF v_base_type_oid NOT IN
    (
        'text'::regtype::oid,
        'character varying'::regtype::oid,
        'character'::regtype::oid
    )
    THEN

        RAISE EXCEPTION
            'Invalid physical datatype for Single-Select Dropdown %.%.%. '
            'Expected text, varchar, char, or a domain based on one of these '
            'types. Actual type: %, base type: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type,
            v_base_data_type
            USING
                ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 8. Resolve master metadata
    --
    -- Exactly one master_table/master_node pair is required.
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
        ON mn.ref_master_table_in_record_id = mt.in_record_id
    WHERE mt."schema"::text = p_schema_name
      AND mt.table_api_name::text = p_table_api_name
      AND mn.node_api_name::text = p_node_api_name;


    ------------------------------------------------------------------
    -- 9. Validate master-node datatype
    ------------------------------------------------------------------

    IF lower(btrim(v_node_data_type))
       <> 'single-select dropdown'
    THEN

        RAISE EXCEPTION
            'Invalid master_node datatype for %.%.%. '
            'Expected Single-Select Dropdown, found "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_node_data_type
            USING
                ERRCODE = '42804';

    END IF;


    ------------------------------------------------------------------
    -- 10. Validate validation_config structure
    --
    -- Accepted:
    --
    --     NULL
    --     JSON null
    --     {}
    --     {"min_length": ...}
    --     {"max_length": ...}
    --     {"min_length": ..., "max_length": ...}
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) NOT IN ('object', 'null')
    THEN

        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'Expected a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '22023';

    END IF;


    ------------------------------------------------------------------
    -- 11. Parse validation_config
    ------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) = 'object'
    THEN

        FOR v_config_key, v_config_value IN
            SELECT
                key,
                value
            FROM jsonb_each(p_validation_config)
        LOOP

            ------------------------------------------------------------------
            -- Only min_length/max_length belong to this physical
            -- constraint function.
            ------------------------------------------------------------------

            IF v_config_key NOT IN
            (
                'min_length',
                'max_length'
            )
            THEN

                RAISE EXCEPTION
                    'Unsupported validation configuration key "%" '
                    'for Single-Select Dropdown %.%.%. '
                    'Supported keys are: min_length, max_length.',
                    v_config_key,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING
                        ERRCODE = '22023';

            END IF;


            ------------------------------------------------------------------
            -- Must be a JSON number.
            --
            -- Strings such as:
            --
            --     {"min_length": "2"}
            --
            -- are rejected intentionally.
            ------------------------------------------------------------------

            v_config_value_type :=
                jsonb_typeof(v_config_value);


            IF v_config_value_type <> 'number' THEN

                RAISE EXCEPTION
                    'Invalid value for validation configuration key "%" '
                    'for Single-Select Dropdown %.%.%. '
                    'Expected a JSON number.',
                    v_config_key,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING
                        ERRCODE = '22023';

            END IF;


            ------------------------------------------------------------------
            -- min_length
            ------------------------------------------------------------------

            IF v_config_key = 'min_length' THEN

                IF v_config_value::text !~ '^[0-9]+$' THEN

                    RAISE EXCEPTION
                        'Invalid min_length for Single-Select Dropdown %.%.%. '
                        'Expected a non-negative integer.',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING
                            ERRCODE = '22023';

                END IF;


                BEGIN

                    v_min_length :=
                        v_config_value::text::bigint;

                EXCEPTION
                    WHEN numeric_value_out_of_range THEN

                        RAISE EXCEPTION
                            'Invalid min_length for Single-Select Dropdown %.%.%. '
                            'Value is outside the supported bigint range.',
                            p_schema_name,
                            p_table_api_name,
                            p_node_api_name
                            USING
                                ERRCODE = '22023';

                END;

            END IF;


            ------------------------------------------------------------------
            -- max_length
            ------------------------------------------------------------------

            IF v_config_key = 'max_length' THEN

                IF v_config_value::text !~ '^[0-9]+$' THEN

                    RAISE EXCEPTION
                        'Invalid max_length for Single-Select Dropdown %.%.%. '
                        'Expected a non-negative integer.',
                        p_schema_name,
                        p_table_api_name,
                        p_node_api_name
                        USING
                            ERRCODE = '22023';

                END IF;


                BEGIN

                    v_max_length :=
                        v_config_value::text::bigint;

                EXCEPTION
                    WHEN numeric_value_out_of_range THEN

                        RAISE EXCEPTION
                            'Invalid max_length for Single-Select Dropdown %.%.%. '
                            'Value is outside the supported bigint range.',
                            p_schema_name,
                            p_table_api_name,
                            p_node_api_name
                            USING
                                ERRCODE = '22023';

                END;

            END IF;

        END LOOP;

    END IF;


    ------------------------------------------------------------------
    -- 12. Validate min/max relationship
    ------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN

        RAISE EXCEPTION
            'Invalid Single-Select Dropdown validation configuration '
            'for %.%.%. min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
            USING
                ERRCODE = '22023',
                HINT =
                    'Set min_length less than or equal to max_length.';

    END IF;


    ------------------------------------------------------------------
    -- 13. Build generated constraint name
    ------------------------------------------------------------------

    v_constraint_name :=
        format(
            'chk_%s_%s_validation',
            p_table_api_name,
            p_node_api_name
        );


    ------------------------------------------------------------------
    -- 14. Build physical CHECK expression
    --
    -- IMPORTANT:
    --
    -- dropdown_values is intentionally NOT used.
    --
    -- This constraint enforces ONLY:
    --
    --     min_length
    --     max_length
    --
    -- NULL is intentionally permitted.
    ------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
    THEN

        v_check_expression :=
            format(
                'char_length((%I)::text) >= %s
                 AND char_length((%I)::text) <= %s',
                p_node_api_name,
                v_min_length,
                p_node_api_name,
                v_max_length
            );


    ELSIF v_min_length IS NOT NULL THEN

        v_check_expression :=
            format(
                'char_length((%I)::text) >= %s',
                p_node_api_name,
                v_min_length
            );


    ELSIF v_max_length IS NOT NULL THEN

        v_check_expression :=
            format(
                'char_length((%I)::text) <= %s',
                p_node_api_name,
                v_max_length
            );


    ELSE

        v_check_expression := NULL;

    END IF;


    ------------------------------------------------------------------
    -- 15. Locate existing generated constraint
    ------------------------------------------------------------------

    SELECT
        con.oid,
        pg_catalog.pg_get_constraintdef(
            con.oid,
            false
        )
    INTO
        v_existing_constraint_oid,
        v_existing_constraint_def
    FROM pg_catalog.pg_constraint AS con
    WHERE con.conrelid = v_relation_oid
      AND con.conname = v_constraint_name
      AND con.contype = 'c';


    ------------------------------------------------------------------
    -- 16. No physical validation configured
    --
    -- If neither min_length nor max_length is configured:
    --
    --     remove the generated constraint if present.
    --
    -- No replacement constraint is created.
    ------------------------------------------------------------------

    IF v_check_expression IS NULL THEN

        IF v_existing_constraint_oid IS NOT NULL THEN

            v_sql :=
                format(
                    'ALTER TABLE %I.%I
                     DROP CONSTRAINT %I',
                    p_schema_name,
                    p_table_api_name,
                    v_constraint_name
                );

            EXECUTE v_sql;

        END IF;

        RETURN;

    END IF;


    ------------------------------------------------------------------
    -- 17. Build expected PostgreSQL constraint definition
    --
    -- pg_get_constraintdef() normalizes PostgreSQL's representation,
    -- therefore compare normalized definitions before performing DDL.
    ------------------------------------------------------------------

    v_expected_constraint_def :=
        format(
            'CHECK (%s)',
            v_check_expression
        );


    ------------------------------------------------------------------
    -- 18. If an equivalent generated constraint already exists,
    --     do nothing.
    --
    -- This prevents unnecessary ACCESS EXCLUSIVE DDL operations.
    ------------------------------------------------------------------

    IF v_existing_constraint_oid IS NOT NULL THEN

        IF regexp_replace(
               lower(v_existing_constraint_def),
               '\s+',
               ' ',
               'g'
           )
           =
           regexp_replace(
               lower(v_expected_constraint_def),
               '\s+',
               ' ',
               'g'
           )
        THEN

            RETURN;

        END IF;

    END IF;


    ------------------------------------------------------------------
    -- 19. Remove stale generated constraint
    --
    -- DROP + ADD executes within the caller transaction.
    --
    -- If ADD fails because existing data violates the new constraint,
    -- the complete transaction can roll back, preserving the previous
    -- constraint.
    ------------------------------------------------------------------

    IF v_existing_constraint_oid IS NOT NULL THEN

        v_sql :=
            format(
                'ALTER TABLE %I.%I
                 DROP CONSTRAINT %I',
                p_schema_name,
                p_table_api_name,
                v_constraint_name
            );

        EXECUTE v_sql;

    END IF;


    ------------------------------------------------------------------
    -- 20. Create the physical CHECK constraint
    --
    -- Existing rows are validated immediately.
    ------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ADD CONSTRAINT %I
             CHECK (%s)',
            p_schema_name,
            p_table_api_name,
            v_constraint_name,
            v_check_expression
        );

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- 21. Successful completion
    ------------------------------------------------------------------

    RETURN;


EXCEPTION

    ------------------------------------------------------------------
    -- No master metadata
    ------------------------------------------------------------------

    WHEN no_data_found THEN

        RAISE EXCEPTION
            'Unable to resolve master metadata for Single-Select Dropdown %.%.%. '
            'Ensure exactly one master_table and one master_node record exists.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '23503';


    ------------------------------------------------------------------
    -- Duplicate master metadata
    ------------------------------------------------------------------

    WHEN too_many_rows THEN

        RAISE EXCEPTION
            'Multiple master metadata records found for Single-Select Dropdown %.%.%. '
            'Expected exactly one master_table and one master_node record.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING
                ERRCODE = '21000';

END;

$function$
;
