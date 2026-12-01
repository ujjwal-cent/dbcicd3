-- DROP FUNCTION public.attachment_metadata_001_config_validation_wrapper();

CREATE OR REPLACE FUNCTION public.attachment_metadata_001_config_validation_wrapper()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_config jsonb;
BEGIN
    PERFORM public.attachment_metadata_001_config_validation_required_fields(
        NEW
    );

    PERFORM public.attachment_metadata_002_config_validation_node(
        NEW
    );

    PERFORM public.attachment_metadata_003_config_validation_parent_record(
        NEW
    );

    SELECT COALESCE(mn.validation_config, '{}'::jsonb)
    INTO v_config
    FROM public.master_node AS mn
    WHERE mn.in_record_id =
          NEW.ref_master_node_in_record_id;

    PERFORM public.attachment_metadata_004_config_validation_file_size(
        NEW, v_config
    );

    PERFORM public.attachment_metadata_005_config_validation_file_type(
        NEW, v_config
    );


    PERFORM public.attachment_metadata_007_config_validation_uniqueness(
        NEW, v_config
    );

    RETURN NEW;
END;
$function$
;
