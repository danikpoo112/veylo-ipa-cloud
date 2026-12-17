create or replace function veylo_store.studio(task text,payload jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare
 me uuid:=auth.uid(); p text:=payload->>'path'; target uuid; field text; new_service boolean;
 today date:=(now() at time zone 'Europe/Moscow')::date;
begin
 if task='feed' then
  return coalesce((select jsonb_agg(case when hidden then jsonb_build_object('path',path,'hidden',true)
  else (to_jsonb(o)-'shot'-'until_date'-'sponsor') || jsonb_build_object('has_shot',shot is not null,
  'sponsor',case when until_date>=today then sponsor end,'banner',case when sponsor is null or until_date>=today then banner end) end) from veylo_store.overrides o),'[]');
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

