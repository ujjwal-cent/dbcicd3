-- DROP FUNCTION public.default_value_005_data_type_email_address(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_005_data_type_email_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$

DECLARE
    v_relation_oid       oid;
    v_column_type_oid    oid;
    v_actual_data_type   text;
    v_default_email      text;
    v_default_expression text;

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


    IF v_column_type_oid <> 'public.email_address'::regtype::oid
    THEN
        RAISE EXCEPTION
            'Invalid physical datatype for Email Address %.%.%. '
            'Expected public.email_address, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
        USING ERRCODE = '42804';
    END IF;


    -------------------------------------------------------------------------
    -- 5. NULL / empty default
    --
    -- NULL or blank means remove the physical DEFAULT.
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
    -- 6. Normalize default email
    -------------------------------------------------------------------------

    v_default_email :=
        btrim(p_default_value);


    -------------------------------------------------------------------------
    -- 7. Reject leading/trailing whitespace
    -------------------------------------------------------------------------

    IF p_default_value <> v_default_email
    THEN
        RAISE EXCEPTION
            'Invalid default email "%" for Email Address %.%.%. '
            'The email address must not contain leading or trailing whitespace.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 8. Validate basic email syntax
    --
    -- Configuration-specific validation such as:
    --
    -- min_length
    -- max_length
    -- domain_type
    -- allowed_domains
    --
    -- belongs to configuration_validate_005_email_address_data_type().
    -------------------------------------------------------------------------

    IF v_default_email !~*
        '^[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}$'
    THEN
        RAISE EXCEPTION
            'Invalid default email "%" for Email Address %.%.%. '
            'Expected a valid email address.',
            v_default_email,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    -------------------------------------------------------------------------
    -- 9. Serialize concurrent DEFAULT changes
    -------------------------------------------------------------------------

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtext(
            format(
                '%I.%I.%I.email_address_default',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            )
        )
    );


    -------------------------------------------------------------------------
    -- 10. Build DEFAULT expression
    -------------------------------------------------------------------------

    v_default_expression :=
        format(
            '%L',
            v_default_email
        );


    -------------------------------------------------------------------------
    -- 11. Apply physical DEFAULT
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

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Email Address physical table or column not found. '
            'Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '42704';


    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple physical tables or columns found while processing '
            'Email Address. Schema: %, Table: %, Node: %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';

END;
$function$
;
