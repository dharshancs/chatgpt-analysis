-- ============================================
-- RATINGS TABLE ADDITION
-- ============================================
-- Run this AFTER DATABASE_FIXES.sql

-- Add average_rating and total_ratings columns to profile tables
ALTER TABLE creator_profiles 
ADD COLUMN IF NOT EXISTS average_rating DECIMAL(3,1) DEFAULT 0,
ADD COLUMN IF NOT EXISTS total_ratings INTEGER DEFAULT 0;

ALTER TABLE brand_profiles 
ADD COLUMN IF NOT EXISTS average_rating DECIMAL(3,1) DEFAULT 0,
ADD COLUMN IF NOT EXISTS total_ratings INTEGER DEFAULT 0;

-- Create index for ratings queries
CREATE INDEX IF NOT EXISTS idx_ratings_rated_user ON ratings(rated_user_id);
CREATE INDEX IF NOT EXISTS idx_ratings_rater_user ON ratings(rater_user_id);
CREATE INDEX IF NOT EXISTS idx_ratings_collaboration ON ratings(collaboration_id);

-- Ratings table RLS policies
ALTER TABLE ratings ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view ratings for profiles" ON ratings;
DROP POLICY IF EXISTS "Users can create ratings for completed collaborations" ON ratings;

CREATE POLICY "Users can view ratings for profiles"
ON ratings FOR SELECT
USING (true); -- Ratings are public

CREATE POLICY "Users can create ratings for completed collaborations"
ON ratings FOR INSERT
WITH CHECK (auth.uid() = rater_user_id);

-- DONE! Rating system is ready
