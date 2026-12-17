insert into veylo_store.services(path) values
('dribbble.com'),
('www.behance.net'),
('unsplash.com'),
('www.pexels.com'),
('pixabay.com'),
('www.flaticon.com'),
('icons8.com'),
('lucide.dev'),
('fontawesome.com'),
('fonts.google.com'),
('penpot.app'),
('haikei.app'),
('undraw.co'),
('www.photoroom.com'),
('www.fotor.com'),
('www.iloveimg.com/ru'),
('ezgif.com'),
('tools.pdf24.org/ru'),
('smallpdf.com/ru'),
('www.sejda.com'),
('cloudconvert.com'),
('www.zamzar.com'),
('123apps.com/ru'),
('pairdrop.net'),
('www.timeanddate.com'),
('pomofocus.io'),
('www.windy.com'),
('yandex.ru/internet'),
('ru.wiktionary.org'),
('ru.wikisource.org'),
('ru.wikibooks.org'),
('commons.wikimedia.org'),
('www.coursera.org'),
('www.edx.org'),
('www.udemy.com'),
('www.ted.com'),
('quizlet.com'),
('ankiweb.net'),
('lingualeo.com'),
('context.reverso.net'),
('www.deepl.com/translator'),
('dictionary.cambridge.org'),
('scholar.google.com'),
('arxiv.org'),
('openstax.org'),
('ocw.mit.edu'),
('www.freecodecamp.org'),
('htmlacademy.ru'),
('practicum.yandex.ru'),
('www.lektorium.tv'),
('arzamas.academy'),
('mybook.ru'),
('rusneb.ru'),
('www.gutenberg.org'),
('openlibrary.org'),
('www.goodreads.com'),
('codepen.io'),
('codesandbox.io'),
('stackblitz.com'),
('jsfiddle.net'),
('replit.com'),
('developer.mozilla.org/ru'),
('caniuse.com'),
('stackoverflow.com'),
('dev.to'),
('habr.com/ru'),
('www.npmjs.com'),
('pypi.org'),
('hub.docker.com'),
('bitbucket.org'),
('sourceforge.net'),
('vercel.com'),
('www.netlify.com'),
('www.cloudflare.com'),
('supabase.com'),
('firebase.google.com'),
('www.kaggle.com'),
('colab.research.google.com'),
('regex101.com'),
('mermaid.live'),
('app.diagrams.net'),
('miro.com'),
('asana.com'),
('clickup.com'),
('linear.app'),
('slack.com'),
('meet.jit.si'),
('calendly.com'),
('www.overleaf.com'),
('sheets.google.com'),
('calendar.yandex.ru'),
('www.bitrix24.ru'),
('kaiten.ru'),
('hh.ru'),
('career.habr.com'),
('vimeo.com'),
('www.dailymotion.com'),
('afisha.yandex.ru'),
('www.afisha.ru'),
('tass.ru'),
('www.kommersant.ru'),
('vc.ru'),
('hi-tech.mail.ru'),
('bandcamp.com'),
('tunein.com'),
('www.mixcloud.com'),
('ru.wikivoyage.org'),
('www.rome2rio.com'),
('vkusvill.ru'),
('lenta.com')
on conflict do nothing;
alter table veylo_store.requests drop constraint requests_kind_check,
 add constraint requests_kind_check check(kind in ('premium','partner','promote','placement','suggest'));
create table veylo_store.overrides(
 path text primary key references veylo_store.services,
 name text check(length(name) between 1 and 60),
 summary text check(length(summary) between 1 and 120),
 category text check(length(category) between 1 and 32),
 icon text, banner text, shot text, hidden boolean not null default false,
 added boolean not null default false,
 sponsor text check(length(sponsor)<=80),
 until_date date,
 changed timestamptz not null default now()
);
create table veylo_store.silenced(uid uuid primary key references auth.users on delete cascade);
create table veylo_store.views(day date not null,path text not null, hits bigint default 1,primary key(day,path));
alter table veylo_store.overrides enable row level security;
alter table veylo_store.silenced enable row level security;
alter table veylo_store.views enable row level security;
revoke all on veylo_store.overrides,veylo_store.silenced,veylo_store.views from public,anon,authenticated;

create function veylo_store.studio(task text,payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); p text:=payload->>'path'; target uuid; field text; new_service boolean;
 today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if task='feed' then
  return coalesce((select jsonb_agg(case when hidden then jsonb_build_object('path',path,'hidden',true)
  else (to_jsonb(o)-'shot'-'until_date'-'sponsor') || jsonb_build_object('has_shot',shot is not null,
  'sponsor',case when until_date>=today then sponsor end) end) from veylo_store.overrides o),'[]');
 elsif task='shot' then
  return (select to_jsonb(shot) from veylo_store.overrides where path=p and not hidden);
 elsif task='view' then
  if p is null or (p<>'/' and not exists(select 1 from veylo_store.services where path=p)) then raise exception 'unknown service';end if;
  insert into veylo_store.views(day,path) values(today,p) on conflict(day,path) do update set hits=veylo_store.views.hits+1;
  return 'true';
 end if;
 if me is null or not exists(select 1 from public.catalog_admins where user_id=me and role='owner') then raise exception 'owner required';end if;
 case task
 when 'save' then
  if p is null or length(p)>120 or p!~'^[a-z0-9][a-z0-9.-]*[.][a-z]{2,24}(/[a-z0-9./-]*)?$'
    or p like '%..%' or split_part(p,'/',1) ~ '(^|[.])(localhost|internal|local|test|invalid)$' then raise exception 'invalid path';end if;
  if coalesce(btrim(payload->>'name'),'')='' or coalesce(btrim(payload->>'category'),'')='' or coalesce(btrim(payload->>'summary'),'')='' then raise exception 'missing fields';end if;
  foreach field in array array['icon','banner','shot'] loop
   if payload->>field is not null and (length(payload->>field)>400000 or (payload->>field)!~'^data:image/(webp|jpeg|png);base64,[A-Za-z0-9+/=]+$') then raise exception 'invalid image';end if;
  end loop;
  insert into veylo_store.services values(p) on conflict do nothing;
  new_service:=found;
  insert into veylo_store.overrides(path,name,summary,category,icon,banner,shot,added,sponsor,until_date)
  values(p,btrim(payload->>'name'),btrim(payload->>'summary'),btrim(payload->>'category'),payload->>'icon',payload->>'banner',payload->>'shot',new_service,
   nullif(btrim(payload->>'sponsor'),''),(payload->>'until_date')::date)
  on conflict(path) do update set name=excluded.name,summary=excluded.summary,category=excluded.category,
   icon=excluded.icon,banner=excluded.banner,shot=excluded.shot,sponsor=excluded.sponsor,until_date=excluded.until_date,changed=now();
 when 'hide' then
  insert into veylo_store.overrides(path,hidden) values(p,(payload->>'hidden')::boolean)
   on conflict(path) do update set hidden=excluded.hidden,changed=now();
 when 'one' then return coalesce((select to_jsonb(o) from veylo_store.overrides o where path=p),'{}');
 when 'people' then
  return coalesce((select jsonb_agg(x) from (select u.id,u.email,u.created_at,(s.uid is not null) muted, (a.user_id is not null) staff
    from auth.users u left join veylo_store.silenced s on u.id=s.uid left join public.catalog_admins a on a.user_id=u.id
   where strpos(lower(coalesce(u.email,'')),lower(coalesce(payload->>'q','')))>0 order by u.created_at desc limit 50 offset greatest(0,coalesce((payload->>'skip')::int,0)))x),'[]');
 when 'mute' then
  target:=(payload->>'uid')::uuid;
  if target=me or exists(select 1 from public.catalog_admins where user_id=target) then raise exception 'protected account';end if;
  if (payload->>'muted')::boolean then insert into veylo_store.silenced values(target) on conflict do nothing;
  else delete from veylo_store.silenced where uid=target;end if;
 when 'summary' then
  return jsonb_build_object('accounts',(select count(*) from auth.users),'days',(select jsonb_agg(x) from
   (select day,hits from veylo_store.views where path='/' and day>today-7 order by day desc)x),
   'top',(select jsonb_agg(x) from (select path,sum(hits) hits from veylo_store.views where path<>'/' and day>today-7 group by path order by hits desc limit 10)x),
   'placements',(select jsonb_agg(jsonb_build_object('path',path,'sponsor',sponsor,'until',until_date,'hidden',hidden)) from veylo_store.overrides where sponsor is not null));
 when 'published' then
  return coalesce((select jsonb_agg(x) from (select id,path,stars,note from veylo_store.reviews where state='published' order by submitted desc limit 50 offset greatest(0,coalesce((payload->>'skip')::int,0)))x),'[]');
 when 'unpublish' then update veylo_store.reviews set state='rejected' where id=(payload->>'id')::uuid and state='published';
 else raise exception 'unknown task';end case;
 return 'true';
end $$;
create function public.store_studio(task text,payload jsonb default '{}') returns jsonb
language sql security invoker set search_path='' as $$select veylo_store.studio(task,payload)$$;
revoke all on function public.store_studio(text,jsonb),veylo_store.studio(text,jsonb) from public,anon,authenticated;
grant execute on function public.store_studio(text,jsonb),veylo_store.studio(text,jsonb) to anon,authenticated;

create or replace function veylo_store.interact(op text, item text, val text, msg text) returns jsonb
language plpgsql security definer set search_path='' as $$
declare uid uuid:=auth.uid(); affected int;
begin
 if op='comments' then
  return coalesce((select jsonb_agg(x) from (select stars,note,submitted from veylo_store.reviews
   where state='published' and path=item and note<>'' order by submitted desc limit 30) x),'[]'::jsonb);
 end if;
 if uid is null or not exists(select 1 from auth.users where id=uid and email_confirmed_at is not null) then
  raise exception 'verified account required';
 end if;
 if op in ('review','request','report') and exists(select 1 from veylo_store.silenced where veylo_store.silenced.uid=auth.uid()) then raise exception 'participation suspended';end if;
 if op='review' then
  insert into veylo_store.reviews(author,path,stars,note) values(uid,item,val::int,btrim(msg))
  on conflict(author,path) do update set id=gen_random_uuid(),stars=excluded.stars,note=excluded.note,submitted=now(),state='pending';
 elsif op='report' then
  insert into veylo_store.reports values(uid,item,val::boolean,now())
  on conflict(author,path) do update set works=excluded.works,submitted=now();
 elsif op='remove_review' then delete from veylo_store.reviews where author=uid and path=item;
 elsif op='remove_report' then delete from veylo_store.reports where author=uid and path=item;
 elsif op='mine' then
  return jsonb_build_object('review',(select jsonb_build_array(stars,note,state) from veylo_store.reviews where author=uid and path=item),
    'report',(select works from veylo_store.reports where author=uid and path=item and submitted>now()-interval '7 days'));
 elsif op='request' then
  if item<>'premium' and length(btrim(msg))<5 then raise exception 'description required';end if;
  insert into veylo_store.requests(author,kind,note) values(uid,item,btrim(msg));
 elsif op='withdraw' then delete from veylo_store.requests where author=uid and kind=item;
 elsif op='requests' then
  return coalesce((select jsonb_object_agg(kind,state) from veylo_store.requests where author=uid),'{}'::jsonb);
 elsif op in ('inbox','moderate','process') then
  if not exists(select 1 from public.catalog_admins where user_id=uid and role='owner') then raise exception 'owner required';end if;
  if op='inbox' then
   return jsonb_build_object('reviews',(select jsonb_agg(x) from (select id,path,stars,note from veylo_store.reviews where state='pending' order by submitted limit 50)x),
   'requests',(select jsonb_agg(x) from (select r.id,r.kind,r.note,r.state,u.email from veylo_store.requests r join auth.users u on u.id=r.author where r.state<>'closed' order by r.submitted limit 100)x));
  elsif op='moderate' then update veylo_store.reviews set state=val where id=item::uuid and state='pending';
  else update veylo_store.requests set state=val where id=item::uuid; end if;
  get diagnostics affected=row_count;
  if affected<>1 then raise exception 'stale item';end if;
 else raise exception 'unknown operation';end if;
 return 'true'::jsonb;
end $$;

