-- DROP FUNCTION public.mtacr_001_wrapper_validation();

CREATE OR REPLACE FUNCTION public.mtacr_001_wrapper_validation()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN

    -- 001: First row must be ROOT
    PERFORM public.mtacr_001_001_validate_first_row_root(
        NEW.ref_services_sku_in_record_id,
        NEW.is_root
    );


    -- 002: First NON-ROOT row validation
    -- Only applicable during INSERT.
    IF TG_OP = 'INSERT' THEN

        PERFORM public.mtacr_001_002_validate_second_non_root_row(
            NEW.ref_services_sku_in_record_id,
            NEW.is_root,
            NEW.permission,
            NEW.ref_master_node_in_record_id_from
        );

    END IF;


    -- 003: Every NON-ROOT row validation
    PERFORM public.mtacr_001_003_validate_non_root_node_permission(
        NEW.ref_services_sku_in_record_id,
        NEW.is_root,
        NEW.permission,
        NEW.ref_master_node_in_record_id_from
    );


    RETURN NEW;

END;
$function$
;
