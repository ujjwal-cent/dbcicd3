-- DROP FUNCTION public.attachment_metadata_005_config_validation_file_type(attachment_metadata, jsonb);

CREATE OR REPLACE FUNCTION public.attachment_metadata_005_config_validation_file_type(p_attachment attachment_metadata, p_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_type text;
    v_extension text;
    v_allowed jsonb;
BEGIN
    v_type := upper(btrim(p_attachment.file_type::text));

    v_extension := upper(
        substring(
            p_attachment.file_name::text
            FROM '\.([^.]+)$'
        )
    );

    IF v_extension IS NOT NULL
       AND v_extension <> v_type THEN
        RAISE EXCEPTION
            'File extension "%" does not match file_type "%".',
            v_extension, v_type
            USING ERRCODE = '23514';
    END IF;

    v_allowed := p_config -> 'allowed_file_types';

    IF v_allowed IS NULL OR v_allowed = 'null'::jsonb THEN
        RETURN;
    END IF;

    IF jsonb_typeof(v_allowed) <> 'array'
       OR jsonb_array_length(v_allowed) = 0 THEN
        RAISE EXCEPTION
            'allowed_file_types must be a non-empty JSON array.'
            USING ERRCODE = '22023';
    END IF;

    IF EXISTS (
        SELECT 1
        FROM jsonb_array_elements(v_allowed) AS x(value)
        WHERE jsonb_typeof(x.value) <> 'string'
           OR btrim(x.value #>> '{}') = ''
    ) THEN
        RAISE EXCEPTION
            'allowed_file_types must contain non-empty strings only.'
            USING ERRCODE = '22023';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM jsonb_array_elements_text(v_allowed) AS x(value)
        WHERE upper(btrim(x.value)) = v_type
    ) THEN
        RAISE EXCEPTION
            'File type "%" is not allowed. Allowed types: %.',
            v_type, v_allowed
            USING ERRCODE = '23514';
    END IF;
END;
$function$
;
