-- DROP FUNCTION public.fn_master_nodes_create_attachment_nodes(int8, _text);

CREATE OR REPLACE FUNCTION public.fn_master_nodes_create_attachment_nodes(p_ref_master_table_record_id bigint, p_node_api_names text[])
 RETURNS TABLE(created_in_record_id bigint, created_in_record_name text, created_node_label text, created_node_api_name text, created_node_data_type text, created_node_status text, created_node_sequence_number integer)
 LANGUAGE plpgsql
AS $function$

DECLARE

    /* =========================
       DEFAULT VALUES
       ========================= */

    v_user_uuid UUID :=
        '5c58b64f-e717-4c8c-a971-170acf7a45e7';

    v_node_data_type TEXT := 'Attachment';
    v_node_status    TEXT := 'Active';

    v_is_master_key  BOOLEAN := FALSE;
    v_is_mandatory   BOOLEAN := FALSE;
    v_in_quick_view  BOOLEAN := FALSE;
    v_in_detail_view BOOLEAN := FALSE;

    v_is_nullable    BOOLEAN := FALSE;
    v_is_identity    BOOLEAN := FALSE;
    v_is_generated   BOOLEAN := FALSE;
    v_is_inherited   BOOLEAN := FALSE;

    /* =========================
       WORKING VARIABLES
       ========================= */

    v_node_api_name      TEXT;
    v_node_label         TEXT;
    v_in_record_name     TEXT;
    v_next_node_sequence INTEGER;

BEGIN

    /* ============================================================
       1. VALIDATE MASTER TABLE RECORD ID
       ============================================================ */

    IF p_ref_master_table_record_id IS NULL THEN

        RAISE EXCEPTION
            'ref_master_table_record_id cannot be NULL';

    END IF;


    /* ============================================================
       2. VALIDATE NODE API NAMES
       ============================================================ */

    IF p_node_api_names IS NULL
       OR cardinality(p_node_api_names) = 0 THEN

        RAISE EXCEPTION
            'At least one node_api_name must be provided';

    END IF;


    /* ============================================================
       3. VALIDATE MASTER TABLE EXISTS
       ============================================================ */

    IF NOT EXISTS (
        SELECT 1
        FROM public.master_table mt
        WHERE mt.in_record_id =
              p_ref_master_table_record_id
    ) THEN

        RAISE EXCEPTION
            'Invalid master table record id %',
            p_ref_master_table_record_id;

    END IF;


    /* ============================================================
       4. GET CURRENT MAX NODE SEQUENCE
       ============================================================ */

    SELECT COALESCE(
               MAX(mn.node_sequence_number),
               0
           )
    INTO v_next_node_sequence
    FROM public.master_node mn
    WHERE mn.ref_master_table_in_record_id =
          p_ref_master_table_record_id;


    /* ============================================================
       5. LOOP THROUGH NODE API NAMES
       ============================================================ */

    FOREACH v_node_api_name IN ARRAY p_node_api_names
    LOOP

        /* ========================================================
           5.1 Ignore NULL / EMPTY API NAMES
           ======================================================== */

        IF v_node_api_name IS NULL
           OR btrim(v_node_api_name) = '' THEN

            RAISE NOTICE
                'Empty node_api_name found. Skipping.';

            CONTINUE;

        END IF;


        /* ========================================================
           5.2 Idempotency Check
           ======================================================== */

        IF EXISTS (
            SELECT 1
            FROM public.master_node mn
            WHERE mn.ref_master_table_in_record_id =
                  p_ref_master_table_record_id
              AND mn.node_api_name = v_node_api_name
        ) THEN

            RAISE NOTICE
                'Node % already exists for master table %. Skipping.',
                v_node_api_name,
                p_ref_master_table_record_id;

            CONTINUE;

        END IF;


        /* ========================================================
           5.3 Increment Sequence
           ======================================================== */

        v_next_node_sequence :=
            v_next_node_sequence + 1;


        /* ========================================================
           5.4 Generate Node Label
           ======================================================== */

        v_node_label :=
            INITCAP(
                REPLACE(
                    v_node_api_name,
                    '_',
                    ' '
                )
            );


        /* ========================================================
           5.5 Generate Record Name
           ======================================================== */

        v_in_record_name :=
            v_node_api_name || '_record';


        /* ========================================================
           5.6 Insert Master Node
           ======================================================== */

        INSERT INTO public.master_node (
            in_record_name,
            in_ref_master_table,
            node_label,
            node_api_name,
            node_data_type,
            ref_master_table_in_record_id_connected,
            node_initial_values,
            is_master_key,
            pre_text_master_key,
            post_text_master_key,
            is_mandatory,
            in_quick_view,
            in_detail_view,
            node_status,
            node_sequence_number,
            master_key_sequence,
            dropdown_values,
            ref_master_table_in_record_id,
            is_nullable,
            is_identity,
            is_generated,
            is_inherited,
            default_value,
            zoho_id,
            in_ref_added_user_uuid,
            in_ref_modified_user_uuid
        )
        VALUES (
            v_in_record_name,
            14,
            v_node_label,
            v_node_api_name,
            v_node_data_type,
            NULL,
            NULL,
            v_is_master_key,
            NULL,
            NULL,
            v_is_mandatory,
            v_in_quick_view,
            v_in_detail_view,
            v_node_status,
            v_next_node_sequence,
            NULL,
            NULL,
            p_ref_master_table_record_id,
            v_is_nullable,
            v_is_identity,
            v_is_generated,
            v_is_inherited,
            NULL,
            NULL,
            v_user_uuid,
            v_user_uuid
        )
        RETURNING
            public.master_node.in_record_id,
            public.master_node.in_record_name,
            public.master_node.node_label,
            public.master_node.node_api_name,
            public.master_node.node_data_type,
            public.master_node.node_status,
            public.master_node.node_sequence_number
        INTO
            created_in_record_id,
            created_in_record_name,
            created_node_label,
            created_node_api_name,
            created_node_data_type,
            created_node_status,
            created_node_sequence_number;


        /* ========================================================
           5.7 Return Created Record
           ======================================================== */

        RETURN NEXT;


        /* ========================================================
           5.8 Notice
           ======================================================== */

        RAISE NOTICE
            'Inserted node: %, label=%, sequence=%',
            v_node_api_name,
            v_node_label,
            v_next_node_sequence;

    END LOOP;

END;

$function$
;
