-- DROP FUNCTION public.chat_groups_001_wrapper_validations();

CREATE OR REPLACE FUNCTION public.chat_groups_001_wrapper_validations()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
    v_request_id BIGINT;

begin
------------------------------------------------------------------
-- INSERT VALIDATIONS
------------------------------------------------------------------

    if TG_OP = 'INSERT' then
------------------------------------------------------------------
-- 1. Owner request must be In Progress
------------------------------------------------------------------

        perform public.chat_groups_001_validate_owner_request(NEW.ref_requests_in_record_id_chat_group_owner);
------------------------------------------------------------------
-- 2. Group name minimum 5 characters
------------------------------------------------------------------

        perform public.chat_groups_002_validate_group_name(NEW.chat_group_name);
end if;
------------------------------------------------------------------
-- UPDATE VALIDATIONS
------------------------------------------------------------------

    if TG_OP = 'UPDATE' then
------------------------------------------------------------------
-- 3. UPDATE CHAT GROUP DETAILS
--
-- Run this validation only when the group name or description
-- is actually being changed.
------------------------------------------------------------------

        if
            NEW.chat_group_name is distinct
from
OLD.chat_group_name
or
            NEW.chat_group_description is distinct
from
OLD.chat_group_description
        then

            perform public.chat_groups_003_validate_update_details(
                NEW.in_record_id
    ,
                OLD.chat_group_name::TEXT
    ,
                OLD.chat_group_description::TEXT
    ,
                NEW.chat_group_name::TEXT
    ,
                NEW.chat_group_description::TEXT
);
end if;
------------------------------------------------------------------
-- 4. CLOSE CHAT GROUP
--
-- Active -> Closed is a separate actionable/validation flow.
--
-- Close-group validation function can be called here once
-- implemented.
------------------------------------------------------------------

        if
            OLD.status::TEXT = 'Active'
and NEW.status::TEXT = 'Closed'
        then

            perform public.chat_groups_004_validate_close_group(
                NEW.in_record_id
    ,
                v_request_id
);
end if;
end if;

return new;
end;

$function$
;
