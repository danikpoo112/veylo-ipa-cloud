-- Some preview tags are incorrectly marked as regular releases upstream.
create or replace function veylo_store.digest4() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('releases',coalesce((select jsonb_agg(r order by released desc,path) from
 (select x.* from veylo_store.releases x left join veylo_store.overrides o using(path)
 where not coalesce(o.hidden,false)
 and x.version !~* '(^|[.+_-])(alpha|beta|rc|canary|dev|nightly|preview|experimental|snapshot|next)[0-9]*([.+_-]|$)'
 order by released desc,path limit 60) r),'[]'::jsonb),
 'days',coalesce((select jsonb_agg(jsonb_build_array(d.path,d.day,d.pass,d.fail) order by d.day desc)
 from veylo_store.ru_days d left join veylo_store.overrides o using(path)
 where not coalesce(o.hidden,false) and d.day>=(now() at time zone 'Europe/Moscow')::date-6),'[]'::jsonb))
$$;
