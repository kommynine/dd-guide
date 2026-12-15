-- 대전 발달센터 사업 길잡이: Supabase 초기 설정
-- Supabase 대시보드 > SQL Editor > New query 에 전체를 붙여 넣고 Run 을 누르세요.
-- 맨 아래 첫 관리자 이메일이 원장님 로그인 이메일과 다르면 먼저 고쳐 주세요.

-- 1. 직원 명단 (승인된 이메일)
create table public.staff (
  email      text primary key check (email = lower(email)),
  is_admin   boolean not null default false,
  created_at timestamptz not null default now()
);

-- 2. 의견 접수함
create table public.feedback (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  target     text not null check (char_length(target) <= 200),
  kind       text not null check (kind in ('이용 후기','칭찬','불편·불만','제안')),
  body       text not null check (char_length(body) between 5 and 2000),
  contact    text check (contact is null or char_length(contact) <= 100),
  status     text not null default '접수' check (status in ('접수','검토 중','처리 완료'))
);

-- 3. 로그인한 사람이 직원인지, 관리자인지 확인하는 함수
create or replace function public.is_staff() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.staff
    where email = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from public.staff
    where email = lower(coalesce(auth.jwt() ->> 'email', '')) and is_admin
  );
$$;

-- 4. 접근 규칙 (서버에서 지켜지는 규칙)
alter table public.staff    enable row level security;
alter table public.feedback enable row level security;

-- 의견: 누구나(로그인 없이도) 보낼 수 있고, 읽기와 상태 변경은 직원만
create policy "누구나 의견 보내기" on public.feedback
  for insert to anon, authenticated with check (status = '접수');
create policy "직원만 의견 읽기" on public.feedback
  for select to authenticated using (public.is_staff());
create policy "직원만 처리 상태 변경" on public.feedback
  for update to authenticated using (public.is_staff()) with check (public.is_staff());

-- 직원 명단: 본인 여부만 확인 가능, 추가·삭제는 관리자만
create policy "본인 또는 관리자만 보기" on public.staff
  for select to authenticated
  using (email = lower(coalesce(auth.jwt() ->> 'email', '')) or public.is_admin());
create policy "관리자만 직원 추가" on public.staff
  for insert to authenticated with check (public.is_admin());
create policy "관리자만 직원 삭제" on public.staff
  for delete to authenticated using (public.is_admin());

-- 5. 첫 관리자 (원장님 로그인 이메일)
insert into public.staff (email, is_admin) values ('kommynine@gmail.com', true);

grant usage on schema public to anon, authenticated;
grant insert on public.feedback to anon, authenticated;
grant select, update on public.feedback to authenticated;
grant select, insert, delete on public.staff to authenticated;
grant execute on function public.is_staff() to anon, authenticated;
grant execute on function public.is_admin() to anon, authenticated;
