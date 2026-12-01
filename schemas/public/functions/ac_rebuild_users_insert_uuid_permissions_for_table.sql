-- DROP FUNCTION public.ac_rebuild_users_insert_uuid_permissions_for_table(int8);

CREATE OR REPLACE FUNCTION public.ac_rebuild_users_insert_uuid_permissions_for_table(p_master_table_id bigint)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_uuid_array jsonb;
    v_final jsonb;
BEGIN

    ------------------------------------------------------------------
    -- Build UNION of users from:
    --
    -- 1. insert_master_users_id_permissions
    --    {"Insert": [490, 586]}
    --
    -- 2. Owners of requests in:
    --    insert_master_request_id_permissions
    --    {"Insert": [23796, 23799, ...]}
    --
    -- Final result:
    -- {"Insert": ["uuid-1", "uuid-2", ...]}
    ------------------------------------------------------------------

    SELECT
        jsonb_agg(
            user_id
            ORDER BY user_record_id
        )
    INTO v_uuid_array
    FROM (
        
        ------------------------------------------------------------------
        -- SOURCE 1:
        -- Explicit user INSERT permissions
        ------------------------------------------------------------------
        SELECT DISTINCT
            u.in_record_id AS user_record_id,
            u.user_id::text AS user_id
        FROM public.master_table mt

        CROSS JOIN LATERAL jsonb_array_elements(
            COALESCE(
                mt.insert_master_users_id_permissions -> 'Insert',
                '[]'::jsonb
            )
        ) AS p(user_id)

        JOIN public.users u
            ON u.in_record_id =
               (p.user_id #>> '{}')::bigint

        WHERE mt.in_record_id = p_master_table_id


        UNION


        ------------------------------------------------------------------
        -- SOURCE 2:
        -- Request owners
        --
        -- insert_master_request_id_permissions
        -- contains requests.in_record_id
        ------------------------------------------------------------------
        SELECT DISTINCT
            u1.in_record_id AS user_record_id,
            u1.user_id::text AS user_id
        FROM public.master_table mt

        CROSS JOIN LATERAL jsonb_array_elements(
            COALESCE(
                mt.insert_master_request_id_permissions -> 'Insert',
                '[]'::jsonb
            )
        ) AS p(request_id)

        JOIN public.requests r1
            ON r1.in_record_id =
               (p.request_id #>> '{}')::bigint

        JOIN public.users u1
            ON r1.ref_users_in_record_id_owner =
               u1.in_record_id

        WHERE mt.in_record_id = p_master_table_id
          AND r1.ref_users_in_record_id_owner IS NOT NULL

    ) combined_users;


    ------------------------------------------------------------------
    -- No users
    ------------------------------------------------------------------

    IF v_uuid_array IS NULL THEN

        v_final := '{}'::jsonb;

    ELSE

        v_final := jsonb_build_object(
            'Insert',
            v_uuid_array
        );

    END IF;


    ------------------------------------------------------------------
    -- Write ONLY to UUID permission column
    ------------------------------------------------------------------

    UPDATE public.master_table mt

    SET insert_master_users_uuid_permissions = v_final

    WHERE mt.in_record_id = p_master_table_id

      AND mt.insert_master_users_uuid_permissions
          IS DISTINCT FROM v_final;


END;
$function$
;
