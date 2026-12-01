-- DROP FUNCTION public.trg_master_node_cascade_masterkey();

CREATE OR REPLACE FUNCTION public.trg_master_node_cascade_masterkey()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_table_api text;
    v_trigger_name text;
    v_exists boolean;
BEGIN
    -- 1️⃣ Identify which form (master_table) this node is connected to
    SELECT mt.table_api_name
    INTO v_table_api
    FROM public.master_table mt
    WHERE mt.master_key = COALESCE(NEW.ref_master_table_in_record_id_connected, OLD.ref_master_table_in_record_id_connected);

    -- 2️⃣ Skip if no linked table
    IF v_table_api IS NULL THEN
        RAISE NOTICE 'ℹ️ No linked form table found for master_node change.';
        RETURN NULL;
    END IF;

    -- 3️⃣ Skip for system tables (safety)
    IF v_table_api IN ('master_table', 'master_node', 'master_key', 'data_logs', 'json_logs', 'security_events') THEN
        RAISE NOTICE '🚫 Skipping system table % for master_key trigger attachment.', v_table_api;
        RETURN NULL;
    END IF;

    -- 4️⃣ Check if masterkey trigger already exists
    SELECT EXISTS (
        SELECT 1
        FROM pg_trigger
        WHERE tgrelid = format('public.%I', v_table_api)::regclass
          AND tgname = format('trg_set_masterkey_%s', v_table_api)
    ) INTO v_exists;

    -- 5️⃣ If trigger missing, auto-attach
    IF NOT v_exists THEN
        BEGIN
            PERFORM public.fn_attach_masterkey_trigger(v_table_api);
            RAISE NOTICE '✅ Auto-attached master key trigger for new form "%".', v_table_api;
        EXCEPTION WHEN OTHERS THEN
            RAISE WARNING '⚠️ Failed to attach master key trigger for "%": %', v_table_api, SQLERRM;
        END;
    END IF;

    -- 6️⃣ Cascade regeneration of all keys if nodes changed
    BEGIN
        PERFORM public.regenerate_all_master_keys(v_table_api);
        RAISE NOTICE '🔄 Regenerated all master keys for table "%".', v_table_api;
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING '⚠️ Failed to regenerate master keys for "%": %', v_table_api, SQLERRM;
    END;

    RETURN NULL;
END;
$function$
;
