-- Checks the rules in the numbered files with made-up data. Run by scripts/test-db.sh.
-- Any failed check stops the run. Everything is rolled back at the end.
begin;

-- Every table must have row-level security, including tables added later.
do $$
begin
  assert (select count(*) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') = 6,
    'expected 6 tables';
  assert not exists (
    select from pg_class
    where relnamespace = 'public'::regnamespace and relkind = 'r'
      and not (relrowsecurity and relforcerowsecurity)
  ), 'a table has no row-level security';
end $$;
\echo 'PASS  every table has row-level security'

-- Two businesses, each set up through the same user the API will use.
set local role booking_app;

select set_config('app.business_id', '00000000-0000-0000-0000-00000000000a', true) \g /dev/null
insert into businesses (id, name, key_hash) values ('00000000-0000-0000-0000-00000000000a', 'Test clinic A', sha256('key'));
insert into staff (id, business_id, name) values
  ('00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-00000000000a', 'Staff A1'),
  ('00000000-0000-0000-0000-0000000000a2', '00000000-0000-0000-0000-00000000000a', 'Staff A2');
insert into opening_hours values ('00000000-0000-0000-0000-00000000000a', 1, '09:00', '17:00');
insert into customers (id, business_id, name, email) values
  ('00000000-0000-0000-0000-0000000000ac', '00000000-0000-0000-0000-00000000000a', 'Customer A', 'a@example.com');
insert into bookings (id, business_id, staff_id, customer_id, starts_at, ends_at, code_hash) values
  ('00000000-0000-0000-0000-0000000000ab', '00000000-0000-0000-0000-00000000000a',
   '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000ac',
   '2030-01-07 10:00Z', '2030-01-07 10:30Z', sha256('code'));
insert into reminders (business_id, booking_id, due_at) values
  ('00000000-0000-0000-0000-00000000000a', '00000000-0000-0000-0000-0000000000ab', '2030-01-06 10:00Z');

select set_config('app.business_id', '00000000-0000-0000-0000-00000000000b', true) \g /dev/null
insert into businesses (id, name, key_hash) values ('00000000-0000-0000-0000-00000000000b', 'Test salon B', sha256('key'));
insert into staff (id, business_id, name) values
  ('00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-00000000000b', 'Staff B1');
insert into customers (id, business_id, name, email) values
  ('00000000-0000-0000-0000-0000000000bc', '00000000-0000-0000-0000-00000000000b', 'Customer B', 'b@example.com');
insert into bookings (id, business_id, staff_id, customer_id, starts_at, ends_at, code_hash) values
  ('00000000-0000-0000-0000-0000000000bb', '00000000-0000-0000-0000-00000000000b',
   '00000000-0000-0000-0000-0000000000b1', '00000000-0000-0000-0000-0000000000bc',
   '2030-01-07 10:00Z', '2030-01-07 10:30Z', sha256('code'));
insert into reminders (business_id, booking_id, due_at) values
  ('00000000-0000-0000-0000-00000000000b', '00000000-0000-0000-0000-0000000000bb', '2030-01-06 10:00Z');

-- Double bookings, as business A.
select set_config('app.business_id', '00000000-0000-0000-0000-00000000000a', true) \g /dev/null
do $$
declare
  a  constant uuid := '00000000-0000-0000-0000-00000000000a';
  s1 constant uuid := '00000000-0000-0000-0000-0000000000a1';
  s2 constant uuid := '00000000-0000-0000-0000-0000000000a2';
  c  constant uuid := '00000000-0000-0000-0000-0000000000ac';
begin
  begin
    insert into bookings (business_id, staff_id, customer_id, starts_at, ends_at, code_hash)
    values (a, s1, c, '2030-01-07 10:15Z', '2030-01-07 10:45Z', sha256('code'));
    assert false, 'an overlapping booking was accepted';
  exception when exclusion_violation then null;
  end;

  insert into bookings (business_id, staff_id, customer_id, starts_at, ends_at, code_hash) values
    (a, s1, c, '2030-01-07 10:30Z', '2030-01-07 11:00Z', sha256('code')),
    (a, s2, c, '2030-01-07 10:00Z', '2030-01-07 10:30Z', sha256('code'));

  begin
    update bookings set starts_at = '2030-01-07 10:15Z', ends_at = '2030-01-07 10:45Z'
    where staff_id = s1 and starts_at = '2030-01-07 10:30Z';
    assert false, 'a booking was moved onto a taken slot';
  exception when exclusion_violation then null;
  end;

  update bookings set status = 'cancelled' where id = '00000000-0000-0000-0000-0000000000ab';
  insert into bookings (business_id, staff_id, customer_id, starts_at, ends_at, code_hash)
  values (a, s1, c, '2030-01-07 10:00Z', '2030-01-07 10:30Z', sha256('code'));

  begin
    update bookings set status = 'booked' where id = '00000000-0000-0000-0000-0000000000ab';
    assert false, 'a cancelled booking came back onto a taken slot';
  exception when exclusion_violation then null;
  end;
end $$;
\echo 'PASS  overlapping bookings are refused, back-to-back and other staff are allowed'
\echo 'PASS  a cancelled slot can be booked again'

-- Keeping businesses apart, still as business A.
do $$
declare
  a constant uuid := '00000000-0000-0000-0000-00000000000a';
  b constant uuid := '00000000-0000-0000-0000-00000000000b';
  n integer;
begin
  assert (select count(*) from businesses) = 1, 'A can see another business';
  assert not exists (select from staff         where business_id = b), 'A can read staff of B';
  assert not exists (select from customers     where business_id = b), 'A can read customers of B';
  assert not exists (select from bookings      where business_id = b), 'A can read bookings of B';
  assert not exists (select from reminders     where business_id = b), 'A can read reminders of B';
  assert exists (select from bookings), 'A cannot read its own bookings';

  update bookings set status = 'cancelled' where business_id = b;
  get diagnostics n = row_count;
  assert n = 0, 'A changed bookings of B';

  begin
    insert into customers (business_id, name, email) values (b, 'x', 'x@example.com');
    assert false, 'A added a customer to B';
  exception when insufficient_privilege then null;
  end;

  begin
    update customers set business_id = b;
    assert false, 'A moved a customer to B';
  exception when insufficient_privilege then null;
  end;

  begin
    insert into bookings (business_id, staff_id, customer_id, starts_at, ends_at, code_hash)
    values (a, '00000000-0000-0000-0000-0000000000a1', '00000000-0000-0000-0000-0000000000bc',
            '2030-01-08 10:00Z', '2030-01-08 10:30Z', sha256('code'));
    assert false, 'A made a booking for a customer of B';
  exception when foreign_key_violation then null;
  end;

  begin
    delete from bookings;
    assert false, 'the API can delete bookings';
  exception when insufficient_privilege then null;
  end;
end $$;
\echo 'PASS  one business cannot read or change the data of another'

-- With no business set, the API sees nothing.
select set_config('app.business_id', '', true) \g /dev/null
do $$
begin
  assert (select count(*) from businesses) + (select count(*) from staff)
       + (select count(*) from opening_hours) + (select count(*) from customers)
       + (select count(*) from bookings) + (select count(*) from reminders) = 0,
    'rows are visible with no business set';
end $$;
\echo 'PASS  with no business set, nothing is visible'

-- The reminder worker.
set local role reminder_worker;
do $$
begin
  assert (select count(distinct business_id) from reminders) = 2, 'the worker cannot see all reminders';
  update reminders set sent_at = now();
  begin
    update reminders set due_at = now();
    assert false, 'the worker can change when a reminder is due';
  exception when insufficient_privilege then null;
  end;
  begin
    perform key_hash from businesses;
    assert false, 'the worker can read business key hashes';
  exception when insufficient_privilege then null;
  end;
  begin
    perform code_hash from bookings;
    assert false, 'the worker can read booking code hashes';
  exception when insufficient_privilege then null;
  end;
  begin
    update bookings set status = 'cancelled';
    assert false, 'the worker can change bookings';
  exception when insufficient_privilege then null;
  end;
end $$;
\echo 'PASS  the worker sees all reminders, can only mark them sent, and cannot read hashes'

rollback;
