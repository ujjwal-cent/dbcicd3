-- DROP FUNCTION public.chat_groups_messages_006_validate_attachment(int8, text);

CREATE OR REPLACE FUNCTION public.chat_groups_messages_006_validate_attachment(p_record_id bigint, p_message_type text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
declare
    v_master_node_id bigint;

begin
------------------------------------------------------------------
-- Only validate messages that require an attachment.
------------------------------------------------------------------
    if p_message_type not in (
    'ATTACHMENT', 'TEXT_WITH_ATTACHMENT'
) then
        return;
end if;
------------------------------------------------------------------
-- Resolve chat_attachment node using THIS message's
-- master-table reference.
------------------------------------------------------------------
    select
    mn.in_record_id
    into
    v_master_node_id
from
    public.master_node mn
join public.chat_groups_messages cgm
      on
    cgm.in_ref_master_table = mn.ref_master_table_in_record_id
where
    cgm.in_record_id = p_record_id
    and cgm.in_ref_master_table is not null
    and mn.node_api_name = 'chat_attachment'
limit 1;

if v_master_node_id is null then
        raise exception
            'Couldn''t resolve attachment node for chat group message %.'
,
            p_record_id;
end if;
------------------------------------------------------------------
-- Attachment metadata must point to this message
-- through the chat_attachment master node.
------------------------------------------------------------------
    if not exists (
    select
        1
    from
        public.attachment_metadata am
    where
        am.ref_master_key_in_record_id = p_record_id
        and am.ref_master_node_in_record_id = v_master_node_id
) then

        raise exception
            'Chat group message % of type % must have an attachment'
,
            p_record_id
,
            p_message_type
    using ERRCODE = '23514';
end if;
end;

$function$
;
