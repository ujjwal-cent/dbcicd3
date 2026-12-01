-- DROP FUNCTION public.default_value_010_data_type_composite_phone_number(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_010_data_type_composite_phone_number(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_relation_oid          oid;
    v_column_type_oid       oid;
    v_actual_data_type      text;
    v_default_country_code  text;
    v_default_expression    text;
BEGIN

    -------------------------------------------------------------------------
    -- 1. Validate input identifiers
    -------------------------------------------------------------------------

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


    -------------------------------------------------------------------------
    -- 2. Resolve physical table
    -------------------------------------------------------------------------

    SELECT c.oid
    INTO STRICT v_relation_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');


    -------------------------------------------------------------------------
    -- 3. Resolve physical column
    -------------------------------------------------------------------------

    SELECT a.atttypid
    INTO STRICT v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    -------------------------------------------------------------------------
    -- 4. Validate physical datatype
    -------------------------------------------------------------------------

    SELECT pg_catalog.format_type(
        v_column_type_oid,
        NULL
    )
    INTO v_actual_data_type;


    IF v_column_type_oid <> 'public.composite_phone_number'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Composite Phone Number %.%.%. '
            'Expected public.composite_phone_number, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    -------------------------------------------------------------------------
    -- 5. NULL / empty default
    --
    -- NULL or blank default means remove the physical DEFAULT.
    -------------------------------------------------------------------------

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN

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


    -------------------------------------------------------------------------
    -- 6. Normalize country code
    -------------------------------------------------------------------------

    v_default_country_code :=
        btrim(p_default_value);


    -------------------------------------------------------------------------
    -- 7. Validate country-code format
    --
    -- Examples:
    -- +1
    -- +44
    -- +91
    -------------------------------------------------------------------------

    IF v_default_country_code !~ '^\+[0-9]{1,3}$'
    THEN
        RAISE EXCEPTION
            'Invalid default country code "%" for Composite Phone Number %.%.%. '
            'Expected format: + followed by 1 to 3 digits, for example +91.',
            v_default_country_code,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 8. Serialize concurrent DEFAULT changes
    -------------------------------------------------------------------------

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtext(
            format(
                '%I.%I.%I.composite_phone_number_default',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            )
        )
    );


    -------------------------------------------------------------------------
    -- 9. Build composite DEFAULT expression
    --
    -- Only country_code receives a default.
    -- mobile_number remains NULL.
    -------------------------------------------------------------------------

    v_default_expression :=
        format(
            'ROW(%L, NULL)::public.composite_phone_number',
            v_default_country_code
        );


    -------------------------------------------------------------------------
    -- 10. Apply physical DEFAULT
    -------------------------------------------------------------------------

    EXECUTE format(
        'ALTER TABLE %I.%I
         ALTER COLUMN %I
         SET DEFAULT %s',
        p_schema_name,
        p_table_api_name,
        p_node_api_name,
        v_default_expression
    );


EXCEPTION

    -------------------------------------------------------------------------
    -- Physical table / column not found
    -------------------------------------------------------------------------

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Composite Phone Number physical table or column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';


    -------------------------------------------------------------------------
    -- Unexpected duplicate metadata/physical objects
    -------------------------------------------------------------------------

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical tables or columns found while processing '
            'Composite Phone Number. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
