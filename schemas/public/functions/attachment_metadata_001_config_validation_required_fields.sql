-- DROP FUNCTION public.attachment_metadata_001_config_validation_required_fields(attachment_metadata);

CREATE OR REPLACE FUNCTION public.attachment_metadata_001_config_validation_required_fields(p_attachment attachment_metadata)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
BEGIN
    IF p_attachment.ref_master_node_in_record_id IS NULL THEN
        RAISE EXCEPTION 'Attachment node reference is required.'
            USING ERRCODE = '23502';
    END IF;

    IF p_attachment.file_name IS NULL
       OR btrim(p_attachment.file_name::text) = '' THEN
        RAISE EXCEPTION 'Attachment file_name cannot be empty.'
            USING ERRCODE = '23502';
    END IF;

    IF p_attachment.file_size IS NULL
       OR p_attachment.file_size::numeric < 0
       OR trunc(p_attachment.file_size::numeric)
            <> p_attachment.file_size::numeric THEN
        RAISE EXCEPTION
            'Attachment file_size must be a non-negative integer number of bytes.'
            USING ERRCODE = '23514';
    END IF;

    IF p_attachment.file_type IS NULL
       OR btrim(p_attachment.file_type::text) = '' THEN
        RAISE EXCEPTION 'Attachment file_type cannot be empty.'
            USING ERRCODE = '23502';
    END IF;

    IF p_attachment.file_path IS NULL
       OR btrim(p_attachment.file_path::text) = '' THEN
        RAISE EXCEPTION 'Attachment file_path cannot be empty.'
            USING ERRCODE = '23502';
    END IF;

    IF p_attachment.status IS NULL
       OR upper(btrim(p_attachment.status::text))
          NOT IN ('PENDING', 'UPLOADED', 'DELETED') THEN
        RAISE EXCEPTION
            'Invalid attachment status: %. Allowed: PENDING, UPLOADED, DELETED.',
            p_attachment.status
            USING ERRCODE = '23514';
    END IF;
END;
$function$
;
