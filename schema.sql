-- ============================================================================
-- منصة وِصال | WESAL — قاعدة البيانات الكاملة لـ Supabase (PostgreSQL)
-- ============================================================================
-- قاعدة الخصوصية الصارمة على مستوى قاعدة البيانات:
-- 1. يوجد مجتمع عام واحد فقط (community_id = 1 CHECK constraint).
-- 2. لا يوجد أي جدول للمحادثات الخاصة (DMs) أو المجموعات المستقلة.
-- 3. تفعيل سياسات أمان الصفوف (RLS) على جميع الجداول.
-- 4. منع تعديل الصلاحيات (role) أو حالة الاعتماد (status) إلا عبر المسؤولين.
-- ============================================================================

-- تفعيل الإضافات المطلوبة
CREATE EXTENSION IF NOT EXISTS "pgcrypto";

-- ----------------------------------------------------------------------------
-- 1. جدول الملفات الشخصية للأعضاء (مرتبط بجدول auth.users)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.profiles (
    id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
    username TEXT UNIQUE NOT NULL CHECK (char_length(username) BETWEEN 3 AND 30),
    full_name TEXT NOT NULL CHECK (char_length(full_name) BETWEEN 2 AND 80),
    student_id TEXT UNIQUE NOT NULL,
    college TEXT NOT NULL DEFAULT 'كلية تقنية المعلومات',
    major TEXT NOT NULL,
    academic_level TEXT NOT NULL,
    bio TEXT DEFAULT '',
    status_text TEXT DEFAULT 'متاح للتعاون الأكاديمي',
    avatar_url TEXT,
    cover_url TEXT,
    role TEXT NOT NULL DEFAULT 'student' CHECK (role IN ('student', 'admin')),
    account_status TEXT NOT NULL DEFAULT 'pending' CHECK (account_status IN ('pending', 'approved', 'banned')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ----------------------------------------------------------------------------
-- 2. جدول المجتمع العام الوحيد (يسمح بصف واحد فقط id = 1)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.community_config (
    id INT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    name TEXT NOT NULL DEFAULT 'مجتمع وِصال العام — كلية تقنية المعلومات',
    description TEXT NOT NULL DEFAULT 'المساحة الرسمية الوحيدة للتواصل والتعاون الأكاديمي بين جميع الطلاب. لا توجد محادثات خاصة أو مجموعات فرعية.',
    avatar_url TEXT,
    pinned_message TEXT NOT NULL DEFAULT 'مرحباً بكم في وِصال | WESAL 🎓 تذكير: التواصل هنا عام ومشترك للجميع، وتمنع المحادثات الخاصة حفاظاً على شفافية المجتمع الأكاديمي.',
    pinned_updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    pinned_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL
);

INSERT INTO public.community_config (id)
VALUES (1)
ON CONFLICT (id) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 3. جدول رسائل المجتمع العام الوحيد (لا توجد رسائل خاصة إطلاقاً)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.community_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    community_id INT NOT NULL DEFAULT 1 CHECK (community_id = 1) REFERENCES public.community_config(id) ON DELETE CASCADE,
    sender_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    content TEXT DEFAULT '',
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    is_official BOOLEAN NOT NULL DEFAULT FALSE,
    reply_to_id UUID REFERENCES public.community_messages(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_community_messages_created_at
    ON public.community_messages(created_at DESC);

-- ----------------------------------------------------------------------------
-- 4. جدول الأقسام الأكاديمية
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.sections (
    id TEXT PRIMARY KEY,
    title TEXT NOT NULL,
    description TEXT NOT NULL,
    icon TEXT NOT NULL DEFAULT 'folder',
    sort_order INT NOT NULL DEFAULT 0,
    allow_student_posts BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

INSERT INTO public.sections (id, title, description, icon, sort_order, allow_student_posts) VALUES
    ('announcements', 'الإعلانات', 'الإعلانات والتنبيهات الرسمية التي تهم طلاب الكلية.', 'megaphone', 1, FALSE),
    ('library', 'المكتبة الأكاديمية', 'مشاركة الكتب، المراجع، المحاضرات، الملخصات وملفات PDF.', 'book-open', 2, TRUE),
    ('qa', 'الأسئلة والمساعدة', 'اطرح سؤالك البرمجي أو الأكاديمي وتعاون مع زملائك في الحل.', 'help-circle', 3, TRUE),
    ('projects', 'مشاريع الطلاب', 'استعراض المشاريع البرمجية، التطبيقات، المواقع وملفات ZIP.', 'code-2', 4, TRUE),
    ('achievements', 'الإنجازات', 'مشاركة الشهادات، الجوائز والنجاحات الأكاديمية والتقنية.', 'award', 5, TRUE),
    ('events', 'الفعاليات', 'الأنشطة الجامعية، الورش، المسابقات والمواعيد المهمة.', 'calendar-days', 6, FALSE)
ON CONFLICT (id) DO NOTHING;

-- ----------------------------------------------------------------------------
-- 5. جدول المنشورات داخل الأقسام
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.posts (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    section_id TEXT NOT NULL REFERENCES public.sections(id) ON DELETE RESTRICT,
    author_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    title TEXT NOT NULL CHECK (char_length(title) BETWEEN 3 AND 160),
    content TEXT NOT NULL CHECK (char_length(content) >= 1),
    is_pinned BOOLEAN NOT NULL DEFAULT FALSE,
    shares_count INT NOT NULL DEFAULT 0,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_posts_section_created
    ON public.posts(section_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 6. جدول التعليقات والردود المتداخلة على المنشورات
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.comments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    post_id UUID NOT NULL REFERENCES public.posts(id) ON DELETE CASCADE,
    author_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    parent_comment_id UUID REFERENCES public.comments(id) ON DELETE CASCADE,
    content TEXT NOT NULL CHECK (char_length(content) BETWEEN 1 AND 2000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_comments_post_id
    ON public.comments(post_id, created_at ASC);

-- ----------------------------------------------------------------------------
-- 7. جدول المرفقات (للرسائل الجماعية وللمنشورات)
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.attachments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    owner_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    message_id UUID REFERENCES public.community_messages(id) ON DELETE CASCADE,
    post_id UUID REFERENCES public.posts(id) ON DELETE CASCADE,
    file_name TEXT NOT NULL,
    file_type TEXT NOT NULL CHECK (file_type IN ('image', 'video', 'pdf', 'document', 'zip', 'code', 'other')),
    mime_type TEXT NOT NULL,
    file_size_bytes BIGINT NOT NULL CHECK (file_size_bytes > 0 AND file_size_bytes <= 52428800), -- حد أقصى 50MB
    storage_path TEXT NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_attachment_target CHECK (
        (message_id IS NOT NULL AND post_id IS NULL) OR
        (message_id IS NULL AND post_id IS NOT NULL)
    )
);

-- ----------------------------------------------------------------------------
-- 8. جدول الإشعارات
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.notifications (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    type TEXT NOT NULL CHECK (type IN ('comment', 'reply', 'announcement', 'event', 'admin_alert')),
    title TEXT NOT NULL,
    body TEXT NOT NULL,
    target_section TEXT,
    target_post_id UUID REFERENCES public.posts(id) ON DELETE CASCADE,
    is_read BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX IF NOT EXISTS idx_notifications_user_created
    ON public.notifications(user_id, created_at DESC);

-- ----------------------------------------------------------------------------
-- 9. جدول البلاغات لمراجعة الإدارة
-- ----------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS public.reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    reporter_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    target_post_id UUID REFERENCES public.posts(id) ON DELETE SET NULL,
    target_message_id UUID REFERENCES public.community_messages(id) ON DELETE SET NULL,
    reason TEXT NOT NULL CHECK (char_length(reason) BETWEEN 5 AND 500),
    status TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'reviewed', 'dismissed')),
    resolved_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- ============================================================================
-- دوال التحقق الأمني (SECURITY DEFINER لتجنب التكرار في RLS)
-- ============================================================================

CREATE OR REPLACE FUNCTION public.is_approved_member(uid UUID)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.profiles
        WHERE id = uid AND account_status = 'approved'
    );
$$;

CREATE OR REPLACE FUNCTION public.is_admin(uid UUID)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
STABLE
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.profiles
        WHERE id = uid AND role = 'admin' AND account_status = 'approved'
    );
$$;

-- منع الطالب من ترقية نفسه إلى admin أو اعتماد حسابه بنفسه
CREATE OR REPLACE FUNCTION public.protect_profile_privileged_fields()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
AS $$
BEGIN
    IF NOT public.is_admin(auth.uid()) THEN
        IF NEW.role IS DISTINCT FROM OLD.role THEN
            RAISE EXCEPTION 'غير مصرح بتغيير نوع الصلاحية';
        END IF;
        IF NEW.account_status IS DISTINCT FROM OLD.account_status THEN
            RAISE EXCEPTION 'غير مصرح بتغيير حالة اعتماد الحساب';
        END IF;
        IF NEW.student_id IS DISTINCT FROM OLD.student_id THEN
            RAISE EXCEPTION 'غير مصرح بتعديل الرقم الجامعي بعد التسجيل';
        END IF;
    END IF;
    NEW.updated_at := NOW();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_protect_profile_fields ON public.profiles;
CREATE TRIGGER trg_protect_profile_fields
    BEFORE UPDATE ON public.profiles
    FOR EACH ROW EXECUTE FUNCTION public.protect_profile_privileged_fields();

-- ============================================================================
-- تفعيل Row Level Security (RLS) على جميع الجداول
-- ============================================================================

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_config ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.community_messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sections ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.posts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.comments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attachments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;

-- سياسات profiles
CREATE POLICY "profiles_select_members" ON public.profiles
    FOR SELECT USING (
        auth.uid() = id
        OR public.is_approved_member(auth.uid())
        OR public.is_admin(auth.uid())
    );

CREATE POLICY "profiles_insert_self" ON public.profiles
    FOR INSERT WITH CHECK (
        auth.uid() = id
        AND role = 'student'
        AND account_status = 'pending'
    );

CREATE POLICY "profiles_update_self_or_admin" ON public.profiles
    FOR UPDATE USING (
        auth.uid() = id OR public.is_admin(auth.uid())
    );

-- سياسات community_config
CREATE POLICY "community_config_select" ON public.community_config
    FOR SELECT USING (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()));

CREATE POLICY "community_config_update_admin" ON public.community_config
    FOR UPDATE USING (public.is_admin(auth.uid()));

-- سياسات community_messages (العامة فقط، community_id = 1)
CREATE POLICY "community_messages_select" ON public.community_messages
    FOR SELECT USING (
        community_id = 1
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "community_messages_insert" ON public.community_messages
    FOR INSERT WITH CHECK (
        community_id = 1
        AND auth.uid() = sender_id
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "community_messages_delete" ON public.community_messages
    FOR DELETE USING (
        auth.uid() = sender_id OR public.is_admin(auth.uid())
    );

-- سياسات sections
CREATE POLICY "sections_select" ON public.sections
    FOR SELECT USING (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()));

CREATE POLICY "sections_manage_admin" ON public.sections
    FOR ALL USING (public.is_admin(auth.uid())) WITH CHECK (public.is_admin(auth.uid()));

-- سياسات posts
CREATE POLICY "posts_select" ON public.posts
    FOR SELECT USING (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()));

CREATE POLICY "posts_insert" ON public.posts
    FOR INSERT WITH CHECK (
        auth.uid() = author_id
        AND (
            public.is_admin(auth.uid())
            OR (
                public.is_approved_member(auth.uid())
                AND EXISTS (
                    SELECT 1 FROM public.sections s
                    WHERE s.id = section_id AND s.allow_student_posts = TRUE
                )
            )
        )
    );

CREATE POLICY "posts_update_own_or_admin" ON public.posts
    FOR UPDATE USING (auth.uid() = author_id OR public.is_admin(auth.uid()));

CREATE POLICY "posts_delete_own_or_admin" ON public.posts
    FOR DELETE USING (auth.uid() = author_id OR public.is_admin(auth.uid()));

-- سياسات comments
CREATE POLICY "comments_select" ON public.comments
    FOR SELECT USING (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()));

CREATE POLICY "comments_insert" ON public.comments
    FOR INSERT WITH CHECK (
        auth.uid() = author_id
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "comments_delete_own_or_admin" ON public.comments
    FOR DELETE USING (auth.uid() = author_id OR public.is_admin(auth.uid()));

-- سياسات attachments
CREATE POLICY "attachments_select" ON public.attachments
    FOR SELECT USING (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()));

CREATE POLICY "attachments_insert" ON public.attachments
    FOR INSERT WITH CHECK (
        auth.uid() = owner_id
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "attachments_delete_own_or_admin" ON public.attachments
    FOR DELETE USING (auth.uid() = owner_id OR public.is_admin(auth.uid()));

-- سياسات notifications (لا يرى العضو إلا إشعاراته فقط)
CREATE POLICY "notifications_select_own" ON public.notifications
    FOR SELECT USING (auth.uid() = user_id);

CREATE POLICY "notifications_update_own" ON public.notifications
    FOR UPDATE USING (auth.uid() = user_id);

CREATE POLICY "notifications_insert_admin" ON public.notifications
    FOR INSERT WITH CHECK (public.is_admin(auth.uid()));

-- سياسات reports
CREATE POLICY "reports_insert_member" ON public.reports
    FOR INSERT WITH CHECK (
        auth.uid() = reporter_id
        AND public.is_approved_member(auth.uid())
    );

CREATE POLICY "reports_admin_only" ON public.reports
    FOR SELECT USING (public.is_admin(auth.uid()));

CREATE POLICY "reports_update_admin" ON public.reports
    FOR UPDATE USING (public.is_admin(auth.uid()));

-- ============================================================================
-- تفعيل Realtime للجداول الفورية
-- ============================================================================
ALTER PUBLICATION supabase_realtime ADD TABLE public.community_messages;
ALTER PUBLICATION supabase_realtime ADD TABLE public.posts;
ALTER PUBLICATION supabase_realtime ADD TABLE public.comments;
ALTER PUBLICATION supabase_realtime ADD TABLE public.notifications;

-- ============================================================================
-- إنشاء مساحة التخزين (Storage Bucket) للمرفقات والصور
-- ============================================================================
INSERT INTO storage.buckets (id, name, public, file_size_limit)
VALUES ('wesal-media', 'wesal-media', FALSE, 52428800)
ON CONFLICT (id) DO NOTHING;

CREATE POLICY "wesal_media_read_members" ON storage.objects
    FOR SELECT USING (
        bucket_id = 'wesal-media'
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "wesal_media_upload_members" ON storage.objects
    FOR INSERT WITH CHECK (
        bucket_id = 'wesal-media'
        AND (public.is_approved_member(auth.uid()) OR public.is_admin(auth.uid()))
    );

CREATE POLICY "wesal_media_delete_owner_or_admin" ON storage.objects
    FOR DELETE USING (
        bucket_id = 'wesal-media'
        AND (auth.uid() = owner OR public.is_admin(auth.uid()))
    );

-- ============================================================================
-- ملاحظة: لتعيين أول مسؤول (Admin) بعد تسجيل حسابك الأول، نفّذ الأمر التالي:
-- UPDATE public.profiles
-- SET role = 'admin', account_status = 'approved'
-- WHERE username = 'اسم_المستخدم_الخاص_بك';
-- ============================================================================
