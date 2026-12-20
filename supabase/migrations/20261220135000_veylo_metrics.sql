create index if not exists outbound_path5 on veylo_store.outbound(path);
create index if not exists reports_path5 on veylo_store.reports(path,submitted);
create index if not exists reviews_path5 on veylo_store.reviews(path);
create index if not exists ru_days_path5 on veylo_store.ru_days(path);

-- One random, opt-in browser ID. No account ID, arbitrary query text, or URL.
create table veylo_store.metrics5 (
 day date not null, browser uuid not null, ref text,
 subjects smallint[] not null default '{}', groups_seen smallint[] not null default '{}',
 primary key(day,browser)
);
create index metrics5_browser on veylo_store.metrics5(browser,day);
alter table veylo_store.metrics5 enable row level security;
revoke all on veylo_store.metrics5 from public,anon,authenticated;
create function veylo_store.metric5(device uuid,kind text,slot integer,source text) returns boolean language plpgsql security definer set search_path='' as $$
declare today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if device is null then return false;end if;
 if kind='erase' then delete from veylo_store.metrics5 where browser=device;return true;end if;
 if kind='visit' then
  insert into veylo_store.metrics5(day,browser,ref) values(today,device,case when source ~ '^[0-9a-f]{12}$' then source end) on conflict do nothing;
 elsif kind='search' and slot between 0 and 117 then
  update veylo_store.metrics5 set subjects=array_append(subjects,slot::smallint)
   where day=today and browser=device and not slot=any(subjects);
 elsif kind='category' and slot between 0 and 32 then
  update veylo_store.metrics5 set groups_seen=array_append(groups_seen,slot::smallint)
   where day=today and browser=device and not slot=any(groups_seen);
 else return false;end if;
 return true;
end$$;
create function public.store_metric5(device uuid,kind text,slot integer default null,source text default null)
 returns boolean language sql security invoker set search_path='' as $$select veylo_store.metric5(device,kind,slot,source)$$;
create function veylo_store.summary5() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if not exists(select from public.catalog_admins where user_id=auth.uid() and role='owner') then raise exception 'Restricted' using errcode='42501';end if;
 return (with days as (select * from veylo_store.metrics5 where day between today-29 and today),
 totals as (select browser,count(*) n from days group by browser)
 select jsonb_build_object(
 'today',(select count(*) from days where day=today),
 'week',(select count(distinct browser) from days where day>today-7),
 'month',(select count(*) from totals),
 'active',(select count(distinct browser) from days where day>today-7 and cardinality(subjects)+cardinality(groups_seen)>0),
 'returning',(select count(*) from totals where n>1),
 'referred',(select count(distinct browser) from days where ref is not null),
 'topics',(select jsonb_agg(t) from (select x,count(distinct browser) n from days,unnest(subjects) x group by x order by n desc,x limit 8)t),
 'categories',(select jsonb_agg(t) from (select x,count(distinct browser) n from days,unnest(groups_seen) x group by x order by n desc,x limit 8)t)));
end$$;
create function public.store_summary5() returns jsonb language sql stable security invoker set search_path='' as $$select veylo_store.summary5()$$;
revoke all on function public.store_metric5(uuid,text,integer,text),veylo_store.metric5(uuid,text,integer,text),public.store_summary5(),veylo_store.summary5() from public,anon,authenticated;
grant execute on function public.store_metric5(uuid,text,integer,text),veylo_store.metric5(uuid,text,integer,text) to anon,authenticated;
grant execute on function public.store_summary5(),veylo_store.summary5() to authenticated;
select cron.schedule('veylo-metrics-expiry','5 21 * * *',$job$delete from veylo_store.metrics5 where day<(now() at time zone 'Europe/Moscow')::date-29$job$);
