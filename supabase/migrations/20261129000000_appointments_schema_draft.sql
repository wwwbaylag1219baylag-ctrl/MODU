-- НИЙТ.мн цаг захиалга — REVIEW-ONLY migration draft
-- АНХААР: Энэ файл production эсвэл ямар нэг Supabase database дээр ажиллуулаагүй.
-- Эхлээд public.businesses(id, owner_id, status) баганын төрөл/нэр,
-- private.is_admin(), grants, extension schema болон RLS conventions-ийг баталгаажуул.
-- Баталгаажуулсны дараа л development орчинд туршиж, review хий.

begin;

-- Давхцсан цагийг DB түвшинд атомикаар хориглох GiST операторын ангилал.
create extension if not exists btree_gist with schema extensions;

create table if not exists public.appointment_services (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  name text not null check (length(btrim(name)) between 1 and 160),
  description text,
  duration_minutes integer not null check (duration_minutes between 5 and 480),
  price numeric(14,2) not null default 0 check (price >= 0),
  currency text not null default 'MNT' check (currency ~ '^[A-Z]{3}$'),
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (id, business_id)
);

create table if not exists public.appointment_staff (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  display_name text not null check (length(btrim(display_name)) between 1 and 160),
  title text,
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  unique (id, business_id)
);

create table if not exists public.appointment_staff_services (
  business_id uuid not null references public.businesses(id) on delete cascade,
  staff_id uuid not null,
  service_id uuid not null,
  created_at timestamptz not null default now(),
  primary key (staff_id, service_id),
  foreign key (staff_id, business_id)
    references public.appointment_staff(id, business_id) on delete cascade,
  foreign key (service_id, business_id)
    references public.appointment_services(id, business_id) on delete cascade
);

create table if not exists public.appointment_working_hours (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  staff_id uuid,
  weekday smallint not null check (weekday between 0 and 6),
  opens_at time,
  closes_at time,
  break_start time,
  break_end time,
  timezone text not null default 'Asia/Ulaanbaatar',
  is_closed boolean not null default false,
  created_at timestamptz not null default now(),
  check (
    (is_closed and opens_at is null and closes_at is null)
    or
    (not is_closed and opens_at is not null and closes_at is not null and opens_at < closes_at)
  ),
  check (
    (break_start is null and break_end is null)
    or
    (break_start is not null and break_end is not null
      and opens_at is not null and closes_at is not null
      and break_start < break_end
      and break_start >= opens_at and break_end <= closes_at)
  ),
  foreign key (staff_id, business_id)
    references public.appointment_staff(id, business_id) on delete cascade
);

create table if not exists public.appointments (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  service_id uuid not null,
  staff_id uuid not null,
  customer_id uuid not null references public.profiles(id) on delete restrict,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  status text not null default 'pending'
    check (status in ('pending','confirmed','cancelled','completed','no_show')),
  customer_note text,
  created_at timestamptz not null default now(),
  check (starts_at < ends_at),
  foreign key (service_id, business_id)
    references public.appointment_services(id, business_id),
  foreign key (staff_id, business_id)
    references public.appointment_staff(id, business_id)
);

-- [start,end) мужир нь яг залгаа цагийг давхцал гэж үзэхгүй.
-- pending/confirmed захиалга нэг ажилтны хувьд давхцах боломжгүй.
alter table public.appointments
  add constraint appointments_staff_no_overlap
  exclude using gist (
    staff_id with =,
    tstzrange(starts_at, ends_at, '[)') with &&
  )
  where (status in ('pending','confirmed'));

create index if not exists appointment_services_business_active_idx
  on public.appointment_services (business_id, is_active);
create index if not exists appointment_staff_business_active_idx
  on public.appointment_staff (business_id, is_active);
create index if not exists appointments_customer_start_idx
  on public.appointments (customer_id, starts_at desc);
create index if not exists appointments_business_start_idx
  on public.appointments (business_id, starts_at);

alter table public.appointment_services enable row level security;
alter table public.appointment_staff enable row level security;
alter table public.appointment_staff_services enable row level security;
alter table public.appointment_working_hours enable row level security;
alter table public.appointments enable row level security;

-- Public catalog: зөвхөн approved байгууллагын идэвхтэй мэдээлэл.
create policy "public reads active services of approved businesses"
on public.appointment_services for select to anon, authenticated
using (
  is_active and exists (
    select 1 from public.businesses b
    where b.id = business_id and b.status = 'approved'
  )
);

create policy "public reads active staff of approved businesses"
on public.appointment_staff for select to anon, authenticated
using (
  is_active and exists (
    select 1 from public.businesses b
    where b.id = business_id and b.status = 'approved'
  )
);

create policy "public reads staff service links of approved businesses"
on public.appointment_staff_services for select to anon, authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_id and b.status = 'approved'
  )
);

create policy "public reads working hours of approved businesses"
on public.appointment_working_hours for select to anon, authenticated
using (
  exists (
    select 1 from public.businesses b
    where b.id = business_id and b.status = 'approved'
  )
);

-- Business owners manage only rows belonging to their own business.
create policy "owners manage own appointment services"
on public.appointment_services for all to authenticated
using (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
))
with check (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
));

create policy "owners manage own appointment staff"
on public.appointment_staff for all to authenticated
using (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
))
with check (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
));

create policy "owners manage own staff service links"
on public.appointment_staff_services for all to authenticated
using (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
))
with check (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
));

create policy "owners manage own appointment working hours"
on public.appointment_working_hours for all to authenticated
using (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
))
with check (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
));

-- Customer sees own bookings; owner sees bookings for own business.
create policy "customers owners and admins read relevant appointments"
on public.appointments for select to authenticated
using (
  customer_id = (select auth.uid())
  or exists (
    select 1 from public.businesses b
    where b.id = business_id and b.owner_id = (select auth.uid())
  )
  or private.is_admin()
);

-- Authenticated customer can request a booking only as themselves.
-- Owner cannot create a booking on behalf of a customer via this policy.
create policy "customers create own pending appointments"
on public.appointments for insert to authenticated
with check (
  customer_id = (select auth.uid())
  and status = 'pending'
  and exists (
    select 1 from public.businesses b
    where b.id = business_id and b.status = 'approved'
  )
  and exists (
    select 1 from public.appointment_services s
    where s.id = public.appointments.service_id
      and s.business_id = public.appointments.business_id and s.is_active
  )
  and exists (
    select 1 from public.appointment_staff st
    where st.id = public.appointments.staff_id
      and st.business_id = public.appointments.business_id and st.is_active
  )
  and exists (
    select 1 from public.appointment_staff_services ss
    where ss.staff_id = public.appointments.staff_id
      and ss.service_id = public.appointments.service_id
      and ss.business_id = public.appointments.business_id
  )
);

-- Business owners can update only their own business bookings.
create policy "owners and admins update appointment status"
on public.appointments for update to authenticated
using (
  private.is_admin()
  or exists (
    select 1 from public.businesses b
    where b.id = business_id and b.owner_id = (select auth.uid())
  )
)
with check (
  private.is_admin()
  or exists (
    select 1 from public.businesses b
    where b.id = business_id and b.owner_id = (select auth.uid())
  )
);

create policy "customers cancel own appointments"
on public.appointments for update to authenticated
using (customer_id = (select auth.uid()))
with check (customer_id = (select auth.uid()) and status = 'cancelled');

-- Keep admin management aligned with the existing private.is_admin() helper.
create policy "admins manage appointment services"
on public.appointment_services for all to authenticated
using (private.is_admin()) with check (private.is_admin());
create policy "admins manage appointment staff"
on public.appointment_staff for all to authenticated
using (private.is_admin()) with check (private.is_admin());
create policy "admins manage appointment staff service links"
on public.appointment_staff_services for all to authenticated
using (private.is_admin()) with check (private.is_admin());
create policy "admins manage appointment working hours"
on public.appointment_working_hours for all to authenticated
using (private.is_admin()) with check (private.is_admin());

-- Validate service/staff linkage and exact service duration at the database boundary.
create or replace function private.validate_appointment_booking()
returns trigger
language plpgsql
set search_path = pg_catalog, public
as $function$
declare
  v_duration integer;
  v_hours public.appointment_working_hours%rowtype;
  v_timezone text;
  v_local_start timestamp;
  v_local_end timestamp;
  v_local_weekday smallint;
  v_business_status text;
begin
  if tg_op = 'INSERT'
     or row(new.business_id, new.service_id, new.staff_id, new.starts_at, new.ends_at)
        is distinct from
        row(old.business_id, old.service_id, old.staff_id, old.starts_at, old.ends_at) then

    select b.status into v_business_status
    from public.businesses b
    where b.id = new.business_id;

    if v_business_status is distinct from 'approved' then
      raise exception 'Business is not approved for appointments'
        using errcode = '23514';
    end if;

    select s.duration_minutes into v_duration
    from public.appointment_services s
    where s.id = new.service_id
      and s.business_id = new.business_id
      and s.is_active;

    if not found then
      raise exception 'Service is unavailable for this business'
        using errcode = '23514';
    end if;

    if not exists (
      select 1 from public.appointment_staff st
      where st.id = new.staff_id
        and st.business_id = new.business_id
        and st.is_active
    ) then
      raise exception 'Staff member is unavailable for this business'
        using errcode = '23514';
    end if;

    if not exists (
      select 1 from public.appointment_staff_services ss
      where ss.staff_id = new.staff_id
        and ss.service_id = new.service_id
        and ss.business_id = new.business_id
    ) then
      raise exception 'Staff member is not assigned to this service'
        using errcode = '23514';
    end if;

    if new.ends_at <> new.starts_at + make_interval(mins => v_duration) then
      raise exception 'Appointment length must match service duration'
        using errcode = '23514';
    end if;

    -- All schedules for one business must use the same IANA timezone.
    select h.timezone into v_timezone
    from public.appointment_working_hours h
    where h.business_id = new.business_id
    order by (h.staff_id is not null), h.weekday
    limit 1;

    if v_timezone is null
       or not exists (
         select 1 from pg_catalog.pg_timezone_names z
         where z.name = v_timezone
       ) then
      raise exception 'A valid business schedule timezone is required'
        using errcode = '23514';
    end if;

    v_local_start := new.starts_at at time zone v_timezone;
    v_local_end := new.ends_at at time zone v_timezone;
    v_local_weekday := extract(dow from v_local_start)::smallint;

    select h.* into v_hours
    from public.appointment_working_hours h
    where h.business_id = new.business_id
      and h.staff_id = new.staff_id
      and h.weekday = v_local_weekday;

    if not found then
      select h.* into v_hours
      from public.appointment_working_hours h
      where h.business_id = new.business_id
        and h.staff_id is null
        and h.weekday = v_local_weekday;
    end if;

    if v_hours.timezone is distinct from v_timezone then
      raise exception 'All schedules for a business must use one timezone'
        using errcode = '23514';
    end if;

    if not found or v_hours.is_closed then
      raise exception 'No working hours are configured for this day'
        using errcode = '23514';
    end if;

    if v_local_start::date <> v_local_end::date
       or v_local_start::time < v_hours.opens_at
       or v_local_end::time > v_hours.closes_at then
      raise exception 'Appointment is outside working hours'
        using errcode = '23514';
    end if;

    if v_hours.break_start is not null
       and v_local_start::time < v_hours.break_end
       and v_local_end::time > v_hours.break_start then
      raise exception 'Appointment overlaps the working-hours break'
        using errcode = '23514';
    end if;
  end if;

  if tg_op = 'UPDATE' and new.status is distinct from old.status then
    if not (
      (old.status = 'pending' and new.status in ('confirmed', 'cancelled'))
      or
      (old.status = 'confirmed' and new.status in ('cancelled', 'completed', 'no_show'))
    ) then
      raise exception 'Invalid appointment status transition'
        using errcode = '23514';
    end if;
  end if;

  return new;
end;
$function$;

create trigger appointments_validate_booking
before insert or update on public.appointments
for each row execute function private.validate_appointment_booking();

-- Public schema tables are no longer auto-exposed by default. Grant only
-- the operations required by the RLS policies and booking workflow.
grant usage on schema public to anon, authenticated;
grant select on public.appointment_services,
                public.appointment_staff,
                public.appointment_staff_services,
                public.appointment_working_hours
to anon, authenticated;
grant insert, update, delete on public.appointment_services,
                               public.appointment_staff,
                               public.appointment_staff_services,
                               public.appointment_working_hours
to authenticated;
grant select, insert on public.appointments to authenticated;
grant update (status) on public.appointments to authenticated;

-- One schedule per business/day and one per staff/day.
create unique index appointment_hours_business_day_unique
  on public.appointment_working_hours (business_id, weekday)
  where staff_id is null;
create unique index appointment_hours_staff_day_unique
  on public.appointment_working_hours (staff_id, weekday)
  where staff_id is not null;

-- Working-hours enforcement (including breaks) belongs in the availability/
-- booking RPC before production; the exclusion constraint still blocks overlap.

commit;
