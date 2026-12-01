-- DROP FUNCTION public.constraints_012_data_type_multiline_html_rich_text(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_012_data_type_multiline_html_rich_text(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$

DECLARE
    ----------------------------------------------------------------------
    -- Validation configuration
    ----------------------------------------------------------------------
    v_min_length           integer;
    v_max_length           integer;

    v_min_value            text;
    v_max_value            text;

    ----------------------------------------------------------------------
    -- Constraint metadata
    ----------------------------------------------------------------------
    v_base_constraint_name text;
    v_constraint_name      text;

    v_check_expression     text;
    v_text_expression      text;
    v_sql                  text;

    ----------------------------------------------------------------------
    -- Target relation / column metadata
    ----------------------------------------------------------------------
    v_table_oid             oid;
    v_column_type_oid       oid;
    v_column_type           text;
    v_column_udt_name       text;

    ----------------------------------------------------------------------
    -- Concurrency
    ----------------------------------------------------------------------
    v_lock_key              bigint;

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
    --
    -- The identifiers are subsequently passed through %I as an additional
    -- SQL-safety measure.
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
    -- 3. Validate validation configuration
    --
    -- NULL, {}, and JSON null mean:
    --     Remove the generated validation constraint.
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN

        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING
            ERRCODE = '22023',
            DETAIL = format(
                'Received JSON type: %s.',
                jsonb_typeof(p_validation_config)
            ),
            HINT = 'Use {} or an object containing min_length and/or max_length.';

    END IF;


    ----------------------------------------------------------------------
    -- 4. Validate supported configuration keys
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
       AND p_validation_config <> 'null'::jsonb
    THEN

        IF EXISTS (
            SELECT 1
            FROM jsonb_object_keys(p_validation_config) AS k(key_name)
            WHERE k.key_name NOT IN (
                'min_length',
                'max_length'
            )
        )
        THEN

            RAISE EXCEPTION
                'Unsupported validation configuration key for %.%.%. '
                'Allowed keys are: min_length, max_length.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Remove unsupported keys from validation_config.';

        END IF;

    END IF;


    ----------------------------------------------------------------------
    -- 5. Validate min_length
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config ? 'min_length'
    THEN

        IF p_validation_config -> 'min_length' = 'null'::jsonb
           OR jsonb_typeof(p_validation_config -> 'min_length') <> 'number'
           OR (p_validation_config ->> 'min_length') !~ '^[0-9]+$'
        THEN

            RAISE EXCEPTION
                'Invalid min_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a value such as 0, 10, or 100.';

        END IF;


        BEGIN

            v_min_length :=
                (p_validation_config ->> 'min_length')::integer;

        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
            THEN

                RAISE EXCEPTION
                    'min_length "%" is outside the supported integer range '
                    'for %.%.%.',
                    p_validation_config ->> 'min_length',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING
                    ERRCODE = '22003';

        END;

    END IF;


    ----------------------------------------------------------------------
    -- 6. Validate max_length
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config ? 'max_length'
    THEN

        IF p_validation_config -> 'max_length' = 'null'::jsonb
           OR jsonb_typeof(p_validation_config -> 'max_length') <> 'number'
           OR (p_validation_config ->> 'max_length') !~ '^[0-9]+$'
        THEN

            RAISE EXCEPTION
                'Invalid max_length for %.%.%. '
                'Expected a non-negative integer.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING
                ERRCODE = '22023',
                HINT = 'Use a value such as 100, 1000, or 5000.';

        END IF;


        BEGIN

            v_max_length :=
                (p_validation_config ->> 'max_length')::integer;

        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
            THEN

                RAISE EXCEPTION
                    'max_length "%" is outside the supported integer range '
                    'for %.%.%.',
                    p_validation_config ->> 'max_length',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                USING
                    ERRCODE = '22003';

        END;

    END IF;


    ----------------------------------------------------------------------
    -- 7. Validate min_length <= max_length
    ----------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN

        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. '
            'min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
        USING
            ERRCODE = '22023',
            HINT = 'Set min_length less than or equal to max_length.';

    END IF;


    ----------------------------------------------------------------------
    -- 8. Resolve target table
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
    -- 9. Validate target relation type
    --
    -- Supported:
    --   r = ordinary table
    --   p = partitioned table
    --   f = foreign table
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
    -- 10. Resolve target column
    ----------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod),
        t.typname
    INTO
        v_column_type_oid,
        v_column_type,
        v_column_udt_name
    FROM pg_attribute AS a
    JOIN pg_type AS t
      ON t.oid = a.atttypid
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
    -- 11. Validate text-compatible datatype
    --
    -- Supported physical types:
    --   text
    --   varchar
    --   bpchar
    --
    -- Also supported:
    --   domains whose base type is text/varchar/bpchar
    --
    -- This is required for custom types such as:
    --   multiline_html_text
    ----------------------------------------------------------------------

    IF NOT EXISTS (
        SELECT 1
        FROM pg_type AS t
        WHERE t.oid = v_column_type_oid
          AND (
                t.oid IN (
                    'text'::regtype,
                    'varchar'::regtype,
                    'bpchar'::regtype
                )
                OR
                t.typbasetype IN (
                    'text'::regtype,
                    'varchar'::regtype,
                    'bpchar'::regtype
                )
              )
    )
    THEN

        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". '
            'Expected text, varchar, char, or a domain based on one of these types.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804',
            HINT = 'Use text, varchar, char, or a domain based on one of these types.';

    END IF;


    ----------------------------------------------------------------------
    -- 12. Generate deterministic constraint name
    --
    -- PostgreSQL identifiers are limited to 63 bytes.
    --
    -- The MD5 suffix guarantees deterministic uniqueness even when the
    -- table/node API names exceed PostgreSQL's identifier length.
    ----------------------------------------------------------------------

    v_base_constraint_name :=
        format(
            'chk_%s_%s_validation',
            p_table_api_name,
            p_node_api_name
        );


    v_constraint_name :=
        format(
            '%s_%s',
            left(
                v_base_constraint_name,
                63 - length(md5(v_base_constraint_name)) - 1
            ),
            md5(v_base_constraint_name)
        );


    ----------------------------------------------------------------------
    -- 13. Acquire transaction-level advisory lock
    --
    -- Prevents concurrent executions from modifying the same generated
    -- constraint simultaneously.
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
    -- 14. Remove existing generated constraint
    --
    -- This makes NULL / {} / JSON null configuration idempotent.
    ----------------------------------------------------------------------

    v_sql :=
        format(
            'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
            p_schema_name,
            p_table_api_name,
            v_constraint_name
        );


    EXECUTE v_sql;


    ----------------------------------------------------------------------
    -- 15. Stop when no effective validation is configured
    ----------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
       OR p_validation_config = 'null'::jsonb
       OR (
            v_min_length IS NULL
            AND v_max_length IS NULL
          )
    THEN

        RETURN;

    END IF;


    ----------------------------------------------------------------------
    -- 16. Build normalized plain-text expression
    --
    -- Rich HTML is validated using its textual content rather than the
    -- raw HTML markup.
    --
    -- Example:
    --
    --   <p>Hello <strong>World</strong></p>
    --
    -- becomes approximately:
    --
    --   Hello World
    --
    -- HTML tags are replaced with spaces and whitespace is normalized.
    --
    -- NULL values remain NULL.
    ----------------------------------------------------------------------

    v_text_expression :=
        format(
            $sql$
            btrim(
                regexp_replace(
                    regexp_replace(
                        %I::text,
                        '<[^>]*>',
                        ' ',
                        'g'
                    ),
                    '\s+',
                    ' ',
                    'g'
                )
            )
            $sql$,
            p_node_api_name
        );


    ----------------------------------------------------------------------
    -- 17. Build CHECK expression
    ----------------------------------------------------------------------

    v_check_expression := NULL;


    IF v_min_length IS NOT NULL THEN

        v_check_expression :=
            format(
                'char_length(%s) >= %s',
                v_text_expression,
                v_min_length
            );

    END IF;


    IF v_max_length IS NOT NULL THEN

        IF v_check_expression IS NOT NULL THEN
            v_check_expression :=
                v_check_expression || ' AND ';
        END IF;


        v_check_expression :=
            v_check_expression ||
            format(
                'char_length(%s) <= %s',
                v_text_expression,
                v_max_length
            );

    END IF;


    ----------------------------------------------------------------------
    -- 18. Defensive guard
    ----------------------------------------------------------------------

    IF NULLIF(btrim(v_check_expression), '') IS NULL THEN
        RETURN;
    END IF;


    ----------------------------------------------------------------------
    -- 19. Create generated CHECK constraint
    --
    -- CHECK expressions evaluate to TRUE or NULL.
    -- Therefore NULL column values are intentionally allowed here.
    --
    -- Mandatory / NOT NULL behavior is handled separately by the
    -- is_mandatory / NOT NULL framework.
    ----------------------------------------------------------------------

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


    ----------------------------------------------------------------------
    -- 20. Successful completion
    ----------------------------------------------------------------------

    RETURN;


EXCEPTION
    WHEN OTHERS THEN

        ------------------------------------------------------------------
        -- Preserve original PostgreSQL SQLSTATE, message, detail,
        -- hint, and context. Do not mask the original exception.
        ------------------------------------------------------------------

        RAISE;

END;

$function$
;
