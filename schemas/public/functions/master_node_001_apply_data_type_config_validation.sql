-- DROP FUNCTION public.master_node_001_apply_data_type_config_validation();

CREATE OR REPLACE FUNCTION public.master_node_001_apply_data_type_config_validation()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_schema_name       text;
    v_table_api_name    text;
    v_node_data_type    text;
BEGIN


    -----------------------------------------------------------------
    -- Bypass physical UNIQUE constraint automation during import
    -----------------------------------------------------------------

    IF COALESCE( current_setting('app.skip_dynamic_node_creation', true), 'false' ) = 'true'
    THEN
        RETURN NEW;
    END IF;

    ------------------------------------------------------------------
    -- Resolve target table metadata
    ------------------------------------------------------------------
    SELECT
        mt."schema"::text,
        mt.table_api_name::text
    INTO STRICT
        v_schema_name,
        v_table_api_name
    FROM public.master_table AS mt
    WHERE mt.in_record_id = NEW.ref_master_table_in_record_id;

    ------------------------------------------------------------------
    -- Validate data type configuration and default value
    --
    -- The wrapper dispatches to the correct validator based on
    -- NEW.node_data_type.
    ------------------------------------------------------------------
    PERFORM public.wrapper_configuration_validate_data_type(
        p_node_data_type    => NEW.node_data_type::text,
        p_default_value     => NEW.default_value::text,
        p_validation_config => NEW.validation_config,
        p_schema_name       => v_schema_name,
        p_table_api_name    => v_table_api_name,
        p_node_api_name     => NEW.node_api_name::text,
		p_dropdown_values    => NEW.dropdown_values
    );

    ------------------------------------------------------------------
    -- Return the validated row
    ------------------------------------------------------------------
    RETURN NEW;

EXCEPTION
    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Master table with in_record_id % does not exist.',
            NEW.ref_master_table_in_record_id
        USING
            ERRCODE = '23503';

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Multiple master_table records found for in_record_id %.',
            NEW.ref_master_table_in_record_id
        USING
            ERRCODE = '21000';
END;
$function$
;
