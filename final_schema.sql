-- =====================================================
-- TrueReach Complete Production Database Schema
-- =====================================================
-- Combines best practices from both schemas
-- Features: Complete RLS, Triggers, Views, Denormalization for performance
-- Run this in your Supabase SQL Editor
-- =====================================================

-- =====================================================
-- EXTENSIONS
-- =====================================================
CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "pg_trgm"; -- For full-text search

-- =====================================================
-- ENUMS
-- =====================================================

CREATE TYPE user_role AS ENUM ('creator', 'brand', 'admin');
CREATE TYPE account_status AS ENUM ('active', 'suspended', 'banned');
CREATE TYPE campaign_status AS ENUM ('draft', 'published', 'active', 'paused', 'completed', 'cancelled');
CREATE TYPE application_status AS ENUM ('submitted', 'pending', 'under_review', 'accepted', 'rejected', 'withdrawn');
CREATE TYPE collaboration_status AS ENUM ('pending', 'active', 'paused', 'completed', 'cancelled');
CREATE TYPE deliverable_status AS ENUM ('pending', 'in_progress', 'submitted', 'approved', 'revision_requested', 'rejected');
CREATE TYPE verification_status AS ENUM ('unverified', 'pending', 'verified', 'rejected');
CREATE TYPE notification_type AS ENUM (
  'application_status_change',
  'collaboration_created',
  'deliverable_submitted',
  'deliverable_approved',
  'message_received',
  'campaign_update',
  'deadline_approaching',
  'payment_received',
  'rating_received'
);
CREATE TYPE media_type AS ENUM ('image', 'video', 'document');
CREATE TYPE media_owner_type AS ENUM ('campaign', 'user', 'deliverable', 'message');
CREATE TYPE platform_type AS ENUM ('instagram', 'youtube', 'tiktok', 'twitter', 'linkedin', 'facebook');
CREATE TYPE payment_status AS ENUM ('pending', 'processing', 'paid', 'failed', 'refunded');

-- =====================================================
-- CORE TABLES
-- =====================================================

-- Users (extends Supabase auth.users)
CREATE TABLE users (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  email TEXT UNIQUE NOT NULL,
  role user_role NOT NULL,
  display_name TEXT,
  is_verified BOOLEAN DEFAULT FALSE,
  is_profile_complete BOOLEAN DEFAULT FALSE,
  
  -- Account moderation
  account_status account_status DEFAULT 'active',
  suspension_until TIMESTAMPTZ,
  suspension_reason TEXT,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Brand Profiles
CREATE TABLE brand_profiles (
  id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  company_name TEXT NOT NULL,
  industry TEXT,
  description TEXT,
  logo_url TEXT, -- Cloudinary URL
  website TEXT,
  location TEXT,
  company_size TEXT CHECK (company_size IN ('startup', 'small', 'medium', 'enterprise')),
  budget_range TEXT, -- e.g., '$1k-$5k', '$5k-$10k', '$10k+'
  verification_status verification_status DEFAULT 'unverified',
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Creator Profiles
CREATE TABLE creator_profiles (
  id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  bio TEXT,
  avatar_url TEXT, -- Cloudinary URL
  location TEXT,
  niche_ids UUID[] DEFAULT '{}',
  content_samples JSONB DEFAULT '[]', -- Array of {url, type, description}
  
  -- Aggregated metrics (denormalized for performance)
  follower_count INTEGER DEFAULT 0,
  engagement_rate DECIMAL(5,2) DEFAULT 0.00,
  average_rate DECIMAL(10,2),
  
  completeness_score INTEGER DEFAULT 0 CHECK (completeness_score >= 0 AND completeness_score <= 100),
  visibility TEXT DEFAULT 'public' CHECK (visibility IN ('public', 'private')),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Niches (categories/industries)
CREATE TABLE niches (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  name TEXT UNIQUE NOT NULL,
  slug TEXT UNIQUE NOT NULL,
  description TEXT,
  is_active BOOLEAN DEFAULT TRUE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Social Accounts
CREATE TABLE social_accounts (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  platform platform_type NOT NULL,
  handle TEXT NOT NULL,
  profile_url TEXT,
  follower_count INTEGER,
  engagement_rate DECIMAL(5,2),
  avg_views INTEGER,
  audience_demographics JSONB DEFAULT '{}', -- {age, gender, location, interests}
  is_verified BOOLEAN DEFAULT FALSE,
  verification_method TEXT CHECK (verification_method IN ('oauth', 'manual')),
  last_synced_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT unique_user_platform UNIQUE (user_id, platform)
);

-- Campaigns
CREATE TABLE campaigns (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  brand_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  
  -- Denormalized brand info for fast reads
  brand_name TEXT NOT NULL,
  brand_logo_url TEXT,
  
  -- Core campaign data
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  status campaign_status DEFAULT 'draft',
  
  -- Budget and slots
  budget_total DECIMAL(10,2),
  budget_per_creator DECIMAL(10,2),
  creator_slots INTEGER NOT NULL DEFAULT 1, -- 1 = "gig", >1 = "campaign"
  creator_slots_filled INTEGER DEFAULT 0,
  
  -- Requirements
  requirements JSONB DEFAULT '{}', -- {minFollowers, maxFollowers, minEngagementRate, platforms, locations, categories}
  deliverable_types JSONB DEFAULT '[]', -- [{type, quantity, description, deadline}]
  
  -- Target audience
  target_audience JSONB DEFAULT '{}', -- {ageRange, gender, locations, interests}
  
  -- Dates
  start_date DATE,
  end_date DATE,
  application_deadline DATE,
  
  -- Metadata
  niche_ids UUID[] DEFAULT '{}',
  platforms platform_type[] DEFAULT '{}',
  location TEXT,
  
  -- Counts (denormalized for performance)
  applications_count INTEGER DEFAULT 0,
  views_count INTEGER DEFAULT 0,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT valid_slots CHECK (creator_slots > 0),
  CONSTRAINT valid_slots_filled CHECK (creator_slots_filled >= 0 AND creator_slots_filled <= creator_slots),
  CONSTRAINT valid_budget CHECK (budget_total >= 0 AND budget_per_creator >= 0)
);

-- Media (for campaigns, users, deliverables)
CREATE TABLE media (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  owner_type media_owner_type NOT NULL,
  owner_id UUID NOT NULL, -- campaign_id, user_id, deliverable_id
  url TEXT NOT NULL, -- Cloudinary URL
  type media_type NOT NULL,
  mime_type TEXT,
  size_bytes INTEGER,
  width INTEGER,
  height INTEGER,
  position INTEGER DEFAULT 0, -- For ordering multiple images
  alt_text TEXT,
  is_cover BOOLEAN DEFAULT FALSE, -- Main/hero image
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Applications
CREATE TABLE applications (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  campaign_id UUID NOT NULL REFERENCES campaigns(id) ON DELETE CASCADE,
  creator_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  
  -- Denormalized creator info for fast reads
  creator_name TEXT NOT NULL,
  creator_avatar_url TEXT,
  
  -- Application data
  message TEXT NOT NULL,
  proposed_rate DECIMAL(10,2),
  status application_status DEFAULT 'submitted',
  rejection_reason TEXT,
  
  -- Metrics
  relevance_score INTEGER DEFAULT 0 CHECK (relevance_score >= 0 AND relevance_score <= 100),
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT unique_application UNIQUE (campaign_id, creator_id)
);

-- Collaborations (accepted applications)
CREATE TABLE collaborations (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  campaign_id UUID NOT NULL REFERENCES campaigns(id) ON DELETE CASCADE,
  creator_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  brand_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  application_id UUID REFERENCES applications(id) ON DELETE SET NULL,
  
  -- Denormalized for fast reads
  campaign_title TEXT NOT NULL,
  creator_name TEXT NOT NULL,
  creator_avatar_url TEXT,
  brand_name TEXT NOT NULL,
  brand_logo_url TEXT,
  
  -- Collaboration terms
  agreed_rate DECIMAL(10,2) NOT NULL,
  status collaboration_status DEFAULT 'pending',
  
  -- Payment tracking
  payment_status payment_status DEFAULT 'pending',
  payment_date TIMESTAMPTZ,
  payment_reference TEXT,
  
  -- Dates
  start_date DATE NOT NULL,
  end_date DATE,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Deliverables
CREATE TABLE deliverables (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  collaboration_id UUID NOT NULL REFERENCES collaborations(id) ON DELETE CASCADE,
  
  -- Deliverable details
  type TEXT NOT NULL, -- 'instagram_post', 'youtube_video', 'tiktok_video', etc.
  description TEXT,
  quantity INTEGER DEFAULT 1,
  status deliverable_status DEFAULT 'pending',
  
  -- Submission
  submission_url TEXT,
  submission_notes TEXT,
  submitted_at TIMESTAMPTZ,
  
  -- Review
  brand_feedback TEXT,
  reviewed_at TIMESTAMPTZ,
  
  -- Deadline
  due_date DATE,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Ratings (mutual ratings after collaboration completes)
CREATE TABLE ratings (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  collaboration_id UUID NOT NULL REFERENCES collaborations(id) ON DELETE CASCADE,
  rater_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  rated_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  
  -- Granular ratings
  timeliness INTEGER CHECK (timeliness >= 1 AND timeliness <= 5),
  communication INTEGER CHECK (communication >= 1 AND communication <= 5),
  professionalism INTEGER CHECK (professionalism >= 1 AND professionalism <= 5),
  quality INTEGER CHECK (quality >= 1 AND quality <= 5),
  would_work_again INTEGER CHECK (would_work_again >= 1 AND would_work_again <= 5),
  
  -- Overall
  overall_rating DECIMAL(2,1) CHECK (overall_rating >= 1.0 AND overall_rating <= 5.0),
  comment TEXT,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT unique_rating UNIQUE (collaboration_id, rater_id)
);

-- Conversations
CREATE TABLE conversations (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  participant_ids UUID[] NOT NULL, -- Always exactly 2 participants
  campaign_id UUID REFERENCES campaigns(id) ON DELETE SET NULL,
  application_id UUID REFERENCES applications(id) ON DELETE SET NULL,
  collaboration_id UUID REFERENCES collaborations(id) ON DELETE SET NULL,
  
  -- Metadata
  last_message_at TIMESTAMPTZ,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT two_participants CHECK (array_length(participant_ids, 1) = 2)
);

-- Messages
CREATE TABLE messages (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  conversation_id UUID NOT NULL REFERENCES conversations(id) ON DELETE CASCADE,
  sender_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  content TEXT,
  attachment_url TEXT,
  read_by UUID[] DEFAULT '{}', -- Array of user IDs who have read the message
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Notifications
CREATE TABLE notifications (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type notification_type NOT NULL,
  title TEXT NOT NULL,
  message TEXT,
  data JSONB, -- Additional structured data
  link_url TEXT, -- Deep link to relevant page
  is_read BOOLEAN DEFAULT FALSE,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Notification Preferences
CREATE TABLE notification_preferences (
  id UUID PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  email_enabled BOOLEAN DEFAULT TRUE,
  push_enabled BOOLEAN DEFAULT TRUE,
  preferences JSONB DEFAULT '{}', -- {application_updates: true, messages: true, etc.}
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Verification Requests (for social accounts and brands)
CREATE TABLE verification_requests (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  type TEXT NOT NULL CHECK (type IN ('social_account', 'brand')),
  
  -- For social account verification
  platform platform_type,
  claimed_handle TEXT,
  screenshot_url TEXT,
  
  -- For brand verification
  business_documents JSONB, -- Array of document URLs
  
  status verification_status DEFAULT 'pending',
  admin_notes TEXT,
  reviewed_by UUID REFERENCES users(id),
  reviewed_at TIMESTAMPTZ,
  
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Reports (user-generated reports for moderation)
CREATE TABLE reports (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  reporter_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  reported_entity_type TEXT NOT NULL, -- 'user', 'campaign', 'message', etc.
  reported_entity_id UUID NOT NULL,
  reason TEXT NOT NULL,
  details TEXT,
  status TEXT DEFAULT 'open' CHECK (status IN ('open', 'investigating', 'resolved', 'dismissed')),
  admin_notes TEXT,
  resolved_by UUID REFERENCES users(id),
  resolved_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Favorites (creators can favorite campaigns, brands can favorite creators)
CREATE TABLE favorites (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  favoritable_type TEXT NOT NULL CHECK (favoritable_type IN ('campaign', 'creator', 'brand')),
  favoritable_id UUID NOT NULL,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  
  CONSTRAINT unique_favorite UNIQUE (user_id, favoritable_type, favoritable_id)
);

-- Saved Searches
CREATE TABLE saved_searches (
  id UUID PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  name TEXT NOT NULL,
  query JSONB NOT NULL, -- Saved search parameters
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Feature Flags
CREATE TABLE feature_flags (
  key TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  description TEXT,
  is_enabled BOOLEAN DEFAULT FALSE,
  updated_at TIMESTAMPTZ DEFAULT NOW()
);

-- Audit Log (immutable log of important actions)
CREATE TABLE audit_log (
  id BIGSERIAL PRIMARY KEY,
  actor_id UUID REFERENCES users(id),
  action TEXT NOT NULL,
  entity_type TEXT NOT NULL,
  entity_id UUID,
  old_data JSONB,
  new_data JSONB,
  ip_address INET,
  user_agent TEXT,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- =====================================================
-- INDEXES FOR PERFORMANCE
-- =====================================================

-- Users
CREATE INDEX idx_users_email ON users(email);
CREATE INDEX idx_users_role ON users(role);
CREATE INDEX idx_users_account_status ON users(account_status);

-- Profiles
CREATE INDEX idx_creator_profiles_visibility ON creator_profiles(visibility);
CREATE INDEX idx_creator_profiles_niche_ids ON creator_profiles USING GIN(niche_ids);
CREATE INDEX idx_brand_profiles_verification_status ON brand_profiles(verification_status);

-- Social Accounts
CREATE INDEX idx_social_accounts_user_id ON social_accounts(user_id);
CREATE INDEX idx_social_accounts_platform ON social_accounts(platform);

-- Campaigns
CREATE INDEX idx_campaigns_brand_id ON campaigns(brand_id);
CREATE INDEX idx_campaigns_status ON campaigns(status);
CREATE INDEX idx_campaigns_niche_ids ON campaigns USING GIN(niche_ids);
CREATE INDEX idx_campaigns_platforms ON campaigns USING GIN(platforms);
CREATE INDEX idx_campaigns_created_at ON campaigns(created_at DESC);

-- Media
CREATE INDEX idx_media_owner ON media(owner_type, owner_id);
CREATE INDEX idx_media_is_cover ON media(owner_type, owner_id, is_cover) WHERE is_cover = true;

-- Applications
CREATE INDEX idx_applications_campaign_id ON applications(campaign_id);
CREATE INDEX idx_applications_creator_id ON applications(creator_id);
CREATE INDEX idx_applications_status ON applications(status);
CREATE INDEX idx_applications_created_at ON applications(created_at DESC);

-- Collaborations
CREATE INDEX idx_collaborations_campaign_id ON collaborations(campaign_id);
CREATE INDEX idx_collaborations_creator_id ON collaborations(creator_id);
CREATE INDEX idx_collaborations_brand_id ON collaborations(brand_id);
CREATE INDEX idx_collaborations_status ON collaborations(status);
CREATE INDEX idx_collaborations_payment_status ON collaborations(payment_status);

-- Deliverables
CREATE INDEX idx_deliverables_collaboration_id ON deliverables(collaboration_id);
CREATE INDEX idx_deliverables_status ON deliverables(status);
CREATE INDEX idx_deliverables_due_date ON deliverables(due_date);

-- Ratings
CREATE INDEX idx_ratings_collaboration_id ON ratings(collaboration_id);
CREATE INDEX idx_ratings_rated_id ON ratings(rated_id);

-- Conversations
CREATE INDEX idx_conversations_participant_ids ON conversations USING GIN(participant_ids);
CREATE INDEX idx_conversations_campaign_id ON conversations(campaign_id);

-- Messages
CREATE INDEX idx_messages_conversation_id ON messages(conversation_id);
CREATE INDEX idx_messages_sender_id ON messages(sender_id);
CREATE INDEX idx_messages_created_at ON messages(created_at DESC);

-- Notifications
CREATE INDEX idx_notifications_user_id ON notifications(user_id);
CREATE INDEX idx_notifications_is_read ON notifications(user_id, is_read);
CREATE INDEX idx_notifications_created_at ON notifications(created_at DESC);

-- Verification Requests
CREATE INDEX idx_verification_requests_user_id ON verification_requests(user_id);
CREATE INDEX idx_verification_requests_status ON verification_requests(status);

-- Reports
CREATE INDEX idx_reports_reporter_id ON reports(reporter_id);
CREATE INDEX idx_reports_status ON reports(status);
CREATE INDEX idx_reports_entity ON reports(reported_entity_type, reported_entity_id);

-- Favorites
CREATE INDEX idx_favorites_user_id ON favorites(user_id);
CREATE INDEX idx_favorites_favoritable ON favorites(favoritable_type, favoritable_id);

-- Saved Searches
CREATE INDEX idx_saved_searches_user_id ON saved_searches(user_id);

-- Audit Log
CREATE INDEX idx_audit_log_actor_id ON audit_log(actor_id);
CREATE INDEX idx_audit_log_entity ON audit_log(entity_type, entity_id);
CREATE INDEX idx_audit_log_created_at ON audit_log(created_at DESC);

-- Full-text search indexes
CREATE INDEX idx_campaigns_search ON campaigns USING GIN(to_tsvector('english', title || ' ' || description));
CREATE INDEX idx_creator_profiles_search ON creator_profiles USING GIN(to_tsvector('english', COALESCE(bio, '')));

-- =====================================================
-- HELPER FUNCTIONS FOR RLS
-- =====================================================

-- Check if user is admin
CREATE OR REPLACE FUNCTION is_admin()
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM users 
    WHERE id = auth.uid() AND role = 'admin'
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Check if user is brand
CREATE OR REPLACE FUNCTION is_brand()
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM users 
    WHERE id = auth.uid() AND role = 'brand'
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Check if user is creator
CREATE OR REPLACE FUNCTION is_creator()
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM users 
    WHERE id = auth.uid() AND role = 'creator'
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Check if user owns campaign
CREATE OR REPLACE FUNCTION owns_campaign(p_campaign_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM campaigns 
    WHERE id = p_campaign_id AND brand_id = auth.uid()
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Check if user is participant in conversation
CREATE OR REPLACE FUNCTION is_conversation_participant(p_conversation_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM conversations 
    WHERE id = p_conversation_id 
    AND auth.uid() = ANY(participant_ids)
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- Check if user is part of collaboration
CREATE OR REPLACE FUNCTION is_collaboration_member(p_collaboration_id UUID)
RETURNS BOOLEAN AS $$
BEGIN
  RETURN EXISTS (
    SELECT 1 FROM collaborations 
    WHERE id = p_collaboration_id 
    AND (creator_id = auth.uid() OR brand_id = auth.uid())
  );
END;
$$ LANGUAGE plpgsql SECURITY DEFINER STABLE;

-- =====================================================
-- TRIGGERS FOR AUTOMATIC UPDATES
-- =====================================================

-- Function to update updated_at timestamp
CREATE OR REPLACE FUNCTION update_updated_at()
RETURNS TRIGGER AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- Apply to relevant tables
CREATE TRIGGER users_updated_at BEFORE UPDATE ON users
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER brand_profiles_updated_at BEFORE UPDATE ON brand_profiles
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER creator_profiles_updated_at BEFORE UPDATE ON creator_profiles
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER social_accounts_updated_at BEFORE UPDATE ON social_accounts
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER campaigns_updated_at BEFORE UPDATE ON campaigns
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER applications_updated_at BEFORE UPDATE ON applications
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER collaborations_updated_at BEFORE UPDATE ON collaborations
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER deliverables_updated_at BEFORE UPDATE ON deliverables
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER verification_requests_updated_at BEFORE UPDATE ON verification_requests
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

CREATE TRIGGER notification_preferences_updated_at BEFORE UPDATE ON notification_preferences
  FOR EACH ROW EXECUTE FUNCTION update_updated_at();

-- Trigger to auto-populate denormalized fields in campaigns
CREATE OR REPLACE FUNCTION populate_campaign_denorm_fields()
RETURNS TRIGGER AS $$
BEGIN
  -- Get brand info
  SELECT 
    display_name,
    bp.logo_url
  INTO 
    NEW.brand_name,
    NEW.brand_logo_url
  FROM users u
  LEFT JOIN brand_profiles bp ON bp.id = u.id
  WHERE u.id = NEW.brand_id;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER campaign_denorm_fields BEFORE INSERT ON campaigns
  FOR EACH ROW EXECUTE FUNCTION populate_campaign_denorm_fields();

-- Trigger to auto-populate denormalized fields in applications
CREATE OR REPLACE FUNCTION populate_application_denorm_fields()
RETURNS TRIGGER AS $$
BEGIN
  -- Get creator info
  SELECT 
    u.display_name,
    cp.avatar_url
  INTO 
    NEW.creator_name,
    NEW.creator_avatar_url
  FROM users u
  LEFT JOIN creator_profiles cp ON cp.id = u.id
  WHERE u.id = NEW.creator_id;
  
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER application_denorm_fields BEFORE INSERT ON applications
  FOR EACH ROW EXECUTE FUNCTION populate_application_denorm_fields();

-- Trigger to increment applications_count when application is created
CREATE OR REPLACE FUNCTION increment_campaign_applications_count()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE campaigns 
  SET applications_count = applications_count + 1
  WHERE id = NEW.campaign_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER increment_applications_count AFTER INSERT ON applications
  FOR EACH ROW EXECUTE FUNCTION increment_campaign_applications_count();

-- Trigger to decrement applications_count when application is deleted
CREATE OR REPLACE FUNCTION decrement_campaign_applications_count()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE campaigns 
  SET applications_count = applications_count - 1
  WHERE id = OLD.campaign_id;
  RETURN OLD;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER decrement_applications_count AFTER DELETE ON applications
  FOR EACH ROW EXECUTE FUNCTION decrement_campaign_applications_count();

-- Trigger to increment creator_slots_filled when collaboration is created
CREATE OR REPLACE FUNCTION increment_campaign_slots_filled()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE campaigns 
  SET creator_slots_filled = creator_slots_filled + 1
  WHERE id = NEW.campaign_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER increment_slots_filled AFTER INSERT ON collaborations
  FOR EACH ROW EXECUTE FUNCTION increment_campaign_slots_filled();

-- Trigger to update conversation last_message_at
CREATE OR REPLACE FUNCTION update_conversation_last_message()
RETURNS TRIGGER AS $$
BEGIN
  UPDATE conversations 
  SET last_message_at = NEW.created_at
  WHERE id = NEW.conversation_id;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER update_last_message AFTER INSERT ON messages
  FOR EACH ROW EXECUTE FUNCTION update_conversation_last_message();

-- Trigger to calculate overall rating
CREATE OR REPLACE FUNCTION calculate_overall_rating()
RETURNS TRIGGER AS $$
BEGIN
  NEW.overall_rating := ROUND(
    (NEW.timeliness + NEW.communication + NEW.professionalism + NEW.quality + NEW.would_work_again) / 5.0,
    1
  );
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER rating_calculate_overall BEFORE INSERT OR UPDATE ON ratings
  FOR EACH ROW EXECUTE FUNCTION calculate_overall_rating();

-- =====================================================
-- ENABLE ROW LEVEL SECURITY
-- =====================================================

ALTER TABLE users ENABLE ROW LEVEL SECURITY;
ALTER TABLE brand_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE creator_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE niches ENABLE ROW LEVEL SECURITY;
ALTER TABLE social_accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE media ENABLE ROW LEVEL SECURITY;
ALTER TABLE applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE collaborations ENABLE ROW LEVEL SECURITY;
ALTER TABLE deliverables ENABLE ROW LEVEL SECURITY;
ALTER TABLE ratings ENABLE ROW LEVEL SECURITY;
ALTER TABLE conversations ENABLE ROW LEVEL SECURITY;
ALTER TABLE messages ENABLE ROW LEVEL SECURITY;
ALTER TABLE notifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE notification_preferences ENABLE ROW LEVEL SECURITY;
ALTER TABLE verification_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE favorites ENABLE ROW LEVEL SECURITY;
ALTER TABLE saved_searches ENABLE ROW LEVEL SECURITY;
ALTER TABLE feature_flags ENABLE ROW LEVEL SECURITY;
ALTER TABLE audit_log ENABLE ROW LEVEL SECURITY;

-- =====================================================
-- ROW LEVEL SECURITY POLICIES
-- =====================================================

-- ---------------------
-- USERS
-- ---------------------

-- Users can view their own data and admins can view all
CREATE POLICY users_select ON users
  FOR SELECT
  USING (id = auth.uid() OR is_admin());

-- Users can update their own data (except role and account_status)
CREATE POLICY users_update_own ON users
  FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (
    id = auth.uid() 
    AND role = (SELECT role FROM users WHERE id = auth.uid()) -- Can't change role
    AND account_status = (SELECT account_status FROM users WHERE id = auth.uid()) -- Can't change status
  );

-- Admins can do everything
CREATE POLICY users_admin_all ON users
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- BRAND PROFILES
-- ---------------------

-- Brands can view their own, others can view verified brands
CREATE POLICY brand_profiles_select ON brand_profiles
  FOR SELECT
  USING (
    id = auth.uid() 
    OR verification_status = 'verified' 
    OR is_admin()
  );

-- Brands can insert/update their own profile
CREATE POLICY brand_profiles_insert_own ON brand_profiles
  FOR INSERT
  WITH CHECK (id = auth.uid() AND is_brand());

CREATE POLICY brand_profiles_update_own ON brand_profiles
  FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

-- Admins can do everything
CREATE POLICY brand_profiles_admin_all ON brand_profiles
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- CREATOR PROFILES
-- ---------------------

-- Public profiles visible to all, private only to owner
CREATE POLICY creator_profiles_select ON creator_profiles
  FOR SELECT
  USING (
    visibility = 'public' 
    OR id = auth.uid() 
    OR is_admin()
  );

-- Creators can insert/update their own profile
CREATE POLICY creator_profiles_insert_own ON creator_profiles
  FOR INSERT
  WITH CHECK (id = auth.uid() AND is_creator());

CREATE POLICY creator_profiles_update_own ON creator_profiles
  FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

-- Admins can do everything
CREATE POLICY creator_profiles_admin_all ON creator_profiles
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- NICHES
-- ---------------------

-- Anyone can read active niches
CREATE POLICY niches_select_all ON niches
  FOR SELECT
  USING (is_active = true OR is_admin());

-- Only admins can modify
CREATE POLICY niches_admin_all ON niches
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- SOCIAL ACCOUNTS
-- ---------------------

-- Visible to owner and brands who received applications from creator
CREATE POLICY social_accounts_select ON social_accounts
  FOR SELECT
  USING (
    user_id = auth.uid() 
    OR is_admin()
    OR EXISTS (
      SELECT 1 FROM applications a
      JOIN campaigns c ON a.campaign_id = c.id
      WHERE a.creator_id = social_accounts.user_id
      AND c.brand_id = auth.uid()
    )
  );

-- Users can manage their own accounts
CREATE POLICY social_accounts_insert_own ON social_accounts
  FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY social_accounts_update_own ON social_accounts
  FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY social_accounts_delete_own ON social_accounts
  FOR DELETE
  USING (user_id = auth.uid());

-- Admins can do everything
CREATE POLICY social_accounts_admin_all ON social_accounts
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- CAMPAIGNS
-- ---------------------

-- Anyone can view published/active campaigns, brands see their own in any status
CREATE POLICY campaigns_select ON campaigns
  FOR SELECT
  USING (
    status IN ('published', 'active') 
    OR brand_id = auth.uid() 
    OR is_admin()
  );

-- Brands can create campaigns
CREATE POLICY campaigns_insert_brand ON campaigns
  FOR INSERT
  WITH CHECK (brand_id = auth.uid() AND is_brand());

-- Brands can update their own campaigns
CREATE POLICY campaigns_update_own ON campaigns
  FOR UPDATE
  USING (brand_id = auth.uid())
  WITH CHECK (brand_id = auth.uid());

-- Brands can delete their own campaigns
CREATE POLICY campaigns_delete_own ON campaigns
  FOR DELETE
  USING (brand_id = auth.uid());

-- Admins can do everything
CREATE POLICY campaigns_admin_all ON campaigns
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- MEDIA
-- ---------------------

-- Media visible based on owner entity's visibility
CREATE POLICY media_select ON media
  FOR SELECT
  USING (
    is_admin()
    OR (owner_type = 'user' AND owner_id = auth.uid())
    OR (owner_type = 'campaign' AND EXISTS (
      SELECT 1 FROM campaigns c 
      WHERE c.id = media.owner_id 
      AND (c.status IN ('published', 'active') OR c.brand_id = auth.uid())
    ))
    OR (owner_type = 'deliverable' AND EXISTS (
      SELECT 1 FROM deliverables d
      JOIN collaborations co ON d.collaboration_id = co.id
      WHERE d.id = media.owner_id
      AND (co.creator_id = auth.uid() OR co.brand_id = auth.uid())
    ))
    OR (owner_type = 'message' AND EXISTS (
      SELECT 1 FROM messages m
      JOIN conversations c ON m.conversation_id = c.id
      WHERE m.id = media.owner_id
      AND auth.uid() = ANY(c.participant_ids)
    ))
  );

-- Users can insert media for their own entities
CREATE POLICY media_insert ON media
  FOR INSERT
  WITH CHECK (
    (owner_type = 'user' AND owner_id = auth.uid())
    OR (owner_type = 'campaign' AND owns_campaign(owner_id))
    OR (owner_type = 'deliverable' AND EXISTS (
      SELECT 1 FROM deliverables d
      JOIN collaborations co ON d.collaboration_id = co.id
      WHERE d.id = owner_id AND co.creator_id = auth.uid()
    ))
  );

-- Users can delete their own media
CREATE POLICY media_delete ON media
  FOR DELETE
  USING (
    (owner_type = 'user' AND owner_id = auth.uid())
    OR (owner_type = 'campaign' AND owns_campaign(owner_id))
    OR is_admin()
  );

-- ---------------------
-- APPLICATIONS
-- ---------------------

-- Creators see their own, brands see applications to their campaigns
CREATE POLICY applications_select ON applications
  FOR SELECT
  USING (
    creator_id = auth.uid() 
    OR EXISTS (
      SELECT 1 FROM campaigns c
      WHERE c.id = applications.campaign_id AND c.brand_id = auth.uid()
    )
    OR is_admin()
  );

-- Creators can create applications
CREATE POLICY applications_insert_creator ON applications
  FOR INSERT
  WITH CHECK (creator_id = auth.uid() AND is_creator());

-- Creators can update their own applications (only if submitted)
CREATE POLICY applications_update_creator ON applications
  FOR UPDATE
  USING (creator_id = auth.uid() AND status = 'submitted')
  WITH CHECK (creator_id = auth.uid());

-- Brands can update application status
CREATE POLICY applications_update_brand ON applications
  FOR UPDATE
  USING (
    EXISTS (
      SELECT 1 FROM campaigns c
      WHERE c.id = applications.campaign_id AND c.brand_id = auth.uid()
    )
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM campaigns c
      WHERE c.id = applications.campaign_id AND c.brand_id = auth.uid()
    )
  );

-- Creators can delete their own applications (only if submitted)
CREATE POLICY applications_delete_creator ON applications
  FOR DELETE
  USING (creator_id = auth.uid() AND status = 'submitted');

-- Admins can do everything
CREATE POLICY applications_admin_all ON applications
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- COLLABORATIONS
-- ---------------------

-- Users can view collaborations they're part of
CREATE POLICY collaborations_select ON collaborations
  FOR SELECT
  USING (
    creator_id = auth.uid() 
    OR brand_id = auth.uid() 
    OR is_admin()
  );

-- Brands can create collaborations
CREATE POLICY collaborations_insert_brand ON collaborations
  FOR INSERT
  WITH CHECK (brand_id = auth.uid() AND owns_campaign(campaign_id));

-- Both parties can update collaboration
CREATE POLICY collaborations_update_members ON collaborations
  FOR UPDATE
  USING (creator_id = auth.uid() OR brand_id = auth.uid())
  WITH CHECK (creator_id = auth.uid() OR brand_id = auth.uid());

-- Admins can do everything
CREATE POLICY collaborations_admin_all ON collaborations
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- DELIVERABLES
-- ---------------------

-- Both parties can view deliverables
CREATE POLICY deliverables_select ON deliverables
  FOR SELECT
  USING (is_collaboration_member(collaboration_id) OR is_admin());

-- Brands can create deliverables
CREATE POLICY deliverables_insert_brand ON deliverables
  FOR INSERT
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM collaborations
      WHERE id = deliverables.collaboration_id
      AND brand_id = auth.uid()
    )
  );

-- Both parties can update deliverables
CREATE POLICY deliverables_update_members ON deliverables
  FOR UPDATE
  USING (is_collaboration_member(collaboration_id))
  WITH CHECK (is_collaboration_member(collaboration_id));

-- Admins can do everything
CREATE POLICY deliverables_admin_all ON deliverables
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- RATINGS
-- ---------------------

-- Users can view ratings they gave or received
CREATE POLICY ratings_select ON ratings
  FOR SELECT
  USING (
    rater_id = auth.uid() 
    OR rated_id = auth.uid() 
    OR is_admin()
  );

-- Users can create ratings for completed collaborations
CREATE POLICY ratings_insert ON ratings
  FOR INSERT
  WITH CHECK (
    rater_id = auth.uid()
    AND EXISTS (
      SELECT 1 FROM collaborations
      WHERE id = ratings.collaboration_id
      AND (creator_id = auth.uid() OR brand_id = auth.uid())
      AND status = 'completed'
    )
  );

-- Ratings cannot be updated or deleted (immutable)
-- Admins can delete if needed
CREATE POLICY ratings_admin_delete ON ratings
  FOR DELETE
  USING (is_admin());

-- ---------------------
-- CONVERSATIONS
-- ---------------------

-- Users can view conversations they're part of
CREATE POLICY conversations_select ON conversations
  FOR SELECT
  USING (auth.uid() = ANY(participant_ids) OR is_admin());

-- Users can create conversations if they're a participant
CREATE POLICY conversations_insert ON conversations
  FOR INSERT
  WITH CHECK (auth.uid() = ANY(participant_ids));

-- Admins can do everything
CREATE POLICY conversations_admin_all ON conversations
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- MESSAGES
-- ---------------------

-- Users can view messages in their conversations
CREATE POLICY messages_select ON messages
  FOR SELECT
  USING (is_conversation_participant(conversation_id) OR is_admin());

-- Users can send messages to their conversations
CREATE POLICY messages_insert ON messages
  FOR INSERT
  WITH CHECK (
    sender_id = auth.uid() 
    AND is_conversation_participant(conversation_id)
  );

-- Users can update messages (for read receipts)
CREATE POLICY messages_update ON messages
  FOR UPDATE
  USING (is_conversation_participant(conversation_id))
  WITH CHECK (is_conversation_participant(conversation_id));

-- Admins can do everything
CREATE POLICY messages_admin_all ON messages
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- NOTIFICATIONS
-- ---------------------

-- Users can view their own notifications
CREATE POLICY notifications_select_own ON notifications
  FOR SELECT
  USING (user_id = auth.uid() OR is_admin());

-- Users can update their own notifications (mark as read)
CREATE POLICY notifications_update_own ON notifications
  FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

-- Users can delete their own notifications
CREATE POLICY notifications_delete_own ON notifications
  FOR DELETE
  USING (user_id = auth.uid());

-- Admins can do everything
CREATE POLICY notifications_admin_all ON notifications
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- NOTIFICATION PREFERENCES
-- ---------------------

-- Users can view/update their own preferences
CREATE POLICY notification_preferences_select_own ON notification_preferences
  FOR SELECT
  USING (id = auth.uid() OR is_admin());

CREATE POLICY notification_preferences_insert_own ON notification_preferences
  FOR INSERT
  WITH CHECK (id = auth.uid());

CREATE POLICY notification_preferences_update_own ON notification_preferences
  FOR UPDATE
  USING (id = auth.uid())
  WITH CHECK (id = auth.uid());

-- ---------------------
-- VERIFICATION REQUESTS
-- ---------------------

-- Users can view their own requests, admins see all
CREATE POLICY verification_requests_select ON verification_requests
  FOR SELECT
  USING (user_id = auth.uid() OR is_admin());

-- Users can create their own requests
CREATE POLICY verification_requests_insert_own ON verification_requests
  FOR INSERT
  WITH CHECK (user_id = auth.uid());

-- Only admins can update/review
CREATE POLICY verification_requests_admin_update ON verification_requests
  FOR UPDATE
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- REPORTS
-- ---------------------

-- Users can view their own reports, admins see all
CREATE POLICY reports_select ON reports
  FOR SELECT
  USING (reporter_id = auth.uid() OR is_admin());

-- Anyone can create reports
CREATE POLICY reports_insert ON reports
  FOR INSERT
  WITH CHECK (reporter_id = auth.uid());

-- Only admins can update/resolve
CREATE POLICY reports_admin_update ON reports
  FOR UPDATE
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- FAVORITES
-- ---------------------

-- Users can view their own favorites
CREATE POLICY favorites_select_own ON favorites
  FOR SELECT
  USING (user_id = auth.uid() OR is_admin());

-- Users can manage their own favorites
CREATE POLICY favorites_insert_own ON favorites
  FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY favorites_delete_own ON favorites
  FOR DELETE
  USING (user_id = auth.uid());

-- ---------------------
-- SAVED SEARCHES
-- ---------------------

-- Users can view their own saved searches
CREATE POLICY saved_searches_select_own ON saved_searches
  FOR SELECT
  USING (user_id = auth.uid() OR is_admin());

-- Users can manage their own saved searches
CREATE POLICY saved_searches_insert_own ON saved_searches
  FOR INSERT
  WITH CHECK (user_id = auth.uid());

CREATE POLICY saved_searches_update_own ON saved_searches
  FOR UPDATE
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

CREATE POLICY saved_searches_delete_own ON saved_searches
  FOR DELETE
  USING (user_id = auth.uid());

-- ---------------------
-- FEATURE FLAGS
-- ---------------------

-- Anyone can read feature flags
CREATE POLICY feature_flags_select_all ON feature_flags
  FOR SELECT
  USING (true);

-- Only admins can modify
CREATE POLICY feature_flags_admin_all ON feature_flags
  FOR ALL
  USING (is_admin())
  WITH CHECK (is_admin());

-- ---------------------
-- AUDIT LOG
-- ---------------------

-- Only admins can view audit log
CREATE POLICY audit_log_admin_select ON audit_log
  FOR SELECT
  USING (is_admin());

-- No one can update or delete audit log (immutable)
-- System writes via service role

-- =====================================================
-- VIEWS FOR DASHBOARDS
-- =====================================================

-- Campaign Dashboard View (for brands)
CREATE OR REPLACE VIEW campaign_dashboard AS
SELECT 
  c.id,
  c.brand_id,
  c.title,
  c.status,
  c.creator_slots,
  c.creator_slots_filled,
  c.budget_total,
  c.applications_count,
  c.views_count,
  c.created_at,
  COUNT(DISTINCT co.id) FILTER (WHERE co.status IN ('active', 'pending')) as active_collaborations,
  COUNT(DISTINCT a.id) FILTER (WHERE a.status IN ('submitted', 'pending', 'under_review')) as pending_applications,
  COALESCE(SUM(co.agreed_rate) FILTER (WHERE co.status IN ('active', 'pending')), 0) as total_committed_spend,
  COUNT(DISTINCT d.id) FILTER (WHERE d.status IN ('pending', 'in_progress')) as pending_deliverables
FROM campaigns c
LEFT JOIN collaborations co ON c.id = co.campaign_id
LEFT JOIN applications a ON c.id = a.campaign_id
LEFT JOIN deliverables d ON co.id = d.collaboration_id
GROUP BY c.id;

-- Creator Dashboard View
CREATE OR REPLACE VIEW creator_dashboard AS
SELECT 
  u.id as creator_id,
  u.display_name,
  COUNT(DISTINCT a.id) as total_applications,
  COUNT(DISTINCT a.id) FILTER (WHERE a.status IN ('submitted', 'pending', 'under_review')) as pending_applications,
  COUNT(DISTINCT a.id) FILTER (WHERE a.status = 'accepted') as accepted_applications,
  COUNT(DISTINCT co.id) as total_collaborations,
  COUNT(DISTINCT co.id) FILTER (WHERE co.status IN ('active', 'pending')) as active_collaborations,
  COUNT(DISTINCT co.id) FILTER (WHERE co.status = 'completed') as completed_collaborations,
  COALESCE(SUM(co.agreed_rate) FILTER (WHERE co.status = 'completed' AND co.payment_status = 'paid'), 0) as total_earnings,
  COALESCE(SUM(co.agreed_rate) FILTER (WHERE co.status IN ('active', 'pending')), 0) as pending_earnings,
  COUNT(DISTINCT d.id) FILTER (WHERE d.status IN ('pending', 'in_progress')) as pending_deliverables,
  COUNT(DISTINCT d.id) FILTER (WHERE d.status = 'approved') as approved_deliverables,
  COALESCE(AVG(r.overall_rating) FILTER (WHERE r.rated_id = u.id), 0) as average_rating,
  COUNT(DISTINCT r.id) FILTER (WHERE r.rated_id = u.id) as total_ratings
FROM users u
LEFT JOIN applications a ON u.id = a.creator_id
LEFT JOIN collaborations co ON u.id = co.creator_id
LEFT JOIN deliverables d ON co.id = d.collaboration_id
LEFT JOIN ratings r ON r.rated_id = u.id
WHERE u.role = 'creator'
GROUP BY u.id, u.display_name;

-- =====================================================
-- APPLICATION LOGIC FUNCTIONS
-- =====================================================

-- Get or create conversation between two users
CREATE OR REPLACE FUNCTION get_or_create_conversation(
  p_user1_id UUID,
  p_user2_id UUID,
  p_campaign_id UUID DEFAULT NULL,
  p_application_id UUID DEFAULT NULL,
  p_collaboration_id UUID DEFAULT NULL
)
RETURNS UUID AS $$
DECLARE
  v_conversation_id UUID;
  v_participant_ids UUID[];
BEGIN
  -- Ensure consistent ordering
  v_participant_ids := ARRAY[LEAST(p_user1_id, p_user2_id), GREATEST(p_user1_id, p_user2_id)];
  
  -- Try to find existing conversation
  SELECT id INTO v_conversation_id
  FROM conversations
  WHERE participant_ids = v_participant_ids
    AND (p_campaign_id IS NULL OR campaign_id = p_campaign_id)
    AND (p_collaboration_id IS NULL OR collaboration_id = p_collaboration_id)
  LIMIT 1;
  
  -- Create if doesn't exist
  IF v_conversation_id IS NULL THEN
    INSERT INTO conversations (participant_ids, campaign_id, application_id, collaboration_id)
    VALUES (v_participant_ids, p_campaign_id, p_application_id, p_collaboration_id)
    RETURNING id INTO v_conversation_id;
  END IF;
  
  RETURN v_conversation_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- Accept application and create collaboration
CREATE OR REPLACE FUNCTION accept_application(p_application_id UUID)
RETURNS UUID AS $$
DECLARE
  v_application applications%ROWTYPE;
  v_campaign campaigns%ROWTYPE;
  v_collaboration_id UUID;
BEGIN
  -- Get application
  SELECT * INTO v_application FROM applications WHERE id = p_application_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application not found';
  END IF;
  
  -- Get campaign
  SELECT * INTO v_campaign FROM campaigns WHERE id = v_application.campaign_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Campaign not found';
  END IF;
  
  -- Check auth
  IF v_campaign.brand_id != auth.uid() THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;
  
  -- Check slots
  IF v_campaign.creator_slots_filled >= v_campaign.creator_slots THEN
    RAISE EXCEPTION 'No available slots';
  END IF;
  
  -- Update application
  UPDATE applications
  SET status = 'accepted', updated_at = NOW()
  WHERE id = p_application_id;
  
  -- Create collaboration
  INSERT INTO collaborations (
    campaign_id,
    creator_id,
    brand_id,
    application_id,
    campaign_title,
    creator_name,
    creator_avatar_url,
    brand_name,
    brand_logo_url,
    agreed_rate,
    status,
    start_date
  )
  VALUES (
    v_application.campaign_id,
    v_application.creator_id,
    v_campaign.brand_id,
    p_application_id,
    v_campaign.title,
    v_application.creator_name,
    v_application.creator_avatar_url,
    v_campaign.brand_name,
    v_campaign.brand_logo_url,
    COALESCE(v_application.proposed_rate, v_campaign.budget_per_creator),
    'pending',
    CURRENT_DATE
  )
  RETURNING id INTO v_collaboration_id;
  
  -- Create notification
  INSERT INTO notifications (user_id, type, title, message, data, link_url)
  VALUES (
    v_application.creator_id,
    'collaboration_created',
    'Application Accepted!',
    'Your application for "' || v_campaign.title || '" has been accepted',
    jsonb_build_object(
      'collaboration_id', v_collaboration_id,
      'campaign_id', v_application.campaign_id,
      'application_id', p_application_id
    ),
    '/creator/collaborations/' || v_collaboration_id
  );
  
  RETURN v_collaboration_id;
END;
$$ LANGUAGE plpgsql SECURITY DEFINER;

-- =====================================================
-- SEED DATA
-- =====================================================

-- Niches
INSERT INTO niches (name, slug, description) VALUES
  ('Fashion & Beauty', 'fashion-beauty', 'Fashion, makeup, skincare, and style content'),
  ('Fitness & Health', 'fitness-health', 'Fitness, wellness, nutrition, and healthy lifestyle'),
  ('Tech & Gaming', 'tech-gaming', 'Technology reviews, gaming, and digital content'),
  ('Food & Cooking', 'food-cooking', 'Recipes, restaurant reviews, and culinary content'),
  ('Travel', 'travel', 'Travel guides, destinations, and adventure content'),
  ('Lifestyle', 'lifestyle', 'General lifestyle, home decor, and daily vlogs'),
  ('Business & Finance', 'business-finance', 'Business insights, investing, and career advice'),
  ('Parenting', 'parenting', 'Parenting tips, family content, and childcare'),
  ('Entertainment', 'entertainment', 'Movies, music, pop culture, and celebrity news'),
  ('Education', 'education', 'Educational content, tutorials, and skill development')
ON CONFLICT (slug) DO NOTHING;

-- Feature Flags
INSERT INTO feature_flags (key, name, description, is_enabled) VALUES
  ('real_time_messaging', 'Real-time Messaging', 'Enable WebSocket-based real-time messaging', false),
  ('email_notifications', 'Email Notifications', 'Send email notifications for key events', true),
  ('advanced_search', 'Advanced Search', 'Enable advanced search with filters', true),
  ('payment_integration', 'Payment Integration', 'Enable payment processing', false),
  ('creator_analytics', 'Creator Analytics', 'Show detailed analytics for creators', true),
  ('brand_verification', 'Brand Verification', 'Enable brand verification process', true),
  ('social_oauth', 'Social OAuth', 'Enable OAuth for social account linking', false)
ON CONFLICT (key) DO NOTHING;

-- =====================================================
-- COMMENTS
-- =====================================================

COMMENT ON TABLE users IS 'Core user accounts extending Supabase auth';
COMMENT ON TABLE brand_profiles IS 'Extended profile data for brand accounts';
COMMENT ON TABLE creator_profiles IS 'Extended profile data for creator accounts';
COMMENT ON TABLE campaigns IS 'Marketing campaigns created by brands';
COMMENT ON TABLE applications IS 'Creator applications to campaigns';
COMMENT ON TABLE collaborations IS 'Active partnerships between creators and brands';
COMMENT ON TABLE deliverables IS 'Content deliverables for collaborations';
COMMENT ON TABLE ratings IS 'Mutual ratings after collaboration completion';
COMMENT ON TABLE media IS 'Centralized media storage for all entities';
COMMENT ON TABLE audit_log IS 'Immutable audit trail for compliance';

-- =====================================================
-- SCHEMA COMPLETE
-- =====================================================

COMMENT ON SCHEMA public IS 'TrueReach production schema v1.0 - Ready for deployment';


-- =====================================================
-- TrueReach Schema Improvements (Final Fix)
-- =====================================================

-- =====================================================
-- STEP 1: Create New ENUM Types (Idempotent)
-- =====================================================
DO $$ 
BEGIN
    -- 1. Create company_size_type
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'company_size_type') THEN
        CREATE TYPE company_size_type AS ENUM ('startup', 'small', 'medium', 'enterprise');
    END IF;
    -- 2. Create visibility_type
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'visibility_type') THEN
        CREATE TYPE visibility_type AS ENUM ('public', 'private');
    END IF;
    -- 3. Create verification_request_type
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'verification_request_type') THEN
        CREATE TYPE verification_request_type AS ENUM ('social_account', 'brand');
    END IF;
    -- 4. Create report_status
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'report_status') THEN
        CREATE TYPE report_status AS ENUM ('open', 'investigating', 'resolved', 'dismissed');
    END IF;
    -- 5. Create favoritable_type
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'favoritable_type') THEN
        CREATE TYPE favoritable_type AS ENUM ('campaign', 'creator', 'brand');
    END IF;
    -- 6. Create conversation_type (This was missing originally)
    IF NOT EXISTS (SELECT 1 FROM pg_type WHERE typname = 'conversation_type') THEN
        CREATE TYPE conversation_type AS ENUM ('direct', 'collaboration');
    END IF;
END $$;

-- =====================================================
-- STEP 2: Alter Tables (Handling Policies & Constraints)
-- =====================================================

-- 2.1 Brand Profiles: company_size
ALTER TABLE brand_profiles 
  DROP CONSTRAINT IF EXISTS brand_profiles_company_size_check; -- Drop old text check

ALTER TABLE brand_profiles 
  ALTER COLUMN company_size TYPE company_size_type 
  USING company_size::company_size_type;

-- 2.2 Creator Profiles: visibility (FIXED: Handles Policy Conflict)
-- First, drop the policy causing the error
DROP POLICY IF EXISTS creator_profiles_select ON creator_profiles;

-- Drop the old check constraint (if it exists explicitly or implicitly)
ALTER TABLE creator_profiles 
  DROP CONSTRAINT IF EXISTS creator_profiles_visibility_check;

-- Drop the default value (text 'public') to avoid type mismatch
ALTER TABLE creator_profiles 
  ALTER COLUMN visibility DROP DEFAULT;

-- Now safely convert the column
ALTER TABLE creator_profiles 
  ALTER COLUMN visibility TYPE visibility_type 
  USING visibility::visibility_type;

-- Re-apply the default value using the new ENUM
ALTER TABLE creator_profiles 
  ALTER COLUMN visibility SET DEFAULT 'public'::visibility_type;

-- Re-create the policy using the new ENUM type
CREATE POLICY creator_profiles_select ON creator_profiles
  FOR SELECT
  USING (
    visibility = 'public'::visibility_type 
    OR id = auth.uid() 
    OR is_admin()
  );

-- 2.3 Verification Requests: type
ALTER TABLE verification_requests 
  DROP CONSTRAINT IF EXISTS verification_requests_type_check;

ALTER TABLE verification_requests 
  ALTER COLUMN type TYPE verification_request_type 
  USING type::verification_request_type;

-- 2.4 Reports: status
ALTER TABLE reports 
  DROP CONSTRAINT IF EXISTS reports_status_check;

ALTER TABLE reports 
  ALTER COLUMN status DROP DEFAULT;

ALTER TABLE reports 
  ALTER COLUMN status TYPE report_status 
  USING status::report_status;

ALTER TABLE reports 
  ALTER COLUMN status SET DEFAULT 'open'::report_status;

-- 2.5 Favorites: favoritable_type
ALTER TABLE favorites 
  DROP CONSTRAINT IF EXISTS favorites_favoritable_type_check;

ALTER TABLE favorites 
  ALTER COLUMN favoritable_type TYPE favoritable_type 
  USING favoritable_type::favoritable_type;

-- =====================================================
-- STEP 3: Add conversation_type Column
-- =====================================================

-- Add type column if it doesn't exist
ALTER TABLE conversations 
  ADD COLUMN IF NOT EXISTS type conversation_type NOT NULL DEFAULT 'direct';

-- Update existing records
UPDATE conversations 
SET type = CASE 
  WHEN collaboration_id IS NOT NULL THEN 'collaboration'::conversation_type
  WHEN campaign_id IS NOT NULL THEN 'collaboration'::conversation_type
  ELSE 'direct'::conversation_type
END;

-- =====================================================
-- VERIFICATION
-- =====================================================

DO $$
BEGIN
  RAISE NOTICE 'Schema migration completed successfully.';
END $$;

create or replace function increment_campaign_views(p_campaign_id uuid)
returns void
language plpgsql
as $$
begin
  update campaigns
  set views_count = coalesce(views_count, 0) + 1
  where id = p_campaign_id;
end;
$$;


-- Add title column to deliverables
ALTER TABLE deliverables ADD COLUMN IF NOT EXISTS title TEXT;

UPDATE deliverables 
SET title = CASE
  WHEN type = 'instagram_post' THEN 'Instagram Post'
  WHEN type = 'youtube_video' THEN 'YouTube Video'
  ELSE CONCAT(INITCAP(REPLACE(type, '_', ' ')), ' Deliverable')
END
WHERE title IS NULL;

ALTER TABLE deliverables ALTER COLUMN title SET NOT NULL;

-- Create function for finding conversations
CREATE OR REPLACE FUNCTION find_conversation_by_participants(p_participant_ids UUID[])
RETURNS SETOF conversations AS $$
BEGIN
  RETURN QUERY
  SELECT * FROM conversations
  WHERE participant_ids @> p_participant_ids AND participant_ids <@ p_participant_ids
  LIMIT 1;
END;
$$ LANGUAGE plpgsql STABLE;


create function public.handle_new_user()
returns trigger as $$
begin
  insert into public.users (id, email)
  values (new.id, new.email);
  return new;
end;
$$ language plpgsql security definer;

drop trigger if exists on_auth_user_created on auth.users;

create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

insert into public.users (id, email)
select id, email
from auth.users
where id not in (select id from public.users);
