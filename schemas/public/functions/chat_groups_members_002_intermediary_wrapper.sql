-- DROP FUNCTION public.chat_groups_members_002_intermediary_wrapper();

CREATE OR REPLACE FUNCTION public.chat_groups_members_002_intermediary_wrapper()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_chat_group_id BIGINT;

begin
------------------------------------------------------------------
-- Resolve Chat Group ID
------------------------------------------------------------------
    if TG_OP = 'DELETE' then

        v_chat_group_id :=
            OLD.ref_chat_groups_in_record_id;
else

        v_chat_group_id :=
            NEW.ref_chat_groups_in_record_id;
end if;
------------------------------------------------------------------
-- Validate complete memberset
------------------------------------------------------------------
    perform public.chat_groups_members_002_001_intermediary_validations(v_chat_group_id);
------------------------------------------------------------------
-- Return row
------------------------------------------------------------------
    if TG_OP = 'DELETE' then
        return old;
else
        return new;
end if;
end;

$function$
;
