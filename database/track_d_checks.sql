-- Track D checks. Run one block at a time on the Neon branch (highlight it, then Run).
-- Blocks named CHECK must show failures = 0 on every row.

-- ===== PREFLIGHT (run BEFORE 01_views.sql) =====
SELECT 'P1 deliveries (expect 34812)' AS check_name, COUNT(*)::text AS result FROM fact_ball_by_ball
UNION ALL SELECT 'P2 matches (expect 149)', COUNT(*)::text FROM dim_match
UNION ALL SELECT 'P3 duplicate ball keys (expect 0)', COUNT(*)::text FROM
  (SELECT 1 FROM fact_ball_by_ball GROUP BY match_id, inning, over_num, ball_num HAVING COUNT(*) > 1) x
UNION ALL SELECT 'P4 over_num range, innings 1-2 (expect 1-20)', MIN(over_num)||'-'||MAX(over_num)
  FROM fact_ball_by_ball WHERE inning IN (1,2)
UNION ALL SELECT 'P5 phase disagrees with over_num (expect 0)', COUNT(*)::text FROM fact_ball_by_ball
  WHERE inning IN (1,2) AND phase <> CASE WHEN over_num <= 6 THEN 'powerplay' WHEN over_num <= 15 THEN 'middle' ELSE 'death' END
UNION ALL SELECT 'P6 team name not in that match (expect 0)', COUNT(*)::text
  FROM fact_ball_by_ball b JOIN dim_match m USING (match_id)
  WHERE b.batting_team NOT IN (m.team_a, m.team_b) OR b.bowling_team NOT IN (m.team_a, m.team_b) OR b.batting_team = b.bowling_team
UNION ALL SELECT 'P7 missing batter, non-striker or bowler (expect 0)', COUNT(*)::text FROM fact_ball_by_ball
  WHERE batter_id IS NULL OR non_striker_id IS NULL OR bowler_id IS NULL
UNION ALL SELECT 'P8 existing v_td_ views (expect 0)', COUNT(*)::text FROM information_schema.views
  WHERE table_schema = 'public' AND table_name LIKE 'v\_td\_%';

-- ===== PREFLIGHT INFO (paste the results back) =====
SELECT 'super over balls' AS item, match_id AS key, COUNT(*) AS n FROM fact_ball_by_ball WHERE inning > 2 GROUP BY match_id
UNION ALL SELECT 'wicket kind', wicket_kind, COUNT(*) FROM fact_ball_by_ball WHERE is_wicket GROUP BY wicket_kind
UNION ALL SELECT 'match with no deliveries', m.match_id, 0 FROM dim_match m
  WHERE NOT EXISTS (SELECT 1 FROM fact_ball_by_ball b WHERE b.match_id = m.match_id)
UNION ALL SELECT 'balls in abandoned or washed-out match', m.match_id, COUNT(b.id) FROM dim_match m
  JOIN fact_ball_by_ball b USING (match_id) WHERE m.match_id IN ('1473481','1473492','1473495','1527685') GROUP BY m.match_id
ORDER BY 1,2;

-- ===== CHECK 1: foundation =====
SELECT 'innings rows equal raw match-innings' AS check_name,
  abs((SELECT COUNT(*) FROM v_td_innings) - (SELECT COUNT(*) FROM (SELECT DISTINCT match_id, inning FROM fact_ball_by_ball WHERE inning IN (1,2)) r)) AS failures
UNION ALL SELECT 'innings runs equal raw runs', abs((SELECT SUM(total_runs) FROM v_td_innings)
  - (SELECT SUM(runs_batter+extras_wides+extras_noballs+extras_byes+extras_legbyes) FROM fact_ball_by_ball WHERE inning IN (1,2)))
UNION ALL SELECT 'wicket rows equal raw wickets', abs((SELECT COUNT(*) FROM v_td_wickets)
  - (SELECT COUNT(*) FROM fact_ball_by_ball WHERE inning IN (1,2) AND is_wicket AND wicket_kind NOT IN ('retired hurt','retired not out')))
UNION ALL SELECT 'no innings has more than 10 wickets', COUNT(*) FROM v_td_innings WHERE wickets > 10
UNION ALL SELECT 'known: openers of 1473438 innings 1',
  1 - COUNT(*) FROM v_td_innings WHERE match_id='1473438' AND inning=1 AND opener_1_id='372455c4' AND opener_2_id='9d430b40'
UNION ALL SELECT 'known: first wicket of 1473438 innings 1',
  1 - COUNT(*) FROM v_td_wickets WHERE match_id='1473438' AND inning=1 AND wicket_number=1
  AND score_at_fall=4 AND over_num=1 AND ball_num=5 AND player_dismissed='372455c4' AND wicket_kind='caught'
UNION ALL SELECT 'known: 8 playoff matches', abs(8 - (SELECT COUNT(DISTINCT match_id) FROM v_td_deliveries WHERE is_playoff));

-- ===== CHECK 2: DOES =====
WITH raw AS (
  SELECT m.season, b.bowling_team AS team, b.bowler_id,
         COUNT(*) FILTER (WHERE b.extras_wides=0 AND b.extras_noballs=0) AS balls,
         SUM(b.runs_batter+b.extras_wides+b.extras_noballs) AS runs
  FROM fact_ball_by_ball b JOIN dim_match m USING (match_id)
  WHERE b.inning IN (1,2) AND b.over_num BETWEEN 16 AND 20 GROUP BY 1,2,3
), t AS (SELECT season, team, SUM(balls) AS balls, SUM(runs) AS runs, MAX(balls) AS top_balls FROM raw GROUP BY 1,2)
SELECT 'primary + other balls and runs equal raw' AS check_name, COUNT(*) AS failures
FROM t LEFT JOIN v_td_does d ON d.season=t.season AND d.team=t.team AND d.stage_scope='all'
WHERE d.team IS NULL OR d.primary_balls + d.other_balls <> t.balls OR d.primary_runs + d.other_runs <> t.runs
UNION ALL SELECT 'primary bowler has the most death balls', COUNT(*)
FROM t JOIN v_td_death_bowler k USING (season, team) WHERE k.death_balls <> t.top_balls
UNION ALL SELECT '20 team-seasons', abs(20 - (SELECT COUNT(*) FROM v_td_death_bowler))
UNION ALL SELECT 'with + without overs add up', COUNT(*) FROM v_td_does
WHERE (trunc(other_overs)*6 + mod(other_overs,1)*10)
   <> (trunc(other_overs_primary_bowled)*6 + mod(other_overs_primary_bowled,1)*10)
    + (trunc(other_overs_primary_absent)*6 + mod(other_overs_primary_absent,1)*10)
UNION ALL SELECT 'does overs convert back to balls', COUNT(*) FROM v_td_does
WHERE trunc(primary_overs)*6 + mod(primary_overs,1)*10 <> primary_balls
   OR trunc(other_overs)*6 + mod(other_overs,1)*10 <> other_balls
UNION ALL SELECT 'pdi overs convert back to balls', COUNT(*) FROM v_td_pdi
WHERE trunc(overs)*6 + mod(overs,1)*10 <> balls;

-- ===== CHECK 3: TDI =====
WITH raw AS (
  SELECT m.season, b.batting_team AS team, SUM(b.runs_batter) AS runs
  FROM fact_ball_by_ball b JOIN dim_match m USING (match_id) WHERE b.inning IN (1,2) GROUP BY 1,2
)
SELECT 'team bat runs equal raw' AS check_name, COUNT(*) AS failures
FROM raw r LEFT JOIN v_td_tdi t ON t.season=r.season AND t.team=r.team AND t.stage_scope='all'
WHERE t.team IS NULL OR t.team_bat_runs <> r.runs
UNION ALL SELECT 'tdi between 0 and 1', COUNT(*) FROM v_td_tdi WHERE tdi NOT BETWEEN 0 AND 1
UNION ALL SELECT 'playoff match counts per team', COUNT(*) FROM (VALUES
  (2025,'Royal Challengers Bengaluru',2),(2025,'Punjab Kings',3),(2025,'Mumbai Indians',2),(2025,'Gujarat Titans',1),
  (2026,'Royal Challengers Bengaluru',2),(2026,'Gujarat Titans',3),(2026,'Rajasthan Royals',2),(2026,'Sunrisers Hyderabad',1)
) e(season, team, n)
FULL JOIN (SELECT season, team, matches FROM v_td_tdi WHERE stage_scope='playoff') t USING (season, team)
WHERE e.n IS DISTINCT FROM t.matches;

-- ===== CHECK 4: CFM (recomputed from the raw table by a different method) =====
WITH w AS (
  SELECT match_id, inning, over_num*100+ball_num AS k, is_wicket, wicket_kind,
         SUM(runs_batter+extras_wides+extras_noballs+extras_byes+extras_legbyes)
           OVER (PARTITION BY match_id, inning ORDER BY over_num, ball_num) AS score
  FROM fact_ball_by_ball WHERE inning IN (1,2)
), f AS (
  SELECT match_id, inning, k, score FROM w WHERE is_wicket AND wicket_kind NOT IN ('retired hurt','retired not out')
), raw AS (
  SELECT DISTINCT a.match_id, a.inning FROM f a JOIN f c
    ON c.match_id=a.match_id AND c.inning=a.inning AND c.k > a.k AND c.score - a.score <= 30
  WHERE (SELECT COUNT(*) FROM f z WHERE z.match_id=a.match_id AND z.inning=a.inning AND z.k BETWEEN a.k AND c.k) >= 3
)
SELECT 'collapse flag matches independent recompute' AS check_name, COUNT(*) AS failures
FROM v_td_cfm_innings v LEFT JOIN raw r ON r.match_id=v.match_id AND r.inning=v.inning
WHERE v.had_collapse <> (r.match_id IS NOT NULL)
UNION ALL SELECT 'collapse needs 3 wickets', COUNT(*) FROM v_td_cfm_innings WHERE had_collapse AND wickets < 3;

-- ===== CHECK 5: PDI =====
SELECT 'pdi between 0 and 1' AS check_name, COUNT(*) AS failures FROM v_td_pdi WHERE pdi NOT BETWEEN 0 AND 1
UNION ALL SELECT 'batting phase totals equal bat runs', abs(
  (SELECT SUM(team_output) FROM v_td_pdi WHERE discipline='batting' AND stage_scope='all')
  - (SELECT SUM(runs_batter) FROM fact_ball_by_ball WHERE inning IN (1,2)))
UNION ALL SELECT 'bowling phase totals equal bowler wickets', abs(
  (SELECT SUM(team_output) FROM v_td_pdi WHERE discipline='bowling' AND stage_scope='all')
  - (SELECT COUNT(*) FROM fact_ball_by_ball WHERE inning IN (1,2) AND is_wicket
     AND wicket_kind NOT IN ('run out','retired hurt','retired not out','retired out','obstructing the field')));

-- ===== CHECK 6 and 7: baseline and stage split =====
SELECT 'league + playoff = all' AS check_name, COUNT(*) AS failures FROM (
  SELECT season, team, metric, split FROM v_td_team_metrics
  GROUP BY season, team, metric, split
  HAVING metric NOT LIKE 'pdi%' AND (
     COALESCE(SUM(num) FILTER (WHERE stage_scope='all'),0) <> COALESCE(SUM(num) FILTER (WHERE stage_scope<>'all'),0)
  OR COALESCE(SUM(den) FILTER (WHERE stage_scope='all'),0) <> COALESCE(SUM(den) FILTER (WHERE stage_scope<>'all'),0))
) x
UNION ALL SELECT 'pooled value lies between team min and max', COUNT(*) FROM v_td_league_baseline
  WHERE pooled_value < team_min - 0.0001 OR pooled_value > team_max + 0.0001
UNION ALL SELECT '10 teams in every all-matches baseline row', COUNT(*) FROM v_td_league_baseline
  WHERE stage_scope='all' AND metric IN ('tdi','cfm_rate') AND n_teams <> 10
UNION ALL SELECT '8 playoff team-seasons in split', abs(8 - (SELECT COUNT(*) FROM (SELECT DISTINCT season, team FROM v_td_stage_split) s));

-- ===== RESULTS TO SHOW (export each and paste back) =====
SELECT season, team, primary_bowler_name, tie_broken, primary_overs, primary_economy, other_overs, other_economy, does_gap,
       other_overs_primary_absent FROM v_td_does WHERE stage_scope='all' ORDER BY season, does_gap DESC;
SELECT t.season, t.team, t.innings, t.tdi, c.collapse_innings, c.collapse_rate
FROM v_td_tdi t JOIN v_td_cfm c USING (season, team, stage_scope) WHERE stage_scope='all' ORDER BY season, team;
SELECT season, team, discipline, phase, top_contributors, top_output, team_output, pdi, overs, balls
FROM v_td_pdi WHERE stage_scope='all' ORDER BY season, team, discipline, phase;
SELECT * FROM v_td_league_baseline ORDER BY season, stage_scope, metric, split;
SELECT * FROM v_td_stage_split ORDER BY season, team, metric, split;
-- Row counts
SELECT 'v_td_deliveries' AS v, COUNT(*) FROM v_td_deliveries UNION ALL SELECT 'v_td_scoped', COUNT(*) FROM v_td_scoped
UNION ALL SELECT 'v_td_innings', COUNT(*) FROM v_td_innings UNION ALL SELECT 'v_td_wickets', COUNT(*) FROM v_td_wickets
UNION ALL SELECT 'v_td_player_phase', COUNT(*) FROM v_td_player_phase UNION ALL SELECT 'v_td_death_bowler', COUNT(*) FROM v_td_death_bowler
UNION ALL SELECT 'v_td_does', COUNT(*) FROM v_td_does UNION ALL SELECT 'v_td_tdi', COUNT(*) FROM v_td_tdi
UNION ALL SELECT 'v_td_cfm_innings', COUNT(*) FROM v_td_cfm_innings UNION ALL SELECT 'v_td_cfm', COUNT(*) FROM v_td_cfm
UNION ALL SELECT 'v_td_pdi', COUNT(*) FROM v_td_pdi UNION ALL SELECT 'v_td_team_metrics', COUNT(*) FROM v_td_team_metrics
UNION ALL SELECT 'v_td_league_baseline', COUNT(*) FROM v_td_league_baseline UNION ALL SELECT 'v_td_stage_split', COUNT(*) FROM v_td_stage_split;
