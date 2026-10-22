-- Owner-only Market Masters admin portal.
-- Apply once to the existing project. The allowlisted Google account is the owner.
begin;
create schema if not exists mm_private;
create table if not exists mm_private.admin_accounts (
  email text primary key check (email = lower(trim(email))),
  created_at timestamptz not null default now()
);
alter table mm_private.admin_accounts enable row level security;
revoke all on mm_private.admin_accounts from public, anon, authenticated;
insert into mm_private.admin_accounts(email) values ('your-google-email@example.com') on conflict (email) do nothing;

create or replace function public.mm_is_admin()
returns boolean language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from mm_private.admin_accounts a
    where a.email = lower(coalesce(auth.jwt()->>'email',''))
  );
$$;
revoke all on function public.mm_is_admin() from public, anon;
grant execute on function public.mm_is_admin() to authenticated;

alter table public.rooms enable row level security;
alter table public.room_members enable row level security;
alter table public.team_decisions enable row level security;
alter table public.round_results enable row level security;
drop policy if exists "admin read all rooms" on public.rooms;
create policy "admin read all rooms" on public.rooms for select to authenticated using (public.mm_is_admin());
drop policy if exists "admin read all room members" on public.room_members;
create policy "admin read all room members" on public.room_members for select to authenticated using (public.mm_is_admin());
drop policy if exists "admin read all decisions" on public.team_decisions;
create policy "admin read all decisions" on public.team_decisions for select to authenticated using (public.mm_is_admin());
drop policy if exists "admin read all results" on public.round_results;
create policy "admin read all results" on public.round_results for select to authenticated using (public.mm_is_admin());

create or replace function public.mm_admin_rename_room(p_room uuid, p_name text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not public.mm_is_admin() then raise exception 'Administrator access required.'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 1 and 60 then raise exception 'Room name must be 1 to 60 characters.'; end if;
  update public.rooms set name=trim(p_name) where id=p_room;
  if not found then raise exception 'Classroom not found.'; end if;
end;
$$;
revoke all on function public.mm_admin_rename_room(uuid,text) from public, anon;
grant execute on function public.mm_admin_rename_room(uuid,text) to authenticated;
commit;

