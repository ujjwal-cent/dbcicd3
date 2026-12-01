-- DROP FUNCTION public.ac_self_update_master_access_api(text, int8);

CREATE OR REPLACE FUNCTION public.ac_self_update_master_access_api(p_table_api_name text, p_record_id bigint)
 RETURNS TABLE(users_changed boolean, requests_changed boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET row_security TO 'off'
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_table_id bigint;

    v_users_direct_json     jsonb := '{}'::jsonb;
    v_users_inherit_json    jsonb := '{}'::jsonb;
    v_users_json            jsonb := '{}'::jsonb;

    v_requests_direct_json  jsonb := '{}'::jsonb;
    v_requests_inherit_json jsonb := '{}'::jsonb;
    v_requests_json         jsonb := '{}'::jsonb;

    v_uuid_json             jsonb := '{}'::jsonb;

    v_users_changed         boolean := false;
    v_requests_changed      boolean := false;

    v_logs boolean :=
        COALESCE(
            NULLIF(
                current_setting('admin.acl_logs', true),
                ''
            ),
            'false'
        )::boolean;
BEGIN
    ------------------------------------------------------------------
    -- RESOLVE TABLE ID
    ------------------------------------------------------------------
    SELECT mt.in_record_id
    INTO v_table_id
    FROM public.master_table AS mt
    WHERE mt.table_api_name = p_table_api_name;

    IF v_table_id IS NULL THEN
        RAISE EXCEPTION
            'Invalid table_api_name: %',
            p_table_api_name;
    END IF;

    ------------------------------------------------------------------
    -- SAFETY
    ------------------------------------------------------------------
    IF p_record_id IS NULL THEN
        RETURN QUERY
        SELECT false, false;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- SYSTEM CONTEXT
    ------------------------------------------------------------------
    PERFORM set_config(
        'row_security',
        'off',
        true
    );

    PERFORM set_config(
        'app.system_write',
        'true',
        true
    );

    PERFORM set_config(
        'app.system_group_expand',
        'true',
        true
    );

    IF v_logs THEN
        RAISE NOTICE
            '[ac_self_update_master_access_api] START table_api_name=% table_id=% record_id=%',
            p_table_api_name,
            v_table_id,
            p_record_id;
    END IF;

    ------------------------------------------------------------------
    -- USERS ACL: DIRECT
    ------------------------------------------------------------------
    v_users_direct_json :=
        COALESCE(
            public.ac_users_direct(
                v_table_id,
                p_record_id
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- USERS ACL: INHERITED
    ------------------------------------------------------------------
    v_users_inherit_json :=
        COALESCE(
            public.ac_users_bottom_up(
                v_table_id,
                p_record_id,
                NULL::record
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- USERS ACL: MERGED
    ------------------------------------------------------------------
    v_users_json :=
        COALESCE(
            public.ac_merge_direct_bottom_up_json(
                v_users_direct_json,
                v_users_inherit_json
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- REQUESTS ACL: DIRECT
    ------------------------------------------------------------------
    v_requests_direct_json :=
        COALESCE(
            public.ac_requests_direct(
                v_table_id,
                p_record_id
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- REQUESTS ACL: INHERITED
    ------------------------------------------------------------------
    v_requests_inherit_json :=
        COALESCE(
            public.ac_requests_bottom_up(
                v_table_id,
                p_record_id,
                NULL::record
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- REQUESTS ACL: MERGED
    ------------------------------------------------------------------
    v_requests_json :=
        COALESCE(
            public.ac_merge_direct_bottom_up_json(
                v_requests_direct_json,
                v_requests_inherit_json
            ),
            '{}'::jsonb
        );

    ------------------------------------------------------------------
    -- BUILD UUID ACL
    --
    -- This is an existing-row API, therefore there is no current
    -- inserted users record to resolve. Explicit NULL arguments avoid
    -- ambiguity with the four-argument function.
    ------------------------------------------------------------------
    v_uuid_json :=
        COALESCE(
            public.ac_build_uuid(
                v_users_json,
                v_requests_json,
                NULL::bigint,
                NULL::uuid
            ),
            '{}'::jsonb
        );

    IF v_logs THEN
        RAISE NOTICE
            '[ac_self_update_master_access_api] users_direct=%',
            v_users_direct_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] users_inherit=%',
            v_users_inherit_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] users=%',
            v_users_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] requests_direct=%',
            v_requests_direct_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] requests_inherit=%',
            v_requests_inherit_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] requests=%',
            v_requests_json;

        RAISE NOTICE
            '[ac_self_update_master_access_api] uuid=%',
            v_uuid_json;
    END IF;

    ------------------------------------------------------------------
    -- PERSIST
    ------------------------------------------------------------------
    SELECT
        t.users_changed,
        t.requests_changed
    INTO
        v_users_changed,
        v_requests_changed
    FROM public.ac_update_master_key(
        v_table_id,
        p_record_id,
        v_users_json,
        v_requests_json,
        v_uuid_json
    ) AS t;

    ------------------------------------------------------------------
    -- RETURN
    ------------------------------------------------------------------
    RETURN QUERY
    SELECT
        COALESCE(v_users_changed, false),
        COALESCE(v_requests_changed, false);

END;
$function$
;
