-- DROP FUNCTION public.default_value_020_data_type_one_many_lookup(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_020_data_type_one_many_lookup(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid          oid;
    v_column_type_oid       oid;

    v_actual_data_type      text;
    v_base_data_type        text;

    v_default_record_id     bigint;
    v_default_expression    text;

BEGIN

    /*
     * ================================================================
     * 1. Resolve physical table
     * ================================================================
     */

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    /*
     * ================================================================
     * 2. Resolve physical column
     * ================================================================
     */

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 3. Get declared physical datatype
     *
     * Expected:
     *
     *     public.record_id
     * ================================================================
     */

    SELECT pg_catalog.format_type(
        a.atttypid,
        a.atttypmod
    )
    INTO v_actual_data_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 4. Resolve underlying/base datatype
     *
     * public.record_id
     *        ↓
     *      bigint
     * ================================================================
     */

    SELECT
        CASE
            WHEN t.typtype = 'd'
            THEN pg_catalog.format_type(
                t.typbasetype,
                t.typtypmod
            )
            ELSE pg_catalog.format_type(
                t.oid,
                -1
            )
        END
    INTO v_base_data_type
    FROM pg_catalog.pg_type AS t
    WHERE t.oid = v_column_type_oid;


    /*
     * ================================================================
     * 5. Validate physical datatype
     * ================================================================
     */

    IF v_actual_data_type <> 'public.record_id'
       OR v_base_data_type <> 'bigint'
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for %.%.%. '
            'Expected public.record_id (bigint), '
            'found physical type "%" with underlying type "%".',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type,
            v_base_data_type
        USING ERRCODE = '42804';
    END IF;


    /*
     * ================================================================
     * 6. NULL / blank default
     *
     * Remove physical DEFAULT.
     * ================================================================
     */

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN

        PERFORM pg_catalog.pg_advisory_xact_lock(
            hashtextextended(
                format(
                    '%I.%I.%I',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name
                ),
                0
            )
        );

        EXECUTE format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I
             DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );

        RETURN;
    END IF;


    /*
     * ================================================================
     * 7. Validate default value as BIGINT
     * ================================================================
     */

    BEGIN

        v_default_record_id :=
            btrim(p_default_value)::bigint;

    EXCEPTION
        WHEN invalid_text_representation
          OR numeric_value_out_of_range
        THEN

            RAISE EXCEPTION
                'Invalid default value "%" for One-Many Lookup %.%.%. '
                'Expected a valid bigint record ID.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22003';

    END;


    /*
     * ================================================================
     * 8. Serialize concurrent DDL
     * ================================================================
     */

    PERFORM pg_catalog.pg_advisory_xact_lock(
        hashtextextended(
            format(
                '%I.%I.%I',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            ),
            0
        )
    );


    /*
     * ================================================================
     * 9. Build DEFAULT expression
     *
     * Apply the default using the actual record_id domain.
     * ================================================================
     */

    v_default_expression :=
        format(
            '%L::public.record_id',
            v_default_record_id
        );


    /*
     * ================================================================
     * 10. Apply physical DEFAULT
     * ================================================================
     */

    EXECUTE format(
        'ALTER TABLE %I.%I
         ALTER COLUMN %I
         SET DEFAULT %s',
        p_schema_name,
        p_table_api_name,
        p_node_api_name,
        v_default_expression
    );


    RETURN;


EXCEPTION

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Physical table or column not found for %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical objects found while resolving %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
