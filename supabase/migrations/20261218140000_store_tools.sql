create table veylo_store.shelves(slot text primary key,entries jsonb not null);
create table veylo_store.folders(uid uuid primary key references auth.users on delete cascade,items jsonb not null default '[]',version int not null default 0);
create table veylo_store.activity(id bigint generated always as identity primary key,created timestamptz not null default now(),actor uuid,operation text,subject text);
alter table veylo_store.shelves enable row level security;
alter table veylo_store.folders enable row level security;
alter table veylo_store.activity enable row level security;
revoke all on veylo_store.shelves,veylo_store.folders,veylo_store.activity from public,anon,authenticated;

create function veylo_store.track_state() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if new.state is distinct from old.state and exists(select from public.catalog_admins where user_id=auth.uid()) then
  insert into veylo_store.activity(actor,operation,subject) values(auth.uid(),tg_table_name,new.id::text||' · '||new.state);
 end if;
 return new;
end $$;
revoke all on function veylo_store.track_state() from public,anon,authenticated;
create trigger review_activity after update of state on veylo_store.reviews for each row execute function veylo_store.track_state();
create trigger request_activity after update of state on veylo_store.requests for each row execute function veylo_store.track_state();

create function veylo_store.clean_folder() returns trigger language plpgsql security definer set search_path='' as $$
begin
 update veylo_store.folders f set items=(select jsonb_agg(jsonb_set(v,'{paths}',(v->'paths')-old.service_path)) from jsonb_array_elements(f.items) v),version=version+1
 where uid=old.user_id and exists(select from jsonb_array_elements(f.items) v where (v->'paths') ? old.service_path);
 return old;
end $$;
revoke all on function veylo_store.clean_folder() from public,anon,authenticated;
create trigger folder_cleanup after delete on public.store_bookmarks for each row execute function veylo_store.clean_folder();
insert into veylo_store.services(path) values
('meteoinfo.ru'),
('www.spbu.ru'),
('www.sima-land.ru'),
('netology.ru'),
('youla.ru'),
('skyeng.ru'),
('www.hse.ru'),
('www.eldorado.ru'),
('www.mvideo.ru'),
('itmo.ru'),
('elementy.ru'),
('www.nkj.ru'),
('skillbox.ru'),
('rp5.ru'),
('selectel.ru'),
('cloud.ru'),
('www.speedtest.net'),
('www.dafont.com'),
('www.beautiful.ai'),
('krita.org'),
('www.mathworks.com'),
('www.mathplanet.com'),
('www.meteoblue.com'),
('www.surveymonkey.com'),
('www.pdffiller.com'),
('fullstackopen.com'),
('www.mindmeister.com'),
('www.sololearn.com'),
('www.trivago.com'),
('www.newscientist.com'),
('www.tinkercad.com'),
('cs50.harvard.edu'),
('www.pluralsight.com'),
('prezi.com'),
('en.wiktionary.org'),
('www.pdfescape.com'),
('www.wolfram.com'),
('inkscape.org'),
('www.unitconverters.net'),
('www.weebly.com'),
('www.blogger.com'),
('www.datacamp.com'),
('www.squarespace.com'),
('www.wunderground.com'),
('weather.com'),
('mathworld.wolfram.com'),
('www.metric-conversions.org'),
('www.code.org'),
('www.physicsclassroom.com'),
('www.accuweather.com'),
('www.seat61.com'),
('www.codechef.com'),
('www.worldometers.info'),
('www.vam.ac.uk'),
('postnauka.org'),
('www.yr.no'),
('www.worldtimebuddy.com'),
('www.onetwotrip.com'),
('www.zoho.com'),
('www.wrike.com'),
('www.hackerrank.com'),
('www.skillshare.com'),
('www.hackerearth.com'),
('www.gimp.org'),
('www.adobe.com/acrobat'),
('ghost.org'),
('www.flightaware.com'),
('www.tate.org.uk'),
('www.sciencedaily.com'),
('www.xodo.com'),
('www.omnicalculator.com'),
('www.wix.com'),
('www.blush.design'),
('www.theodinproject.com'),
('www.udacity.com'),
('www.pdf2go.com'),
('www.calculator.net'),
('www.pitch.com'),
('projecteuler.net'),
('www.mindomo.com'),
('www.sketchup.com'),
('www.scientificamerican.com'),
('www.airtable.com'),
('www.atlassian.com'),
('www.slideshare.net'),
('www.meistertask.com'),
('wordpress.com'),
('www.spanishdict.com'),
('scratch.mit.edu'),
('mochajs.org'),
('www.djangoproject.com'),
('esbuild.github.io'),
('eslint.org'),
('pkg.go.dev'),
('readthedocs.org'),
('capacitorjs.com'),
('sass-lang.com'),
('babeljs.io'),
('vitest.dev'),
('alpinejs.dev'),
('www.php.net'),
('devdocs.io'),
('www.pythonanywhere.com'),
('gradio.app'),
('cdnjs.com'),
('keras.io'),
('docs.python.org'),
('gohugo.io'),
('webpack.js.org'),
('www.radix-ui.com'),
('www.gitkraken.com'),
('symfony.com'),
('preactjs.com'),
('reactnative.dev'),
('numpy.org'),
('learnxinyminutes.com'),
('www.gatsbyjs.com'),
('htmx.org'),
('pages.cloudflare.com'),
('expo.dev'),
('streamlit.io'),
('daisyui.com'),
('www.solidjs.com'),
('elixir-lang.org'),
('testing-library.com'),
('flask.palletsprojects.com'),
('tauri.app'),
('www.smashingmagazine.com'),
('www.lua.org'),
('chakra-ui.com'),
('pnpm.io'),
('www.ovhcloud.com'),
('postcss.org'),
('rollupjs.org'),
('www.fastly.com'),
('scipy.org'),
('parceljs.org'),
('dart.dev'),
('www.diffchecker.com'),
('superuser.com'),
('www.electronjs.org'),
('render.com'),
('www.erlang.org'),
('www.haskell.org'),
('railway.com'),
('www.ruby-lang.org'),
('clojure.org'),
('www.tensorflow.org'),
('jestjs.io'),
('bulma.io') on conflict do nothing;
create or replace function veylo_store.studio(task text,payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); p text:=payload->>'path'; item jsonb; target uuid; field text; new_service boolean;
 today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if task='shelves' then
  return coalesce((select jsonb_object_agg(o.slot,o.entries) from veylo_store.shelves o),'{}');
 elsif task in ('folders','save_folders') then
  if me is null then raise exception 'account required';end if;
  if task='save_folders' then
   if jsonb_typeof(payload->'items') is distinct from 'array' or length(payload::text)>200000 or jsonb_array_length(payload->'items')>50 then raise exception 'invalid folders';end if;
   for item in select value from jsonb_array_elements(payload->'items') loop
    if coalesce(length(btrim(item->>'name')),0) not between 1 and 36 or jsonb_typeof(item->'name') is distinct from 'string' or jsonb_typeof(item->'paths') is distinct from 'array'
       or exists(select from jsonb_array_elements_text(item->'paths') k where not exists(select from public.store_bookmarks b where b.user_id=me and b.service_path=k.value))
    then raise exception 'invalid folder'; end if;
   end loop;
   insert into veylo_store.folders(uid) values(me) on conflict do nothing;
   update veylo_store.folders set items=payload->'items',version=version+1 where uid=me and version=(payload->>'version')::int;
   if not found then raise exception 'stale version';end if;
  end if;
  return coalesce((select jsonb_build_object('items',items,'version',version) from veylo_store.folders where uid=me),'{"items":[],"version":0}');
 elsif task='week' then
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
 if task in ('save','batch','hide','mute','unpublish','import','curate','backup') then
  insert into veylo_store.activity(actor,operation,subject) values(me,task,left(coalesce(p,payload->>'slot',payload->>'uid',payload->>'id',payload->>'paths',jsonb_array_length(payload->'rows')::text,''),1000));
 end if;
 case task
 when 'log' then
  return coalesce((select jsonb_agg(r) from (select created,operation,subject,left(actor::text,8) as admin from veylo_store.activity order by id desc limit 100)r),'[]');
 when 'backup' then
  return jsonb_build_object('created',now(),'overrides',coalesce((select jsonb_agg(o) from veylo_store.overrides o),'[]'),'shelves',veylo_store.studio('shelves','{}'));
 when 'curate' then
  if coalesce(payload->>'slot','') not in ('editor','quick') or jsonb_typeof(payload->'paths') is distinct from 'array' or jsonb_array_length(payload->'paths')>20
     or (select count(distinct value) from jsonb_array_elements_text(payload->'paths'))<>jsonb_array_length(payload->'paths')
     or exists(select from jsonb_array_elements_text(payload->'paths') el where not exists(select from veylo_store.services s left join veylo_store.overrides o using(path) where s.path=el.value and not coalesce(o.hidden,false)))
    then raise exception 'invalid selection'; end if;
  insert into veylo_store.shelves(slot,entries) values(payload->>'slot',payload->'paths') on conflict(slot) do update set entries=excluded.entries;
 when 'import' then
  if jsonb_typeof(payload->'rows') is distinct from 'array' or jsonb_array_length(payload->'rows') not between 1 and 150 then raise exception 'invalid import';end if;
  lock table veylo_store.services in share row exclusive mode;
  for item in select value from jsonb_array_elements(payload->'rows') loop
   p=item->>'path';
   if exists(select from veylo_store.services s where regexp_replace(rtrim(s.path,'/'),'^www[.]','')=regexp_replace(rtrim(p,'/'),'^www[.]','')) then raise exception 'duplicate';end if;
   perform veylo_store.studio('save',jsonb_build_object('path',p,'name',item->>'name','summary',item->>'summary','category',item->>'category'));
  end loop;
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
