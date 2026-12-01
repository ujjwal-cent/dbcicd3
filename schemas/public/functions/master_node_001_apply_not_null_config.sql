-- DROP FUNCTION public.master_node_001_apply_not_null_config();

CREATE OR REPLACE FUNCTION public.master_node_001_apply_not_null_config()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
DECLARE
    v_schema_name       text;
    v_table_name        text;
    v_column_name       text;
    v_is_nullable       boolean;
    v_null_count        bigint;
BEGIN



    -----------------------------------------------------------------
    -- Bypass physical UNIQUE constraint automation during import
    -----------------------------------------------------------------

    IF COALESCE( current_setting('app.skip_dynamic_node_creation', true), 'false' ) = 'true'
    THEN
        RETURN NEW;
    END IF;


    /*
     * UPDATE:
     * Only process when is_mandatory actually changes.
     */
    IF TG_OP = 'UPDATE'
       AND NEW.is_mandatory IS NOT DISTINCT FROM OLD.is_mandatory
    THEN
        RETURN NEW;
    END IF;

    /*
     * Resolve the physical table from master_table.
     */
    SELECT
        mt."schema"::text,
        mt.table_api_name::text
    INTO
        v_schema_name,
        v_table_name
    FROM public.master_table mt
    WHERE mt.in_record_id = NEW.ref_master_table_in_record_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Cannot synchronize mandatory property for master_node %. '
            'Master table record % does not exist.',
            NEW.in_record_id,
            NEW.ref_master_table_in_record_id;
    END IF;

    /*
     * Physical column is node_api_name.
     */
    v_column_name := NEW.node_api_name::text;

    /*
     * Get current physical column nullability.
     */
    SELECT
        (c.is_nullable = 'YES')
    INTO
        v_is_nullable
    FROM information_schema.columns c
    WHERE c.table_schema = v_schema_name
      AND c.table_name   = v_table_name
      AND c.column_name  = v_column_name;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Cannot synchronize mandatory property for master_node %. '
            'Physical column %.% does not exist.',
            NEW.in_record_id,
            v_schema_name,
            v_column_name;
    END IF;

    /*
     * is_mandatory = TRUE
     * Physical column must be NOT NULL.
     */
    IF COALESCE(NEW.is_mandatory::boolean, false) THEN

        /*
         * Already NOT NULL — nothing to do.
         */
        IF NOT v_is_nullable THEN
            RETURN NEW;
        END IF;

        /*
         * Check for existing NULL values before SET NOT NULL.
         */
        EXECUTE format(
            'SELECT COUNT(*) FROM %I.%I WHERE %I IS NULL',
            v_schema_name,
            v_table_name,
            v_column_name
        )
        INTO v_null_count;

        IF v_null_count > 0 THEN
            RAISE EXCEPTION
                'Cannot make column %.% mandatory. '
                'Column "%" contains % NULL value(s). '
                'Populate these values before setting is_mandatory = true.',
                v_schema_name,
                v_table_name,
                v_column_name,
                v_null_count;
        END IF;

        /*
         * No NULL values — safely enforce NOT NULL.
         */
        EXECUTE format(
            'ALTER TABLE %I.%I ALTER COLUMN %I SET NOT NULL',
            v_schema_name,
            v_table_name,
            v_column_name
        );

    /*
     * is_mandatory = FALSE
     * Physical column must be nullable.
     */
    ELSE

        /*
         * Already nullable — nothing to do.
         */
        IF v_is_nullable THEN
            RETURN NEW;
        END IF;

        EXECUTE format(
            'ALTER TABLE %I.%I ALTER COLUMN %I DROP NOT NULL',
            v_schema_name,
            v_table_name,
            v_column_name
        );

    END IF;

    RETURN NEW;
END;
$function$
;
