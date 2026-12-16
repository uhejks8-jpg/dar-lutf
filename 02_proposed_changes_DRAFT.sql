-- =====================================================================
-- 02_proposed_changes_DRAFT.sql — مسودة مقترحة. لم تُنفَّذ ولم تُختبر على قاعدتك.
-- لا تشغّلها قبل: (أ) مراجعتك لها، (ب) نتائج 01_audit_readonly.sql ليتم
-- تعديل أسماء السياسات/الأعمدة/أنواع المعرّفات بما يطابق قاعدتك الفعلية.
-- أسماء الأعمدة هنا مستنتجة من كود الموقع (index.html) وليست من قاعدتك.
-- شغّلها داخل معاملة واحدة (BEGIN ... COMMIT) وليس قبل أخذ نسخة احتياطية.
-- =====================================================================
begin;

-- ---------- A) المسؤولون: بالمعرّف uid وليس بالبريد ----------
-- السبب: إن كانت is_admin() تقارن البريد النصّي، فمن يسجّل بنفس بريد المدير
-- (خصوصاً إن كان "Confirm email" مغلقاً) أو يغيّر بريده قد ينتحل الصلاحية.
-- الأثر: لا يتغير شيء للمدير الحالي بعد إدراج uid الخاص به أدناه.
create table if not exists public.admin_users(
  user_id uuid primary key references auth.users(id) on delete cascade,
  added_at timestamptz default now());
alter table public.admin_users enable row level security;          -- بلا سياسات = لا وصول عبر API
revoke all on public.admin_users from anon, authenticated;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = '' as $$
  select exists (
    select 1 from public.admin_users a
    join auth.users u on u.id = a.user_id
    where a.user_id = (select auth.uid())
      and u.email_confirmed_at is not null);
$$;
revoke execute on function public.is_admin() from public, anon;
grant  execute on function public.is_admin() to authenticated;

-- !! أضف نفسك يدوياً (غيّر البريد) وبعد التأكد أن حسابك مؤكَّد:
-- insert into public.admin_users(user_id) select id from auth.users where email = 'YOUR_ADMIN_EMAIL';

-- ---------- B) دالة مساعدة: هل يملك المستخدم حق الوصول؟ ----------
create or replace function public.has_access(p_kind text, p_property bigint) returns boolean
language sql stable security definer set search_path = '' as $$
  select public.is_admin()
      or exists (select 1 from public.memberships m
                 where m.user_id = (select auth.uid()) and m.expires_at > now())
      or exists (select 1 from public.purchases x
                 where x.user_id = (select auth.uid()) and x.kind = p_kind and x.property_id = p_property);
$$;
revoke execute on function public.has_access(text,bigint) from public, anon;
grant  execute on function public.has_access(text,bigint) to authenticated;

-- ---------- C) settings: فصل العام عن الخاص ----------
-- العام: prices و site_url فقط.   الخاص: wallets وأي مفتاح آخر.
-- أسقط سياسات SELECT المفتوحة الحالية على settings (الأسماء من نتيجة (2) في الفحص):
-- drop policy "<اسم السياسة المفتوحة>" on public.settings;
alter table public.settings enable row level security;
create policy settings_admin_all on public.settings for all to authenticated
  using (public.is_admin()) with check (public.is_admin());

create or replace view public.public_settings as
  select key, value from public.settings where key in ('prices','site_url');
grant select on public.public_settings to anon, authenticated;
-- ملاحظة: العرض يعمل بصلاحية المالك عمداً ليُظهر المفتاحين العامين فقط (قد يُنبّه Supabase Linter؛ مقبول هنا).

create or replace function public.get_wallets() returns text
language sql stable security definer set search_path = '' as $$
  select value from public.settings where key='wallets' and (select auth.uid()) is not null;
$$;
revoke execute on function public.get_wallets() from public, anon;
grant  execute on function public.get_wallets() to authenticated;

-- ---------- D) payment_requests ----------
alter table public.payment_requests enable row level security;
-- (أسقط السياسات القديمة بحسب نتيجة الفحص ثم:)
create policy pr_select on public.payment_requests for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());
create policy pr_insert on public.payment_requests for insert to authenticated
  with check (user_id = (select auth.uid()) and status = 'pending'
              and kind in ('plans','gps','vip'));
-- لا UPDATE/DELETE للمستخدمين: التأكيد والرفض عبر الدوال فقط.
revoke update, delete on public.payment_requests from anon, authenticated;

-- المبلغ يُحسب في الخادم من settings (لا يثق بما يرسله المتصفح)
create or replace function public.pr_before_insert() returns trigger
language plpgsql security definer set search_path = '' as $$
declare pr jsonb; usd numeric; yer numeric;
begin
  new.user_id := auth.uid();
  new.status  := 'pending';
  select coalesce(value::jsonb,'{}'::jsonb) into pr from public.settings where key='prices';
  usd := coalesce((pr->>new.kind)::numeric, case new.kind when 'plans' then 1 when 'gps' then .5 else 10 end);
  select per_usd into yer from public.rates where currency='YER';
  new.amount_usd := usd;
  new.amount_yer := round(usd * coalesce(yer,0));
  if new.kind='vip' then new.property_id := null;
  elsif new.property_id is null then raise exception 'property_id required'; end if;
  return new;
end $$;
drop trigger if exists pr_before_insert on public.payment_requests;
create trigger pr_before_insert before insert on public.payment_requests
  for each row execute function public.pr_before_insert();

-- ---------- E) purchases / memberships: قراءة صاحبها فقط، والكتابة عبر الدوال ----------
alter table public.purchases   enable row level security;
alter table public.memberships enable row level security;
create policy pu_select on public.purchases   for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());
create policy me_select on public.memberships for select to authenticated
  using (user_id = (select auth.uid()) or public.is_admin());
revoke insert, update, delete on public.purchases, public.memberships from anon, authenticated;

-- ---------- F) property_gps / property_locked / property_notes ----------
alter table public.property_gps    enable row level security;
alter table public.property_locked enable row level security;
alter table public.property_notes  enable row level security;
create policy gps_read    on public.property_gps    for select to authenticated using (public.has_access('gps',   property_id));
create policy locked_read on public.property_locked for select to authenticated using (public.has_access('plans', property_id));
create policy gps_admin    on public.property_gps    for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy locked_admin on public.property_locked for all to authenticated using (public.is_admin()) with check (public.is_admin());
create policy notes_admin  on public.property_notes  for all to authenticated using (public.is_admin()) with check (public.is_admin());
revoke all on public.property_gps, public.property_locked, public.property_notes from anon;

-- ---------- G) properties: غير المنشور لا يقرؤه إلا المدير ----------
-- (الموقع يفلتر published في المتصفح فقط، فيمكن لأي أحد قراءة المخفي عبر API)
-- أسقط سياسة SELECT العامة القديمة ثم:
create policy prop_read  on public.properties for select to anon, authenticated using (published or public.is_admin());
create policy prop_admin on public.properties for all    to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- H) requests / events ----------
alter table public.requests enable row level security;
alter table public.events   enable row level security;
create policy req_insert on public.requests for insert to anon, authenticated
  with check (kind in ('remote_view','purchase','viewing') and length(coalesce(details,'')) < 3000);
create policy req_admin  on public.requests for all to authenticated using (public.is_admin()) with check (public.is_admin());
-- إن كان في requests عمود user_id أضف:  using (user_id = (select auth.uid()) or public.is_admin()) لقراءة "طلباتي".
create policy ev_insert on public.events for insert to anon, authenticated
  with check (type in ('pageview','whatsapp') and length(coalesce(visitor_id,'')) < 64);
create policy ev_admin on public.events for select to authenticated using (public.is_admin());
revoke update, delete on public.events from anon, authenticated;

-- ---------- I) Storage ----------
-- 'locked' يجب أن تكون حاوية خاصة: update storage.buckets set public=false where id='locked';
-- أسقط أي سياسات قديمة على 'locked' (الأسماء من نتيجة (10)) ثم:
create policy locked_obj_read on storage.objects for select to authenticated
  using (bucket_id='locked' and public.has_access('plans', ((storage.foldername(name))[1])::bigint));
create policy locked_obj_admin on storage.objects for all to authenticated
  using (bucket_id='locked' and public.is_admin()) with check (bucket_id='locked' and public.is_admin());
-- 'properties' (صور الإعلان) عامة للقراءة لكن الكتابة للمدير فقط:
create policy props_obj_admin on storage.objects for all to authenticated
  using (bucket_id='properties' and public.is_admin()) with check (bucket_id='properties' and public.is_admin());

-- ---------- J) دوال الإدارة: حارس صريح + إغلاق التنفيذ ----------
-- لا أستبدل نصوص confirm_payment/reject_payment/admin_stats دون رؤية تعريفاتها الحالية (نتيجة (4)).
-- المطلوب في كل منها، كأول سطر داخل الدالة:
--     if not public.is_admin() then raise exception 'forbidden' using errcode='42501'; end if;
-- وأن تكون: security definer + set search_path='' + قفل الصف (for update) وفحص status='pending'.
-- وبعد ذلك:
-- revoke execute on function public.confirm_payment(bigint) from public, anon;
-- revoke execute on function public.reject_payment(bigint)  from public, anon;
-- revoke execute on function public.admin_stats(int)        from public, anon;
-- (عدّل أنواع الوسائط بحسب نتيجة (5)).

rollback;  -- ← غيّرها إلى commit فقط بعد مراجعتك وموافقتك. هذا يمنع التنفيذ غير المقصود.
