-- DROP FUNCTION public.app_work_allocation_availability_affinity();

CREATE OR REPLACE FUNCTION public.app_work_allocation_availability_affinity()
 RETURNS TABLE(id bigint, name text, availbility integer)
 LANGUAGE sql
 STABLE
AS $function$

--availability affinity

select

u1.in_record_id as id,

u1.gen_full_name as Name,

case 

 when 

 a1.availability_type = 'Working' and a1.planned_availability is null and a1.admin_availability is null 

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time

 and CURRENT_TIMESTAMP <= (CASE

           WHEN s1.shift_end_time::time <= s1.shift_start_time::time

           THEN

               CURRENT_DATE

               + s1.shift_end_time::time

               + INTERVAL '1 day'

           ELSE

               CURRENT_DATE

               + s1.shift_end_time::time

            END) 

 then 1

 when 

 a1.availability_type = 'Working' and a1.planned_availability = 'Available 1st Half'

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time

 and CURRENT_TIMESTAMP <= CURRENT_DATE + s1.shift_start_time::time + INTERVAL '4 hours 30 minutes' 

 then 1

 when 

 a1.availability_type = 'Working' and a1.planned_availability = 'Available 2nd Half'

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time + INTERVAL '4 hours 30 minutes'

 and CURRENT_TIMESTAMP <= (CASE

           WHEN s1.shift_end_time::time <= s1.shift_start_time::time

           THEN

               CURRENT_DATE

               + s1.shift_end_time::time

               + INTERVAL '1 day'

           ELSE

               CURRENT_DATE

               + s1.shift_end_time::time

            END)

 then 1

 when 

 a1.availability_type = 'Working' and (a1.planned_availability = 'In Lieu of (second Half)' or a1.planned_availability = 'In Lieu of (first Half)')

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time

 and CURRENT_TIMESTAMP <= (CASE

           WHEN s1.shift_end_time::time <= s1.shift_start_time::time

           THEN

               CURRENT_DATE

               + s1.shift_end_time::time

               + INTERVAL '1 day'

           ELSE

               CURRENT_DATE

               + s1.shift_end_time::time

            END) 

 then 1

 when a1.availability_type = 'Week-Off' and a1.planned_availability = 'Available' 

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time

 and CURRENT_TIMESTAMP <= (CASE

           WHEN s1.shift_end_time::time <= s1.shift_start_time::time

           THEN

               CURRENT_DATE

               + s1.shift_end_time::time

               + INTERVAL '1 day'

           ELSE

               CURRENT_DATE

               + s1.shift_end_time::time

            END) 

 then 1

 when a1.availability_type = 'Holiday' and a1.planned_availability = 'Available' 

 and CURRENT_TIMESTAMP >= CURRENT_DATE + s1.shift_start_time::time

 and CURRENT_TIMESTAMP <= (CASE

           WHEN s1.shift_end_time::time <= s1.shift_start_time::time

           THEN

               CURRENT_DATE

               + s1.shift_end_time::time

               + INTERVAL '1 day'

           ELSE

               CURRENT_DATE

               + s1.shift_end_time::time

            END) 

  then 1

  else 0

end as availbility

from availability_planning_exception a1

left join users u1 on a1.ref_users_in_record_id_employee_name = U1.In_record_id

left join users_internal u2 on u1.in_record_id = u2.ref_users_in_record_id

left join shifts s1 on a1.ref_shifts_in_record_id = s1.in_record_id 

where a1.exception_date = CURRENT_DATE and u2.talent_status in ('Centizen', 'New Bee', 'Serving Notice Period/KT');

$function$
;
