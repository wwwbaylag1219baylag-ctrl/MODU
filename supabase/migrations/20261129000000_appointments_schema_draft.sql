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
  customer_id uuid not null references auth.users(id) on delete restrict,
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
create policy "customers and owners read relevant appointments"
on public.appointments for select to authenticated
using (
  customer_id = (select auth.uid())
  or exists (
    select 1 from public.businesses b
    where b.id = business_id and b.owner_id = (select auth.uid())
  )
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
);

-- Business owners can update only their own business bookings.
create policy "owners update own appointments"
on public.appointments for update to authenticated
using (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
))
with check (exists (
  select 1 from public.businesses b
  where b.id = business_id and b.owner_id = (select auth.uid())
));

-- Grants, admin policy integration, safe status transitions, and customer cancellation
-- are intentionally left for a follow-up after reviewing current project conventions.

commit;
