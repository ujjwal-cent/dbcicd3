-- DROP FUNCTION public.app_work_allocation_workload_affinity();

CREATE OR REPLACE FUNCTION public.app_work_allocation_workload_affinity()
 RETURNS TABLE(solution_owner_id bigint, solution_owner text, workload numeric)
 LANGUAGE sql
 STABLE
AS $function$

--Workload affinity
select 
us1.in_record_id as Solution_Owner_id,
us1.gen_full_name as Solution_Owner,
greatest(coalesce(Sum(s1.keyboard_time_in_hours * u1.quantity),0),
sum(case
 when current_timestamp < ((t.from_date_time).date_part + (t.from_date_time).time_part)
 then extract(EPOCH from(((t.to_date_time).date_part + (t.to_date_time).time_part) - ((t.from_date_time).date_part + (t.from_date_time).time_part))/3600)
 when current_timestamp >= ((t.from_date_time).date_part + (t.from_date_time).time_part) and current_timestamp <= ((t.to_date_time).date_part + (t.to_date_time).time_part)
 then extract(EPOCH FROM(((t.to_date_time).date_part + (t.to_date_time).time_part) - current_timestamp)/3600)
 else 0
end)) as Workload
from users us1
left join requests r1 on us1.in_record_id = r1.ref_users_in_record_id_owner
left join usage u1 on u1.ref_requests_in_record_id = r1.in_record_id and r1.module = 'Roles'
left join services_sku s1 on u1.ref_services_sku_in_record_id = s1.in_record_id
left join timesheet t on t.ref_requests_in_record_id_request = r1.in_record_id
where u1.status = 'Delivery In Progress'
group by us1.in_record_id, us1.gen_full_name

$function$
;
