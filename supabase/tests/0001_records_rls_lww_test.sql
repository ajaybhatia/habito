-- pgTAP tests for public.records RLS policies, constraints, LWW trigger, and FK cascade.
-- Run via: npx supabase test db

begin;

select plan(19);

-- Fixed UUIDs for deterministic tenant isolation tests.
-- Tenant A: 00000000-0000-0000-0000-00000000000a
-- Tenant B: 00000000-0000-0000-0000-00000000000b
-- Record 1: 11111111-1111-1111-1111-111111111111
-- Record 2: 22222222-2222-2222-2222-222222222222

insert into auth.users (id, aud, role, email)
values
  ('00000000-0000-0000-0000-00000000000a', 'authenticated', 'authenticated', 'tenant-a@habito.test'),
  ('00000000-0000-0000-0000-00000000000b', 'authenticated', 'authenticated', 'tenant-b@habito.test');

-- ---------------------------------------------------------------------------
-- 1. Schema constraints (collection regex, 128 KB data limit, device_id length)
-- ---------------------------------------------------------------------------

select throws_ok(
  $$insert into public.records (user_id, collection, id, data, updated_at, device_id)
    values ('00000000-0000-0000-0000-00000000000a', 'Bad-Name', '11111111-1111-1111-1111-111111111111', '{}'::jsonb, '2026-01-01T00:00:00Z', 'dev-a')$$,
  '23514',
  null,
  'invalid collection name fails check constraint'
);

select throws_ok(
  $$insert into public.records (user_id, collection, id, data, updated_at, device_id)
    values ('00000000-0000-0000-0000-00000000000a', 'habits', '11111111-1111-1111-1111-111111111111', jsonb_build_object('pad', repeat('x', 131072)), '2026-01-01T00:00:00Z', 'dev-a')$$,
  '23514',
  null,
  'data payload exceeding 128 KB fails check constraint'
);

select throws_ok(
  $$insert into public.records (user_id, collection, id, data, updated_at, device_id)
    values ('00000000-0000-0000-0000-00000000000a', 'habits', '11111111-1111-1111-1111-111111111111', '{}'::jsonb, '2026-01-01T00:00:00Z', '')$$,
  '23514',
  null,
  'empty device_id fails check constraint'
);

-- Seed one record for Tenant A as postgres before testing anon/tenant access.
insert into public.records (user_id, collection, id, data, updated_at, device_id, deleted_at)
values (
  '00000000-0000-0000-0000-00000000000a',
  'habits',
  '11111111-1111-1111-1111-111111111111',
  '{"name":"Read"}'::jsonb,
  '2026-01-01T10:00:00Z',
  'dev-b',
  null
);

-- ---------------------------------------------------------------------------
-- 2. Anonymous role denied select / insert / update / delete
-- ---------------------------------------------------------------------------

set local role anon;
select set_config('request.jwt.claim.sub', '', true);

select throws_ok(
  $$select * from public.records$$,
  '42501',
  null,
  'anon is denied select on public.records'
);

select throws_ok(
  $$insert into public.records (user_id, collection, id, data, updated_at, device_id)
    values ('00000000-0000-0000-0000-00000000000a', 'habits', '22222222-2222-2222-2222-222222222222', '{}'::jsonb, '2026-01-01T10:00:00Z', 'dev-anon')$$,
  '42501',
  null,
  'anon is denied insert on public.records'
);

select throws_ok(
  $$update public.records set data = '{"hack":true}'::jsonb
    where id = '11111111-1111-1111-1111-111111111111'$$,
  '42501',
  null,
  'anon is denied update on public.records'
);

select throws_ok(
  $$delete from public.records where id = '11111111-1111-1111-1111-111111111111'$$,
  '42501',
  null,
  'anon is denied delete on public.records'
);

-- ---------------------------------------------------------------------------
-- 3. Tenant isolation: Tenant B cannot read / modify / insert-for Tenant A
-- ---------------------------------------------------------------------------

set local role authenticated;
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000b', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000b","role":"authenticated"}', true);

select is(
  (select count(*)::int from public.records),
  0,
  'tenant B cannot read tenant A records'
);

select throws_ok(
  $$insert into public.records (user_id, collection, id, data, updated_at, device_id)
    values ('00000000-0000-0000-0000-00000000000a', 'habits', '22222222-2222-2222-2222-222222222222', '{}'::jsonb, '2026-01-01T10:00:00Z', 'dev-b')$$,
  '42501',
  null,
  'tenant B cannot insert records for tenant A'
);

update public.records
set data = '{"name":"Tampered"}'::jsonb,
    updated_at = '2026-01-02T00:00:00Z',
    device_id = 'dev-z'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

-- Verify as Tenant A that Tenant B's update had no effect.
select set_config('request.jwt.claim.sub', '00000000-0000-0000-0000-00000000000a', true);
select set_config('request.jwt.claims', '{"sub":"00000000-0000-0000-0000-00000000000a","role":"authenticated"}', true);

select is(
  (select data->>'name' from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'Read',
  'tenant B update did not modify tenant A record'
);

-- ---------------------------------------------------------------------------
-- 4. Client delete denied (even for row owner)
-- ---------------------------------------------------------------------------

select throws_ok(
  $$delete from public.records
    where user_id = '00000000-0000-0000-0000-00000000000a'
      and id = '11111111-1111-1111-1111-111111111111'$$,
  '42501',
  null,
  'authenticated client is denied delete on own records'
);

-- ---------------------------------------------------------------------------
-- 5. LWW trigger behavior (older updated_at, equal updated_at tie-break, resurrection)
-- ---------------------------------------------------------------------------

-- Snapshot initial server_seq in a transaction-local setting.
select set_config(
  'test.seq_initial',
  (select server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  true
);

-- 5a. Older updated_at is ignored without bumping server_seq.
update public.records
set data = '{"name":"Stale"}'::jsonb,
    updated_at = '2025-12-31T23:59:59Z',
    device_id = 'dev-z'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select is(
  (select data->>'name' || ':' || server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'Read:' || current_setting('test.seq_initial'),
  'LWW rejects older updated_at without bumping server_seq'
);

-- 5b. Equal updated_at with smaller device_id is ignored without bumping server_seq.
update public.records
set data = '{"name":"SmallerDevice"}'::jsonb,
    updated_at = '2026-01-01T10:00:00Z',
    device_id = 'dev-a'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select is(
  (select data->>'name' || ':' || server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'Read:' || current_setting('test.seq_initial'),
  'LWW rejects equal updated_at with smaller device_id without bumping server_seq'
);

-- 5c. Equal updated_at with equal device_id is ignored without bumping server_seq.
update public.records
set data = '{"name":"SameDevice"}'::jsonb,
    updated_at = '2026-01-01T10:00:00Z',
    device_id = 'dev-b'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select is(
  (select data->>'name' || ':' || server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'Read:' || current_setting('test.seq_initial'),
  'LWW rejects equal updated_at with equal device_id without bumping server_seq'
);

-- 5d. Equal updated_at with lexicographically greater device_id wins and bumps server_seq.
update public.records
set data = '{"name":"TieWin"}'::jsonb,
    updated_at = '2026-01-01T10:00:00Z',
    device_id = 'dev-c'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select ok(
  (select data->>'name' = 'TieWin' and server_seq > current_setting('test.seq_initial')::bigint
   from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'LWW accepts equal updated_at with greater device_id and bumps server_seq'
);

-- 5e. Newer tombstone sets deleted_at and bumps server_seq.
select set_config(
  'test.seq_before_tombstone',
  (select server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  true
);

update public.records
set deleted_at = '2026-01-02T10:00:00Z',
    updated_at = '2026-01-02T10:00:00Z',
    device_id = 'dev-a'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select ok(
  (select deleted_at = '2026-01-02T10:00:00Z'::timestamptz
      and server_seq > current_setting('test.seq_before_tombstone')::bigint
   from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'newer tombstone updates deleted_at and bumps server_seq'
);

-- 5f. Newer resurrection (deleted_at -> null) wins and bumps server_seq.
select set_config(
  'test.seq_before_resurrect',
  (select server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  true
);

update public.records
set data = '{"name":"Resurrected"}'::jsonb,
    deleted_at = null,
    updated_at = '2026-01-03T10:00:00Z',
    device_id = 'dev-a'
where user_id = '00000000-0000-0000-0000-00000000000a'
  and id = '11111111-1111-1111-1111-111111111111';

select ok(
  (select deleted_at is null
      and data->>'name' = 'Resurrected'
      and server_seq > current_setting('test.seq_before_resurrect')::bigint
   from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'newer resurrection clears deleted_at and bumps server_seq'
);

-- 5g. Upsert conflict with stale row keeps newer data and server_seq unchanged.
select set_config(
  'test.seq_before_upsert',
  (select server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  true
);

insert into public.records (user_id, collection, id, data, updated_at, device_id, deleted_at)
values (
  '00000000-0000-0000-0000-00000000000a',
  'habits',
  '11111111-1111-1111-1111-111111111111',
  '{"name":"StaleUpsert"}'::jsonb,
  '2026-01-02T00:00:00Z',
  'dev-z',
  '2026-01-02T00:00:00Z'
)
on conflict (user_id, collection, id) do update
set data = excluded.data,
    updated_at = excluded.updated_at,
    device_id = excluded.device_id,
    deleted_at = excluded.deleted_at;

select is(
  (select data->>'name' || ':' || server_seq::text from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'
     and id = '11111111-1111-1111-1111-111111111111'),
  'Resurrected:' || current_setting('test.seq_before_upsert'),
  'stale upsert keeps existing row and server_seq unchanged'
);

-- ---------------------------------------------------------------------------
-- 6. FK cascade on auth.users deletion removes all rows for that user
-- ---------------------------------------------------------------------------

reset role;

delete from auth.users where id = '00000000-0000-0000-0000-00000000000a';

select is(
  (select count(*)::int from public.records
   where user_id = '00000000-0000-0000-0000-00000000000a'),
  0,
  'deleting auth.users cascades and removes user records'
);

select * from finish();

rollback;
