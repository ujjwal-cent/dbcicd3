-- DROP FUNCTION public.actionables_001_bypass_raise_services_actionable();

CREATE OR REPLACE FUNCTION public.actionables_001_bypass_raise_services_actionable()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
DECLARE
    v_metadata_id bigint;
    v_config      jsonb;
    v_raise_services_config jsonb;
BEGIN

    ------------------------------------------------------------------
    -- Raise Services configuration
    ------------------------------------------------------------------
    v_raise_services_config := '{
        "Type": "Request-Request",
        "Steps": {
            "1": {
                "Next Step": null,
                "Step Type": "Request Based",
                "Step Owner": "Request Owner",
                "Step Status": [
                    "Planned",
                    "Open",
                    "Draft",
                    "Scheduled",
                    "Complete",
                    "Discard"
                ],
                "Allow Timesheet": true
            }
        },
        "Category": "Request",
        "Allowed On": [
            {
                "Labels": "*",
                "Module": "Problem",
                "Statuses": [
                    "Open"
                ]
            },
            {
                "Labels": "*",
                "Module": "Services",
                "Statuses": [
                    "In Progress"
                ]
            },
            {
                "Labels": "*",
                "Module": "Staffing",
                "Statuses": [
                    "In Progress"
                ]
            }
        ],
        "Completed By": [
            "Current Request"
        ],
        "Bulk Complete": false,
        "Can Be Created As Bulk": false
    }'::jsonb;


    ------------------------------------------------------------------
    -- Get latest actionable execution metadata
    ------------------------------------------------------------------
    SELECT
        in_record_id,
        actionable_config
    INTO
        v_metadata_id,
        v_config
    FROM public.actionables_execution_metadata
    ORDER BY in_record_id DESC
    LIMIT 1;


    IF v_metadata_id IS NULL THEN
        RAISE EXCEPTION
            'No actionable execution metadata found.';
    END IF;


    ------------------------------------------------------------------
    -- Add / replace:
    --
    -- Request
    --   -> Actionable
    --       -> Raise Services
    ------------------------------------------------------------------
    v_config :=
        jsonb_set(
            v_config,
            '{Request,Actionable,"Raise Services"}',
            v_raise_services_config,
            true
        );


    ------------------------------------------------------------------
    -- Save configuration
    ------------------------------------------------------------------
    UPDATE public.actionables_execution_metadata
    SET actionable_config = v_config
    WHERE in_record_id = v_metadata_id;


    ------------------------------------------------------------------
    -- Confirmation
    ------------------------------------------------------------------
    RAISE NOTICE
        'Raise Services actionable configured successfully. Metadata ID: %',
        v_metadata_id;

END;
$function$
;
