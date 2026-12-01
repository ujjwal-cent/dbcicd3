-- DROP FUNCTION public.constraints_011_data_type_multiline_html(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_011_data_type_multiline_html(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_min_length            integer;
    v_max_length            integer;

    v_min_value             text;
    v_max_value             text;

    v_base_constraint_name  text;
    v_constraint_name       text;
    v_check_expression      text;
    v_text_expression       text;
    v_sql                   text;

    v_table_oid             oid;
    v_column_type_oid       oid;
    v_column_type           text;
    v_base_type_name        text;
    v_type_kind             "char";

    v_lock_key              bigint;
BEGIN
    ----------------------------------------------------------------------
    -- Validate required identifiers
    ----------------------------------------------------------------------

    IF p_schema_name IS NULL
       OR btrim(p_schema_name) = ''
    THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF p_table_api_name IS NULL
       OR btrim(p_table_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF p_node_api_name IS NULL
       OR btrim(p_node_api_name) = ''
    THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF p_schema_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name "%".',
            p_schema_name
            USING ERRCODE = '42602';
    END IF;

    IF p_table_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name "%".',
            p_table_api_name
            USING ERRCODE = '42602';
    END IF;

    IF p_node_api_name !~ '^[a-zA-Z_][a-zA-Z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name "%".',
            p_node_api_name
            USING ERRCODE = '42602';
    END IF;

    ----------------------------------------------------------------------
    -- Validate validation_config
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND jsonb_typeof(p_validation_config) <> 'object'
    THEN
        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;

    ----------------------------------------------------------------------
    -- Validate supported configuration keys
    ----------------------------------------------------------------------

    IF p_validation_config IS NOT NULL
       AND p_validation_config <> '{}'::jsonb
       AND EXISTS
       (
           SELECT 1
           FROM jsonb_object_keys(p_validation_config) AS k(key_name)
           WHERE k.key_name NOT IN
           (
               'min_length',
               'max_length'
           )
       )
    THEN
        RAISE EXCEPTION
            'Unsupported validation key for %.%.%. Allowed keys: min_length, max_length.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22023';
    END IF;

    ----------------------------------------------------------------------
    -- Validate min_length
    --
    -- Accepted:
    -- {
    --     "min_length": 10
    -- }
    --
    -- Rejected:
    -- - strings
    -- - NULL
    -- - negative values
    -- - decimals
    -- - scientific notation
    ----------------------------------------------------------------------

    IF p_validation_config ? 'min_length' THEN
        IF p_validation_config -> 'min_length' = 'null'::jsonb
           OR jsonb_typeof(p_validation_config -> 'min_length') <> 'number'
           OR (p_validation_config ->> 'min_length') !~ '^[0-9]+$'
        THEN
            RAISE EXCEPTION
                'min_length must be a non-negative JSON integer for %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';
        END IF;
    END IF;

    ----------------------------------------------------------------------
    -- Validate max_length
    ----------------------------------------------------------------------

    IF p_validation_config ? 'max_length' THEN
        IF p_validation_config -> 'max_length' = 'null'::jsonb
           OR jsonb_typeof(p_validation_config -> 'max_length') <> 'number'
           OR (p_validation_config ->> 'max_length') !~ '^[0-9]+$'
        THEN
            RAISE EXCEPTION
                'max_length must be a non-negative JSON integer for %.%.%.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
                USING ERRCODE = '22023';
        END IF;
    END IF;

    ----------------------------------------------------------------------
    -- Read raw configuration values
    ----------------------------------------------------------------------

    v_min_value :=
        NULLIF(
            btrim(p_validation_config ->> 'min_length'),
            ''
        );

    v_max_value :=
        NULLIF(
            btrim(p_validation_config ->> 'max_length'),
            ''
        );

    ----------------------------------------------------------------------
    -- Convert min_length safely
    ----------------------------------------------------------------------

    IF v_min_value IS NOT NULL THEN
        BEGIN
            v_min_length := v_min_value::integer;
        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
            THEN
                RAISE EXCEPTION
                    'min_length "%" is outside the supported integer range for %.%.%.',
                    v_min_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22023';
        END;
    ELSE
        v_min_length := NULL;
    END IF;

    ----------------------------------------------------------------------
    -- Convert max_length safely
    ----------------------------------------------------------------------

    IF v_max_value IS NOT NULL THEN
        BEGIN
            v_max_length := v_max_value::integer;
        EXCEPTION
            WHEN numeric_value_out_of_range
              OR invalid_text_representation
            THEN
                RAISE EXCEPTION
                    'max_length "%" is outside the supported integer range for %.%.%.',
                    v_max_value,
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                    USING ERRCODE = '22023';
        END;
    ELSE
        v_max_length := NULL;
    END IF;

    ----------------------------------------------------------------------
    -- Validate min_length <= max_length
    ----------------------------------------------------------------------

    IF v_min_length IS NOT NULL
       AND v_max_length IS NOT NULL
       AND v_min_length > v_max_length
    THEN
        RAISE EXCEPTION
            'Invalid validation configuration for %.%.%. min_length (%) cannot be greater than max_length (%).',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_min_length,
            v_max_length
            USING ERRCODE = '22023';
    END IF;

    ----------------------------------------------------------------------
    -- Resolve target table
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
            USING ERRCODE = '42P01';
    END IF;

    ----------------------------------------------------------------------
    -- Validate target relation type
    ----------------------------------------------------------------------

    IF NOT EXISTS
    (
        SELECT 1
        FROM pg_catalog.pg_class AS c
        WHERE c.oid = v_table_oid
          AND c.relkind IN ('r', 'p')
    )
    THEN
        RAISE EXCEPTION
            'Target relation %.% is not a supported table.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42809';
    END IF;

    ----------------------------------------------------------------------
    -- Resolve target column
    --
    -- Important:
    -- For a domain such as public.multiline_html:
    --
    --   t.typname       = multiline_html
    --   t.typtype       = d
    --   t.typbasetype   = character varying
    --
    -- The validator checks the resolved base type instead of the
    -- domain name.
    ----------------------------------------------------------------------

    SELECT
        a.atttypid,
        format_type(a.atttypid, a.atttypmod),
        t.typtype,
        CASE
            WHEN t.typtype = 'd'
                THEN format_type(t.typbasetype, NULL)
            ELSE
                format_type(t.oid, NULL)
        END
    INTO
        v_column_type_oid,
        v_column_type,
        v_type_kind,
        v_base_type_name
    FROM pg_catalog.pg_attribute AS a
    JOIN pg_catalog.pg_type AS t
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
            USING ERRCODE = '42703';
    END IF;

    ----------------------------------------------------------------------
    -- Validate supported base datatypes
    --
    -- Supports:
    --   text
    --   character varying / varchar
    --   character / char
    --   domains over these types, including multiline_html
    ----------------------------------------------------------------------

    IF v_base_type_name NOT IN
    (
        'text',
        'character varying',
        'character'
    )
    THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". Resolved base datatype is "%". Expected text, varchar, char, or a domain over one of these types.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_column_type,
            v_base_type_name
            USING ERRCODE = '42804';
    END IF;

    ----------------------------------------------------------------------
    -- Generate deterministic constraint name
    --
    -- PostgreSQL identifiers are limited to 63 bytes.
    -- MD5 suffix prevents collisions after truncation.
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
    -- Serialize concurrent changes for this schema/table/node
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
    -- Remove previously generated constraint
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
    -- No effective validation configuration
    ----------------------------------------------------------------------

    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
       OR
       (
           v_min_length IS NULL
           AND v_max_length IS NULL
       )
    THEN
        RETURN;
    END IF;

    ----------------------------------------------------------------------
    -- Convert HTML to normalized plain text
    --
    -- 1. Replace HTML tags with spaces
    -- 2. Collapse consecutive whitespace
    -- 3. Trim leading/trailing whitespace
    ----------------------------------------------------------------------

    v_text_expression :=
        format(
            $sql$
            btrim(
                regexp_replace(
                    regexp_replace(
                        %I,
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
    -- Build CHECK expression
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
            coalesce(v_check_expression, '') ||
            format(
                'char_length(%s) <= %s',
                v_text_expression,
                v_max_length
            );
    END IF;

    ----------------------------------------------------------------------
    -- Defensive guard
    ----------------------------------------------------------------------

    IF v_check_expression IS NULL THEN
        RETURN;
    END IF;

    ----------------------------------------------------------------------
    -- Create CHECK constraint
    --
    -- NULL values intentionally pass CHECK constraints.
    -- Apply NOT NULL separately when required.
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

    RETURN;
END;
$function$
;
