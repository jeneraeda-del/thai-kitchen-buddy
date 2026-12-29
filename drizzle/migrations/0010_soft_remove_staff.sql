ALTER TABLE public.staff ADD COLUMN IF NOT EXISTS removed_at timestamptz;

CREATE OR REPLACE FUNCTION public.delete_staff(_id uuid, _admin_pin text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
DECLARE
  target public.staff%ROWTYPE;
  outstanding numeric;
  unpaid_count bigint;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Forbidden'; END IF;
  IF _admin_pin IS NULL OR NOT public.is_admin_pin(_admin_pin) THEN
    RAISE EXCEPTION 'Admin PIN required';
  END IF;

  -- Soft removal only: the row is never deleted, so every historical
  -- record (and the name resolved for it) stays intact.
  SELECT * INTO target FROM public.staff WHERE id = _id FOR UPDATE;
  IF target.id IS NULL THEN
    RETURN;
  END IF;

  SELECT count(*), coalesce(sum(c.amount), 0)
  INTO unpaid_count, outstanding
  FROM public.staff_tab_charges c
  WHERE c.staff_id = _id
    AND c.status = 'unpaid';

  IF unpaid_count > 0 THEN
    RAISE EXCEPTION
      'Cannot remove this employee: unpaid staff tab of ฿% is still outstanding. Settle it first. / ไม่สามารถลบพนักงานได้: ยังมียอดค้างชำระ ฿% กรุณาชำระให้เรียบร้อยก่อน',
      trim(to_char(outstanding, 'FM999,999,990.00')),
      trim(to_char(outstanding, 'FM999,999,990.00'));
  END IF;

  IF target.role = 'admin'::app_role
     AND target.active
     AND target.removed_at IS NULL
     AND NOT EXISTS (
       SELECT 1 FROM public.staff s
       WHERE s.id <> _id
         AND s.role = 'admin'::app_role
         AND s.active
         AND s.removed_at IS NULL
     ) THEN
    RAISE EXCEPTION
      'Cannot remove the last active admin. / ไม่สามารถลบผู้ดูแลระบบคนสุดท้ายที่ยังใช้งานอยู่ได้';
  END IF;

  UPDATE public.staff
  SET active = false,
      removed_at = coalesce(removed_at, now())
  WHERE id = _id;
END; $function$;

CREATE OR REPLACE FUNCTION public.list_archived_staff_profiles()
 RETURNS TABLE(id uuid, name text, role app_role, job_position text, active boolean)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select s.id, s.name, s.role, s.position, s.active
  from public.staff s
  where not s.active
    and s.removed_at is null
  order by s.name;
$function$;

CREATE OR REPLACE FUNCTION public.set_staff_active(_id uuid, _active boolean, _admin_pin text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions'
AS $function$
begin
  if auth.uid() is null then raise exception 'Forbidden'; end if;
  if _admin_pin is null or not public.is_admin_pin(_admin_pin) then
    raise exception 'Admin PIN required';
  end if;
  update public.staff set active = _active where id = _id and removed_at is null;
end; $function$;