-- DROP FUNCTION public.master_node_001_apply_data_type_constraints();

CREATE OR REPLACE FUNCTION public.master_node_001_apply_data_type_constraints()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_schema_name       text;
    v_table_api_name    text;
BEGIN


    -----------------------------------------------------------------
    -- Bypass physical UNIQUE constraint automation during import
    -----------------------------------------------------------------

    IF COALESCE( current_setting('app.skip_dynamic_node_creation', true), 'false' ) = 'true'
    THEN
        RETURN NEW;
    END IF;

    ------------------------------------------------------------------
    -- Resolve physical table information from master_table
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
    -- Validate resolved physical table information
    ------------------------------------------------------------------

    IF NULLIF(btrim(v_schema_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Invalid schema mapping for master_node "%". '
            'Resolved schema is NULL or empty. '
            'master_table reference: %.',
            NEW.node_api_name,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';
    END IF;

    IF NULLIF(btrim(v_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Invalid table mapping for master_node "%". '
            'Resolved table_api_name is NULL or empty. '
            'master_table reference: %.',
            NEW.node_api_name,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';
    END IF;

    ------------------------------------------------------------------
    -- Apply datatype-specific constraints
    ------------------------------------------------------------------

    PERFORM public.wrapper_constraints_data_type(
        p_node_data_type    => NEW.node_data_type,
        p_schema_name       => v_schema_name,
        p_table_api_name    => v_table_api_name,
        p_node_api_name     => NEW.node_api_name,
        p_validation_config => NEW.validation_config
    );

    RETURN NEW;

EXCEPTION
    ------------------------------------------------------------------
    -- Handle missing master_table mapping explicitly
    ------------------------------------------------------------------

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Unable to determine physical table for master_node "%". '
            'No master_table found for reference: %.',
            NEW.node_api_name,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';

    ------------------------------------------------------------------
    -- Handle duplicate master_table mapping explicitly
    ------------------------------------------------------------------

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Unable to determine physical table for master_node "%". '
            'Multiple master_table records found for reference: %.',
            NEW.node_api_name,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '21000';
END;
$function$
;
