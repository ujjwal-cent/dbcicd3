-- DROP FUNCTION public.master_node_001_apply_unique_constraint();

CREATE OR REPLACE FUNCTION public.master_node_001_apply_unique_constraint()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    v_old_schema_name       text;
    v_old_table_api_name    text;

    v_schema_name           text;
    v_table_api_name        text;

    v_constraint_name       text;
    v_sql                   text;

    v_old_is_unique         boolean;
    v_new_is_unique         boolean;
BEGIN


    -----------------------------------------------------------------
    -- Bypass physical UNIQUE constraint automation during import
    -----------------------------------------------------------------

    IF COALESCE( current_setting('app.skip_dynamic_node_creation', true), 'false' ) = 'true'
    THEN
        RETURN NEW;
    END IF;


    /*
     * Normalize NULL checkbox values to false.
     */
    v_old_is_unique := COALESCE(OLD.is_unique::boolean, false);
    v_new_is_unique := COALESCE(NEW.is_unique::boolean, false);

    /*
     * Resolve NEW physical table.
     */
    SELECT
        mt."schema",
        mt.table_api_name
    INTO
        v_schema_name,
        v_table_api_name
    FROM public.master_table mt
    WHERE mt.in_record_id = NEW.ref_master_table_in_record_id;

    IF v_schema_name IS NULL
       OR v_table_api_name IS NULL
    THEN
        RAISE EXCEPTION
            'Unable to resolve physical table for master_node %.',
            NEW.in_record_id;
    END IF;

    /*
     * Drop the OLD generated UNIQUE constraint when required.
     */
    IF TG_OP = 'UPDATE'
       AND (
            OLD.ref_master_table_in_record_id IS DISTINCT FROM
                NEW.ref_master_table_in_record_id
            OR OLD.node_api_name IS DISTINCT FROM
                NEW.node_api_name
            OR v_old_is_unique IS DISTINCT FROM
                v_new_is_unique
       )
    THEN
        SELECT
            mt."schema",
            mt.table_api_name
        INTO
            v_old_schema_name,
            v_old_table_api_name
        FROM public.master_table mt
        WHERE mt.in_record_id = OLD.ref_master_table_in_record_id;

        IF v_old_schema_name IS NOT NULL
           AND v_old_table_api_name IS NOT NULL
        THEN
            v_constraint_name := format(
                'uq_%s_%s',
                v_old_table_api_name,
                OLD.node_api_name
            );

            v_sql := format(
                'ALTER TABLE %I.%I DROP CONSTRAINT IF EXISTS %I',
                v_old_schema_name,
                v_old_table_api_name,
                v_constraint_name
            );

            EXECUTE v_sql;
        END IF;
    END IF;

    /*
     * If uniqueness is disabled, stop after dropping the old constraint.
     */
    IF v_new_is_unique = false THEN
        RETURN NEW;
    END IF;

    /*
     * Build deterministic constraint name for NEW metadata.
     */
    v_constraint_name := format(
        'uq_%s_%s',
        v_table_api_name,
        NEW.node_api_name
    );

    /*
     * Apply UNIQUE constraint to the physical column.
     */
    v_sql := format(
        'ALTER TABLE %I.%I ADD CONSTRAINT %I UNIQUE (%I)',
        v_schema_name,
        v_table_api_name,
        v_constraint_name,
        NEW.node_api_name
    );

    BEGIN
        EXECUTE v_sql;

    EXCEPTION
        WHEN duplicate_object THEN
            /*
             * Constraint already exists.
             */
            NULL;

        WHEN unique_violation THEN
            RAISE EXCEPTION
                'Cannot enable is_unique for %.%. Column %. Existing records contain duplicate values.',
                v_schema_name,
                v_table_api_name,
                NEW.node_api_name
                USING ERRCODE = '23514';
    END;

    RETURN NEW;
END;
$function$
;
