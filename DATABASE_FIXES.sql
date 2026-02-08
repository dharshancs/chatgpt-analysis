-- ============================================
-- DATABASE FIXES FOR INFLUENCER MARKETPLACE
-- ============================================
-- Run these SQL commands in Supabase SQL Editor

-- 1. FIX ENUM TYPE FOR PLATFORMS
-- The error shows 'Instagram' is invalid for enum platform_type
-- We need to use lowercase values or update the enum

-- Drop existing type if it has wrong values
DROP TYPE IF EXISTS platform_type CASCADE;

-- Create platform_type enum with correct values
CREATE TYPE platform_type AS ENUM ('instagram', 'tiktok', 'youtube', 'twitter', 'linkedin');

-- 2. FIX UUID ISSUES FOR NICHES
-- The error shows niche IDs are using integers ("7", "2") instead of UUIDs
-- Option A: Change niche_ids to use text array instead of uuid array
-- Option B: Update existing data to use proper UUIDs

-- For campaigns table - change niche_ids to text[]
ALTER TABLE campaigns 
ALTER COLUMN niche_ids TYPE text[] USING niche_ids::text[];

-- For creator_profiles table
ALTER TABLE creator_profiles 
ALTER COLUMN primary_niche_id TYPE text USING primary_niche_id::text,
ALTER COLUMN secondary_niche_ids TYPE text[] USING secondary_niche_ids::text[];

-- 3. FIX ROW LEVEL SECURITY (RLS) POLICIES

-- Enable RLS on all tables
ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE brand_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE collaborations ENABLE ROW LEVEL SECURITY;
ALTER TABLE deliverables ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE social_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_preferences ENABLE ROW LEVEL SECURITY;

-- USERS TABLE POLICIES
DROP POLICY IF EXISTS "Users can insert their own record" ON users;
DROP POLICY IF EXISTS "Users can read their own data" ON users;
DROP POLICY IF EXISTS "Users can update their own data" ON users;

CREATE POLICY "Users can insert their own record"
ON users FOR INSERT
WITH CHECK (auth.uid() = id);

CREATE POLICY "Users can read their own data"
ON users FOR SELECT
USING (auth.uid() = id);

CREATE POLICY "Users can update their own data"
ON users FOR UPDATE
USING (auth.uid() = id);

-- CREATOR PROFILES POLICIES
DROP POLICY IF EXISTS "Creator profiles are viewable by everyone" ON creator_profiles;
DROP POLICY IF EXISTS "Creators can insert their own profile" ON creator_profiles;
DROP POLICY IF EXISTS "Creators can update their own profile" ON creator_profiles;

CREATE POLICY "Creator profiles are viewable by everyone"
ON creator_profiles FOR SELECT
USING (profile_complete = true OR auth.uid() = id);

CREATE POLICY "Creators can insert their own profile"
ON creator_profiles FOR INSERT
WITH CHECK (auth.uid() = id);

CREATE POLICY "Creators can update their own profile"
ON creator_profiles FOR UPDATE
USING (auth.uid() = id);

-- BRAND PROFILES POLICIES
DROP POLICY IF EXISTS "Brand profiles are viewable by everyone" ON brand_profiles;
DROP POLICY IF EXISTS "Brands can insert their own profile" ON brand_profiles;
DROP POLICY IF EXISTS "Brands can update their own profile" ON brand_profiles;

CREATE POLICY "Brand profiles are viewable by everyone"
ON brand_profiles FOR SELECT
USING (profile_complete = true OR auth.uid() = id);

CREATE POLICY "Brands can insert their own profile"
ON brand_profiles FOR INSERT
WITH CHECK (auth.uid() = id);

CREATE POLICY "Brands can update their own profile"
ON brand_profiles FOR UPDATE
USING (auth.uid() = id);

-- CAMPAIGNS POLICIES
DROP POLICY IF EXISTS "Published campaigns are viewable by everyone" ON campaigns;
DROP POLICY IF EXISTS "Brands can insert their own campaigns" ON campaigns;
DROP POLICY IF EXISTS "Brands can update their own campaigns" ON campaigns;
DROP POLICY IF EXISTS "Brands can delete their own campaigns" ON campaigns;

CREATE POLICY "Published campaigns are viewable by everyone"
ON campaigns FOR SELECT
USING (status != 'draft' OR auth.uid() = brand_id);

CREATE POLICY "Brands can insert their own campaigns"
ON campaigns FOR INSERT
WITH CHECK (auth.uid() = brand_id);

CREATE POLICY "Brands can update their own campaigns"
ON campaigns FOR UPDATE
USING (auth.uid() = brand_id);

CREATE POLICY "Brands can delete their own campaigns"
ON campaigns FOR DELETE
USING (auth.uid() = brand_id);

-- APPLICATIONS POLICIES
DROP POLICY IF EXISTS "Users can view their own applications" ON applications;
DROP POLICY IF EXISTS "Creators can insert applications" ON applications;
DROP POLICY IF EXISTS "Brands can update applications for their campaigns" ON applications;

CREATE POLICY "Users can view their own applications"
ON applications FOR SELECT
USING (auth.uid() = creator_id OR auth.uid() = brand_id);

CREATE POLICY "Creators can insert applications"
ON applications FOR INSERT
WITH CHECK (auth.uid() = creator_id);

CREATE POLICY "Brands can update applications for their campaigns"
ON applications FOR UPDATE
USING (auth.uid() = brand_id);

-- COLLABORATIONS POLICIES
DROP POLICY IF EXISTS "Users can view their own collaborations" ON collaborations;
DROP POLICY IF EXISTS "System can insert collaborations" ON collaborations;
DROP POLICY IF EXISTS "Participants can update collaborations" ON collaborations;

CREATE POLICY "Users can view their own collaborations"
ON collaborations FOR SELECT
USING (auth.uid() = creator_id OR auth.uid() = brand_id);

CREATE POLICY "System can insert collaborations"
ON collaborations FOR INSERT
WITH CHECK (auth.uid() = brand_id OR auth.uid() = creator_id);

CREATE POLICY "Participants can update collaborations"
ON collaborations FOR UPDATE
USING (auth.uid() = creator_id OR auth.uid() = brand_id);

-- DELIVERABLES POLICIES
DROP POLICY IF EXISTS "Users can view deliverables for their collaborations" ON deliverables;
DROP POLICY IF EXISTS "Creators can insert deliverables" ON deliverables;
DROP POLICY IF EXISTS "Participants can update deliverables" ON deliverables;

CREATE POLICY "Users can view deliverables for their collaborations"
ON deliverables FOR SELECT
USING (
  EXISTS (
    SELECT 1 FROM collaborations
    WHERE collaborations.id = deliverables.collaboration_id
    AND (collaborations.creator_id = auth.uid() OR collaborations.brand_id = auth.uid())
  )
);

CREATE POLICY "Creators can insert deliverables"
ON deliverables FOR INSERT
WITH CHECK (
  EXISTS (
    SELECT 1 FROM collaborations
    WHERE collaborations.id = collaboration_id
    AND collaborations.creator_id = auth.uid()
  )
);

CREATE POLICY "Participants can update deliverables"
ON deliverables FOR UPDATE
USING (
  EXISTS (
    SELECT 1 FROM collaborations
    WHERE collaborations.id = deliverables.collaboration_id
    AND (collaborations.creator_id = auth.uid() OR collaborations.brand_id = auth.uid())
  )
);

-- MESSAGES POLICIES
DROP POLICY IF EXISTS "Users can view their own messages" ON messages;
DROP POLICY IF EXISTS "Users can insert messages in their conversations" ON messages;
DROP POLICY IF EXISTS "Users can update their own messages" ON messages;

CREATE POLICY "Users can view their own messages"
ON messages FOR SELECT
USING (auth.uid() = sender_id OR auth.uid() = receiver_id);

CREATE POLICY "Users can insert messages in their conversations"
ON messages FOR INSERT
WITH CHECK (auth.uid() = sender_id);

CREATE POLICY "Users can update their own messages"
ON messages FOR UPDATE
USING (auth.uid() = sender_id OR auth.uid() = receiver_id);

-- CONVERSATIONS POLICIES
DROP POLICY IF EXISTS "Users can view their own conversations" ON conversations;
DROP POLICY IF EXISTS "Users can create conversations" ON conversations;
DROP POLICY IF EXISTS "Users can update their own conversations" ON conversations;

CREATE POLICY "Users can view their own conversations"
ON conversations FOR SELECT
USING (auth.uid() = user1_id OR auth.uid() = user2_id);

CREATE POLICY "Users can create conversations"
ON conversations FOR INSERT
WITH CHECK (auth.uid() = user1_id OR auth.uid() = user2_id);

CREATE POLICY "Users can update their own conversations"
ON conversations FOR UPDATE
USING (auth.uid() = user1_id OR auth.uid() = user2_id);

-- NOTIFICATIONS POLICIES
DROP POLICY IF EXISTS "Users can view their own notifications" ON notifications;
DROP POLICY IF EXISTS "System can insert notifications" ON notifications;
DROP POLICY IF EXISTS "Users can update their own notifications" ON notifications;

CREATE POLICY "Users can view their own notifications"
ON notifications FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "System can insert notifications"
ON notifications FOR INSERT
WITH CHECK (true); -- Allow system to create notifications for any user

CREATE POLICY "Users can update their own notifications"
ON notifications FOR UPDATE
USING (auth.uid() = user_id);

-- SOCIAL ACCOUNTS POLICIES
DROP POLICY IF EXISTS "Social accounts are viewable with creator profiles" ON social_accounts;
DROP POLICY IF EXISTS "Creators can insert their own social accounts" ON social_accounts;
DROP POLICY IF EXISTS "Creators can update their own social accounts" ON social_accounts;

CREATE POLICY "Social accounts are viewable with creator profiles"
ON social_accounts FOR SELECT
USING (
  EXISTS (
    SELECT 1 FROM creator_profiles
    WHERE creator_profiles.id = social_accounts.creator_id
    AND (creator_profiles.profile_complete = true OR auth.uid() = creator_profiles.id)
  )
);

CREATE POLICY "Creators can insert their own social accounts"
ON social_accounts FOR INSERT
WITH CHECK (auth.uid() = creator_id);

CREATE POLICY "Creators can update their own social accounts"
ON social_accounts FOR UPDATE
USING (auth.uid() = creator_id);

-- NOTIFICATION PREFERENCES POLICIES
DROP POLICY IF EXISTS "Users can view their own notification preferences" ON notification_preferences;
DROP POLICY IF EXISTS "Users can insert their own notification preferences" ON notification_preferences;
DROP POLICY IF EXISTS "Users can update their own notification preferences" ON notification_preferences;

CREATE POLICY "Users can view their own notification preferences"
ON notification_preferences FOR SELECT
USING (auth.uid() = user_id);

CREATE POLICY "Users can insert their own notification preferences"
ON notification_preferences FOR INSERT
WITH CHECK (auth.uid() = user_id);

CREATE POLICY "Users can update their own notification preferences"
ON notification_preferences FOR UPDATE
USING (auth.uid() = user_id);

-- 4. CREATE INDEXES FOR PERFORMANCE
CREATE INDEX IF NOT EXISTS idx_campaigns_status ON campaigns(status);
CREATE INDEX IF NOT EXISTS idx_campaigns_brand_id ON campaigns(brand_id);
CREATE INDEX IF NOT EXISTS idx_applications_creator_id ON applications(creator_id);
CREATE INDEX IF NOT EXISTS idx_applications_campaign_id ON applications(campaign_id);
CREATE INDEX IF NOT EXISTS idx_collaborations_creator_id ON collaborations(creator_id);
CREATE INDEX IF NOT EXISTS idx_collaborations_brand_id ON collaborations(brand_id);
CREATE INDEX IF NOT EXISTS idx_messages_conversation_id ON messages(conversation_id);
CREATE INDEX IF NOT EXISTS idx_notifications_user_id ON notifications(user_id);
CREATE INDEX IF NOT EXISTS idx_notifications_read ON notifications(read);

-- 5. ADD MISSING COLUMNS IF NEEDED
-- Check if these columns exist, add if missing

DO $$ 
BEGIN
    -- Add profile_complete to creator_profiles if not exists
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                   WHERE table_name='creator_profiles' AND column_name='profile_complete') THEN
        ALTER TABLE creator_profiles ADD COLUMN profile_complete BOOLEAN DEFAULT false;
    END IF;

    -- Add profile_complete to brand_profiles if not exists
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                   WHERE table_name='brand_profiles' AND column_name='profile_complete') THEN
        ALTER TABLE brand_profiles ADD COLUMN profile_complete BOOLEAN DEFAULT false;
    END IF;

    -- Add applications_count to campaigns if not exists
    IF NOT EXISTS (SELECT 1 FROM information_schema.columns 
                   WHERE table_name='campaigns' AND column_name='applications_count') THEN
        ALTER TABLE campaigns ADD COLUMN applications_count INTEGER DEFAULT 0;
    END IF;
END $$;

-- DONE! Your database should now be properly configured.
