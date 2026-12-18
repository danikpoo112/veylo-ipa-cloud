alter table veylo_store.overrides add column start_date date;
insert into veylo_store.services(path) values
('python.org'),
('www.w3schools.com'),
('javascript.info'),
('learn.microsoft.com'),
('web.dev'),
('www.codecademy.com'),
('exercism.org'),
('www.codewars.com'),
('roadmap.sh'),
('brilliant.org'),
('www.symbolab.com'),
('www.mathsisfun.com'),
('phet.colorado.edu'),
('www.nasa.gov'),
('science.nasa.gov'),
('www.esa.int'),
('stellarium-web.org'),
('www.nationalgeographic.com'),
('www.britannica.com'),
('artsandculture.google.com'),
('www.louvre.fr'),
('www.tretyakovgallery.ru'),
('www.pushkinmuseum.art'),
('www.rsl.ru'),
('www.litres.ru'),
('www.labirint.ru'),
('www.chitai-gorod.ru'),
('www.livelib.ru'),
('fantlab.ru'),
('standardebooks.org'),
('www.loc.gov'),
('archive.org'),
('www.europeana.eu'),
('www.semanticscholar.org'),
('www.crossref.org'),
('www.zotero.org'),
('ourworldindata.org'),
('www.gapminder.org'),
('www.memrise.com'),
('www.busuu.com'),
('www.babbel.com'),
('www.lingq.com'),
('www.thesaurus.com'),
('youglish.com'),
('www.oxfordlearnersdictionaries.com'),
('www.multitran.com'),
('www.svgrepo.com'),
('heroicons.com'),
('tabler.io'),
('phosphoricons.com'),
('remixicon.com'),
('simpleicons.org'),
('iconify.design'),
('www.vecteezy.com'),
('www.framer.com'),
('webflow.com'),
('tilda.cc'),
('carrd.co'),
('coolors.co'),
('color.adobe.com'),
('colorhunt.co'),
('cssgradient.io'),
('www.colorhexa.com'),
('www.happyhues.co'),
('www.awwwards.com'),
('mobbin.com'),
('www.pinterest.com'),
('www.sketch.com'),
('www.autodraw.com'),
('www.tldraw.com'),
('react.dev'),
('vuejs.org'),
('angular.dev'),
('svelte.dev'),
('nextjs.org'),
('nuxt.com'),
('astro.build'),
('vite.dev'),
('nodejs.org'),
('deno.com'),
('bun.sh'),
('www.typescriptlang.org'),
('go.dev'),
('rust-lang.org'),
('flutter.dev'),
('developer.apple.com'),
('developer.android.com'),
('developers.google.com'),
('www.postgresql.org'),
('www.sqlite.org'),
('www.mongodb.com'),
('redis.io'),
('www.mysql.com'),
('kubernetes.io'),
('docs.docker.com'),
('nginx.org'),
('tailwindcss.com'),
('getbootstrap.com'),
('mui.com'),
('ui.shadcn.com'),
('storybook.js.org'),
('threejs.org'),
('d3js.org'),
('www.chartjs.org'),
('www.postman.com'),
('swagger.io'),
('git-scm.com'),
('code.visualstudio.com'),
('vscode.dev'),
('www.jetbrains.com'),
('monday.com'),
('www.typeform.com'),
('www.jotform.com'),
('tally.so'),
('www.mentimeter.com'),
('www.slido.com'),
('www.onlyoffice.com'),
('www.libreoffice.org'),
('www.grammarly.com'),
('languagetool.org'),
('hemingwayapp.com'),
('www.loom.com'),
('whereby.com'),
('www.webex.com'),
('www.figma.com/figjam'),
('www.dropbox.com/sign'),
('www.tripadvisor.com'),
('www.booking.com'),
('www.airbnb.com'),
('www.alltrails.com'),
('www.komoot.com'),
('www.mapillary.com'),
('www.waze.com') on conflict do nothing;
create or replace function veylo_store.studio(task text,payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); p text:=payload->>'path'; target uuid; field text; new_service boolean;
 today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if task='week' then
  return coalesce((select jsonb_agg(x order by hits desc,path) from
   (select v.path,sum(v.hits) hits from veylo_store.views v join veylo_store.services s using(path)
    left join veylo_store.overrides o using(path)
    where not coalesce(o.hidden,false) and v.day between today-6 and today
    group by v.path order by hits desc,v.path limit 10)x),'[]'::jsonb);
 elsif task='feed' then
  return coalesce((select jsonb_agg(case when hidden then jsonb_build_object('path',path,'hidden',true)
  else (to_jsonb(o)-'start_date'-'shot'-'until_date'-'sponsor') || jsonb_build_object('has_shot',shot is not null,
  'sponsor',case when (start_date is null or start_date<=today) and until_date>=today then sponsor end,'banner',case when sponsor is null or (start_date is null or start_date<=today) and until_date>=today then banner end) end) from veylo_store.overrides o),'[]');
 elsif task='shot' then
  return (select to_jsonb(shot) from veylo_store.overrides where path=p and not hidden);
 elsif task='view' then
  if p is null or (p<>'/' and not exists(select 1 from veylo_store.services where path=p)) then raise exception 'unknown service';end if;
  insert into veylo_store.views(day,path) values(today,p) on conflict(day,path) do update set hits=veylo_store.views.hits+1;
  return 'true';
 end if;
 if me is null or not exists(select 1 from public.catalog_admins where user_id=me and role='owner') then raise exception 'owner required';end if;
 case task
 when 'batch' then
  if jsonb_typeof(payload->'paths') is distinct from 'array' or jsonb_array_length(payload->'paths') not between 1 and 20 or
     coalesce(payload->>'mode','') not in ('show','hide','category') then raise exception 'invalid selection';end if;
  for p in select distinct value from jsonb_array_elements_text(payload->'paths') loop
   if payload->>'mode'='category' then
    if coalesce(btrim(payload->>'category'),'')='' then raise exception 'missing category';end if;
    insert into veylo_store.overrides(path,category) values(p,btrim(payload->>'category'))
    on conflict(path) do update set category=excluded.category,changed=now();
   else
    insert into veylo_store.overrides(path,hidden) values(p,payload->>'mode'='hide')
    on conflict(path) do update set hidden=excluded.hidden,changed=now();
   end if;
  end loop;
 when 'save' then
  if nullif(btrim(payload->>'sponsor'),'') is not null and
     (payload->>'until_date' is null or (payload->>'start_date')::date > (payload->>'until_date')::date)
     then raise exception 'invalid dates';end if;
  if p is null or length(p)>120 or p!~'^[a-z0-9][a-z0-9.-]*[.][a-z]{2,24}(/[a-z0-9./-]*)?$'
    or p like '%..%' or split_part(p,'/',1) ~ '(^|[.])(localhost|internal|local|test|invalid)$' then raise exception 'invalid path';end if;
  if coalesce(btrim(payload->>'name'),'')='' or coalesce(btrim(payload->>'category'),'')='' or coalesce(btrim(payload->>'summary'),'')='' then raise exception 'missing fields';end if;
  foreach field in array array['icon','banner','shot'] loop
   if payload->>field is not null and (length(payload->>field)>400000 or (payload->>field)!~'^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$') then raise exception 'invalid image';end if;
  end loop;
  insert into veylo_store.services values(p) on conflict do nothing;
  new_service:=found;
  insert into veylo_store.overrides(path,name,summary,category,icon,banner,shot,added,sponsor,start_date,until_date)
  values(p,btrim(payload->>'name'),btrim(payload->>'summary'),btrim(payload->>'category'),payload->>'icon',payload->>'banner',payload->>'shot',new_service,
   nullif(btrim(payload->>'sponsor'),''),(payload->>'start_date')::date,(payload->>'until_date')::date)
  on conflict(path) do update set name=excluded.name,summary=excluded.summary,category=excluded.category,
   icon=excluded.icon,banner=excluded.banner,shot=excluded.shot,sponsor=excluded.sponsor,start_date=excluded.start_date,until_date=excluded.until_date,changed=now();
 when 'hide' then
  insert into veylo_store.overrides(path,hidden) values(p,(payload->>'hidden')::boolean)
   on conflict(path) do update set hidden=excluded.hidden,changed=now();
 when 'one' then return coalesce((select to_jsonb(o) from veylo_store.overrides o where path=p),'{}');
 when 'people' then
  return coalesce((select jsonb_agg(x) from (select u.id,u.email,u.created_at,(s.uid is not null) muted, (a.user_id is not null) staff
    from auth.users u left join veylo_store.silenced s on u.id=s.uid left join public.catalog_admins a on a.user_id=u.id
   where (case payload->>'role' when 'muted' then s.uid is not null when 'staff' then a.user_id is not null else true end)
   and strpos(lower(coalesce(u.email,'')),lower(coalesce(payload->>'q','')))>0 order by u.created_at desc limit 50 offset greatest(0,coalesce((payload->>'skip')::int,0)))x),'[]');
 when 'mute' then
  target:=(payload->>'uid')::uuid;
  if target=me or exists(select 1 from public.catalog_admins where user_id=target) then raise exception 'protected account';end if;
  if (payload->>'muted')::boolean then insert into veylo_store.silenced values(target) on conflict do nothing;
  else delete from veylo_store.silenced where uid=target;end if;
 when 'summary' then
  return jsonb_build_object('accounts',(select count(*) from auth.users),'days',(select jsonb_agg(x) from
   (select day,hits from veylo_store.views where path='/' and day>today-7 order by day desc)x),
   'top',(select jsonb_agg(x) from (select path,sum(hits) hits from veylo_store.views where path<>'/' and day>today-7 group by path order by hits desc limit 10)x),
   'trend',(select jsonb_agg(x) from (select path,sum(case when day>today-7 then hits else 0 end) as current_hits,
    sum(case when day<=today-7 then hits else 0 end) as previous_hits from veylo_store.views
    where path<>'/' and day between today-13 and today group by path order by current_hits desc,path limit 20)x),
   'placements',(select jsonb_agg(jsonb_build_object('path',path,'sponsor',sponsor,'start',start_date,'until',until_date,'hidden',hidden)) from veylo_store.overrides where sponsor is not null));
 when 'published' then
  return coalesce((select jsonb_agg(x) from (select id,path,stars,note from veylo_store.reviews where state='published' order by submitted desc limit 50 offset greatest(0,coalesce((payload->>'skip')::int,0)))x),'[]');
 when 'unpublish' then update veylo_store.reviews set state='rejected' where id=(payload->>'id')::uuid and state='published';
 else raise exception 'unknown task';end case;
 return 'true';
end $$;

