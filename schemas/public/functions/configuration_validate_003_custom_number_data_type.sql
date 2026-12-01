-- DROP FUNCTION public.configuration_validate_003_custom_number_data_type(jsonb, text, text, text, text);

CREATE OR REPLACE FUNCTION public.configuration_validate_003_custom_number_data_type(p_validation_config jsonb, p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_schema_name       text;
    v_table_api_name    text;
    v_node_api_name     text;
    v_default_value     text;
    v_config            jsonb;
    v_min_value         numeric;
    v_max_value         numeric;
    v_default_numeric   numeric;
    v_column_data_type  text;
    v_column_udt_schema text;
    v_column_udt_name   text;
    v_table_exists      boolean;
BEGIN

    /*
     * Normalize and validate identifiers.
     */
    v_schema_name    := NULLIF(btrim(p_schema_name), '');
    v_table_api_name := NULLIF(btrim(p_table_api_name), '');
    v_node_api_name  := NULLIF(btrim(p_node_api_name), '');

    IF v_schema_name IS NULL THEN
        RAISE EXCEPTION
            'Schema name is required for Custom Number validation.'
            USING ERRCODE = '22023';
    END IF;

    IF v_table_api_name IS NULL THEN
        RAISE EXCEPTION
            'Table API name is required for Custom Number validation.'
            USING ERRCODE = '22023';
    END IF;

    IF v_node_api_name IS NULL THEN
        RAISE EXCEPTION
            'Node API name is required for Custom Number validation.'
            USING ERRCODE = '22023';
    END IF;

    IF v_schema_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid schema API name: "%".',
            v_schema_name
            USING ERRCODE = '42602';
    END IF;

    IF v_table_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid table API name: "%".',
            v_table_api_name
            USING ERRCODE = '42602';
    END IF;

    IF v_node_api_name !~ '^[a-z_][a-z0-9_]*$' THEN
        RAISE EXCEPTION
            'Invalid node API name: "%".',
            v_node_api_name
            USING ERRCODE = '42602';
    END IF;


    /*
     * Normalize default value.
     */
    v_default_value := NULLIF(btrim(p_default_value), '');


    /*
     * Normalize SQL NULL and JSON null.
     */
    v_config :=
        CASE
            WHEN p_validation_config IS NULL
              OR p_validation_config = 'null'::jsonb
            THEN '{}'::jsonb
            ELSE p_validation_config
        END;

    IF jsonb_typeof(v_config) <> 'object' THEN
        RAISE EXCEPTION
            'Validation configuration for %.%.% must be a JSON object.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '22023';
    END IF;


    /*
     * Only min and max are supported.
     */
    IF EXISTS (
        SELECT 1
        FROM jsonb_object_keys(v_config) AS k(key_name)
        WHERE k.key_name NOT IN ('min', 'max')
    ) THEN
        RAISE EXCEPTION
            'Unsupported validation key in Custom Number configuration for %.%.%. Allowed keys: min, max.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '22023';
    END IF;


    /*
     * Validate min.
     */
    IF v_config ? 'min' THEN

        IF jsonb_typeof(v_config -> 'min') <> 'number' THEN
            RAISE EXCEPTION
                'min must be a JSON numeric value for %.%.%.',
                v_schema_name,
                v_table_api_name,
                v_node_api_name
                USING ERRCODE = '22023';
        END IF;

        BEGIN
            v_min_value := (v_config ->> 'min')::numeric;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range THEN
                RAISE EXCEPTION
                    'min must contain a valid numeric value for %.%.%.',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                    USING ERRCODE = '22023';
        END;
    END IF;


    /*
     * Validate max.
     */
    IF v_config ? 'max' THEN

        IF jsonb_typeof(v_config -> 'max') <> 'number' THEN
            RAISE EXCEPTION
                'max must be a JSON numeric value for %.%.%.',
                v_schema_name,
                v_table_api_name,
                v_node_api_name
                USING ERRCODE = '22023';
        END IF;

        BEGIN
            v_max_value := (v_config ->> 'max')::numeric;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range THEN
                RAISE EXCEPTION
                    'max must contain a valid numeric value for %.%.%.',
                    v_schema_name,
                    v_table_api_name,
                    v_node_api_name
                    USING ERRCODE = '22023';
        END;
    END IF;


    /*
     * Validate range.
     */
    IF v_min_value IS NOT NULL
       AND v_max_value IS NOT NULL
       AND v_min_value > v_max_value THEN

        RAISE EXCEPTION
            'min cannot be greater than max for %.%.%.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '22023';
    END IF;


    /*
     * Validate default syntax.
     */
    IF v_default_value IS NOT NULL THEN

        IF v_default_value !~ '^-?[0-9]+(\.[0-9]+)?$' THEN
            RAISE EXCEPTION
                'Invalid Custom Number default value "%" for %.%.%.',
                v_default_value,
                v_schema_name,
                v_table_api_name,
                v_node_api_name
                USING ERRCODE = '22023';
        END IF;

        BEGIN
            v_default_numeric := v_default_value::numeric;
        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range THEN
                RAISE EXCEPTION
                    'Custom Number default value "%" is outside the supported numeric range.',
                    v_default_value
                    USING ERRCODE = '22003';
        END;
    END IF;


    /*
     * Validate default against min.
     */
    IF v_default_numeric IS NOT NULL
       AND v_min_value IS NOT NULL
       AND v_default_numeric < v_min_value THEN

        RAISE EXCEPTION
            'Default value % cannot be less than min % for %.%.%.',
            v_default_numeric,
            v_min_value,
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '22023';
    END IF;


    /*
     * Validate default against max.
     */
    IF v_default_numeric IS NOT NULL
       AND v_max_value IS NOT NULL
       AND v_default_numeric > v_max_value THEN

        RAISE EXCEPTION
            'Default value % cannot be greater than max % for %.%.%.',
            v_default_numeric,
            v_max_value,
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '22023';
    END IF;


    /*
     * Resolve target table.
     */
    SELECT EXISTS (
        SELECT 1
        FROM pg_catalog.pg_namespace n
        JOIN pg_catalog.pg_class c
          ON c.relnamespace = n.oid
        WHERE n.nspname = v_schema_name
          AND c.relname = v_table_api_name
          AND c.relkind IN ('r', 'p')
    )
    INTO v_table_exists;

    IF NOT v_table_exists THEN
        RAISE EXCEPTION
            'Target table %.% does not exist.',
            v_schema_name,
            v_table_api_name
            USING ERRCODE = '42P01';
    END IF;


    /*
     * Resolve and validate target column datatype.
     */
    SELECT
        format_type(a.atttypid, a.atttypmod),
        tn.nspname,
        t.typname
    INTO
        v_column_data_type,
        v_column_udt_schema,
        v_column_udt_name
    FROM pg_catalog.pg_attribute a
    JOIN pg_catalog.pg_class c
      ON c.oid = a.attrelid
    JOIN pg_catalog.pg_namespace n
      ON n.oid = c.relnamespace
    JOIN pg_catalog.pg_type t
      ON t.oid = a.atttypid
    JOIN pg_catalog.pg_namespace tn
      ON tn.oid = t.typnamespace
    WHERE n.nspname = v_schema_name
      AND c.relname = v_table_api_name
      AND a.attname = v_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Target column %.%.% does not exist.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name
            USING ERRCODE = '42703';
    END IF;


    IF NOT (
        v_column_data_type IN (
            'smallint',
            'integer',
            'bigint',
            'numeric'
        )
        OR (
            v_column_udt_schema = 'public'
            AND v_column_udt_name = 'custom_number'
        )
    ) THEN
        RAISE EXCEPTION
            'Column %.%.% has unsupported datatype "%". Expected smallint, integer, bigint, numeric, or public.custom_number.',
            v_schema_name,
            v_table_api_name,
            v_node_api_name,
            v_column_data_type
            USING ERRCODE = '42804';
    END IF;

    RETURN;

END;
$function$
;
