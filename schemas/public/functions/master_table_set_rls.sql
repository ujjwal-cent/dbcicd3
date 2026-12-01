-- DROP FUNCTION public.master_table_set_rls(int8, bool, bool);

CREATE OR REPLACE FUNCTION public.master_table_set_rls(p_master_table_id bigint, p_enable boolean, p_force boolean DEFAULT true)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_schema text;
    v_table  text;
BEGIN

    ----------------------------------------------------------
    -- Resolve metadata
    ----------------------------------------------------------
    SELECT schema, table_api_name
    INTO v_schema, v_table
    FROM public.master_table
    WHERE in_record_id = p_master_table_id;

    IF v_schema IS NULL THEN
        RAISE EXCEPTION
        'master_table id % not found',
        p_master_table_id;
    END IF;

    ----------------------------------------------------------
    -- ENABLE RLS
    ----------------------------------------------------------
    IF p_enable THEN

        EXECUTE format(
            'ALTER TABLE %I.%I ENABLE ROW LEVEL SECURITY',
            v_schema,
            v_table
        );

        ------------------------------------------------------
        -- FORCE RLS (optional)
        ------------------------------------------------------
        IF p_force THEN
            EXECUTE format(
                'ALTER TABLE %I.%I FORCE ROW LEVEL SECURITY',
                v_schema,
                v_table
            );
        ELSE
            EXECUTE format(
                'ALTER TABLE %I.%I NO FORCE ROW LEVEL SECURITY',
                v_schema,
                v_table
            );
        END IF;

    ----------------------------------------------------------
    -- DISABLE RLS
    ----------------------------------------------------------
    ELSE

        EXECUTE format(
            'ALTER TABLE %I.%I NO FORCE ROW LEVEL SECURITY',
            v_schema,
            v_table
        );

        EXECUTE format(
            'ALTER TABLE %I.%I DISABLE ROW LEVEL SECURITY',
            v_schema,
            v_table
        );

    END IF;

END;
$function$
;
