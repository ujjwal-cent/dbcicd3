-- DROP PROCEDURE public.fix_master_table_access_control();

CREATE OR REPLACE PROCEDURE public.fix_master_table_access_control()
 LANGUAGE plpgsql
AS $procedure$
DECLARE
    r RECORD;

    v_start_time  timestamptz;
    v_end_time    timestamptz;
    v_elapsed     interval;

    v_total_start timestamptz := clock_timestamp();
    v_total_end   timestamptz;
BEGIN

    RAISE NOTICE
        '============================================================';

    RAISE NOTICE
        'ACL FIX STARTED | timestamp=%',
        to_char(
            clock_timestamp(),
            'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
        );

    RAISE NOTICE
        '============================================================';

    FOR r IN
        SELECT DISTINCT
            ref_master_table_in_record_id_to AS master_table_id
        FROM (
            SELECT ref_master_table_in_record_id_to
            FROM public.master_table_access_control_services_sku
            WHERE ref_master_table_in_record_id_to IS NOT NULL

            UNION

            SELECT ref_master_table_in_record_id_to
            FROM public.master_table_access_control_users
            WHERE ref_master_table_in_record_id_to IS NOT NULL
        ) x
        ORDER BY ref_master_table_in_record_id_to
    LOOP

        v_start_time := clock_timestamp();

        RAISE NOTICE
            '------------------------------------------------------------';

        RAISE NOTICE
            'START | master_table_id=% | timestamp=%',
            r.master_table_id,
            to_char(
                v_start_time,
                'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
            );

        CALL public.ac_sync_access_control_per_table(
            r.master_table_id,
            0
        );

        v_end_time := clock_timestamp();
        v_elapsed := v_end_time - v_start_time;

        RAISE NOTICE
            'COMPLETED | master_table_id=% | timestamp=% | time_taken=%',
            r.master_table_id,
            to_char(
                v_end_time,
                'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
            ),
            v_elapsed;

    END LOOP;

    v_total_end := clock_timestamp();

    RAISE NOTICE
        '============================================================';

    RAISE NOTICE
        'ACL FIX COMPLETED | timestamp=% | TOTAL TIME=%',
        to_char(
            v_total_end,
            'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
        ),
        v_total_end - v_total_start;

    RAISE NOTICE
        '============================================================';

END;
$procedure$
;
