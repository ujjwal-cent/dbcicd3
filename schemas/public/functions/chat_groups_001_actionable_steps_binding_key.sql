-- DROP FUNCTION public.chat_groups_001_actionable_steps_binding_key(int8, int4);

CREATE OR REPLACE FUNCTION public.chat_groups_001_actionable_steps_binding_key(p_actionable_id bigint, p_step_no integer)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
AS $function$
select
    'app.actionable.step.bind'
    || '.a_' || p_actionable_id::text
    || '.s_' || p_step_no::text;

$function$
;
