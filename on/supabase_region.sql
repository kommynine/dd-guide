-- 이어주고 채워주는 발달ON: 지역별 접수함·직원 구조로 바꾸기
-- supabase_setup.sql, supabase_grants.sql 다음에 SQL Editor에서 한 번 실행하세요.
-- 기존 의견과 직원은 모두 대전(daejeon)으로 옮겨지고, kommynine@gmail.com은 전체 관리자가 됩니다.
-- 지역을 적지 않고 들어오는 의견·직원은 대전으로 들어가므로, 대전 버전(/dd-guide/)은 지금처럼 그대로 작동합니다.

-- 1. 지역 칸 추가
alter table public.feedback add column if not exists region text not null default 'daejeon';
alter table public.staff    add column if not exists region text default 'daejeon'; -- 비어 있으면 전국(전체 관리자)
update public.staff set region = 'daejeon' where email <> 'kommynine@gmail.com' and region is null;
update public.staff set region = null, is_admin = true where email = 'kommynine@gmail.com';

alter table public.feedback add constraint feedback_region_chk check (region in
  ('seoul','busan','daegu','incheon','gwangju','daejeon','ulsan','sejong','gyeonggi',
   'gangwon','chungbuk','chungnam','jeonbuk','jeonnam','gyeongbuk','gyeongnam','jeju'));
alter table public.staff add constraint staff_region_chk check (region is null or region in
  ('seoul','busan','daegu','incheon','gwangju','daejeon','ulsan','sejong','gyeonggi',
   'gangwon','chungbuk','chungnam','jeonbuk','jeonnam','gyeongbuk','gyeongnam','jeju'));

-- 2. 로그인한 사람의 지역·권한을 알려 주는 함수
create or replace function public.my_staff() returns table(region text, is_admin boolean)
language sql stable security definer set search_path = public as $$
  select s.region, s.is_admin from public.staff s
  where s.email = lower(coalesce(auth.jwt() ->> 'email', ''));
$$;

-- 전체 관리자: 지역이 비어 있는 관리자
create or replace function public.is_super() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.my_staff() m where m.region is null and m.is_admin);
$$;

-- 이 지역 의견을 볼 수 있는가: 그 지역 직원 또는 전체 관리자
create or replace function public.can_see(r text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_super() or exists (select 1 from public.my_staff() m where m.region = r);
$$;

-- 이 지역 직원을 관리할 수 있는가: 그 지역 관리자 또는 전체 관리자
create or replace function public.can_manage(r text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.is_super() or exists (select 1 from public.my_staff() m where m.region = r and m.is_admin);
$$;

-- 3. 접근 규칙 바꾸기
drop policy if exists "직원만 의견 읽기" on public.feedback;
drop policy if exists "직원만 처리 상태 변경" on public.feedback;
drop policy if exists "본인 또는 관리자만 보기" on public.staff;
drop policy if exists "관리자만 직원 추가" on public.staff;
drop policy if exists "관리자만 직원 삭제" on public.staff;

create policy "지역 직원만 의견 읽기" on public.feedback
  for select to authenticated using (public.can_see(region));
create policy "지역 직원만 처리 상태 변경" on public.feedback
  for update to authenticated using (public.can_see(region)) with check (public.can_see(region));

create policy "본인 또는 해당 지역 관리자만 보기" on public.staff
  for select to authenticated
  using (email = lower(coalesce(auth.jwt() ->> 'email', ''))
         or (region is not null and public.can_manage(region)) or public.is_super());
-- 지역 관리자는 자기 지역 직원만, 전체 관리자는 누구든 추가·삭제
create policy "관리자만 직원 추가" on public.staff
  for insert to authenticated
  with check (public.is_super()
              or (region is not null and not is_admin and public.can_manage(region)));
create policy "관리자만 직원 삭제" on public.staff
  for delete to authenticated
  using (email <> lower(coalesce(auth.jwt() ->> 'email', ''))
         and ((region is not null and public.can_manage(region)) or public.is_super()));
-- 지역 관리자 지정·해제는 전체 관리자만
grant update on public.staff to authenticated;
create policy "전체 관리자만 직원 권한 변경" on public.staff
  for update to authenticated using (public.is_super()) with check (public.is_super());

grant execute on function public.my_staff()        to anon, authenticated;
grant execute on function public.is_super()        to anon, authenticated;
grant execute on function public.can_see(text)     to anon, authenticated;
grant execute on function public.can_manage(text)  to anon, authenticated;
