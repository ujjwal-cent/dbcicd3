-- DROP FUNCTION public.app_current_request_id_policy_helper();

CREATE OR REPLACE FUNCTION public.app_current_request_id_policy_helper()
 RETURNS bigint
 LANGUAGE sql
 STABLE
AS $function$
    SELECT NULLIF(
        trim(current_setting('app.CURRENT_REQUEST_ID', true)),
        ''
    )::bigint;
$function$
;
