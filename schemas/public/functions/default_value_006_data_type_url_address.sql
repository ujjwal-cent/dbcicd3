-- DROP FUNCTION public.default_value_006_data_type_url_address(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_006_data_type_url_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_table_oid          oid;
    v_column_attnum      smallint;
    v_actual_type_oid    oid;
    v_base_type_oid      oid;
    v_actual_data_type   text;
    v_default_value      text;

    v_url_pattern CONSTANT text :=
        '^https://([a-zA-Z0-9-]+\.)+[a-zA-Z]{2,}(:[0-9]{1,5})?(/[^\s]*)?$';
BEGIN
    /*
     * Validate required parameters.
     */
    IF NULLIF(btrim(p_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Schema name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Table API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    IF NULLIF(btrim(p_node_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Node API name cannot be NULL or empty.'
            USING ERRCODE = '22023';
    END IF;

    /*
     * Resolve target table.
     */
    SELECT c.oid
    INTO v_table_oid
    FROM pg_catalog.pg_class AS c
    INNER JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = p_schema_name
      AND c.relname = p_table_api_name
      AND c.relkind IN ('r', 'p');

    IF v_table_oid IS NULL THEN
        RAISE EXCEPTION
            'Target table %.% does not exist.',
            p_schema_name,
            p_table_api_name
            USING ERRCODE = '42P01';
    END IF;

    /*
     * Resolve target column.
     */
    SELECT a.attnum,
           a.atttypid
    INTO v_column_attnum,
         v_actual_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_table_oid
      AND a.attname = p_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF v_column_attnum IS NULL THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '42703';
    END IF;

    /*
     * Resolve the underlying base type.
     *
     * This supports text columns and domains based on text,
     * including public.url_address.
     */
    v_actual_data_type :=
        pg_catalog.format_type(v_actual_type_oid, NULL);

    v_base_type_oid := v_actual_type_oid;

    WHILE EXISTS (
        SELECT 1
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid
          AND t.typtype = 'd'
    )
    LOOP
        SELECT t.typbasetype
        INTO v_base_type_oid
        FROM pg_catalog.pg_type AS t
        WHERE t.oid = v_base_type_oid;
    END LOOP;

    /*
     * URL Address must be text or a domain based on text.
     */
    IF v_base_type_oid <> 'text'::regtype::oid THEN
        RAISE EXCEPTION
            'Invalid data type for %.%.%. Expected text or a domain based on text, found %.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            v_actual_data_type
            USING ERRCODE = '42804';
    END IF;

    /*
     * NULL or blank default removes the existing default.
     */
    IF p_default_value IS NULL
       OR btrim(p_default_value) = '' THEN

        EXECUTE format(
            'ALTER TABLE %I.%I ALTER COLUMN %I DROP DEFAULT',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        );

        RETURN;
    END IF;

    v_default_value := btrim(p_default_value);

    /*
     * Only HTTPS URLs are allowed.
     *
     * Allowed:
     *   https://example.com
     *   https://www.example.com
     *   https://example.com:443/api
     *
     * Rejected:
     *   example.com
     *   http://example.com
     *   www.example.com
     *   ftp://example.com
     */
    IF v_default_value !~ v_url_pattern THEN
        RAISE EXCEPTION
            'Invalid URL Address default value for %.%.%: "%". Only valid HTTPS URLs are allowed.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            p_default_value
            USING ERRCODE = '22023';
    END IF;

    /*
     * Apply the default.
     *
     * The literal is safely quoted using %L.
     * The actual column type is resolved from PostgreSQL catalogs.
     */
    EXECUTE format(
        'ALTER TABLE %I.%I ALTER COLUMN %I SET DEFAULT %L::%s',
        p_schema_name,
        p_table_api_name,
        p_node_api_name,
        v_default_value,
        v_actual_data_type
    );

EXCEPTION
    WHEN check_violation THEN
        RAISE EXCEPTION
            'Default value "%" violates the URL Address domain constraint for %.%.%.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '23514';

    WHEN invalid_text_representation THEN
        RAISE EXCEPTION
            'Invalid URL Address default value "%" for %.%.%.',
            p_default_value,
            p_schema_name,
            p_table_api_name,
            p_node_api_name
            USING ERRCODE = '22P02';
END;
$function$
;
