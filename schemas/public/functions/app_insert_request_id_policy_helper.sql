-- DROP FUNCTION public.app_insert_request_id_policy_helper(text);

CREATE OR REPLACE FUNCTION public.app_insert_request_id_policy_helper(p_table text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
 SET row_security TO 'off'
AS $function$
SELECT EXISTS (
    SELECT 1
    FROM public.master_table AS t
    WHERE t.table_api_name = p_table
      AND public.app_current_request_id_policy_helper() IS NOT NULL
      AND EXISTS (
          SELECT 1
          FROM jsonb_array_elements(
              COALESCE(
                  t.insert_master_request_id_permissions -> 'Insert',
                  '[]'::jsonb
              )
          ) AS permission_item(request_id)
          WHERE permission_item.request_id =
                to_jsonb(
                    public.app_current_request_id_policy_helper()
                )
      )
);
$function$
;
