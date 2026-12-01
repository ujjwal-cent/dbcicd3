-- DROP FUNCTION public.actionables_steps_003_wrapper_binding();

CREATE OR REPLACE FUNCTION public.actionables_steps_003_wrapper_binding()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_catalog'
AS $function$
BEGIN
    IF NEW.status::TEXT = 'Complete'
       AND OLD.status::TEXT IS DISTINCT FROM 'Complete'
    THEN
        -- Initiate a New Chat: KEEP
        PERFORM public."actionables_steps_003_001_Collaborations_binding"(
            NEW.ref_actionables_in_record_id,
            NEW.step_no::INTEGER,
            NEW.status,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );

        -- Reply to a Chat: KEEP
        PERFORM public."actionables_steps_003_003_Collaborations_reply_to_chat_binding"(
            NEW.ref_actionables_in_record_id,
            NEW.step_no::INTEGER,
            NEW.status,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );

        -- Bookmark Chat: KEEP
        PERFORM public."actionables_steps_003_004_Collaborations_bookmark_chat_binding"(
            NEW.ref_actionables_in_record_id,
            NEW.step_no::INTEGER,
            NEW.status,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );

        -- Update ChatGroup Details: unchanged for now
        PERFORM public."actionables_steps_003_002_Collaborations_update_chat_group_deta"(
            NEW.ref_actionables_in_record_id,
            NEW.step_no::INTEGER,
            NEW.status,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );

        -- Update ChatGroup Members: unchanged for now
        PERFORM public."actionables_steps_003_005_Collaborations_update_chat_group_memb"(
            NEW.ref_actionables_in_record_id,
            NEW.step_no::INTEGER,
            NEW.status,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );

        -- Leave a ChatGroup: REMOVED

        -- Common transaction binding: KEEP
        PERFORM public.actionables_steps_transaction_binding_apply(
            NEW.in_record_id,
            NEW.ref_actionables_in_record_id,
            NEW.ref_users_in_record_id_completed_by,
            NEW.step_completion_time
        );
    END IF;

    RETURN NEW;
END;
$function$
;
