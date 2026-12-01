-- DROP FUNCTION public.chat_groups_003_chat_group_update_details(int8, int8, int8, text, text, text, text);

CREATE OR REPLACE FUNCTION public.chat_groups_003_chat_group_update_details(p_actionable_step_id bigint, p_request_id bigint, p_chat_group_id bigint, p_old_group_name text, p_old_group_description text, p_new_group_name text, p_new_group_description text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
declare
-- Step metadata
v_step_metadata JSONB;
-- Update metadata
v_update_group_metadata JSONB;

v_metadata_group_id BIGINT;

v_metadata_group_name TEXT;

v_metadata_description TEXT;
-- Chat group
v_status TEXT;

v_owner_request_id BIGINT;
-- Hierarchy
v_owner_path BIGINT[];

v_root_request_id BIGINT;
-- Duplicate group
v_duplicate_group_id BIGINT;

begin
-- Get actionable step metadata
    select
        s.step_metadata
    into
        v_step_metadata
from
    public.actionables_steps s
where
    s.in_record_id = p_actionable_step_id;

if not found then
        raise exception
            'Chat Group update denied. Actionable Step % does not exist.'
,
            p_actionable_step_id
    using ERRCODE = 'P0001';
end if;
-- Get UpdateGroupMetaData
v_update_group_metadata :=
        v_step_metadata
        #> '{metadata,UpdateGroupMetaData}';

v_metadata_group_id :=
        (
            v_update_group_metadata
            #>> '{selectedChatGroup,chatGroupId}'
)::BIGINT;

v_metadata_group_name :=
        v_update_group_metadata
        #>> '{UpdateGroupName}';

v_metadata_description :=
        v_update_group_metadata
        #>> '{UpdateGroupDescription}';
-- Metadata Chat Group ID is required
    if v_metadata_group_id is null then
        raise exception
            'Chat Group update denied. Chat Group ID is missing from actionable metadata for Step %.'
,
            p_actionable_step_id
    using ERRCODE = 'P0001';
end if;
-- Metadata Chat Group ID must match
    if v_metadata_group_id <> p_chat_group_id then
        raise exception
            'Chat Group update denied. Metadata Chat Group % does not match updated Chat Group %.'
,
            v_metadata_group_id
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
-- Metadata name must match requested update
    if v_metadata_group_name is distinct
from
p_new_group_name then
        raise exception
            'Chat Group update denied. New Chat Group Name does not match actionable metadata.'
    using ERRCODE = 'P0001';
end if;
-- Metadata description must match requested update
    if v_metadata_description is distinct
from
p_new_group_description then
        raise exception
            'Chat Group update denied. New Chat Group Description does not match actionable metadata.'
    using ERRCODE = 'P0001';
end if;
-- Get chat group
    select
        cg.status::TEXT
    ,
        cg.ref_requests_in_record_id_chat_group_owner
    into
        v_status
    ,
        v_owner_request_id
from
    public.chat_groups cg
where
    cg.in_record_id = p_chat_group_id;

if not found then
        raise exception
            'Chat Group update denied. Chat Group % does not exist.'
,
            p_chat_group_id
    using ERRCODE = 'P0001';
end if;
-- Chat group must be active
    if v_status <> 'Active' then
        raise exception
            'Chat Group update denied. Chat Group % is not Active. Current status: %.'
,
            p_chat_group_id
,
            v_status
    using ERRCODE = 'P0001';
end if;
-- Request must be the chat group owner
    if p_request_id <> v_owner_request_id then
        raise exception
            'Chat Group update denied. Request % is not the owner of Chat Group %. Chat Group owner is Request %.'
,
            p_request_id
,
            p_chat_group_id
,
            v_owner_request_id
    using ERRCODE = 'P0001';
end if;
-- Chat group name must be greater than 5 characters
    if p_new_group_name is null
or length(btrim(p_new_group_name)) <= 5
    then
        raise exception
            'Chat Group update denied. Chat Group name must be greater than 5 characters.'
    using ERRCODE = 'P0001';
end if;
-- Name or description must change
    if
        p_old_group_name is not distinct
from
p_new_group_name
and
        p_old_group_description is not distinct
from
p_new_group_description
    then
        raise exception
            'Chat Group update denied. Chat group name or description must be modified.'
    using ERRCODE = 'P0001';
end if;
-- Resolve problem root
    select
        h.full_path
    into
        v_owner_path
from
    public.chat_groups_requests_hierarchy_all_modules_v4(v_owner_request_id) h;

if v_owner_path is null
or cardinality(v_owner_path) = 0
    then
        raise exception
            'Chat Group update denied. Unable to determine Problem hierarchy for owner Request %.'
,
            v_owner_request_id
    using ERRCODE = 'P0001';
end if;

v_root_request_id := v_owner_path[1];
-- Updated group name must not be duplicate
    if p_new_group_name is not null
and btrim(p_new_group_name) <> ''
    then

        select
            cg.in_record_id
        into
            v_duplicate_group_id
from
    public.chat_groups cg
join lateral
        (
        select
                h.full_path
        from
            public.chat_groups_requests_hierarchy_all_modules_v4(cg.ref_requests_in_record_id_chat_group_owner) h
    ) hierarchy
            on
    true
where
    cg.in_record_id <> p_chat_group_id
    and cg.chat_group_name = p_new_group_name
    and hierarchy.full_path[1] = v_root_request_id
limit 1;

if v_duplicate_group_id is not null then
            raise exception
                'Chat Group update denied. Chat group name "%" already exists within the same Problem hierarchy. Existing Chat Group ID: %.'
,
                p_new_group_name
,
                v_duplicate_group_id
    using ERRCODE = 'P0001';
end if;
end if;

return;
end;

$function$
;
