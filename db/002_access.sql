-- Adds what the API needs to know who is calling, and how long a slot is.
-- Only hashes are stored, so a copy of the database does not reveal any key or code.

alter table businesses
  add column key_hash bytea not null check (octet_length(key_hash) = 32),
  add column slot_minutes smallint not null default 30 check (slot_minutes between 5 and 240);

alter table bookings
  add column code_hash bytea not null check (octet_length(code_hash) = 32);

-- The worker never needs the hashes, so it can read only the other columns.
revoke select on businesses, bookings from reminder_worker;
grant select (id, name, timezone) on businesses to reminder_worker;
grant select (id, business_id, staff_id, customer_id, starts_at, ends_at, status)
  on bookings to reminder_worker;
