-- DROP FUNCTION public.chat_groups_members_002_update_members_validate();

CREATE OR REPLACE FUNCTION public.chat_groups_members_002_update_members_validate()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public', 'pg_temp'
AS $function$
declare
    v_context JSONB;

v_actionable_step_id BIGINT;

v_request_id BIGINT;

v_chat_group_id BIGINT;

v_step_metadata JSONB;

v_validation_key TEXT;

v_validated_key TEXT;

begin

    v_context := nullif(
        current_setting(
            'app.update_chat_group_members_context',
            true
        ),
        ''
    )::JSONB;

if v_context is null then
        return case
    when TG_OP = 'DELETE' then old
    else new
end;
end if;

v_actionable_step_id :=
        nullif(v_context ->> 'actionable_step_id', '')::BIGINT;

v_request_id :=
        nullif(v_context ->> 'request_id', '')::BIGINT;

v_chat_group_id :=
        nullif(v_context ->> 'chat_group_id', '')::BIGINT;

v_step_metadata := v_context -> 'step_metadata';

if v_actionable_step_id is null
or v_request_id is null
or v_chat_group_id is null
    then
        raise exception
            'Update ChatGroup Members context is incomplete.';
end if;
----------------------------------------------------------------
-- Create a transaction-scoped validation key
----------------------------------------------------------------

v_validation_key :=
        v_actionable_step_id::TEXT || ':' ||
        v_request_id::TEXT || ':' ||
        v_chat_group_id::TEXT;

v_validated_key := nullif(
        current_setting(
            'app.update_chat_group_members_validated_context',
            true
        ),
        ''
    );
----------------------------------------------------------------
-- Execute complete batch validation only once
----------------------------------------------------------------

    if v_validated_key is distinct
from
v_validation_key then

        perform public.chat_groups_002_update_chat_group_members_wrapper(
            v_actionable_step_id
    ,
            v_request_id
    ,
            v_chat_group_id
    ,
            v_step_metadata
);
-- Mark validation successful only after wrapper succeeds
        perform set_config(
            'app.update_chat_group_members_validated_context',
            v_validation_key,
            true
        );
end if;

return case
    when TG_OP = 'DELETE' then old
    else new
end;
end;

$function$
;
