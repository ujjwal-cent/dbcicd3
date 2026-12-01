-- DROP FUNCTION public.mtacr_001_001_validate_first_row_root(record_id, bool);

CREATE OR REPLACE FUNCTION public.mtacr_001_001_validate_first_row_root(p_ref_services_sku_in_record_id record_id, p_is_root boolean)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
BEGIN

    -- First row for this service SKU must be the root
    IF NOT EXISTS (
        SELECT 1
        FROM public.master_table_access_control_services_sku
        WHERE ref_services_sku_in_record_id = p_ref_services_sku_in_record_id
    ) THEN

        IF p_is_root IS DISTINCT FROM TRUE THEN
            RAISE EXCEPTION
                'First access-control row for ref_services_sku_in_record_id % must have is_root = TRUE',
                p_ref_services_sku_in_record_id
            USING ERRCODE = '23514';
        END IF;

    END IF;

END;
$function$
;
