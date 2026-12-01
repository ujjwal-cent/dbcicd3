-- DROP FUNCTION public.mtacr_002_wrapper_validation();

CREATE OR REPLACE FUNCTION public.mtacr_002_wrapper_validation()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
BEGIN

    /*
     * Validation 001
     * Validate:
     *
     * master_node
     *      ↓
     * connected master table
     *      ↓
     * NEW.ref_master_table_in_record_id_to
     */
    PERFORM public.mtacr_002_001_validate_connected_config(
        NEW.ref_services_sku_in_record_id,
        NEW.ref_master_table_in_record_id_to,
        NEW.ref_master_node_in_record_id_from,
        NEW.is_root
    );


    /*
     * Validation 002
     * Validate that the selected node is an allowed
     * node for the respective service SKU.
     */
    PERFORM public.mtacr_002_002_validate_allowed_node(
        NEW.ref_services_sku_in_record_id,
        NEW.ref_master_table_in_record_id_to,
        NEW.ref_master_node_in_record_id_from,
        NEW.is_root
    );


    RETURN NEW;

END;
$function$
;
