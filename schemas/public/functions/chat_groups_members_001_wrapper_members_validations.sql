-- DROP FUNCTION public.chat_groups_members_001_wrapper_members_validations();

CREATE OR REPLACE FUNCTION public.chat_groups_members_001_wrapper_members_validations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_chat_group_id BIGINT;

begin

    v_chat_group_id :=
        coalesce(
            NEW.ref_chat_groups_in_record_id,
            OLD.ref_chat_groups_in_record_id
        );

perform public.chat_groups_members_001_001_validate_memberset(v_chat_group_id);
------------------------------------------------------------------
-- 2. DUPLICATE GROUP + MEMBERSET VALIDATION
------------------------------------------------------------------

    perform public.chat_groups_003_validate_duplicate_group_members(v_chat_group_id);

return case
        when TG_OP = 'DELETE' then old
    else new
end;
end;

$function$
;
