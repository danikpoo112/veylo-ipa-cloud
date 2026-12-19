create extension if not exists pg_cron;
create extension if not exists pg_net with schema extensions;
-- HTTP headers contain only a scoped job token. Queue contents are private.
revoke select on net.http_request_queue from public,anon,authenticated;
create table veylo_store.ru_status(
 path text primary key references veylo_store.services(path) on delete cascade,
 ok boolean not null, streak integer not null, checked timestamptz not null default now(), recovered timestamptz
);
create table veylo_store.devices(
 endpoint text primary key, uid uuid not null references auth.users(id) on delete cascade,
 keys jsonb not null, created timestamptz not null default now(), cursor_at timestamptz not null default now(),
 attempts int not null default 0
);
create index devices_uid on veylo_store.devices(uid);
alter table veylo_store.devices enable row level security;
alter table veylo_store.ru_status enable row level security;
revoke all on veylo_store.devices,veylo_store.ru_status from public,anon,authenticated;
select vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'veylo_worker_key');
select vault.create_secret(encode(extensions.gen_random_bytes(32),'hex'),'veylo_ru_ingest');

create function veylo_store.signals() returns jsonb language sql stable security definer set search_path='' as $$
 with clock as (select (now() at time zone 'Europe/Moscow')::date today),
 base as (
 select v.path,v.day,v.hits,c.today from veylo_store.views v join veylo_store.services s using(path)
 left join veylo_store.overrides o using(path) cross join clock c
 where not coalesce(o.hidden,false) and v.day between c.today-29 and c.today
 ), counts as (
 select path,sum(hits) as hits,coalesce(sum(hits) filter(where day>today-7),0) as recent,
 coalesce(sum(hits) filter(where day between today-13 and today-7),0) as prior from base group by path
 ), rising as (
 select path,recent as hits,prior,recent-prior as gain from counts
 where recent>prior and recent>=3 and (select min(day) from base)<=(select today-13 from clock)
 order by gain desc,path limit 10
 ), monthly as (select path,hits from counts order by hits desc,path limit 10)
 select veylo_store.pulse() || jsonb_build_object(
 'since',(select min(day) from base),
 'month',coalesce((select jsonb_agg(m order by hits desc,path) from monthly m),'[]'),
 'rising',coalesce((select jsonb_agg(r order by gain desc,path) from rising r),'[]'),
 'ru',coalesce((select jsonb_object_agg(r.path,jsonb_build_array(r.ok,r.streak,r.checked)) from veylo_store.ru_status r
 left join veylo_store.overrides o using(path) where not coalesce(o.hidden,false) and r.checked>now()-interval '6 hours'),'{}'),
 'pushKey',(select decrypted_secret::jsonb->>'publicKey' from vault.decrypted_secrets where name='veylo_vapid')
 );
$$;
revoke all on function veylo_store.signals() from public;
grant execute on function veylo_store.signals() to anon,authenticated;
create or replace function public.store_pulse() returns jsonb language sql stable security invoker set search_path='' as $$select veylo_store.signals()$$;

create function veylo_store.set_device(sub jsonb, enabled boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); ep text:=sub->>'endpoint';
begin
 if me is null then raise exception 'login required';end if;
 if not enabled then delete from veylo_store.devices where uid=me and endpoint=ep;return true; end if;
 if ep is null or ep !~ '^https://(web[.]push[.]apple[.]com|fcm[.]googleapis[.]com|updates[.]push[.]services[.]mozilla[.]com)/[a-zA-Z0-9_:/.-]{10,1800}$'
    or coalesce(sub#>>'{keys,p256dh}','') !~ '^[A-Za-z0-9_-]{87}$' or coalesce(sub#>>'{keys,auth}','') !~ '^[A-Za-z0-9_-]{22}$'
    or length(sub::text)>2600 then raise exception 'invalid subscription'; end if;
 perform pg_advisory_xact_lock(hashtext(me::text));
 if (select count(*) from veylo_store.devices where uid=me and endpoint<>ep)>=5 then raise exception 'device limit';end if;
 insert into veylo_store.devices as d(endpoint,uid,keys) values(ep,me,sub->'keys')
 on conflict(endpoint) do update set keys=excluded.keys,attempts=0 where d.uid=me;
 return found;
end$$;
revoke all on function veylo_store.set_device(jsonb,boolean) from public,anon;
grant execute on function veylo_store.set_device(jsonb,boolean) to authenticated;
create function public.store_device(sub jsonb,enabled boolean) returns boolean language sql security invoker set search_path='' as $$select veylo_store.set_device(sub,enabled)$$;
revoke all on function public.store_device(jsonb,boolean) from public,anon;
grant execute on function public.store_device(jsonb,boolean) to authenticated;

create function public.veylo_worker(op text,token text,payload jsonb default '{}') returns jsonb language plpgsql security definer set search_path='' as $$
declare k jsonb; stamp timestamptz:=now();
begin
 if token is null or not exists(select from vault.decrypted_secrets where name=case when op='ru' then 'veylo_ru_ingest' else 'veylo_worker_key' end and decrypted_secret=token) then raise exception 'forbidden';end if;
 if op='ru' then
  insert into veylo_store.ru_status as r(path,ok,streak)
  select t.key,t.value::boolean,1 from jsonb_each(payload) t join veylo_store.services s on s.path=t.key where jsonb_typeof(t.value)='boolean'
  on conflict(path) do update set ok=excluded.ok,checked=stamp,
   streak=case when r.ok=excluded.ok and r.checked>stamp-interval '6 hours' then least(r.streak+1,100) else 1 end,
   recovered=case when excluded.ok and not r.ok and r.streak>=2 then 'infinity'::timestamptz when excluded.ok and r.ok and r.recovered='infinity'::timestamptz and r.streak=1 then stamp when not excluded.ok then null else r.recovered end
   where r.checked < stamp-interval '15 minutes';
  return 'true';
 end if;
 if op='init' then
  perform pg_advisory_xact_lock(40233);
  if not exists(select from vault.secrets where name='veylo_vapid') then perform vault.create_secret(payload::text,'veylo_vapid');end if;
  return 'true';
 end if;
 if op='take' then
  select decrypted_secret::jsonb into k from vault.decrypted_secrets where name='veylo_vapid';
  return jsonb_build_object('key',k,'time',stamp,'jobs',coalesce((select jsonb_agg(j) from (
   select d.endpoint,d.keys,d.cursor_at,exists(
    select from public.store_bookmarks b join veylo_store.ru_status r on b.service_path=r.path
    where b.user_id=d.uid and r.ok and r.streak>=2 and r.recovered>d.cursor_at and r.checked>stamp-interval '6 hours'
   ) as restored
   from veylo_store.devices d where d.cursor_at<stamp-interval '8 minutes' order by d.cursor_at limit 40
  )j),'[]'));
 end if;
 if op='finish' then
  delete from veylo_store.devices where endpoint in (select jsonb_array_elements_text(payload->'gone'));
  update veylo_store.devices set cursor_at=(payload->>'time')::timestamptz,attempts=0 where endpoint in (select jsonb_array_elements_text(payload->'done'));
  update veylo_store.devices set attempts=attempts+1 where endpoint in (select jsonb_array_elements_text(payload->'retry'));
  delete from veylo_store.devices where attempts>=12;
  return 'true';
 end if;
 raise exception 'unknown operation';
end$$;
revoke all on function public.veylo_worker(text,text,jsonb) from public,anon,authenticated;
grant execute on function public.veylo_worker(text,text,jsonb) to service_role;

create function veylo_store.notify_tick() returns bigint language sql security definer set search_path='' as $$
 select net.http_post(
 url:='https://hsebrtllstatcztmdpxe.supabase.co/functions/v1/veylo-notify',
 headers:=jsonb_build_object('Content-Type','application/json','x-worker', (select decrypted_secret from vault.decrypted_secrets where name='veylo_worker_key')),
 body:='{}'::jsonb,timeout_milliseconds:=45000)
 where exists(select from veylo_store.devices) or not exists(select from vault.secrets where name='veylo_vapid')
$$;
revoke all on function veylo_store.notify_tick() from public,anon,authenticated;
select cron.schedule('veylo-notify','*/15 * * * *','select veylo_store.notify_tick()');
