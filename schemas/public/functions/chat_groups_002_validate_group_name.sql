-- DROP FUNCTION public.chat_groups_002_validate_group_name(single_line_text);

CREATE OR REPLACE FUNCTION public.chat_groups_002_validate_group_name(p_group_name single_line_text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
begin
------------------------------------------------------------------
-- Group name is mandatory
------------------------------------------------------------------
    if p_group_name is null
or btrim(p_group_name::text) = ''
    then
        raise exception
            'Chat group creation denied. Chat group name is required.'
    using ERRCODE = 'P0001';
end if;
------------------------------------------------------------------
-- Minimum 5 characters
-- Use trimmed value so leading/trailing spaces do not count.
------------------------------------------------------------------
    if char_length(btrim(p_group_name::text)) < 5 then
        raise exception
            'Chat group creation denied. Chat group name must contain at least 5 characters. Current length: %.'
,
            char_length(btrim(p_group_name::text))
    using ERRCODE = 'P0001';
end if;

return;
end;

$function$
;
