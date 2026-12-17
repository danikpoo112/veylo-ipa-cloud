create table public.store_bookmarks (
  user_id uuid not null references auth.users(id) on delete cascade,
  service_path text not null check (service_path ~ '^[a-z0-9./-]{1,120}$'),
  primary key(user_id, service_path)
);
alter table public.store_bookmarks enable row level security;
revoke all on public.store_bookmarks from public, anon, authenticated;
grant select,insert,delete on public.store_bookmarks to authenticated;
create policy own_bookmarks_read on public.store_bookmarks for select to authenticated using ((select auth.uid()) = user_id);
create policy own_bookmarks_add on public.store_bookmarks for insert to authenticated with check ((select auth.uid()) = user_id);
create policy own_bookmarks_remove on public.store_bookmarks for delete to authenticated using ((select auth.uid()) = user_id);
