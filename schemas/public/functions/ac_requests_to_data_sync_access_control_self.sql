-- DROP FUNCTION public.ac_requests_to_data_sync_access_control_self(int8, int8);

CREATE OR REPLACE FUNCTION public.ac_requests_to_data_sync_access_control_self(p_master_table bigint, p_in_record_id bigint)
 RETURNS void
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
    -- RESOLVE AND VALIDATE MASTER TABLE
    ------------------------------------------------------------------
    SELECT mt.in_record_id
    INTO v_table_id
    FROM public.master_table AS mt
    WHERE mt.in_record_id = p_master_table;

    IF v_table_id IS NULL THEN
        RAISE EXCEPTION
            'Invalid master_table ID: %',
            p_master_table;
    END IF;

    ------------------------------------------------------------------
    -- SAFETY
    ------------------------------------------------------------------
    IF p_in_record_id IS NULL THEN
        RETURN;
    END IF;


    IF v_logs THEN
        RAISE NOTICE
            '[ac_self_update_master_access] START table_id=% record_id=%',
            v_table_id,
            p_in_record_id;
    END IF;

    ------------------------------------------------------------------
    -- USERS ACL: DIRECT
    ------------------------------------------------------------------
    v_users_direct_json :=
        COALESCE(
            public.ac_users_direct(
                v_table_id,
                p_in_record_id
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
                p_in_record_id,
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
                p_in_record_id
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
                p_in_record_id,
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
            '[ac_self_update_master_access] users=%',
            v_users_json;

        RAISE NOTICE
            '[ac_self_update_master_access] requests=%',
            v_requests_json;

        RAISE NOTICE
            '[ac_self_update_master_access] uuid=%',
            v_uuid_json;
    END IF;

    ------------------------------------------------------------------
    -- PERSIST ACCESS CONTROL
    ------------------------------------------------------------------
    SELECT
        t.users_changed,
        t.requests_changed
    INTO
        v_users_changed,
        v_requests_changed
    FROM public.ac_update_master_key(
        v_table_id,
        p_in_record_id,
        v_users_json,
        v_requests_json,
        v_uuid_json
    ) AS t;

    IF v_logs THEN
        RAISE NOTICE
            '[ac_self_update_master_access] COMPLETE users_changed=% requests_changed=%',
            COALESCE(v_users_changed, false),
            COALESCE(v_requests_changed, false);
    END IF;

    RETURN;
END;
$function$
;
