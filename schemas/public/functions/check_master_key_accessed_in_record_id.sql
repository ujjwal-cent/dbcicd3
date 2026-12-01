-- DROP FUNCTION public.check_master_key_accessed_in_record_id();

CREATE OR REPLACE FUNCTION public.check_master_key_accessed_in_record_id()
 RETURNS TABLE(total_rows bigint, users_id_not_empty bigint, request_id_not_empty bigint, uuid_not_empty bigint)
 LANGUAGE plpgsql
AS $function$
BEGIN

    RETURN QUERY
    SELECT
        COUNT(*) AS total_rows,

        COUNT(*) FILTER (
            WHERE in_ref_master_users_id <> '{}'::jsonb
        ) AS users_id_not_empty,

        COUNT(*) FILTER (
            WHERE in_ref_master_request_id <> '{}'::jsonb
        ) AS request_id_not_empty,

        COUNT(*) FILTER (
            WHERE in_ref_master_user_uuid <> '{}'::jsonb
        ) AS uuid_not_empty

    FROM public.master_key;

END;
$function$
;
