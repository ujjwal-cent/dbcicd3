-- DROP FUNCTION public.app_cds_revoke_access_v001(record_id, record_id, _record_id);

CREATE OR REPLACE FUNCTION public.app_cds_revoke_access_v001(p_ref_requests_in_record_id record_id, p_ref_master_table_in_record_id record_id, p_ref_master_key_in_record_id record_id[])
 RETURNS integer
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_deleted_count integer;
BEGIN

    DELETE FROM public.requests_to_data
    WHERE ref_requests_in_record_id = p_ref_requests_in_record_id
      AND ref_master_table_in_record_id = p_ref_master_table_in_record_id
      AND ref_master_key_in_record_id = ANY(p_ref_master_key_in_record_id);

    GET DIAGNOSTICS v_deleted_count = ROW_COUNT;

    RETURN v_deleted_count;

END;
$function$
;
