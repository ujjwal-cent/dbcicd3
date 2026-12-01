-- DROP FUNCTION public.master_table_rebuild_child_access_control_trigger(int8, bool);

CREATE OR REPLACE FUNCTION public.master_table_rebuild_child_access_control_trigger(p_master_table_id bigint, p_enable boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_schema            text;
    v_table             text;
    v_table_reg         regclass;
    v_table_oid         oid;
    v_has_child_columns boolean;
    v_lock_key          bigint;
BEGIN

    ------------------------------------------------------------------
    -- Skip system writes
    ------------------------------------------------------------------
    IF current_setting('app.system_write', true) = 'true' THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Resolve table metadata
    ------------------------------------------------------------------
    SELECT
        mt.table_api_name,
        COALESCE(mt.schema, 'public')
    INTO
        v_table,
        v_schema
    FROM public.master_table mt
    WHERE mt.in_record_id = p_master_table_id;

    IF v_table IS NULL THEN
        RAISE EXCEPTION
            'Master table % not found',
            p_master_table_id;
    END IF;

    ------------------------------------------------------------------
    -- Resolve relation
    ------------------------------------------------------------------
    SELECT to_regclass(
        format('%I.%I', v_schema, v_table)
    )
    INTO v_table_reg;

    IF v_table_reg IS NULL THEN
        RAISE EXCEPTION
            'Table %.% does not exist',
            v_schema,
            v_table;
    END IF;

    v_table_oid := v_table_reg::oid;

    ------------------------------------------------------------------
    -- Advisory lock
    ------------------------------------------------------------------
    v_lock_key := hashtext(
        v_schema || '.' || v_table || '.child_acl'
    );

    PERFORM pg_advisory_xact_lock(v_lock_key);

    ------------------------------------------------------------------
    -- Validate CHILD ACL columns exist
    ------------------------------------------------------------------
    SELECT EXISTS (
        SELECT 1
        FROM pg_attribute a
        WHERE a.attrelid = v_table_oid
          AND a.attnum > 0
          AND NOT a.attisdropped
          AND a.attname IN (
              'in_ref_master_request_id',
              'in_ref_master_users_id',
              'in_ref_master_users_role_id'
          )
    )
    INTO v_has_child_columns;

    ------------------------------------------------------------------
    -- Drop existing trigger
    ------------------------------------------------------------------
    EXECUTE format(
        'DROP TRIGGER IF EXISTS
            tgr_9_1_child_master_access_control
         ON %I.%I',
        v_schema,
        v_table
    );

    ------------------------------------------------------------------
    -- Exit if disabled
    ------------------------------------------------------------------
    IF NOT p_enable THEN
        RETURN;
    END IF;

    ------------------------------------------------------------------
    -- Create deferred constraint trigger
    ------------------------------------------------------------------
    IF v_has_child_columns THEN

        EXECUTE format(
            'CREATE CONSTRAINT TRIGGER
                tgr_9_1_child_master_access_control
             AFTER INSERT
                OR DELETE
                OR UPDATE
             ON %I.%I
             DEFERRABLE INITIALLY DEFERRED
             FOR EACH ROW
             EXECUTE FUNCTION
                public.global_tgr_child_master_table_access_control()',
            v_schema,
            v_table
        );

    END IF;

END;
$function$
;
