-- MAOL 决赛冲刺 sync table. Paste all of this into Supabase > SQL Editor > New query, then Run.
-- It lives next to 45/space's "docs" table in the same project but is a separate table, so the two apps never mix.
-- Each row is one saved item (a problem's score, a day's tick, a mistake). Every user only sees their own rows.

create table if not exists public.docs_maol (
  uid        uuid        not null default auth.uid() references auth.users on delete cascade,
  path       text        not null,
  data       jsonb,
  deleted    boolean     not null default false,
  updated    bigint      not null default 0,
  synced_at  timestamptz not null default now(),
  primary key (uid, path)
);
create index if not exists docs_maol_uid_synced on public.docs_maol (uid, synced_at);

-- Signed-in users may use the table (rows are still limited to their own by the policy below).
-- New Supabase projects don't grant this by default; without it every sync fails with "permission denied".
grant select, insert, update, delete on public.docs_maol to authenticated;

alter table public.docs_maol enable row level security;
drop policy if exists "own rows" on public.docs_maol;
create policy "own rows" on public.docs_maol
  for all to authenticated
  using (uid = auth.uid())
  with check (uid = auth.uid());

-- Stamp the server time on every write, and never let an older edit overwrite a newer one.
create or replace function public.docs_maol_touch() returns trigger
language plpgsql as $$
begin
  if tg_op = 'UPDATE' and new.updated < old.updated then
    return old;
  end if;
  new.synced_at := clock_timestamp();
  return new;
end $$;

drop trigger if exists docs_maol_touch on public.docs_maol;
create trigger docs_maol_touch before insert or update on public.docs_maol
  for each row execute function public.docs_maol_touch();

-- Tell the API to pick up the new table right away (otherwise: "Could not find the table ... in the schema cache").
notify pgrst, 'reload schema';
