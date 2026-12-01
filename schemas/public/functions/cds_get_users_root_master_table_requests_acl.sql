-- DROP FUNCTION public.cds_get_users_root_master_table_requests_acl(uuid);

CREATE OR REPLACE FUNCTION public.cds_get_users_root_master_table_requests_acl(p_user_id uuid)
 RETURNS TABLE(root_master_table bigint)
 LANGUAGE sql
 STABLE
AS $function$
    SELECT DISTINCT
        rtd.ref_master_table_in_record_id AS root_master_table
    FROM public.users u
    JOIN public.requests r
        ON r.ref_users_in_record_id_owner = u.in_record_id
    JOIN public.requests_to_data rtd
        ON rtd.ref_requests_in_record_id = r.in_record_id
    WHERE u.user_id = p_user_id
    ORDER BY rtd.ref_master_table_in_record_id;
$function$
;
