create or replace function veylo_store.pulse()
returns jsonb language sql stable security definer set search_path = '' as $$
 with clock as (select (now() at time zone 'Europe/Moscow')::date as today),
 leaders as (
   select v.path,v.hits from veylo_store.views v
   join veylo_store.services s using(path)
   left join veylo_store.overrides o using(path)
   cross join clock
   where v.day=today and not coalesce(o.hidden,false) and v.hits>0
   order by v.hits desc,v.path limit 10
 ), incidents as (
   select r.path,(r.submitted at time zone 'Europe/Moscow')::date as day,count(*) as reports
   from veylo_store.reports r join veylo_store.services s using(path)
   left join veylo_store.overrides o using(path) cross join clock
   where not r.works and not coalesce(o.hidden,false)
     and r.submitted >= ((today-6)::timestamp at time zone 'Europe/Moscow')
   group by 1,2 having count(*)>=2
 )
 select jsonb_build_object('day',(select today from clock),
  'leaders',coalesce((select jsonb_agg(l order by hits desc,path) from leaders l),'[]'::jsonb),
  'incidents',coalesce((select jsonb_agg(i order by day desc,path) from incidents i),'[]'::jsonb));
$$;
revoke all on function veylo_store.pulse() from public,anon,authenticated;
grant execute on function veylo_store.pulse() to anon,authenticated;
create or replace function public.store_pulse()
returns jsonb language sql stable security invoker set search_path = '' as $$
 select veylo_store.pulse();
$$;
revoke all on function public.store_pulse() from public;
grant execute on function public.store_pulse() to anon,authenticated;

