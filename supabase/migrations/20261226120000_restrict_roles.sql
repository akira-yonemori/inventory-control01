-- 役割で守る（2026-12-26 の点検で見つかった穴をふさぐ）
--
-- 直す前：新しく登録した人が全員 admin になり、ログインさえすれば誰でも
--         profiles の role を書き換えられ、全部の表を読み書きできた。
-- 直した後：
--   pending … 登録しただけの人。自分のプロフィールしか見えない。
--   user    … 在庫・注文を扱える人。
--   admin   … user の権限に加えて、ほかの人の role を変えられる人。
--
-- 🔴 すでに登録済みの人の role は、この SQL では変えない（誰が本人かは機械では分からない）。
--    当てた後に、必ず一覧を見て、知らない人を pending に下げること：
--      select p.id, u.email, p.role, p.created_at
--        from public.profiles p join auth.users u on u.id = p.id order by p.created_at;
--      update public.profiles set role = 'pending' where id = '（知らない人の id）';

alter table public.profiles alter column role set default 'pending';
-- 前からある行に決まりの外の値があっても止まらないよう、これから書く行だけを確かめる。
alter table public.profiles
  add constraint profiles_role_allowed check (role in ('admin', 'user', 'pending')) not valid;

-- 自分の role を読む。security definer なので、profiles の RLS と堂々めぐりにならない。
create or replace function public.current_app_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.profiles where id = auth.uid()
$$;

create or replace function public.is_app_member()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select coalesce(public.current_app_role() in ('admin', 'user'), false)
$$;

revoke all on function public.current_app_role() from public;
revoke all on function public.is_app_member() from public;
grant execute on function public.current_app_role() to authenticated;
grant execute on function public.is_app_member() to authenticated;

-- 新しく登録した人は pending
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, display_name, role)
  values (
    new.id,
    coalesce(
      new.raw_user_meta_data ->> 'full_name',
      new.raw_user_meta_data ->> 'name',
      case
        when new.email is not null then split_part(new.email, '@', 1)
        else null
      end
    ),
    'pending'
  );
  return new;
exception
  when unique_violation then
    return new;
end;
$$;

-- profiles：行は登録時のトリガーだけが作る（insert の決まりは置かない）
drop policy if exists "authenticated_select_profiles" on public.profiles;
drop policy if exists "authenticated_insert_profiles" on public.profiles;
drop policy if exists "authenticated_update_profiles" on public.profiles;

create policy "profiles_select_own_or_member" on public.profiles
  for select to authenticated
  using (id = auth.uid() or public.is_app_member());

-- 自分の行は直せるが、role は今のままに限る
create policy "profiles_update_own_except_role" on public.profiles
  for update to authenticated
  using (id = auth.uid())
  with check (id = auth.uid() and role = public.current_app_role());

create policy "profiles_update_by_admin" on public.profiles
  for update to authenticated
  using (public.current_app_role() = 'admin')
  with check (public.current_app_role() = 'admin');

-- 業務の表：user と admin だけ
do $$
declare
  t text;
begin
  foreach t in array array[
    'categories', 'product_groups', 'product_skus',
    'inventory_movements', 'orders', 'order_lines'
  ] loop
    execute format('drop policy if exists %I on public.%I', 'authenticated_all_' || t, t);
    execute format(
      'create policy %I on public.%I for all to authenticated using (public.is_app_member()) with check (public.is_app_member())',
      'member_all_' || t, t
    );
  end loop;
end;
$$;

-- 在庫・注文の関数は security definer で RLS を通らないため、呼んだ人の権限で動かす形に替える。
-- こうすると、上の表の決まりがそのまま効く。
alter function public.adjust_sku_quantity(uuid, int) security invoker;
alter function public.barcode_inbound(text, int) security invoker;
alter function public.import_product_csv_rows(jsonb) security invoker;
alter function public.place_order(jsonb, numeric) security invoker;

revoke execute on function public.adjust_sku_quantity(uuid, int) from public, anon;
revoke execute on function public.barcode_inbound(text, int) from public, anon;
revoke execute on function public.import_product_csv_rows(jsonb) from public, anon;
revoke execute on function public.place_order(jsonb, numeric) from public, anon;
