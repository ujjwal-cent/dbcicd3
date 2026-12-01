-- DROP FUNCTION public.attachment_metadata_007_config_validation_uniqueness(attachment_metadata, jsonb);

CREATE OR REPLACE FUNCTION public.attachment_metadata_007_config_validation_uniqueness(p_attachment attachment_metadata, p_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_is_unique boolean;
    v_count bigint;
BEGIN
    SELECT COALESCE(mn.is_unique::boolean, false)
    INTO v_is_unique
    FROM public.master_node AS mn
    WHERE mn.in_record_id =
          p_attachment.ref_master_node_in_record_id;

    IF p_config ? 'is_unique'
       AND p_config -> 'is_unique' <> 'null'::jsonb THEN
        IF jsonb_typeof(p_config -> 'is_unique') <> 'boolean' THEN
            RAISE EXCEPTION
                'Attachment configuration is_unique must be a JSON boolean.'
                USING ERRCODE = '22023';
        END IF;

        v_is_unique := (p_config ->> 'is_unique')::boolean;
    END IF;

    IF NOT COALESCE(v_is_unique, false)
       OR upper(p_attachment.status::text) = 'DELETED' THEN
        RETURN;
    END IF;

    SELECT count(*)
    INTO v_count
    FROM public.attachment_metadata AS am
    WHERE am.ref_master_node_in_record_id =
          p_attachment.ref_master_node_in_record_id
      AND am.ref_master_key_in_record_id
          IS NOT DISTINCT FROM
          p_attachment.ref_master_key_in_record_id
      AND upper(am.status::text) <> 'DELETED'
      AND (
          p_attachment.in_record_id IS NULL
          OR am.in_record_id <> p_attachment.in_record_id
      );

    IF v_count > 0 THEN
        RAISE EXCEPTION
            'Only one active attachment is allowed for node % and parent record %.',
            p_attachment.ref_master_node_in_record_id,
            COALESCE(
                p_attachment.ref_master_key_in_record_id::text,
                '<NULL>'
            )
            USING ERRCODE = '23505';
    END IF;
END;
$function$
;
