create schema veylo_store;
revoke all on schema veylo_store from public,anon,authenticated;
grant usage on schema veylo_store to anon,authenticated;

create table veylo_store.services(path text primary key);
insert into veylo_store.services(path) values
('web.telegram.org'),
('yandex.ru/maps'),
('chat.deepseek.com'),
('squoosh.app'),
('disk.yandex.ru'),
('rutube.ru'),
('online.sberbank.ru'),
('www.tbank.ru'),
('online.vtb.ru'),
('alfabank.ru/everyday/online/alfaonline/'),
('ib.online.gpb.ru'),
('www.psbank.ru/personal/remote'),
('cloud.mail.ru'),
('ru.wikipedia.org'),
('2gis.ru'),
('www.openstreetmap.org'),
('alice.yandex.ru'),
('chat.qwen.ai'),
('translate.yandex.ru'),
('www.geogebra.org/calculator'),
('www.desmos.com/calculator'),
('www.wolframalpha.com'),
('www.photopea.com'),
('www.remove.bg/ru'),
('www.ilovepdf.com/ru'),
('github.com'),
('trello.com'),
('drive.google.com'),
('docs.google.com'),
('calendar.google.com'),
('keep.google.com'),
('mail.ru'),
('mail.google.com'),
('vk.com'),
('dzen.ru'),
('music.yandex.ru'),
('www.ozon.ru'),
('www.wildberries.ru'),
('market.yandex.ru'),
('www.cbr.ru'),
('fincult.info'),
('www.banki.ru'),
('www.moex.com'),
('giga.chat'),
('chatgpt.com'),
('gemini.google.com'),
('www.perplexity.ai'),
('huggingface.co'),
('www.kinopoisk.ru'),
('www.ivi.ru'),
('okko.tv'),
('wink.ru'),
('www.culture.ru'),
('vkvideo.ru'),
('www.youtube.com'),
('zvuk.com'),
('open.spotify.com'),
('soundcloud.com'),
('www.radiorecord.ru'),
('music.apple.com'),
('ok.ru'),
('web.max.ru'),
('web.whatsapp.com'),
('discord.com'),
('www.reddit.com'),
('www.gosuslugi.ru'),
('www.nalog.gov.ru'),
('sfr.gov.ru'),
('trudvsem.ru'),
('www.dropbox.com'),
('www.icloud.com'),
('onedrive.live.com'),
('drive.proton.me'),
('www.notion.com'),
('docs.yandex.ru'),
('telemost.yandex.ru'),
('zoom.us'),
('meet.google.com'),
('www.figma.com'),
('www.canva.com'),
('excalidraw.com'),
('todoist.com'),
('gitlab.com'),
('mail.yandex.ru'),
('mail.proton.me'),
('cyberleninka.ru'),
('stepik.org'),
('openedu.ru'),
('www.duolingo.com'),
('www.khanacademy.org'),
('translate.google.com'),
('gramota.ru'),
('www.tutu.ru'),
('www.aviasales.ru'),
('travel.yandex.ru'),
('ostrovok.ru'),
('kuper.ru'),
('www.lamoda.ru'),
('www.detmir.ru'),
('pixlr.com'),
('tinypng.com'),
('www.adobe.com/express'),
('fast.com'),
('convertio.co/ru'),
('www.wolframcloud.com'),
('yandex.ru/pogoda'),
('rasp.yandex.ru');

create table veylo_store.reviews(
 id uuid primary key default gen_random_uuid(),
 author uuid not null references auth.users on delete cascade,
 path text not null references veylo_store.services,
 stars int not null check(stars between 1 and 5),
 note text not null check(length(note)<=450),
 state text not null default 'pending' check(state in ('pending','published','rejected')),
 submitted timestamptz not null default now(), unique(author,path)
);
create table veylo_store.reports(
 author uuid not null references auth.users on delete cascade,
 path text not null references veylo_store.services,
 works boolean not null, submitted timestamptz not null default now(), primary key(author,path)
);
create table veylo_store.requests(
 id uuid primary key default gen_random_uuid(),
 author uuid not null references auth.users on delete cascade,
 kind text not null check(kind in ('premium','partner','promote','placement')),
 note text not null check(length(note)<=450),
 state text not null default 'new' check(state in ('new','processing','closed')),
 submitted timestamptz not null default now(), unique(author,kind)
);
create index store_review_state on veylo_store.reviews(state,path);
create index store_report_time on veylo_store.reports(submitted,path);
alter table veylo_store.services enable row level security;
alter table veylo_store.reviews enable row level security;
alter table veylo_store.reports enable row level security;
alter table veylo_store.requests enable row level security;
revoke all on all tables in schema veylo_store from public,anon,authenticated;

create function veylo_store.read_catalog() returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object(
 'scores',coalesce((select jsonb_object_agg(path,jsonb_build_array(score,n)) from
 (select path,round(avg(stars),1) score,count(*) n from veylo_store.reviews where state='published' group by path) x),'{}'::jsonb),
 'rf',coalesce((select jsonb_object_agg(path,jsonb_build_array(yes,n)) from
 (select path,count(*) filter(where works) yes,count(*) n from veylo_store.reports where submitted>now()-interval '7 days' group by path) x),'{}'::jsonb),
 'popular',coalesce((select jsonb_agg(service_path order by n desc,service_path) from
 (select b.service_path,count(*) n from public.store_bookmarks b join veylo_store.services s on b.service_path=s.path
 group by b.service_path having count(*)>=3 order by n desc,b.service_path limit 15) x),'[]'::jsonb))
$$;
create function public.store_discovery() returns jsonb language sql stable security invoker set search_path='' as $$
 select veylo_store.read_catalog()
$$;
create function veylo_store.interact(op text, item text, val text, msg text) returns jsonb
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
create function public.store_interact(op text,item text default '',val text default '',msg text default '') returns jsonb
language sql security invoker set search_path='' as $$select veylo_store.interact(op,item,val,msg)$$;
revoke all on function veylo_store.read_catalog(),veylo_store.interact(text,text,text,text),public.store_discovery(),public.store_interact(text,text,text,text) from public,anon,authenticated;
grant execute on function veylo_store.read_catalog(),veylo_store.interact(text,text,text,text),public.store_discovery(),public.store_interact(text,text,text,text) to anon,authenticated;
