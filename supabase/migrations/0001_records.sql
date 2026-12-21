-- Increment 2: generic sync records table with RLS, LWW trigger, and monotonic server_seq cursor.
-- See docs/ARCHITECTURE.md and docs/adr/0004-generic-records-table-rls-lww.md.

create sequence public.records_seq;

create table public.records (
  user_id uuid not null references auth.users(id) on delete cascade,
  collection text not null check (collection ~ '^[a-z][a-z0-9_]{0,39}$'),
  id uuid not null,
  data jsonb not null default '{}'::jsonb check (octet_length(data::text) <= 131072),
  updated_at timestamptz not null,
  device_id text not null check (char_length(device_id) between 1 and 64),
  deleted_at timestamptz,
  server_seq bigint not null unique,
  primary key (user_id, collection, id)
);

create index records_pull_idx on public.records (user_id, server_seq);

create or replace function public.records_apply_lww()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' then
    if new.updated_at < old.updated_at
       or (new.updated_at = old.updated_at and new.device_id collate "C" <= old.device_id collate "C") then
      return old;
    end if;
  end if;

  new.server_seq := nextval('public.records_seq');
  return new;
end;
$$;

create trigger records_lww_trigger
  before insert or update on public.records
  for each row
  execute function public.records_apply_lww();

alter table public.records enable row level security;

revoke all on table public.records from anon;
revoke all on sequence public.records_seq from anon;
revoke delete on table public.records from authenticated;

grant select, insert, update on table public.records to authenticated;
grant usage, select on sequence public.records_seq to authenticated;

create policy records_select_own on public.records
  for select to authenticated
  using (user_id = (select auth.uid()));

create policy records_insert_own on public.records
  for insert to authenticated
  with check (user_id = (select auth.uid()));

create policy records_update_own on public.records
  for update to authenticated
  using (user_id = (select auth.uid()))
  with check (user_id = (select auth.uid()));

-- No delete policy: clients only tombstone; only auth.users deletion (cascade) removes rows.
