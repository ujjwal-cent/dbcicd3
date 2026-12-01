-- DROP FUNCTION public.ac_rebuild_requests_insert_permissions_for_table(int8);

CREATE OR REPLACE FUNCTION public.ac_rebuild_requests_insert_permissions_for_table(p_master_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_permissions jsonb;
BEGIN

    SELECT
        CASE
            WHEN COUNT(*) = 0 THEN
                '{}'::jsonb
            ELSE
                jsonb_build_object(
                    'Insert',
                    jsonb_agg( request_id ORDER BY request_id )
                )
        END
    INTO v_permissions
    FROM (
        SELECT DISTINCT
            r2.ref_requests_in_record_id::bigint AS request_id
        FROM public.requests_sku_roles r2
		JOIN public.requests r4 on r2.ref_requests_in_record_id = r4.in_record_id
        JOIN public.master_table_access_control_services_sku r3
            ON r2.ref_services_sku_roles_in_record_id =
               r3.ref_services_sku_in_record_id
        WHERE r3.ref_master_table_in_record_id_to =
              p_master_table_id
          AND r3.permission @>
              ARRAY['Insert'::dropdown]
		 AND r4.status = 'In Progress'
    ) t;

    ------------------------------------------------------------------
    -- Update only when the value has actually changed
    ------------------------------------------------------------------

    UPDATE public.master_table mt
    SET insert_master_request_id_permissions = v_permissions
    WHERE mt.in_record_id = p_master_table_id
      AND mt.insert_master_request_id_permissions
          IS DISTINCT FROM v_permissions;

END;
$function$
;
