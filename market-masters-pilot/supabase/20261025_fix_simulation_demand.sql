-- Correct the Market Masters demand model.
-- Apply this migration to the existing Market Masters Supabase project.
-- Sales volume now responds to calculated market appeal instead of being fixed at the cap.
-- The single-team pilot reports market appeal rather than claiming 100% market share.
begin;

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

commit;
