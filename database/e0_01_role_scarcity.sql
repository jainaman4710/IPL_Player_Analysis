-- E0-01: all-rounder scarcity

BEGIN;
CREATE OR REPLACE VIEW v_bowling_engagement AS
WITH matches_played AS (
  SELECT player_id, count(DISTINCT match_id) AS matches_played FROM v_player_match_involvement GROUP BY player_id
), matches_bowled AS (
  SELECT bowler_id AS player_id, count(DISTINCT match_id) AS matches_bowled FROM fact_ball_by_ball GROUP BY bowler_id
)
SELECT mp.player_id,
  mp.matches_played,
  COALESCE(mb.matches_bowled, 0::bigint) AS matches_bowled,
  round(COALESCE(mb.matches_bowled, 0::bigint)::numeric * 100::numeric / mp.matches_played::numeric, 1) AS bowling_frequency_pct,
  CASE
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.80 THEN 'Primary Bowler'::text
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.60 THEN 'Frontline Bowler'::text
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.40 THEN 'Regular Bowler'::text
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.25 THEN 'Part-timer'::text
    ELSE 'Rarely Bowls'::text
  END AS engagement_band,
  CASE
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.80 THEN 1
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.60 THEN 2
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.40 THEN 3
    WHEN (COALESCE(mb.matches_bowled, 0::bigint)::numeric / mp.matches_played::numeric) >= 0.25 THEN 4
    ELSE 5
  END AS engagement_band_code
FROM matches_played mp
LEFT JOIN matches_bowled mb ON mb.player_id::text = mp.player_id::text;

CREATE OR REPLACE VIEW v_role_scarcity AS
WITH player_categories AS (
  SELECT p.player_id, p.player_name,
    m.playing_role::text = 'Wicketkeeper-Batter'::text AS is_wk_batsman,
    (m.playing_role::text = ANY (ARRAY['All-rounder','Batting Allrounder','Bowling Allrounder']))
      AND eng.engagement_band_code <= 3 AS is_allrounder,
    (m.playing_role::text = ANY (ARRAY['All-rounder','Batting Allrounder','Bowling Allrounder']))
      AND eng.engagement_band_code <= 3 AND m.pace_category IS NOT NULL AS is_pace_leaning_allrounder
  FROM dim_player p
  LEFT JOIN dim_player_metadata m ON m.player_id::text = p.player_id::text
  LEFT JOIN v_bowling_engagement eng ON eng.player_id::text = p.player_id::text
), category_counts AS (
  SELECT (SELECT count(*) FROM player_categories WHERE is_wk_batsman) AS wk_batsman_count,
         (SELECT count(*) FROM player_categories WHERE is_allrounder) AS allrounder_count,
         (SELECT count(*) FROM player_categories WHERE is_pace_leaning_allrounder) AS pace_allrounder_count
), bounds AS (
  SELECT LEAST(wk_batsman_count, allrounder_count, pace_allrounder_count) AS min_count,
         GREATEST(wk_batsman_count, allrounder_count, pace_allrounder_count) AS max_count
  FROM category_counts
), scores AS (
  SELECT cc.wk_batsman_count, cc.allrounder_count, cc.pace_allrounder_count,
    CASE WHEN b.max_count = b.min_count THEN 10::numeric
         ELSE round(1::numeric + (b.max_count - cc.wk_batsman_count)::numeric / (b.max_count - b.min_count)::numeric * 9::numeric, 2) END AS wk_batsman_scarcity_score,
    CASE WHEN b.max_count = b.min_count THEN 10::numeric
         ELSE round(1::numeric + (b.max_count - cc.allrounder_count)::numeric / (b.max_count - b.min_count)::numeric * 9::numeric, 2) END AS allrounder_scarcity_score,
    CASE WHEN b.max_count = b.min_count THEN 10::numeric
         ELSE round(1::numeric + (b.max_count - cc.pace_allrounder_count)::numeric / (b.max_count - b.min_count)::numeric * 9::numeric, 2) END AS pace_allrounder_scarcity_score
  FROM category_counts cc CROSS JOIN bounds b
)
SELECT pc.player_id, pc.player_name, pc.is_wk_batsman, pc.is_allrounder, pc.is_pace_leaning_allrounder,
  s.wk_batsman_count, s.wk_batsman_scarcity_score, s.allrounder_count, s.allrounder_scarcity_score,
  s.pace_allrounder_count, s.pace_allrounder_scarcity_score
FROM player_categories pc CROSS JOIN scores s;
COMMIT;
