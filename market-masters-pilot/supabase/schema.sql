-- Market Masters multiplayer pilot: one room, one shared team, up to five players.
-- Apply in the Supabase SQL editor or with Supabase CLI migrations.
create extension if not exists pgcrypto with schema extensions;

create table if not exists public.rooms (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(name) between 1 and 60),
  join_code text not null unique,
  owner_id uuid not null references auth.users(id),
  current_round integer not null default 1 check (current_round between 1 and 4),
  status text not null default 'active' check (status in ('active','complete')),
  market_event text not null default 'none' check (market_event in ('none','price','viral','cost','entrant','influencer','claims')),
  created_at timestamptz not null default now()
);
create table if not exists public.room_members (
  room_id uuid not null references public.rooms(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('faculty','student')),
  joined_at timestamptz not null default now(),
  primary key (room_id,user_id)
);
create table if not exists public.team_decisions (
  room_id uuid not null references public.rooms(id) on delete cascade,
  round_no integer not null check (round_no between 1 and 4),
  decision jsonb not null,
  status text not null default 'draft' check (status in ('draft','submitted')),
  updated_by uuid not null references auth.users(id),
  updated_at timestamptz not null default now(),
  primary key (room_id,round_no)
);
create table if not exists public.round_results (
  room_id uuid not null references public.rooms(id) on delete cascade,
  round_no integer not null check (round_no between 1 and 4),
  result jsonb not null,
  published_at timestamptz not null default now(),
  primary key (room_id,round_no)
);

-- Faculty access codes are stored only as a hash in a non-API schema.
create schema if not exists mm_private;
revoke all on schema mm_private from public, anon, authenticated;
create table if not exists mm_private.faculty_settings (
  singleton boolean primary key default true check (singleton),
  faculty_code_hash text not null
);
alter table mm_private.faculty_settings enable row level security;
create table if not exists mm_private.faculty_pin_attempts (
  user_id uuid primary key references auth.users(id) on delete cascade,
  failed_attempts integer not null default 0 check (failed_attempts between 0 and 5),
  window_started_at timestamptz not null default now()
);
alter table mm_private.faculty_pin_attempts enable row level security;
revoke all on all tables in schema mm_private from public, anon, authenticated;

create or replace function public.mm_is_member(p_room uuid)
returns boolean language sql stable security definer set search_path = '' as $$
  select exists(select 1 from public.room_members m where m.room_id=p_room and m.user_id=(select auth.uid()))
$$;
revoke all on function public.mm_is_member(uuid) from public;
grant execute on function public.mm_is_member(uuid) to authenticated;

alter table public.rooms enable row level security;
alter table public.room_members enable row level security;
alter table public.team_decisions enable row level security;
alter table public.round_results enable row level security;
drop policy if exists room_read_members on public.rooms;
create policy room_read_members on public.rooms for select to authenticated using (public.mm_is_member(id));
drop policy if exists members_read_roster on public.room_members;
create policy members_read_roster on public.room_members for select to authenticated using (public.mm_is_member(room_id));
drop policy if exists decisions_read_members on public.team_decisions;
create policy decisions_read_members on public.team_decisions for select to authenticated using (public.mm_is_member(room_id));
drop policy if exists results_read_members on public.round_results;
create policy results_read_members on public.round_results for select to authenticated using (public.mm_is_member(room_id));
revoke all on public.rooms, public.room_members, public.team_decisions, public.round_results from anon, authenticated;
grant select on public.rooms, public.room_members, public.team_decisions, public.round_results to authenticated;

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
create or replace function public.mm_join_room(p_code text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_user uuid := auth.uid(); v_room public.rooms;
begin
  if v_user is null then raise exception 'Sign in first.'; end if;
  select * into v_room from public.rooms where join_code=upper(trim(coalesce(p_code,''))) and status='active' for update;
  if not found then raise exception 'Room code is invalid or the room is complete.'; end if;
  if not exists(select 1 from public.room_members where room_id=v_room.id and user_id=v_user) then
    if (select count(*) from public.room_members where room_id=v_room.id and role='student') >= 5 then raise exception 'This room already has five student places filled.'; end if;
    insert into public.room_members(room_id,user_id,role) values(v_room.id,v_user,'student');
  end if;
  return to_jsonb(v_room);
end $$;

create or replace function public.mm_save_decision(p_room uuid,p_decision jsonb,p_submit boolean default false)
returns void language plpgsql security definer set search_path = '' as $$
declare v_round int; v_status text; v_budget jsonb; v_total numeric;
begin
  if not public.mm_is_member(p_room) then raise exception 'You are not a member of this room.'; end if;
  if p_submit and not exists(select 1 from public.room_members where room_id=p_room and user_id=auth.uid() and role='faculty') then raise exception 'Only faculty can submit and lock team decisions.'; end if;
  select current_round,status into v_round,v_status from public.rooms where id=p_room for update;
  if v_status <> 'active' then raise exception 'This room has completed all rounds.'; end if;
  if exists(select 1 from public.team_decisions where room_id=p_room and round_no=v_round and status='submitted') then raise exception 'Decisions are already submitted and locked.'; end if;
  if p_decision is null or p_decision->>'segment' is null or p_decision->>'position' is null or p_decision->>'channel' is null or p_decision->>'response' is null or p_decision->>'price' is null or p_decision->>'presentation' is null or p_decision->'budget' is null then raise exception 'A required decision is missing.'; end if;
  if p_decision->>'segment' not in ('students','professionals','fitness','families','premium') or p_decision->>'position' not in ('health','energy','lifestyle','value') or p_decision->>'channel' not in ('digital','influencer','retail','sampling') or p_decision->>'response' not in ('match','value','bundle','reposition') then raise exception 'A decision contains an invalid choice.'; end if;
  if (p_decision->>'price')::numeric not in (60,70,80,90,100) then raise exception 'Choose a permitted price.'; end if;
  if (p_decision->>'presentation')::numeric not between 0 and 10 then raise exception 'Justification score must be from 0 to 10.'; end if;
  v_budget:=p_decision->'budget';
  if v_budget is null then raise exception 'Budget allocation is missing.'; end if;
  if exists(select 1 from jsonb_each_text(v_budget) e where e.key not in ('product','digital','influencer','retail','research','sampling') or e.value !~ '^\d{1,2}$' or e.value::numeric > 50) then raise exception 'Budget amounts must be whole numbers from 0 to 50.'; end if;
  select coalesce(sum(value::numeric),0) into v_total from jsonb_each_text(v_budget);
  if v_total<>50 or (select count(*) from jsonb_object_keys(v_budget))<>6 then raise exception 'Budget must total exactly 50 lakh across all six categories.'; end if;
  insert into public.team_decisions(room_id,round_no,decision,status,updated_by)
  values(p_room,v_round,p_decision,case when p_submit then 'submitted' else 'draft' end,auth.uid())
  on conflict(room_id,round_no) do update set decision=excluded.decision,status=excluded.status,updated_by=excluded.updated_by,updated_at=now();
end $$;

create or replace function public.mm_set_event(p_room uuid,p_event text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.room_members where room_id=p_room and user_id=auth.uid() and role='faculty') then raise exception 'Only faculty can change the market event.'; end if;
  if p_event not in ('none','price','viral','cost','entrant','influencer','claims') then raise exception 'Invalid market event.'; end if;
  update public.rooms set market_event=p_event where id=p_room and status='active';
  if not found then raise exception 'Room is not active.'; end if;
end $$;

create or replace function public.mm_run_round(p_room uuid)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare v_room public.rooms; v_d jsonb; v_b jsonb; v_event text; v_fit numeric:=65; v_appeal numeric; v_price numeric; v_units numeric; v_revenue numeric; v_profit numeric; v_roi numeric; v_awareness numeric; v_satisfaction numeric; v_profit_score numeric; v_eff numeric; v_response numeric; v_score numeric; v_result jsonb;
begin
  if not exists(select 1 from public.room_members where room_id=p_room and user_id=auth.uid() and role='faculty') then raise exception 'Only faculty can run a round.'; end if;
  select * into v_room from public.rooms where id=p_room for update;
  if v_room.status<>'active' then raise exception 'This room is complete.'; end if;
  select decision into v_d from public.team_decisions where room_id=p_room and round_no=v_room.current_round and status='submitted' for update;
  if v_d is null then raise exception 'Submit the team decisions before running the round.'; end if;
  if exists(select 1 from public.round_results where room_id=p_room and round_no=v_room.current_round) then raise exception 'This round has already been processed.'; end if;
  v_b:=v_d->'budget'; v_event:=v_room.market_event; v_price:=(v_d->>'price')::numeric;
  if (v_d->>'position') in (case v_d->>'segment' when 'students' then 'value' when 'professionals' then 'energy' when 'fitness' then 'health' when 'families' then 'value' else 'lifestyle' end, case v_d->>'segment' when 'students' then 'lifestyle' when 'professionals' then 'health' when 'fitness' then 'energy' when 'families' then 'health' else 'health' end) then v_fit:=v_fit+18; else v_fit:=v_fit-12; end if;
  if ((v_d->>'segment') in ('students','families') and v_price<=70) or ((v_d->>'segment') in ('fitness','premium') and v_price>=80) or ((v_d->>'segment')='professionals' and v_price between 70 and 90) then v_fit:=v_fit+8; end if;
  if (v_b->>'research')::numeric>=5 then v_fit:=v_fit+5; end if;
  v_fit:=greatest(20,least(96,v_fit));
  v_appeal:=35+v_fit*.42+least(12,(v_b->>'digital')::numeric*.55)+least(9,(v_b->>'influencer')::numeric*.65)+least(11,(v_b->>'retail')::numeric*.55)+least(8,(v_b->>'sampling')::numeric*.75)+least(7,(v_b->>'research')::numeric*.8)+least(4,(v_b->>'product')::numeric*.5);
  v_appeal:=v_appeal-abs(v_price-(case v_d->>'segment' when 'students' then 65 when 'professionals' then 80 when 'fitness' then 85 when 'families' then 65 else 95 end))*.42;
  v_appeal:=v_appeal+case v_d->>'channel' when 'digital' then least(7,(v_b->>'digital')::numeric*.25) when 'influencer' then least(7,(v_b->>'influencer')::numeric*.55) when 'retail' then least(7,(v_b->>'retail')::numeric*.3) else least(7,(v_b->>'sampling')::numeric*.5) end;
  if v_event='price' then v_appeal:=v_appeal+case v_d->>'response' when 'match' then 8 when 'bundle' then 5 when 'value' then 2 else 1 end; if v_d->>'segment' in ('students','families') and v_d->>'response'<>'match' then v_appeal:=v_appeal-5; end if; if v_d->>'response'='match' then v_appeal:=v_appeal-greatest(0,(v_price*.15)/2); end if; end if;
  if v_event='viral' then v_appeal:=v_appeal+case when (v_b->>'research')::numeric>=5 then 4 else -5 end; end if;
  if v_event='cost' and v_d->>'channel'='retail' then v_appeal:=v_appeal-5; end if;
  if v_event='entrant' and v_d->>'position'='health' then v_appeal:=v_appeal-7; end if;
  if v_event='influencer' and v_d->>'channel'='influencer' then v_appeal:=v_appeal-least(12,(v_b->>'influencer')::numeric*.6); end if;
  if v_event='claims' and v_d->>'position'='health' then v_appeal:=v_appeal+case when (v_b->>'research')::numeric>=5 then 4 else -8 end; end if;
  v_appeal:=greatest(5,v_appeal);
  -- Demand responds to market appeal, so better decisions can change sales volume.
  -- Base demand is 30,000 units plus 900 units per appeal point, bounded for classroom balance.
  v_units:=round((30000 + v_appeal*900)*(case when v_event='viral' then .9 else 1 end));
  if v_room.current_round=1 then v_units:=round(v_units*.78); end if;
  v_units:=greatest(25000,least(140000,v_units));
  v_revenue:=v_units*v_price;
  v_profit:=v_revenue-v_units*40-5000000-10000000-case when v_event='cost' and v_d->>'channel'='retail' then v_units*3 else 0 end;
  v_roi:=((v_revenue-v_units*40-(case when v_event='cost' and v_d->>'channel'='retail' then v_units*3 else 0 end)-5000000)/5000000)*100;
  v_awareness:=greatest(15,least(95,round(20+(v_b->>'digital')::numeric*1.5+(v_b->>'influencer')::numeric*1.4+(v_b->>'sampling')::numeric*.8+v_fit*.15-case when v_event='viral' then 8 else 0 end)));
  v_satisfaction:=greatest(25,least(95,round(50+v_fit*.3+case when (v_b->>'research')::numeric>=5 then 5 else 0 end-case when v_price>90 then 5 else 0 end-case when v_event='claims' and v_d->>'position'='health' and (v_b->>'research')::numeric<5 then 12 else 0 end)));
  v_profit_score:=greatest(0,least(25,((v_profit/1000000+5)/20)*25));
  v_eff:=greatest(0,least(15,(v_roi+50)/10));
  v_response:=case when v_event='none' then 7 when v_event='price' and v_d->>'response' in ('match','bundle') then 9 when (v_b->>'research')::numeric>=5 then 8 else 5 end;
  v_score:=round(v_profit_score+20+v_fit/100*20+v_eff+v_response+(v_d->>'presentation')::numeric);
  v_result:=jsonb_build_object('round',v_room.current_round,'event',v_event,'units',v_units,'revenue',v_revenue,'profit',v_profit,'roi',round(v_roi,1),'marketAppeal',round(v_appeal,1),'awareness',v_awareness,'satisfaction',v_satisfaction,'fit',v_fit,'score',greatest(0,least(100,v_score)),'budget',5000000,'price',v_price);
  insert into public.round_results(room_id,round_no,result) values(p_room,v_room.current_round,v_result);
  if v_room.current_round=4 then update public.rooms set status='complete' where id=p_room; else update public.rooms set current_round=current_round+1 where id=p_room; end if;
  return v_result;
end $$;

revoke all on function public.mm_create_room(text,text), public.mm_join_room(text), public.mm_save_decision(uuid,jsonb,boolean), public.mm_set_event(uuid,text), public.mm_run_round(uuid) from public, anon;
grant execute on function public.mm_create_room(text,text), public.mm_join_room(text), public.mm_save_decision(uuid,jsonb,boolean), public.mm_set_event(uuid,text), public.mm_run_round(uuid) to authenticated;

-- Realtime is used for room, decision, and result changes. Add tables once per project.
alter publication supabase_realtime add table public.rooms;
alter publication supabase_realtime add table public.team_decisions;
alter publication supabase_realtime add table public.round_results;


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

