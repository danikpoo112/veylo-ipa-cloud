-- Only the owner can read settings. No browsing history is synced.
create table veylo_store.personal4 (
 uid uuid primary key references auth.users on delete cascade,
 prefs jsonb not null check(jsonb_typeof(prefs)='object' and octet_length(prefs::text)<=32768),
 rev bigint not null default 1
);
alter table veylo_store.personal4 enable row level security;
revoke all on veylo_store.personal4 from anon,authenticated,public;
create function veylo_store.settings4(payload jsonb, expected bigint) returns jsonb
language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); item veylo_store.personal4;
begin
 if me is null then raise exception 'Login required'; end if;
 if payload is null then
  select * into item from veylo_store.personal4 where uid=me;
 elsif expected=0 then
  insert into veylo_store.personal4(uid,prefs) values(me,payload) on conflict do nothing returning * into item;
 else
  update veylo_store.personal4 set prefs=payload,rev=rev+1 where uid=me and rev=expected returning * into item;
 end if;
 if payload is not null and item.uid is null then raise exception 'Reload preferences' using errcode='40001'; end if;
 return jsonb_build_object('rev',coalesce(item.rev,0),'prefs',item.prefs);
end$$;
create function public.store_settings4(payload jsonb default null, expected bigint default 0)
 returns jsonb language sql security invoker set search_path='' as $$select veylo_store.settings4(payload,expected)$$;
revoke all on function public.store_settings4(jsonb,bigint),veylo_store.settings4(jsonb,bigint) from public,anon;
grant execute on function public.store_settings4(jsonb,bigint),veylo_store.settings4(jsonb,bigint) to authenticated;

create table veylo_store.release_sources (
 path text primary key references veylo_store.services(path), repo text unique not null,
 request_id bigint, checked timestamptz, status integer
);
insert into veylo_store.release_sources(path,repo) values
 ('vuejs.org','vuejs/core'),('react.dev','facebook/react'),('deno.com','denoland/deno'),
 ('nodejs.org','nodejs/node'),('penpot.app','penpot/penpot'),('excalidraw.com','excalidraw/excalidraw'),
 ('vite.dev','vitejs/vite'),('nuxt.com','nuxt/nuxt'),('getbootstrap.com','twbs/bootstrap'),
 ('kubernetes.io','kubernetes/kubernetes'),('tailwindcss.com','tailwindlabs/tailwindcss'),('www.typescriptlang.org','microsoft/TypeScript');
create table veylo_store.releases (
 path text references veylo_store.release_sources on delete cascade,
 version text, released timestamptz not null, url text not null,primary key(path,version)
);
create table veylo_store.ru_days(
 path text references veylo_store.services on delete cascade, day date, pass int not null, fail int not null, primary key(day,path)
);
alter table veylo_store.ru_days enable row level security;
alter table veylo_store.release_sources enable row level security;
alter table veylo_store.releases enable row level security;
revoke all on veylo_store.ru_days,veylo_store.release_sources,veylo_store.releases from public,anon,authenticated;
create function veylo_store.record_day() returns trigger language plpgsql security definer set search_path='' as $$
begin
 insert into veylo_store.ru_days as d values(new.path,(new.checked at time zone 'Europe/Moscow')::date,new.ok::int,(not new.ok)::int)
 on conflict(day,path) do update set pass=d.pass+excluded.pass,fail=d.fail+excluded.fail;
 return new;
end$$;
create trigger record_ru_day after insert or update on veylo_store.ru_status for each row execute function veylo_store.record_day();

create function veylo_store.collect_versions() returns void language plpgsql security definer set search_path='' as $$
begin
 update veylo_store.release_sources set request_id=net.http_get(
 url:='https://api.github.com/repos/'||repo||'/releases/latest',
 headers:='{"Accept":"application/vnd.github+json","User-Agent":"VEYLO-Release-Reader"}'::jsonb,timeout_milliseconds:=12000);
end$$;
create function veylo_store.read_versions() returns void language plpgsql security definer set search_path='' as $$
declare src record; j jsonb; tag text;
begin
 for src in select s.path,s.repo,h.status_code,h.content from veylo_store.release_sources s join net._http_response h on s.request_id=h.id loop
  update veylo_store.release_sources set checked=now(),status=src.status_code,request_id=null where path=src.path;
  begin
   if src.status_code=200 then
    j:=src.content::jsonb; tag:=j->>'tag_name';
    if tag ~ '^[A-Za-z0-9._+-]{1,60}$' and j->>'draft'='false' and j->>'prerelease'='false'
      and lower(j->>'html_url')=lower('https://github.com/'||src.repo||'/releases/tag/'||tag)
      and (j->>'published_at')::timestamptz between now()-interval '120 days' and now() then
     insert into veylo_store.releases values(src.path,tag,(j->>'published_at')::timestamptz,j->>'html_url') on conflict do nothing;
    end if;
   end if;
  exception when data_exception then continue;
  end;
 end loop;
 delete from veylo_store.releases where released<now()-interval '120 days';
 delete from veylo_store.ru_days where day<current_date-30;
end$$;
revoke all on function veylo_store.record_day(),veylo_store.collect_versions(),veylo_store.read_versions() from public,anon,authenticated;
create function veylo_store.digest4() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('releases',coalesce((select jsonb_agg(r order by released desc,path) from
 (select x.* from veylo_store.releases x left join veylo_store.overrides o using(path)
 where not coalesce(o.hidden,false) order by released desc,path limit 60) r),'[]'::jsonb),
 'days',coalesce((select jsonb_agg(jsonb_build_array(d.path,d.day,d.pass,d.fail) order by d.day desc)
 from veylo_store.ru_days d left join veylo_store.overrides o using(path)
 where not coalesce(o.hidden,false) and d.day>=(now() at time zone 'Europe/Moscow')::date-6),'[]'::jsonb))
$$;
create function public.store_digest4() returns jsonb language sql stable security invoker set search_path='' as $$select veylo_store.digest4()$$;
revoke all on function public.store_digest4(),veylo_store.digest4() from public;
grant execute on function public.store_digest4(),veylo_store.digest4() to anon,authenticated;
select cron.schedule('veylo-releases','13 1,13 * * *','select veylo_store.collect_versions()');
select cron.schedule('veylo-release-parse','16 1,13 * * *','select veylo_store.read_versions()');
