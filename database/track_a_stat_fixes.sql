-- Track A stat fixes: balls faced, runs conceded, dismissal credit

BEGIN;
CREATE OR REPLACE VIEW v_ball_enriched AS
SELECT b.match_id, b.inning, b.over_num, b.ball_num, b.batter_id, b.bowler_id, m.season, b.batting_team, b.bowling_team, b.phase, b.runs_batter,
  b.runs_batter + b.extras_byes + b.extras_legbyes AS runs_off_ball,
  b.extras_wides = 0 AND b.extras_noballs = 0 AS is_legal_ball,
  b.is_wicket AND b.player_dismissed::text = b.batter_id::text AS is_batter_dismissal,
  b.is_wicket AND (b.wicket_kind::text <> ALL (ARRAY['run out','retired hurt','retired out','obstructing the field'])) AS is_bowler_wicket,
  COALESCE(bwt.bowler_type, 'Unknown'::text) AS vs_bowler_type,
  COALESCE(bm.batting_hand, 'Unknown'::character varying) AS vs_batting_hand,
  CASE WHEN htv_bat.venue_cricsheet_exact IS NOT NULL THEN 'Home'::text ELSE 'Away'::text END AS batting_home_away,
  CASE WHEN htv_bowl.venue_cricsheet_exact IS NOT NULL THEN 'Home'::text ELSE 'Away'::text END AS bowling_home_away,
  CASE WHEN b.runs_batter = 4 THEN 2.5 WHEN b.runs_batter = 6 THEN 3.5 ELSE 0::numeric END AS batting_mvp_points,
  CASE WHEN b.is_wicket AND (b.wicket_kind::text <> ALL (ARRAY['run out','retired hurt','retired out','obstructing the field'])) THEN 3.5 ELSE 0::numeric END
  + CASE WHEN b.runs_batter = 0 AND b.extras_wides = 0 AND b.extras_noballs = 0 AND b.extras_byes = 0 AND b.extras_legbyes = 0 THEN 1.0 ELSE 0::numeric END AS bowling_mvp_points,
  -- new columns (appended at the end)
  b.runs_batter + b.extras_wides + b.extras_noballs AS bowler_runs,
  b.extras_wides = 0 AS is_ball_faced,
  b.player_dismissed AS dismissed_batter_id,
  b.is_wicket AND (COALESCE(b.wicket_kind, ''::character varying)::text <> ALL (ARRAY['retired hurt','retired not out'])) AS is_counted_dismissal
FROM fact_ball_by_ball b
JOIN dim_match m ON m.match_id::text = b.match_id::text
LEFT JOIN v_bowler_type bwt ON bwt.player_id::text = b.bowler_id::text
LEFT JOIN dim_player_metadata bm ON bm.player_id::text = b.batter_id::text
LEFT JOIN dim_team_home_venues htv_bat ON htv_bat.franchise::text = b.batting_team::text AND htv_bat.season = m.season AND htv_bat.venue_cricsheet_exact::text = m.venue::text
LEFT JOIN dim_team_home_venues htv_bowl ON htv_bowl.franchise::text = b.bowling_team::text AND htv_bowl.season = m.season AND htv_bowl.venue_cricsheet_exact::text = m.venue::text;

CREATE OR REPLACE VIEW v_batting_fact_grain AS
WITH ev AS (
  SELECT e.batter_id AS player_id, e.season, e.batting_team, e.phase, e.vs_bowler_type, e.batting_home_away,
    CASE WHEN e.is_ball_faced THEN 1 ELSE 0 END AS balls,
    e.runs_batter AS runs,
    0 AS dismissal,
    e.batting_mvp_points,
    COALESCE(CASE WHEN sc.raw_delta_normalized >= 0::numeric THEN sc.raw_delta_normalized * 1.0
                  ELSE sc.raw_delta_normalized * 0.25 END, 0::numeric) AS sav
  FROM v_ball_enriched e
  LEFT JOIN v_ball_sav_credit sc ON sc.match_id::text = e.match_id::text AND sc.inning = e.inning AND sc.over_num = e.over_num AND sc.ball_num = e.ball_num
  UNION ALL
  SELECT e.dismissed_batter_id, e.season, e.batting_team, e.phase, e.vs_bowler_type, e.batting_home_away,
    0, 0, 1, 0::numeric, 0::numeric
  FROM v_ball_enriched e
  WHERE e.is_counted_dismissal AND e.dismissed_batter_id IS NOT NULL
)
SELECT e.player_id, p.player_name, e.season, e.batting_team AS team, e.phase, e.vs_bowler_type,
  e.batting_home_away AS home_away, bp.batting_role,
  sum(e.balls) AS balls_faced,
  sum(e.runs) AS runs,
  sum(e.dismissal) AS dismissals,
  sum(e.batting_mvp_points) AS batting_mvp_points,
  sum(e.sav) AS batting_sav
FROM ev e
JOIN dim_player p ON p.player_id::text = e.player_id::text
LEFT JOIN v_batting_position bp ON bp.player_id::text = e.player_id::text
GROUP BY e.player_id, p.player_name, e.season, e.batting_team, e.phase, e.vs_bowler_type, e.batting_home_away, bp.batting_role;

CREATE OR REPLACE VIEW v_bowling_fact_grain AS
SELECT e.bowler_id AS player_id, p.player_name, e.season, e.bowling_team AS team, e.phase, e.vs_batting_hand,
  e.bowling_home_away AS home_away, eng.engagement_band, tm.has_powerplay_trust, tm.has_death_trust,
  count(*) FILTER (WHERE e.is_legal_ball) AS legal_balls,
  sum(e.bowler_runs) AS runs_conceded,
  sum(CASE WHEN e.is_bowler_wicket THEN 1 ELSE 0 END) AS wickets,
  sum(e.bowling_mvp_points) AS bowling_mvp_points,
  sum(COALESCE(CASE WHEN (- sc.raw_delta_normalized) >= 0::numeric THEN (- sc.raw_delta_normalized) * 1.0
                    ELSE (- sc.raw_delta_normalized) * 0.25 END, 0::numeric)) AS bowling_sav
FROM v_ball_enriched e
JOIN dim_player p ON p.player_id::text = e.bowler_id::text
LEFT JOIN v_bowling_engagement eng ON eng.player_id::text = e.bowler_id::text
LEFT JOIN v_bowling_trust_marks tm ON tm.player_id::text = e.bowler_id::text
LEFT JOIN v_ball_sav_credit sc ON sc.match_id::text = e.match_id::text AND sc.inning = e.inning AND sc.over_num = e.over_num AND sc.ball_num = e.ball_num
GROUP BY e.bowler_id, p.player_name, e.season, e.bowling_team, e.phase, e.vs_batting_hand, e.bowling_home_away, eng.engagement_band, tm.has_powerplay_trust, tm.has_death_trust;
COMMIT;
