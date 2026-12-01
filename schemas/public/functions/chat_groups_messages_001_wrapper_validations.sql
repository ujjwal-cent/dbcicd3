-- DROP FUNCTION public.chat_groups_messages_001_wrapper_validations();

CREATE OR REPLACE FUNCTION public.chat_groups_messages_001_wrapper_validations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
begin
------------------------------------------------------------------
-- 1. CHAT GROUP MUST BE ACTIVE
------------------------------------------------------------------

    perform public.chat_groups_messages_002_validate_active_group(NEW.ref_chat_groups_in_record_id);
------------------------------------------------------------------
-- 2. SENDER REQUEST MUST BE AN ACTIVE CHAT GROUP MEMBER
------------------------------------------------------------------

    perform public.chat_groups_messages_003_validate_active_member(
        NEW.ref_chat_groups_in_record_id
    ,
        NEW.ref_requests_in_record_id_sender
);

return new;
end;

$function$
;
