-- DROP FUNCTION public.attachment_metadata_002_config_validation_node(attachment_metadata);

CREATE OR REPLACE FUNCTION public.attachment_metadata_002_config_validation_node(p_attachment attachment_metadata)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_node_data_type text;
    v_node_table_id public.master_node.ref_master_table_in_record_id%TYPE;
    v_config jsonb;
BEGIN
    SELECT
        mn.node_data_type::text,
        mn.ref_master_table_in_record_id,
        mn.validation_config
    INTO
        v_node_data_type,
        v_node_table_id,
        v_config
    FROM public.master_node AS mn
    WHERE mn.in_record_id =
          p_attachment.ref_master_node_in_record_id
    FOR SHARE;

    IF NOT FOUND THEN
        RAISE EXCEPTION
            'Attachment node % does not exist.',
            p_attachment.ref_master_node_in_record_id
            USING ERRCODE = '23503';
    END IF;

    IF lower(btrim(v_node_data_type)) <> 'attachment' THEN
        RAISE EXCEPTION
            'Node % has data type "%"; expected Attachment.',
            p_attachment.ref_master_node_in_record_id,
            v_node_data_type
            USING ERRCODE = '23514';
    END IF;

    IF v_node_table_id IS NULL THEN
        RAISE EXCEPTION
            'Attachment node % has no associated master table.',
            p_attachment.ref_master_node_in_record_id
            USING ERRCODE = '23514';
    END IF;

    IF v_config IS NOT NULL
       AND jsonb_typeof(v_config) <> 'object' THEN
        RAISE EXCEPTION
            'Attachment node % validation_config must be a JSON object.',
            p_attachment.ref_master_node_in_record_id
            USING ERRCODE = '22023';
    END IF;
END;
$function$
;
