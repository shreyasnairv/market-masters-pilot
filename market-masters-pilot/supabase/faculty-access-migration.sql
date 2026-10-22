-- Apply once to the existing Market Masters Supabase project.
-- This removes the old unprotected room-creation RPC and replaces it with a
-- version that validates a six-digit faculty PIN stored with bcrypt.
begin;

create extension if not exists pgcrypto with schema extensions;
create schema if not exists mm_private;
revoke all on schema mm_private from public, anon, authenticated;
create table if not exists mm_private.faculty_settings (
  singleton boolean primary key default true check (singleton),
  faculty_code_hash text not null
);
alter table mm_private.faculty_settings alter column faculty_code_hash type text using faculty_code_hash::text;
alter table mm_private.faculty_settings enable row level security;
create table if not exists mm_private.faculty_pin_attempts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  failed_attempts integer not null default 0 check (failed_attempts between 0 and 5),
  window_started_at timestamptz not null default now()
);
alter table mm_private.faculty_pin_attempts enable row level security;
revoke all on all tables in schema mm_private from public, anon, authenticated;

drop function if exists public.mm_create_room(text);
create or replace function public.mm_create_room(p_name text,p_faculty_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_room public.rooms; v_code text; v_expected text; v_failed integer; v_window timestamptz;
begin
  if v_user is null then raise exception 'Sign in first.'; end if;
  if char_length(trim(coalesce(p_name,''))) not between 1 and 60 then raise exception 'Room name must be 1 to 60 characters.'; end if;
  if p_faculty_code is null or p_faculty_code !~ '^[0-9]{6}$' then raise exception 'Enter a six-digit faculty PIN.'; end if;
  select failed_attempts,window_started_at into v_failed,v_window from mm_private.faculty_pin_attempts where user_id=v_user;
  if coalesce(v_failed,0)>=5 and v_window>now()-interval '15 minutes' then
    return jsonb_build_object('error','Too many incorrect PIN attempts. Please wait 15 minutes and try again.');
  end if;
  select faculty_code_hash into v_expected from mm_private.faculty_settings where singleton=true;
  if v_expected is null then raise exception 'Faculty access code is not configured. Ask the site administrator.'; end if;
  if extensions.crypt(p_faculty_code,v_expected)<>v_expected then
    insert into mm_private.faculty_pin_attempts(user_id,failed_attempts,window_started_at) values(v_user,1,now())
    on conflict (user_id) do update set
      failed_attempts=case when mm_private.faculty_pin_attempts.window_started_at<=now()-interval '15 minutes' then 1 else least(mm_private.faculty_pin_attempts.failed_attempts+1,5) end,
      window_started_at=case when mm_private.faculty_pin_attempts.window_started_at<=now()-interval '15 minutes' then now() else mm_private.faculty_pin_attempts.window_started_at end;
    return jsonb_build_object('error','That PIN is incorrect. Check it and try again.');
  end if;
  delete from mm_private.faculty_pin_attempts where user_id=v_user;
  loop
    v_code := upper(encode(extensions.gen_random_bytes(6),'hex'));
    exit when not exists(select 1 from public.rooms where join_code=v_code);
  end loop;
  insert into public.rooms(name,join_code,owner_id) values(trim(p_name),v_code,v_user) returning * into v_room;
  insert into public.room_members(room_id,user_id,role) values(v_room.id,v_user,'faculty');
  return to_jsonb(v_room);
end $$;

revoke all on function public.mm_create_room(text,text) from public, anon;
grant execute on function public.mm_create_room(text,text) to authenticated;
commit;
