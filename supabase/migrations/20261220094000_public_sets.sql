-- Explicit opt-in snapshots of catalog paths only. No account IDs, names or uploaded files in the response.
create table veylo_store.public_sets (
 id uuid primary key default gen_random_uuid(), creator uuid not null references auth.users on delete cascade,
 paths text[] not null, cover int not null check(cover between 0 and 4), posted timestamptz not null default now(),
 check(cardinality(paths) between 2 and 20), unique(creator,paths)
);
create index public_sets_order on veylo_store.public_sets(posted desc);
alter table veylo_store.public_sets enable row level security;
revoke all on veylo_store.public_sets from public,anon,authenticated;
create function veylo_store.sets4(op text,body jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare me uuid:=auth.uid(); items text[]; key_id uuid;
begin
 if op='list' then
  return (select coalesce(jsonb_agg(q order by q.mine desc,q.posted desc),'[]') from (
   select id,posted,cover,coalesce(creator=me,false) mine,
    array(select p from unnest(paths) p join veylo_store.services s on s.path=p left join veylo_store.overrides o using(path) where not coalesce(o.hidden,false)) paths
   from veylo_store.public_sets order by coalesce(creator=me,false) desc,posted desc limit 50
  ) q where mine or cardinality(q.paths)>1);
 end if;
 if me is null then raise exception 'Sign in required';end if;
 if op='remove' then
  delete from veylo_store.public_sets where creator=me and id=(body->>'id')::uuid;
  return to_jsonb(found);
 end if;
 if op<>'publish' or op is null or octet_length(body::text)>4096 or jsonb_array_length(body->'paths') not between 2 and 20 then raise exception 'Invalid request';end if;
 perform pg_advisory_xact_lock(hashtext(me::text));
 if (select count(*) from veylo_store.public_sets where creator=me)>=5 or exists(select from veylo_store.silenced where uid=me) then raise exception 'Publication limit';end if;
 select array_agg(x.p order by x.idx) into items from jsonb_array_elements_text(body->'paths') with ordinality x(p,idx)
 join veylo_store.services s on s.path=x.p left join veylo_store.overrides o using(path) where not coalesce(o.hidden,false);
 if items is null or cardinality(items)<>jsonb_array_length(body->'paths') or cardinality(items)<>(select count(distinct p) from unnest(items) p) then raise exception 'Invalid paths';end if;
 insert into veylo_store.public_sets(creator,paths,cover) values(me,items,(body->>'cover')::int) returning id into key_id;
 return to_jsonb(key_id);
end$$;
create function public.store_sets4(op text,body jsonb default '{}') returns jsonb language sql security invoker set search_path='' as $$select veylo_store.sets4(op,body)$$;
revoke all on function public.store_sets4(text,jsonb),veylo_store.sets4(text,jsonb) from public;
grant execute on function public.store_sets4(text,jsonb),veylo_store.sets4(text,jsonb) to anon,authenticated;
