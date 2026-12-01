-- DROP FUNCTION public.check_cds_accessed_master_key_by_request_id(int8);

CREATE OR REPLACE FUNCTION public.check_cds_accessed_master_key_by_request_id(p_request_id bigint)
 RETURNS TABLE(in_record_id bigint, in_record_name record_name, in_added_time datetime, in_modified_time datetime, in_ref_master_table record_id, table_api_name text, in_ref_master_user_uuid config_json, zoho_id record_id, in_ref_added_user_uuid uuid, in_ref_modified_user_uuid uuid, in_ref_master_users_role_id config_json, in_ref_master_request_id config_json, in_ref_master_users_id config_json)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT
        mk.in_record_id,
        mk.in_record_name,
        mk.in_added_time,
        mk.in_modified_time,
        mk.in_ref_master_table,
        mt.table_api_name,
        mk.in_ref_master_user_uuid,
        mk.zoho_id,
        mk.in_ref_added_user_uuid,
        mk.in_ref_modified_user_uuid,
        mk.in_ref_master_users_role_id,
        mk.in_ref_master_request_id,
        mk.in_ref_master_users_id
    FROM public.master_key AS mk
    LEFT JOIN public.master_table AS mt
        ON mt.in_record_id = mk.in_ref_master_table
    WHERE
        mk.in_ref_master_request_id @>
            jsonb_build_object(
                'Select',
                jsonb_build_array(p_request_id)
            )
        OR
        mk.in_ref_master_request_id @>
            jsonb_build_object(
                'Update',
                jsonb_build_array(p_request_id)
            )
        OR
        mk.in_ref_master_request_id @>
            jsonb_build_object(
                'Delete',
                jsonb_build_array(p_request_id)
            );
$function$
;
