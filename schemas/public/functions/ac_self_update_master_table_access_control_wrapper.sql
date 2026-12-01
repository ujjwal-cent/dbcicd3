-- DROP FUNCTION public.ac_self_update_master_table_access_control_wrapper(record);

CREATE OR REPLACE FUNCTION public.ac_self_update_master_table_access_control_wrapper(p_row record)
 RETURNS TABLE(users_id_json jsonb, users_uuid_json jsonb, request_id_json jsonb)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET row_security TO 'off'
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_row_json jsonb;

    v_table_id bigint;
    v_key_id   bigint;

    v_logs boolean :=  COALESCE( NULLIF(current_setting('admin.acl_logs', true), ''), 'false' )::boolean;

    v_current_user_uuid uuid;

    v_users_direct     jsonb := '{}'::jsonb;
    v_users_inherit    jsonb := '{}'::jsonb;
    v_users_json       jsonb := '{}'::jsonb;

    v_requests_direct  jsonb := '{}'::jsonb;
    v_requests_inherit jsonb := '{}'::jsonb;
    v_requests_json    jsonb := '{}'::jsonb;

    v_uuid_json        jsonb := '{}'::jsonb;
BEGIN
    ------------------------------------------------------------------
    -- DEBUG
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ACL WRAPPER] START row=%',
            p_row;
    END IF;

    ------------------------------------------------------------------
    -- SAFETY CHECK
    ------------------------------------------------------------------
    IF p_row IS NULL THEN
        RETURN QUERY
        SELECT
            '{}'::jsonb,
            '{}'::jsonb,
            '{}'::jsonb;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- SAFE RECORD ACCESS
    ------------------------------------------------------------------
    v_row_json := to_jsonb(p_row);

    v_table_id :=
        NULLIF(
            v_row_json ->> 'in_ref_master_table',
            ''
        )::bigint;

    v_key_id :=
        NULLIF(
            v_row_json ->> 'in_record_id',
            ''
        )::bigint;


    v_current_user_uuid :=
        NULLIF(
            v_row_json ->> 'user_id',
            ''
        )::uuid;

    ------------------------------------------------------------------
    -- LOG INPUT VALUES
    ------------------------------------------------------------------

    IF v_logs THEN
        RAISE NOTICE
            '[ACL WRAPPER] table_id=% key_id=% current_user_uuid=%',
            v_table_id,
            v_key_id,
            v_current_user_uuid;
    END IF;

    ------------------------------------------------------------------
    -- REQUIRED VALUES
    ------------------------------------------------------------------
    IF v_table_id IS NULL
       OR v_key_id IS NULL
    THEN
        RETURN QUERY
        SELECT
            '{}'::jsonb,
            '{}'::jsonb,
            '{}'::jsonb;

        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- USERS ACL
    ------------------------------------------------------------------
    v_users_direct :=
        public.ac_users_direct(
            v_table_id,
            v_key_id
        );

    v_users_inherit :=
        public.ac_users_bottom_up(
            NULL,
            NULL,
            p_row
        );

    v_users_json :=
        public.ac_merge_direct_bottom_up_json(
            COALESCE(v_users_direct, '{}'::jsonb),
            COALESCE(v_users_inherit, '{}'::jsonb)
        );

    ------------------------------------------------------------------
    -- LOG USERS ACL
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ACL WRAPPER] users_direct=% users_inherit=% users_json=%',
            v_users_direct,
            v_users_inherit,
            v_users_json;
    END IF;

    ------------------------------------------------------------------
    -- REQUEST ACL
    ------------------------------------------------------------------
    v_requests_direct :=
        public.ac_requests_direct(
            v_table_id,
            v_key_id
        );

    v_requests_inherit :=
        public.ac_requests_bottom_up(
            NULL,
            NULL,
            p_row
        );

    v_requests_json :=
        public.ac_merge_direct_bottom_up_json(
            COALESCE(v_requests_direct, '{}'::jsonb),
            COALESCE(v_requests_inherit, '{}'::jsonb)
        );

    ------------------------------------------------------------------
    -- LOG REQUEST ACL
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ACL WRAPPER] requests_direct=% requests_inherit=% requests_json=%',
            v_requests_direct,
            v_requests_inherit,
            v_requests_json;
    END IF;

    ------------------------------------------------------------------
    -- UUID ACL
    ------------------------------------------------------------------

    v_uuid_json :=
        public.ac_build_uuid(
            COALESCE(v_users_json, '{}'::jsonb),
            COALESCE(v_requests_json, '{}'::jsonb),
            v_key_id,
            v_current_user_uuid
        );

    ------------------------------------------------------------------
    -- LOG UUID ACL
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ACL WRAPPER] uuid_json=%',
            v_uuid_json;
    END IF;

    ------------------------------------------------------------------
    -- RETURN
    ------------------------------------------------------------------
    RETURN QUERY
    SELECT
        COALESCE(v_users_json, '{}')::jsonb,
        COALESCE(v_uuid_json, '{}')::jsonb,
        COALESCE(v_requests_json, '{}')::jsonb;
END;
$function$
;
