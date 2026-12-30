-- Tables and rules for the booking platform. Run once, by scripts/apply-schema.sh.

-- Lets one constraint compare a staff member (equal) and a time range (overlapping).
create extension if not exists btree_gist;

-- The clinics and salons that use the platform.
create table businesses (
  id          uuid primary key default gen_random_uuid(),
  name        text not null,
  timezone    text not null default 'UTC',
  created_at  timestamptz not null default now()
);

-- The people who can be booked.
create table staff (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references businesses (id),
  name         text not null,
  unique (business_id, id)
);

-- When each business is open. Weekday 1 is Monday and 7 is Sunday. Times are local.
create table opening_hours (
  business_id  uuid not null references businesses (id),
  weekday      smallint not null check (weekday between 1 and 7),
  opens_at     time not null,
  closes_at    time not null,
  primary key (business_id, weekday, opens_at),
  check (closes_at > opens_at)
);

-- The people who book. All data in this project is made up.
create table customers (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references businesses (id),
  name         text not null,
  email        text not null,
  unique (business_id, id),
  unique (business_id, email)
);

-- The bookings. The foreign keys include business_id, so a booking can never
-- point to the staff or customers of another business.
create table bookings (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references businesses (id),
  staff_id     uuid not null,
  customer_id  uuid not null,
  starts_at    timestamptz not null,
  ends_at      timestamptz not null,
  status       text not null default 'booked' check (status in ('booked', 'cancelled')),
  created_at   timestamptz not null default now(),
  unique (business_id, id),
  check (ends_at > starts_at),
  foreign key (business_id, staff_id) references staff (business_id, id),
  foreign key (business_id, customer_id) references customers (business_id, id),

  -- Stops double bookings. One person cannot have two active bookings that overlap.
  -- Back-to-back bookings are fine, and cancelled bookings do not count.
  constraint no_double_booking exclude using gist (
    staff_id with =,
    tstzrange(starts_at, ends_at) with &&
  ) where (status = 'booked')
);

create index bookings_by_start on bookings (business_id, starts_at);
create index bookings_by_customer on bookings (business_id, customer_id);

-- One reminder per booking. An empty sent_at means it has not been sent.
create table reminders (
  id           uuid primary key default gen_random_uuid(),
  business_id  uuid not null references businesses (id),
  booking_id   uuid not null,
  due_at       timestamptz not null,
  sent_at      timestamptz,
  unique (business_id, booking_id),
  foreign key (business_id, booking_id) references bookings (business_id, id)
);

-- Helps the worker find reminders that are due.
create index reminders_unsent on reminders (due_at) where sent_at is null;

-- Returns the business the app is working for, or nothing if the app did not set one.
-- The app sets it in each transaction: set_config('app.business_id', '<id>', true)
create function current_business() returns uuid
  language sql stable
  return nullif(current_setting('app.business_id', true), '')::uuid;

-- Row-level security. With no matching policy, a user sees no rows.
-- "Force" makes the rules apply to the table owner too.
alter table businesses    enable row level security;
alter table businesses    force  row level security;
alter table staff         enable row level security;
alter table staff         force  row level security;
alter table opening_hours enable row level security;
alter table opening_hours force  row level security;
alter table customers     enable row level security;
alter table customers     force  row level security;
alter table bookings      enable row level security;
alter table bookings      force  row level security;
alter table reminders     enable row level security;
alter table reminders     force  row level security;

-- The booking API works for one business at a time.
create policy app_one_business on businesses    to booking_app using (id = current_business());
create policy app_one_business on staff         to booking_app using (business_id = current_business());
create policy app_one_business on opening_hours to booking_app using (business_id = current_business());
create policy app_one_business on customers     to booking_app using (business_id = current_business());
create policy app_one_business on bookings      to booking_app using (business_id = current_business());
create policy app_one_business on reminders     to booking_app using (business_id = current_business());

-- The reminder worker reads the reminders of every business.
create policy worker_read on businesses for select to reminder_worker using (true);
create policy worker_read on staff      for select to reminder_worker using (true);
create policy worker_read on customers  for select to reminder_worker using (true);
create policy worker_read on bookings   for select to reminder_worker using (true);
create policy worker_read on reminders  for select to reminder_worker using (true);
create policy worker_mark_sent on reminders for update to reminder_worker using (true);

-- Bookings are cancelled, not deleted, so the API gets no delete right on them.
grant select, insert, update on businesses, staff, customers, bookings, reminders to booking_app;
grant select, insert, update, delete on opening_hours to booking_app;

-- The worker can change only one thing: when a reminder was sent.
grant select on businesses, staff, customers, bookings, reminders to reminder_worker;
grant update (sent_at) on reminders to reminder_worker;
