-- DROP FUNCTION public.global_set_modified_fields();

CREATE OR REPLACE FUNCTION public.global_set_modified_fields()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE

    ------------------------------------------------------------------
    -- Application user
    ------------------------------------------------------------------

    v_user_uuid uuid;


    ------------------------------------------------------------------
    -- Record snapshots
    ------------------------------------------------------------------

    v_new jsonb := TO_JSONB(NEW);
    v_old jsonb := TO_JSONB(OLD);


    ------------------------------------------------------------------
    -- Explicitly excluded ACL columns
    ------------------------------------------------------------------

    v_acl_columns constant text[] := ARRAY[
        'in_ref_master_user_uuid',
        'in_ref_master_users_role_id',
        'in_ref_master_request_id',
        'in_ref_master_users_id'
    ];


    ------------------------------------------------------------------
    -- Dynamically discovered generated columns
    ------------------------------------------------------------------

    v_gen_columns text[];

    v_excluded_columns text[];


BEGIN

    ------------------------------------------------------------------
    -- 1. Identify all columns beginning with gen_
    ------------------------------------------------------------------

    v_gen_columns := ARRAY(
        SELECT column_name
        FROM JSONB_OBJECT_KEYS(v_new) AS k(column_name)
        WHERE LEFT(column_name, 4) = 'gen_'
    );


    ------------------------------------------------------------------
    -- 2. Combine all excluded columns
    ------------------------------------------------------------------

    v_excluded_columns :=
        v_acl_columns || v_gen_columns;


    ------------------------------------------------------------------
    -- 3. Skip audit updates when only excluded columns change
    ------------------------------------------------------------------

    IF (
        v_new - v_excluded_columns
    ) IS NOT DISTINCT FROM (
        v_old - v_excluded_columns
    )
    THEN

        RETURN NEW;

    END IF;


    ------------------------------------------------------------------
    -- 4. Retrieve application user UUID
    ------------------------------------------------------------------

    v_user_uuid :=
        NULLIF(
            BTRIM(
                CURRENT_SETTING(
                    'app.current_user_id',
                    true
                )
            ),
            ''
        )::uuid;


    ------------------------------------------------------------------
    -- 5. Set modified timestamp
    ------------------------------------------------------------------

    IF v_new ? 'in_modified_time' THEN

        NEW.in_modified_time := CURRENT_TIMESTAMP;

    END IF;


    ------------------------------------------------------------------
    -- 6. Set modified user UUID
    ------------------------------------------------------------------

    IF v_new ? 'in_ref_modified_user_uuid' THEN

        NEW.in_ref_modified_user_uuid :=
            COALESCE(
                v_user_uuid,
                NEW.in_ref_modified_user_uuid
            );

    END IF;


    ------------------------------------------------------------------
    -- 7. Return updated record
    ------------------------------------------------------------------

    RETURN NEW;

END;
$function$
;
