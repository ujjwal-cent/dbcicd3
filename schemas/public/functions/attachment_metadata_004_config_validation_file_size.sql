-- DROP FUNCTION public.attachment_metadata_004_config_validation_file_size(attachment_metadata, jsonb);

CREATE OR REPLACE FUNCTION public.attachment_metadata_004_config_validation_file_size(p_attachment attachment_metadata, p_config jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'pg_catalog', 'public'
AS $function$
DECLARE
    v_min numeric;
    v_max numeric;
    v_size numeric;
BEGIN
    v_size := p_attachment.file_size::numeric;

    IF p_config ? 'min_size'
       AND p_config -> 'min_size' <> 'null'::jsonb THEN
        IF jsonb_typeof(p_config -> 'min_size') <> 'number' THEN
            RAISE EXCEPTION 'min_size must be a JSON number.'
                USING ERRCODE = '22023';
        END IF;

        v_min := (p_config ->> 'min_size')::numeric;

        IF v_min < 0 OR trunc(v_min) <> v_min THEN
            RAISE EXCEPTION
                'min_size must be a non-negative integer number of bytes.'
                USING ERRCODE = '22023';
        END IF;

        IF v_size < v_min THEN
            RAISE EXCEPTION
                'File size % bytes is below min_size % bytes.',
                v_size, v_min
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF p_config ? 'max_size'
       AND p_config -> 'max_size' <> 'null'::jsonb THEN
        IF jsonb_typeof(p_config -> 'max_size') <> 'number' THEN
            RAISE EXCEPTION 'max_size must be a JSON number.'
                USING ERRCODE = '22023';
        END IF;

        v_max := (p_config ->> 'max_size')::numeric;

        IF v_max < 0 OR trunc(v_max) <> v_max THEN
            RAISE EXCEPTION
                'max_size must be a non-negative integer number of bytes.'
                USING ERRCODE = '22023';
        END IF;

        IF v_size > v_max THEN
            RAISE EXCEPTION
                'File size % bytes exceeds max_size % bytes.',
                v_size, v_max
                USING ERRCODE = '23514';
        END IF;
    END IF;

    IF v_min IS NOT NULL
       AND v_max IS NOT NULL
       AND v_min > v_max THEN
        RAISE EXCEPTION
            'Invalid Attachment configuration: min_size (%) exceeds max_size (%).',
            v_min, v_max
            USING ERRCODE = '22023';
    END IF;
END;
$function$
;
