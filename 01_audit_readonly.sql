-- =====================================================================
-- 01_audit_readonly.sql  — قراءة فقط. لا يغيّر شيئاً.
-- شغّله في Supabase > SQL Editor، ثم الصق لي نتيجة كل استعلام.
-- =====================================================================

-- (1) هل RLS مفعّل على الجداول؟  (المطلوب: true لكل الجداول)
select c.relname as table_name, c.relrowsecurity as rls_on, c.relforcerowsecurity as rls_forced
from pg_class c join pg_namespace n on n.oid=c.relnamespace
where n.nspname='public' and c.relkind in ('r','v')
order by 1;

-- (2) كل السياسات الحالية على جداول المشروع
select schemaname, tablename, policyname, cmd, roles, qual as using_expr, with_check
from pg_policies
where schemaname='public'
order by tablename, cmd, policyname;

-- (3) صلاحيات الجداول الممنوحة لـ anon وauthenticated
select table_name, grantee, string_agg(privilege_type, ',' order by privilege_type) as privs
from information_schema.role_table_grants
where table_schema='public' and grantee in ('anon','authenticated')
group by 1,2 order by 1,2;

-- (4) نصوص الدوال المهمة (انسخ لي الناتج كاملاً)
select p.proname, pg_get_functiondef(p.oid) as definition
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('is_admin','confirm_payment','reject_payment','admin_stats');

-- (5) هل الدوال SECURITY DEFINER؟ وهل search_path مثبّت؟ ومن يستطيع تنفيذها؟
select p.proname, p.prosecdef as security_definer, p.proconfig as config,
       has_function_privilege('anon', p.oid, 'execute')          as anon_can_run,
       has_function_privilege('authenticated', p.oid, 'execute') as authed_can_run
from pg_proc p join pg_namespace n on n.oid=p.pronamespace
where n.nspname='public' and p.proname in ('is_admin','confirm_payment','reject_payment','admin_stats');

-- (6) أعمدة الجداول الحساسة (لمعرفة هل فيها user_id وحقول الحالة)
select table_name, column_name, data_type, column_default
from information_schema.columns
where table_schema='public'
  and table_name in ('settings','requests','events','payment_requests','memberships','purchases','property_gps','property_locked','property_notes','properties','rates')
order by table_name, ordinal_position;

-- (7) مفاتيح settings فقط (بدون قيمها) وطول القيمة
select key, length(value) as value_len from public.settings order by key;

-- (8) المشغّلات (triggers) على جداول الدفع
select event_object_table, trigger_name, action_timing, event_manipulation, action_statement
from information_schema.triggers
where trigger_schema='public' order by 1,2;

-- (9) Storage: الحاويات (هل هي public؟)
select id, name, public, file_size_limit, allowed_mime_types from storage.buckets;

-- (10) Storage: سياسات storage.objects
select policyname, cmd, roles, qual as using_expr, with_check
from pg_policies where schemaname='storage' and tablename='objects' order by policyname;

-- (11) مسؤولو الموقع الحاليون (يعتمد على تعريف is_admin الحالي — راجع نتيجة (4))
-- لا يوجد استعلام ثابت هنا لأننا لا نعرف شكل التعريف الحالي.
