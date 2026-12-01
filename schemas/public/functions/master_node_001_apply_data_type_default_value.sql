-- DROP FUNCTION public.master_node_001_apply_data_type_default_value();

CREATE OR REPLACE FUNCTION public.master_node_001_apply_data_type_default_value()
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
    -- Resolve the physical table from master_table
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
            'Invalid physical schema mapping for master_node record %. '
            'master_table reference: %.',
            NEW.in_record_id,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';
    END IF;

    IF NULLIF(btrim(v_table_api_name), '') IS NULL THEN
        RAISE EXCEPTION
            'Invalid physical table mapping for master_node record %. '
            'master_table reference: %.',
            NEW.in_record_id,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';
    END IF;

    ------------------------------------------------------------------
    -- Apply the physical database default
    ------------------------------------------------------------------

    PERFORM public.wrapper_default_value_data_type(
        p_node_data_type => NEW.node_data_type,
        p_schema_name    => v_schema_name,
        p_table_api_name => v_table_api_name,
        p_node_api_name  => NEW.node_api_name,
        p_default_value  => NEW.default_value
    );

    ------------------------------------------------------------------
    -- Return the modified row
    ------------------------------------------------------------------

    RETURN NEW;

EXCEPTION
    ------------------------------------------------------------------
    -- No master_table mapping found
    ------------------------------------------------------------------

    WHEN no_data_found THEN
        RAISE EXCEPTION
            'Unable to resolve physical table for master_node record %. '
            'No master_table found for reference: %.',
            NEW.in_record_id,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '23503';

    ------------------------------------------------------------------
    -- More than one master_table mapping found
    ------------------------------------------------------------------

    WHEN too_many_rows THEN
        RAISE EXCEPTION
            'Unable to resolve physical table for master_node record %. '
            'Multiple master_table rows found for reference: %.',
            NEW.in_record_id,
            NEW.ref_master_table_in_record_id
            USING
                ERRCODE = '21000';
END;
$function$
;
