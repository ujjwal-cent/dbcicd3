-- DROP FUNCTION public.default_value_019_data_type_one_one_lookup(text, text, text, text);

CREATE OR REPLACE FUNCTION public.default_value_019_data_type_one_one_lookup(p_schema_name text, p_table_api_name text, p_node_api_name text, p_default_value text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
DECLARE
    /*
     * ================================================================
     * Physical target
     * ================================================================
     */

    v_relation_oid              oid;
    v_column_type_oid           oid;
    v_column_base_type_oid      oid;

    v_actual_data_type          text;
    v_base_data_type            text;


    /*
     * ================================================================
     * Default
     * ================================================================
     */

    v_default_record_id         bigint;
    v_default_expression        text;


    /*
     * ================================================================
     * Physical target
     *
     * ref_%:
     *     supplied schema/table/node
     *
     * inv_%:
     *     corresponding ref_% schema/table/node
     * ================================================================
     */

    v_target_schema_name        text;
    v_target_table_api_name     text;
    v_target_node_api_name      text;


    /*
     * ================================================================
     * Relationship metadata
     * ================================================================
     */

    v_current_node_id           bigint;
    v_resolved_node_id          bigint;

    v_inverse_node_id           bigint;


    /*
     * ================================================================
     * Recursion guard
     * ================================================================
     */

    v_skip_default_sync         boolean := false;


BEGIN

    /*
     * ================================================================
     * 0. Recursion guard
     * ================================================================
     *
     * When this function synchronizes the inverse master_node row,
     * UPDATE master_node fires the normal default-value trigger again.
     *
     * The nested invocation detects this transaction-local flag and
     * exits without performing another synchronization/DDL operation.
     *
     * The flag is transaction-local and is reset after the internal
     * UPDATE.
     * ================================================================
     */

    v_skip_default_sync :=
        COALESCE(
            pg_catalog.current_setting(
                'app.skip_one_one_lookup_default_sync',
                true
            ),
            'false'
        ) = 'true';


    IF v_skip_default_sync
    THEN
        RETURN;
    END IF;


    /*
     * ================================================================
     * 1. Validate node name
     * ================================================================
     */

    IF p_node_api_name IS NULL
    THEN
        RAISE EXCEPTION
            'One-One Lookup node_api_name cannot be NULL.'
        USING ERRCODE = '22004';
    END IF;


    IF p_node_api_name NOT LIKE 'ref\_%' ESCAPE '\'
       AND p_node_api_name NOT LIKE 'inv\_%' ESCAPE '\'
    THEN
        RAISE EXCEPTION
            'Invalid One-One Lookup node_api_name "%". '
            'Expected node_api_name beginning with "ref_" or "inv_".',
            p_node_api_name
        USING ERRCODE = '22023';
    END IF;


    /*
     * ================================================================
     * 2. Resolve target node
     * ================================================================
     *
     * ref_%:
     *     The current node is the physical node.
     *
     * inv_%:
     *     The current node is metadata-only.
     *
     *     Resolve:
     *
     *         inv node
     *             ↓
     *         ref_master_node_inverse_in_record_id
     *             ↓
     *         ref node
     *
     * Never derive the ref node name by string manipulation.
     * ================================================================
     */

    IF p_node_api_name LIKE 'ref\_%' ESCAPE '\'
    THEN

        /*
         * ------------------------------------------------------------
         * REF NODE
         * ------------------------------------------------------------
         */

        SELECT
            mn.in_record_id,
            mn.ref_master_node_inverse_in_record_id
        INTO STRICT
            v_current_node_id,
            v_inverse_node_id
        FROM public.master_node AS mn
        JOIN public.master_table AS mt
            ON mt.in_record_id =
               mn.ref_master_table_in_record_id
        WHERE mt.schema::text = p_schema_name
          AND mt.table_api_name::text = p_table_api_name
          AND mn.node_api_name::text = p_node_api_name
          AND mn.node_data_type = 'One-One Lookup';


        /*
         * The ref node itself is the physical target.
         */

        v_target_schema_name    := p_schema_name;
        v_target_table_api_name := p_table_api_name;
        v_target_node_api_name  := p_node_api_name;


        /*
         * The ref node must have an inverse node.
         */

        IF v_inverse_node_id IS NULL
        THEN
            RAISE EXCEPTION
                'One-One Lookup ref node %.%.% does not have '
                'ref_master_node_inverse_in_record_id configured.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23514';
        END IF;


    ELSIF p_node_api_name LIKE 'inv\_%' ESCAPE '\'
    THEN

        /*
         * ------------------------------------------------------------
         * INVERSE NODE
         * ------------------------------------------------------------
         *
         * inv_% is metadata-only.
         *
         * It does not have a physical column.
         * ------------------------------------------------------------
         */

        SELECT
            mn.in_record_id,
            mn.ref_master_node_inverse_in_record_id
        INTO STRICT
            v_current_node_id,
            v_resolved_node_id
        FROM public.master_node AS mn
        JOIN public.master_table AS mt
            ON mt.in_record_id =
               mn.ref_master_table_in_record_id
        WHERE mt.schema::text = p_schema_name
          AND mt.table_api_name::text = p_table_api_name
          AND mn.node_api_name::text = p_node_api_name
          AND mn.node_data_type = 'One-One Lookup';


        /*
         * v_resolved_node_id is the corresponding ref_% node.
         */

        IF v_resolved_node_id IS NULL
        THEN
            RAISE EXCEPTION
                'One-One Lookup inverse node %.%.% does not have '
                'ref_master_node_inverse_in_record_id configured.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '23514';
        END IF;


        /*
         * Resolve the actual ref_% physical node.
         */

        SELECT
            n2.in_record_id,
            n2.node_api_name::text,
            mt.schema::text,
            mt.table_api_name::text
        INTO STRICT
            v_resolved_node_id,
            v_target_node_api_name,
            v_target_schema_name,
            v_target_table_api_name
        FROM public.master_node AS n1
        JOIN public.master_node AS n2
            ON n1.in_record_id =
               n2.ref_master_node_inverse_in_record_id
        JOIN public.master_table AS mt
            ON mt.in_record_id =
               n2.ref_master_table_in_record_id
        WHERE n1.in_record_id = v_current_node_id
          AND n1.node_data_type = 'One-One Lookup'
          AND n1.node_api_name LIKE 'inv\_%' ESCAPE '\'
          AND n2.node_data_type = 'One-One Lookup'
          AND n2.node_api_name LIKE 'ref\_%' ESCAPE '\';


        /*
         * The resolved node must actually be ref_%.
         */

        IF v_target_node_api_name NOT LIKE 'ref\_%' ESCAPE '\'
        THEN
            RAISE EXCEPTION
                'Invalid One-One Lookup relationship for %.%.%. '
                'Resolved node "%" is not a ref_ node.',
                p_schema_name,
                p_table_api_name,
                p_node_api_name,
                v_target_node_api_name
            USING ERRCODE = '23514';
        END IF;


        /*
         * For an inverse node, its inverse is the physical ref node.
         */

        v_inverse_node_id := v_resolved_node_id;

    END IF;


    /*
     * ================================================================
     * 3. Resolve target physical table
     * ================================================================
     *
     * This always resolves the ref_% side.
     * ================================================================
     */

    SELECT c.oid
    INTO STRICT
        v_relation_oid
    FROM pg_catalog.pg_class AS c
    JOIN pg_catalog.pg_namespace AS n
        ON n.oid = c.relnamespace
    WHERE n.nspname = v_target_schema_name
      AND c.relname = v_target_table_api_name
      AND c.relkind IN ('r', 'p');


    /*
     * ================================================================
     * 4. Resolve target physical column
     * ================================================================
     */

    SELECT a.atttypid
    INTO STRICT
        v_column_type_oid
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = v_target_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 5. Get declared physical datatype
     * ================================================================
     *
     * Used for diagnostics only.
     *
     * Do NOT use format_type() for identity comparison.
     *
     * PostgreSQL can display:
     *
     *     record_id
     *
     * even though the actual type is:
     *
     *     public.record_id
     * ================================================================
     */

    SELECT
        pg_catalog.format_type(
            a.atttypid,
            a.atttypmod
        )
    INTO
        v_actual_data_type
    FROM pg_catalog.pg_attribute AS a
    WHERE a.attrelid = v_relation_oid
      AND a.attname = v_target_node_api_name
      AND a.attnum > 0
      AND NOT a.attisdropped;


    /*
     * ================================================================
     * 6. Resolve underlying/base datatype
     * ================================================================
     */

    SELECT
        CASE
            WHEN t.typtype = 'd'
            THEN pg_catalog.format_type(
                t.typbasetype,
                t.typtypmod
            )
            ELSE pg_catalog.format_type(
                t.oid,
                -1
            )
        END,

        CASE
            WHEN t.typtype = 'd'
            THEN t.typbasetype
            ELSE t.oid
        END

    INTO
        v_base_data_type,
        v_column_base_type_oid

    FROM pg_catalog.pg_type AS t
    WHERE t.oid = v_column_type_oid;


    /*
     * ================================================================
     * 7. Validate physical datatype
     * ================================================================
     *
     * Required:
     *
     *     physical type = public.record_id
     *     base type     = bigint
     *
     * Compare OIDs, not formatted strings.
     * ================================================================
     */

    IF v_column_type_oid <> 'public.record_id'::regtype
       OR v_column_base_type_oid <> 'pg_catalog.int8'::regtype
    THEN

        RAISE EXCEPTION
            'Invalid physical datatype for %.%.%. '
            'Expected public.record_id (bigint), '
            'found physical type "%" with underlying type "%".',
            v_target_schema_name,
            v_target_table_api_name,
            v_target_node_api_name,
            v_actual_data_type,
            v_base_data_type
        USING ERRCODE = '42804';

    END IF;


    /*
     * ================================================================
     * 8. Validate default value
     * ================================================================
     *
     * NULL / blank is valid and means:
     *
     *     no physical DEFAULT
     *
     * Non-blank must be a valid bigint.
     *
     * We intentionally do not verify that the referenced record
     * actually exists.
     * ================================================================
     */

    IF p_default_value IS NOT NULL
       AND btrim(p_default_value) <> ''
    THEN

        BEGIN

            v_default_record_id :=
                btrim(p_default_value)::bigint;

        EXCEPTION
            WHEN invalid_text_representation
              OR numeric_value_out_of_range
        THEN

            RAISE EXCEPTION
                'Invalid default value "%" for One-One Lookup %.%.%. '
                'Expected a valid bigint record ID.',
                p_default_value,
                p_schema_name,
                p_table_api_name,
                p_node_api_name
            USING ERRCODE = '22003';

        END;

    END IF;


    /*
     * ================================================================
     * 9. Synchronize inverse metadata default_value
     * ================================================================
     *
     * Both sides of a One-One Lookup relationship must contain the
     * same metadata default_value.
     *
     * IMPORTANT:
     *
     * The physical DEFAULT is only applied to the ref_% node.
     *
     * The inv_% node is metadata-only.
     *
     * The UPDATE below fires the normal master_node trigger.
     *
     * Therefore:
     *
     *     app.skip_one_one_lookup_default_sync = true
     *
     * is set transaction-locally before the UPDATE.
     *
     * The nested invocation of this function immediately returns
     * because of the guard at the beginning of this function.
     * ================================================================
     */

    IF v_inverse_node_id IS NOT NULL
    THEN

        PERFORM pg_catalog.set_config(
            'app.skip_one_one_lookup_default_sync',
            'true',
            true
        );


        UPDATE public.master_node
        SET default_value = p_default_value
        WHERE in_record_id = v_inverse_node_id
          AND default_value IS DISTINCT FROM p_default_value;


        /*
         * Restore the flag for the remainder of the transaction.
         */
        PERFORM pg_catalog.set_config(
            'app.skip_one_one_lookup_default_sync',
            'false',
            true
        );

    END IF;


    /*
     * ================================================================
     * 10. NULL / blank default
     * ================================================================
     *
     * Metadata has already been synchronized.
     *
     * Now remove the physical default from the ref_% column.
     * ================================================================
     */

    IF p_default_value IS NULL
       OR btrim(p_default_value) = ''
    THEN

        PERFORM pg_catalog.pg_advisory_xact_lock(
            pg_catalog.hashtextextended(
                pg_catalog.format(
                    '%I.%I.%I',
                    v_target_schema_name,
                    v_target_table_api_name,
                    v_target_node_api_name
                ),
                0
            )
        );


        EXECUTE pg_catalog.format(
            'ALTER TABLE %I.%I
             ALTER COLUMN %I
             DROP DEFAULT',
            v_target_schema_name,
            v_target_table_api_name,
            v_target_node_api_name
        );

        RETURN;

    END IF;


    /*
     * ================================================================
     * 11. Serialize concurrent physical DDL
     * ================================================================
     */

    PERFORM pg_catalog.pg_advisory_xact_lock(
        pg_catalog.hashtextextended(
            pg_catalog.format(
                '%I.%I.%I',
                v_target_schema_name,
                v_target_table_api_name,
                v_target_node_api_name
            ),
            0
        )
    );


    /*
     * ================================================================
     * 12. Build physical DEFAULT expression
     * ================================================================
     */

    v_default_expression :=
        pg_catalog.format(
            '%L::public.record_id',
            v_default_record_id
        );


    /*
     * ================================================================
     * 13. Apply physical DEFAULT
     * ================================================================
     */

    EXECUTE pg_catalog.format(
        'ALTER TABLE %I.%I
         ALTER COLUMN %I
         SET DEFAULT %s',
        v_target_schema_name,
        v_target_table_api_name,
        v_target_node_api_name,
        v_default_expression
    );


    /*
     * ================================================================
     * 14. Success
     * ================================================================
     */

    RETURN;


EXCEPTION

    WHEN no_data_found THEN

        /*
         * Restore recursion flag if an error occurs after it was set.
         */
        PERFORM pg_catalog.set_config(
            'app.skip_one_one_lookup_default_sync',
            'false',
            true
        );

        RAISE EXCEPTION
            'Physical table, column, or One-One Lookup relationship '
            'not found while resolving target for %.%.%. '
            'Resolved target was %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name,
            COALESCE(v_target_schema_name, '<NULL>'),
            COALESCE(v_target_table_api_name, '<NULL>'),
            COALESCE(v_target_node_api_name, '<NULL>')
        USING ERRCODE = '42704';


    WHEN too_many_rows THEN

        PERFORM pg_catalog.set_config(
            'app.skip_one_one_lookup_default_sync',
            'false',
            true
        );

        RAISE EXCEPTION
            'Multiple physical objects or One-One Lookup relationships '
            'found while resolving %.%.%.',
            p_schema_name,
            p_table_api_name,
            p_node_api_name
        USING ERRCODE = '21000';


    WHEN OTHERS THEN

        /*
         * Always restore the transaction-local synchronization flag
         * before propagating the original exception.
         */
        PERFORM pg_catalog.set_config(
            'app.skip_one_one_lookup_default_sync',
            'false',
            true
        );

        RAISE;

END;
$function$
;
