-- DROP FUNCTION public.automation_attach_global_triggers(text);

CREATE OR REPLACE FUNCTION public.automation_attach_global_triggers(_table_name text)
 RETURNS void
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_table text := lower(trim(_table_name));
    v_sql text;
BEGIN
    ----------------------------------------------------------------
    -- 1️ Validate table exists
    ----------------------------------------------------------------
    IF v_table IS NULL OR v_table = '' THEN
        RAISE EXCEPTION '❌ automation_attach_global_triggers: table name cannot be empty.';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM pg_class
        WHERE relname = v_table
        AND relnamespace = 'public'::regnamespace
    ) THEN
        RAISE EXCEPTION '❌ automation_attach_global_triggers: table "%" does not exist.', v_table;
    END IF;


    ----------------------------------------------------------------
    -- 1 tgr_1_1_prevent_user_write — prevent delete
    ----------------------------------------------------------------
    v_sql := format($sql$
        CREATE TRIGGER tgr_1_1_prevent_user_write
        BEFORE DELETE ON public.%1$I
        FOR EACH ROW EXECUTE FUNCTION public.global_prevent_user_write();
    $sql$, v_table);
    EXECUTE v_sql;


    ----------------------------------------------------------------
    -- 2 tgr_1_3_set_added_fields — added metadata
    ----------------------------------------------------------------
    v_sql := format($sql$
        CREATE TRIGGER tgr_1_3_set_added_fields
        BEFORE INSERT ON public.%1$I
        FOR EACH ROW EXECUTE FUNCTION public.global_set_added_fields();
    $sql$, v_table);
    EXECUTE v_sql;


    ----------------------------------------------------------------
    -- 4️ tgr_1_4_set_modified_fields — modified metadata
    ----------------------------------------------------------------
    v_sql := format($sql$
        CREATE TRIGGER tgr_1_4_set_modified_fields
        BEFORE UPDATE ON public.%1$I
        FOR EACH ROW EXECUTE FUNCTION public.global_set_modified_fields();
    $sql$, v_table);
    EXECUTE v_sql;

    ----------------------------------------------------------------
    -- 7️⃣ Success
    ----------------------------------------------------------------
    RAISE NOTICE '✅ Attached global triggers for table "%".', v_table;

EXCEPTION WHEN OTHERS THEN
    RAISE EXCEPTION '💥 Failed attaching global triggers for table "%": %',
        v_table, SQLERRM;

END;
$function$
;
