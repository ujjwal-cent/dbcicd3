-- DROP FUNCTION public.ac_build_uuid(jsonb, jsonb, int8, uuid);

CREATE OR REPLACE FUNCTION public.ac_build_uuid(p_users_json jsonb, p_requests_json jsonb, p_current_user_record_id bigint DEFAULT NULL::bigint, p_current_user_uuid uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_logs boolean :=
        COALESCE(
            NULLIF(
                current_setting('admin.acl_logs', true),
                ''
            ),
            'false'
        )::boolean;

    v_result jsonb := '{}'::jsonb;
BEGIN
    ------------------------------------------------------------------
    -- LOG INPUT
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ac_build_uuid] START users_json=% requests_json=% current_record_id=% current_uuid=%',
            COALESCE(p_users_json::text, 'NULL'),
            COALESCE(p_requests_json::text, 'NULL'),
            p_current_user_record_id,
            p_current_user_uuid;
    END IF;


    ------------------------------------------------------------------
    -- BUILD UUID JSON
    ------------------------------------------------------------------
    SELECT COALESCE(
        jsonb_object_agg(perm, uuid_list),
        '{}'::jsonb
    )
    INTO v_result
    FROM (
        SELECT
            perm,
            jsonb_agg(
                DISTINCT user_id
                ORDER BY user_id
            ) AS uuid_list
        FROM (
            ------------------------------------------------------------------
            -- USERS ACL: RECORD ID -> USER UUID
            ------------------------------------------------------------------
            SELECT
                users_acl.perm,

                COALESCE(
                    /*
                     * BEFORE INSERT CASE:
                     * The current NEW row is not yet visible in public.users.
                     */
                    CASE
                        WHEN users_acl.record_id = p_current_user_record_id
                        THEN p_current_user_uuid
                    END,

                    /*
                     * Existing users are resolved normally.
                     */
                    existing_user.user_id
                ) AS user_id

            FROM (
                SELECT
                    acl_entry.key AS perm,
                    acl_record.value_id::bigint AS record_id
                FROM jsonb_each(
                    COALESCE(p_users_json, '{}'::jsonb)
                ) AS acl_entry
                CROSS JOIN LATERAL jsonb_array_elements_text(
                    acl_entry.value
                ) AS acl_record(value_id)
            ) AS users_acl

            LEFT JOIN public.users AS existing_user
                ON existing_user.in_record_id = users_acl.record_id

            WHERE
                /*
                 * Keep the current NEW user when its UUID was supplied.
                 */
                (
                    users_acl.record_id = p_current_user_record_id
                    AND p_current_user_uuid IS NOT NULL
                )

                OR

                /*
                 * Keep normal existing users.
                 */
                existing_user.user_id IS NOT NULL


            UNION ALL


            ------------------------------------------------------------------
            -- REQUEST ACL: REQUEST ID -> REQUEST OWNER -> USER UUID
            ------------------------------------------------------------------
            SELECT
                request_acl.perm,
                request_owner.user_id

            FROM (
                SELECT
                    acl_entry.key AS perm,
                    request_record.value_id::bigint AS request_id
                FROM jsonb_each(
                    COALESCE(p_requests_json, '{}'::jsonb)
                ) AS acl_entry
                CROSS JOIN LATERAL jsonb_array_elements_text(
                    acl_entry.value
                ) AS request_record(value_id)
            ) AS request_acl

            JOIN public.requests AS request_row
                ON request_row.in_record_id = request_acl.request_id

            JOIN public.users AS request_owner
                ON request_owner.in_record_id = request_row.owner

            WHERE request_owner.user_id IS NOT NULL
        ) AS combined

        WHERE user_id IS NOT NULL
        GROUP BY perm
    ) AS final;


    ------------------------------------------------------------------
    -- LOG RESULT
    ------------------------------------------------------------------
    IF v_logs THEN
        RAISE NOTICE
            '[ac_build_uuid] RESULT=%',
            v_result;
    END IF;


    ------------------------------------------------------------------
    -- RETURN
    ------------------------------------------------------------------
    RETURN v_result;
END;
$function$
;
