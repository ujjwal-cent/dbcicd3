-- DROP FUNCTION public.app_current_user_uuid_policy_helper();

CREATE OR REPLACE FUNCTION public.app_current_user_uuid_policy_helper()
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
    SELECT NULLIF(
               btrim(
                   current_setting('app.CURRENT_USER_ID', true)
               ),
               ''
           )::uuid;
$function$
;
