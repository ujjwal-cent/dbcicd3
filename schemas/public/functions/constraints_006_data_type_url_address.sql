-- DROP FUNCTION public.constraints_006_data_type_url_address(text, text, text, jsonb);

CREATE OR REPLACE FUNCTION public.constraints_006_data_type_url_address(p_schema_name text, p_table_api_name text, p_node_api_name text, p_validation_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_pattern          text;

    v_constraint_name  text;
    v_check_expression text;
    v_sql              text;
BEGIN

    ------------------------------------------------------------------
    -- Constraint name
    ------------------------------------------------------------------
    v_constraint_name :=
        format(
            'chk_%s_%s_validation',
            p_table_api_name,
            p_node_api_name
        );


    ------------------------------------------------------------------
    -- Read validation configuration
    ------------------------------------------------------------------
    v_pattern :=
        NULLIF(
            p_validation_config ->> 'pattern',
            ''
        );


    ------------------------------------------------------------------
    -- Validate regex pattern
    ------------------------------------------------------------------
    IF v_pattern IS NOT NULL
    THEN
        BEGIN

            PERFORM ''::text ~ v_pattern;

        EXCEPTION
            WHEN invalid_regular_expression
            THEN
                RAISE EXCEPTION
                    'Invalid URL pattern for %.%.%: %',
                    p_schema_name,
                    p_table_api_name,
                    p_node_api_name,
                    v_pattern;
        END;
    END IF;


    ------------------------------------------------------------------
    -- Build CHECK expression
    ------------------------------------------------------------------
    v_check_expression := NULL;


    ------------------------------------------------------------------
    -- URL validation
    ------------------------------------------------------------------
    IF v_pattern IS NOT NULL
    THEN

        v_check_expression :=
            format(
                '%I ~* %L',
                p_node_api_name,
                v_pattern
            );

    ELSE

        ------------------------------------------------------------------
        -- Default URL validation
        ------------------------------------------------------------------
        v_check_expression :=
            format(
                '%I ~* %L',
                p_node_api_name,
                '^https?://[^[:space:]]+$'
            );

    END IF;


    ------------------------------------------------------------------
    -- Remove existing generated constraint
    ------------------------------------------------------------------
    v_sql :=
        format(
            'ALTER TABLE %I.%I
             DROP CONSTRAINT IF EXISTS %I',
            p_schema_name,
            p_table_api_name,
            v_constraint_name
        );

    EXECUTE v_sql;


    ------------------------------------------------------------------
    -- No validation configured
    ------------------------------------------------------------------
    IF p_validation_config IS NULL
       OR p_validation_config = '{}'::jsonb
    THEN
        RETURN;
    END IF;


    ------------------------------------------------------------------
    -- Create CHECK constraint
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


    RETURN;

END;
$function$
;
