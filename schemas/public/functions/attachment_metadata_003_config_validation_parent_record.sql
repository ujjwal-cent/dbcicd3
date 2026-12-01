-- DROP FUNCTION public.attachment_metadata_003_config_validation_parent_record(attachment_metadata);

CREATE OR REPLACE FUNCTION public.attachment_metadata_003_config_validation_parent_record(p_attachment attachment_metadata)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
BEGIN
    IF p_attachment.ref_master_key_in_record_id IS NULL THEN
        RETURN;
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.master_key AS mk
        JOIN public.master_node AS mn
          ON mn.in_record_id =
             p_attachment.ref_master_node_in_record_id
        WHERE mk.in_record_id =
              p_attachment.ref_master_key_in_record_id
          AND mk.in_ref_master_table =
              mn.ref_master_table_in_record_id
    ) THEN
        RAISE EXCEPTION
            'Parent record % does not belong to the master table associated with Attachment node %.',
            p_attachment.ref_master_key_in_record_id,
            p_attachment.ref_master_node_in_record_id
            USING ERRCODE = '23514';
    END IF;
END;
$function$
;
