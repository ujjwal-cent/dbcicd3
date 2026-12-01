-- DROP FUNCTION public.default_value_004_data_type_decimal_number(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_004_data_type_decimal_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_schema_name        text;
    v_table_api_name     text;
    v_node_api_name      text;
    v_default_value      text;

    v_relation_oid       oid;
    v_column_oid         oid;
    v_column_type        regtype;

    v_sql                text;
BEGIN
    /*
     * ============================================================
     * 1. Normalize inputs
     * ============================================================
     */

    v_schema_name :=
        NULLIF(btrim(p_schema_name), '');

    v_table_api_name :=
        NULLIF(btrim(p_table_api_name), '');

    v_node_api_name :=
        NULLIF(btrim(p_node_api_name), '');

    v_default_value :=
        NULLIF(btrim(p_default_value), '');


    /*
     * ============================================================
     * 2. Validate required identifiers
     * ============================================================
     */

    IF v_schema_name IS NULL THEN
        RAISE EXCEPTION
            'Schema name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid schema name.';
    END IF;

    IF v_table_api_name IS NULL THEN
        RAISE EXCEPTION
            'Table API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid table API name.';
    END IF;

    IF v_node_api_name IS NULL THEN
        RAISE EXCEPTION
            'Node API name is required.'
        USING
            ERRCODE = '22023',
            HINT = 'Provide a valid node API name.';
    END IF;


    /*
     * ============================================================
     * 3. Validate identifier format
     * ============================================================
     */

    IF v_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema name "%".',
            v_schema_name
        USING
            ERRCODE = '42602';
    END IF;

    IF v_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name "%".',
            v_table_api_name
        USING
            ERRCODE = '42602';
    END IF;

    IF v_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name "%".',
            v_node_api_name
        USING
            ERRCODE = '42602';
    END IF;


    /*
     * ============================================================
     * 4. Validate target table
     * ============================================================
     */

    SELECT c.oid
    INTO v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = v_schema_name
      AND c.relname = v_table_api_name
      AND c.relkind IN ('r', 'p');

    IF v_relation_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist or is not a regular/partitioned table.',
            v_schema_name,
            v_table_api_name
        USING
            ERRCODE = '42P01';
    END IF;


    /*
     * ============================================================
     * 5. Validate target column
     * ============================================================
     */

    SELECT
        a.atttypid,
        a.atttypid::regtype
    INTO
        v_column_oid,
        v_column_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = v_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF v_column_oid IS NULL THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
        USING
            ERRCODE = '42703';
    END IF;


    /*
     * ============================================================
     * 6. Validate target data type
     *
     * Supports:
     *   smallint
     *   integer
     *   bigint
     *   numeric
     *   real
     *   double precision
     *   numeric domains
     *
     * Examples:
     *   numeric
     *   numeric(19,9)
     *   public.decimal1
     *
     * A domain is accepted only when its base type is numeric.
     * ============================================================
     */

    IF NOT EXISTS (
        SELECT 1
        FROM pg_catalog.pg_attribute AS a
        INNER JOIN pg_catalog.pg_type AS t
            ON t.oid = a.atttypid
        LEFT JOIN pg_catalog.pg_type AS base_type
            ON base_type.oid = t.typbasetype
        WHERE a.attrelid = v_relation_oid
          AND a.attname = v_node_api_name
          AND a.attnum > 0
          AND NOT a.attisdropped
          AND COALESCE(
                base_type.typcategory,
                t.typcategory
              ) = 'N'
    )
    THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported data type "%". '
            'Decimal Number default value requires a numeric data type or a domain based on a numeric type.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name,
            v_column_type
        USING
            ERRCODE = '42804';
    END IF;


    /*
     * ============================================================
     * 7. Validate default value
     *
     * NULL or empty value means:
     *   - Drop the existing default
     *   - Do not assign a new default
     * ============================================================
     */

    IF v_default_value IS NULL THEN

        v_sql :=
            format(
                'ALTER TABLE %I.%I
                 ALTER COLUMN %I DROP DEFAULT',
                v_schema_name,
                v_table_api_name,
                v_node_api_name
            );

        EXECUTE v_sql;

        RETURN;
    END IF;


    /*
     * ============================================================
     * 8. Validate numeric default value format
     *
     * Accepted examples:
     *   10
     *   -10
     *   +10
     *   10.50
     *   .50
     *   -.50
     *   10.
     *
     * Scientific notation is intentionally not accepted.
     * ============================================================
     */

    IF v_default_value !~ '^[+-]?([0-9]+(\.[0-9]*)?|\.[0-9]+)$' THEN
        RAISE EXCEPTION
            'Invalid decimal number default value "%" for %.%.%.',
            p_default_value,
            v_schema_name,
            v_table_api_name,
            v_node_api_name
        USING
            ERRCODE = '22P02',
            HINT = 'Provide a valid numeric value, for example 10, -10, 10.50, or .50.';
    END IF;


    /*
     * ============================================================
     * 9. Validate cast to actual column data type
     *
     * This also validates:
     *   - Numeric precision
     *   - Numeric scale
     *   - Domain constraints
     *   - Range limitations
     * ============================================================
     */

    BEGIN
        v_sql :=
            format(
                'SELECT %L::%s',
                v_default_value,
                v_column_type
            );

        EXECUTE v_sql;

    EXCEPTION
        WHEN invalid_text_representation
          OR numeric_value_out_of_range
          OR datatype_mismatch
          OR check_violation
        THEN
            RAISE EXCEPTION
                'Default value "%" cannot be assigned to %.%.% with data type "%".',
                p_default_value,
                v_schema_name,
                v_table_api_name,
                v_node_api_name,
                v_column_type
            USING
                ERRCODE = '22023',
                HINT = 'Provide a value compatible with the column data type, precision, scale, and domain constraints.';
    END;


    /*
     * ============================================================
     * 10. Apply default value
     *
     * The explicit cast ensures that PostgreSQL validates the
     * value against the actual column type or domain.
     * ============================================================
     */

    v_sql :=
        format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I SET DEFAULT %L::%s',
            v_schema_name,
            v_table_api_name,
            v_node_api_name,
            v_default_value,
            v_column_type
        );

    EXECUTE v_sql;

END;
$function$
;
