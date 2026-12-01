-- DROP PROCEDURE public.ac_sync_access_control_per_table(int8, int8);

CREATE OR REPLACE PROCEDURE public.ac_sync_access_control_per_table(IN p_master_table_id bigint, IN p_start_in_record_id bigint DEFAULT 0)
 LANGUAGE plpgsql
AS $procedure$
DECLARE
    -------------------------------------------------------------------------
    -- Master table metadata
    -------------------------------------------------------------------------
    v_table_api_name        text;

    -------------------------------------------------------------------------
    -- Dynamic record
    -------------------------------------------------------------------------
    v_record                record;
    v_sql                   text;

    -------------------------------------------------------------------------
    -- Counters
    -------------------------------------------------------------------------
    v_count                 bigint := 0;
    v_failed_count          bigint := 0;

    -------------------------------------------------------------------------
    -- Overall table timing
    -------------------------------------------------------------------------
    v_table_start_time      timestamptz;
    v_table_end_time        timestamptz;
    v_table_elapsed         interval;

    -------------------------------------------------------------------------
    -- Per-record timing
    -------------------------------------------------------------------------
    v_previous_record_time  timestamptz;
    v_current_record_time   timestamptz;
    v_record_elapsed        interval;

    -------------------------------------------------------------------------
    -- Cumulative timing from start of this master table
    -------------------------------------------------------------------------
    v_cumulative_elapsed    interval;

BEGIN

    -------------------------------------------------------------------------
    -- Start timing
    -------------------------------------------------------------------------
    v_table_start_time := clock_timestamp();
    v_previous_record_time := v_table_start_time;

    -------------------------------------------------------------------------
    -- Validate master table
    -------------------------------------------------------------------------
    SELECT mt.table_api_name
      INTO v_table_api_name
      FROM public.master_table mt
     WHERE mt.in_record_id = p_master_table_id;

    IF NOT FOUND THEN

        RAISE EXCEPTION
            'Master table not found | master_table_id=%',
            p_master_table_id;

    END IF;

    IF v_table_api_name IS NULL
       OR btrim(v_table_api_name) = '' THEN

        RAISE EXCEPTION
            'Invalid table_api_name | master_table_id=%',
            p_master_table_id;

    END IF;

    -------------------------------------------------------------------------
    -- Start log
    -------------------------------------------------------------------------
    RAISE NOTICE
        '============================================================';

    RAISE NOTICE
        'ACL TABLE SYNC STARTED | master_table_id=% | table=% | start_record_id=% | timestamp=%',
        p_master_table_id,
        v_table_api_name,
        p_start_in_record_id,
        to_char(
            v_table_start_time,
            'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
        );

    RAISE NOTICE
        '============================================================';

    -------------------------------------------------------------------------
    -- Dynamic SQL
    --
    -- table_api_name comes from master_table and is safely quoted with %I.
    -------------------------------------------------------------------------
    v_sql := format(
        $f$
            SELECT
                t.in_ref_master_table,
                t.in_record_id
            FROM public.%I AS t
            WHERE t.in_record_id >= $1
            ORDER BY t.in_record_id
        $f$,
        v_table_api_name
    );

    -------------------------------------------------------------------------
    -- Process every record
    -------------------------------------------------------------------------
    FOR v_record IN
        EXECUTE v_sql
        USING p_start_in_record_id
    LOOP

        BEGIN

            -----------------------------------------------------------------
            -- Execute ACL synchronization
            -----------------------------------------------------------------
            PERFORM public.ac_self_child_update_master_access_wrapper(
                v_record.in_ref_master_table,
                v_record.in_record_id
            );

            -----------------------------------------------------------------
            -- Record completed successfully
            -----------------------------------------------------------------
            v_current_record_time := clock_timestamp();

            v_record_elapsed :=
                v_current_record_time - v_previous_record_time;

            v_cumulative_elapsed :=
                v_current_record_time - v_table_start_time;

            v_count := v_count + 1;

            -----------------------------------------------------------------
            -- Per-record production log
            -----------------------------------------------------------------
            RAISE NOTICE
                'PROCESSED | row=% | record_id=% | table=% | timestamp=% | time_since_previous=% | cumulative_time=%',
                v_count,
                v_record.in_record_id,
                v_table_api_name,
                to_char(
                    v_current_record_time,
                    'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
                ),
                v_record_elapsed,
                v_cumulative_elapsed;

            -----------------------------------------------------------------
            -- Current record becomes baseline for next record
            -----------------------------------------------------------------
            v_previous_record_time := v_current_record_time;

        EXCEPTION
            WHEN OTHERS THEN

                -----------------------------------------------------------------
                -- Capture failure timing
                -----------------------------------------------------------------
                v_current_record_time := clock_timestamp();

                v_record_elapsed :=
                    v_current_record_time - v_previous_record_time;

                v_cumulative_elapsed :=
                    v_current_record_time - v_table_start_time;

                v_failed_count := v_failed_count + 1;

                -----------------------------------------------------------------
                -- Do NOT increment successful count
                -----------------------------------------------------------------

                RAISE NOTICE
                    'FAILED | row=% | record_id=% | table=% | timestamp=% | time_since_previous=% | cumulative_time=% | error=%',
                    v_count + v_failed_count,
                    v_record.in_record_id,
                    v_table_api_name,
                    to_char(
                        v_current_record_time,
                        'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
                    ),
                    v_record_elapsed,
                    v_cumulative_elapsed,
                    SQLERRM;

                -----------------------------------------------------------------
                -- Error becomes timing baseline for next record
                -----------------------------------------------------------------
                v_previous_record_time := v_current_record_time;

        END;

    END LOOP;

    -------------------------------------------------------------------------
    -- Final timing
    -------------------------------------------------------------------------
    v_table_end_time := clock_timestamp();

    v_table_elapsed :=
        v_table_end_time - v_table_start_time;

    -------------------------------------------------------------------------
    -- Final summary
    -------------------------------------------------------------------------
    RAISE NOTICE
        '============================================================';

    RAISE NOTICE
        'ACL TABLE SYNC COMPLETED | master_table_id=% | table=%',
        p_master_table_id,
        v_table_api_name;

    RAISE NOTICE
        'TOTAL PROCESSED=% | TOTAL FAILED=% | END_TIMESTAMP=% | TOTAL_TIME=%',
        v_count,
        v_failed_count,
        to_char(
            v_table_end_time,
            'YYYY-MM-DD HH24:MI:SS.MS TZH:TZM'
        ),
        v_table_elapsed;

    RAISE NOTICE
        '============================================================';

END;
$procedure$
;
