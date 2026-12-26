-- Track D: team-season diagnostics. New views only. Run on a disposable Neon branch first.
-- Creates 14 views. Plain CREATE VIEW on purpose: it fails rather than overwrite anything.
-- Overs columns use cricket notation (16.3 = 16 overs 3 balls). Do not add or average them; use the ball counts.
BEGIN;

-- 1. One row per delivery, main innings only (super overs are inning 3 and above).
CREATE VIEW v_td_deliveries AS
SELECT b.match_id, m.season, m.match_date, m.stage, (m.stage IS NOT NULL) AS is_playoff,
       b.inning, b.over_num, b.ball_num, b.batting_team, b.bowling_team,
       b.batter_id, b.non_striker_id, b.bowler_id, b.phase, b.runs_batter,
       b.runs_batter + b.extras_wides + b.extras_noballs + b.extras_byes + b.extras_legbyes AS total_runs,
       b.runs_batter + b.extras_wides + b.extras_noballs AS bowler_runs,
       (b.extras_wides = 0 AND b.extras_noballs = 0) AS is_legal_ball,
       (b.extras_wides = 0) AS is_ball_faced,
       (b.is_wicket AND COALESCE(b.wicket_kind,'') NOT IN ('retired hurt','retired not out')) AS is_team_wicket,
       (b.is_wicket AND COALESCE(b.wicket_kind,'') NOT IN
            ('run out','retired hurt','retired not out','retired out','obstructing the field')) AS is_bowler_wicket,
       b.wicket_kind, b.player_dismissed
FROM fact_ball_by_ball b
JOIN dim_match m ON m.match_id = b.match_id
WHERE b.inning IN (1,2);

-- 2. Same rows tagged twice: once as 'all', once as 'league' or 'playoff'.
CREATE VIEW v_td_scoped AS
SELECT s.stage_scope, d.*
FROM v_td_deliveries d
CROSS JOIN LATERAL (VALUES ('all'), (CASE WHEN d.is_playoff THEN 'playoff' ELSE 'league' END)) AS s(stage_scope);

-- 3. Foundation: one row per team innings, with that innings' opening pair.
CREATE VIEW v_td_innings AS
WITH first_ball AS (
  SELECT DISTINCT ON (match_id, inning) match_id, inning,
         batter_id AS opener_1_id, non_striker_id AS opener_2_id
  FROM v_td_deliveries ORDER BY match_id, inning, over_num, ball_num
)
SELECT d.season, d.match_id, d.inning, d.batting_team, d.bowling_team, d.stage, d.is_playoff,
       f.opener_1_id, f.opener_2_id,
       SUM(d.total_runs) AS total_runs,
       SUM(d.runs_batter) AS bat_runs,
       COALESCE(SUM(d.runs_batter) FILTER (WHERE d.batter_id IN (f.opener_1_id, f.opener_2_id)), 0) AS opener_bat_runs,
       COUNT(*) FILTER (WHERE d.is_legal_ball) AS legal_balls,
       COUNT(*) FILTER (WHERE d.is_team_wicket) AS wickets,
       'td-innings-1'::text AS definition_version
FROM v_td_deliveries d
JOIN first_ball f ON f.match_id = d.match_id AND f.inning = d.inning
GROUP BY d.season, d.match_id, d.inning, d.batting_team, d.bowling_team, d.stage, d.is_playoff,
         f.opener_1_id, f.opener_2_id;

-- 4. Foundation: wicket-fall sequence. score_at_fall includes runs on the wicket ball.
CREATE VIEW v_td_wickets AS
WITH running AS (
  SELECT d.*, SUM(total_runs) OVER (PARTITION BY match_id, inning ORDER BY over_num, ball_num) AS score
  FROM v_td_deliveries d
)
SELECT season, match_id, inning, batting_team, stage, is_playoff,
       ROW_NUMBER() OVER (PARTITION BY match_id, inning ORDER BY over_num, ball_num) AS wicket_number,
       score AS score_at_fall, over_num, ball_num, player_dismissed, wicket_kind,
       'td-wickets-1'::text AS definition_version
FROM running WHERE is_team_wicket;

-- 5. Foundation: phase output by player. balls = balls faced (batting) or legal balls (bowling).
CREATE VIEW v_td_player_phase AS
WITH x AS (
  SELECT season, stage_scope, batting_team AS team, 'batting'::text AS discipline, phase,
         batter_id AS player_id, match_id, is_ball_faced AS counts_ball,
         runs_batter AS runs, 0 AS wkt
  FROM v_td_scoped
  UNION ALL
  SELECT season, stage_scope, bowling_team, 'bowling', phase, bowler_id, match_id, is_legal_ball,
         bowler_runs, is_bowler_wicket::int
  FROM v_td_scoped
)
SELECT x.season, x.team, x.stage_scope, x.discipline, x.phase, x.player_id, p.player_name,
       COUNT(DISTINCT x.match_id) AS matches,
       COUNT(*) FILTER (WHERE x.counts_ball) AS balls,
       SUM(x.runs) AS runs,
       SUM(x.wkt) AS wickets,
       'td-player-phase-1'::text AS definition_version
FROM x LEFT JOIN dim_player p ON p.player_id = x.player_id
GROUP BY x.season, x.team, x.stage_scope, x.discipline, x.phase, x.player_id, p.player_name;

-- 6. Primary death bowler: one per team-season, chosen on the full season.
CREATE VIEW v_td_death_bowler AS
WITH agg AS (
  SELECT season, bowling_team AS team, bowler_id,
         COUNT(*) FILTER (WHERE is_legal_ball AND over_num BETWEEN 16 AND 20) AS death_balls,
         COUNT(DISTINCT match_id) FILTER (WHERE over_num BETWEEN 16 AND 20) AS death_matches,
         COUNT(*) FILTER (WHERE is_legal_ball) AS all_balls
  FROM v_td_deliveries GROUP BY season, bowling_team, bowler_id
), ranked AS (
  SELECT a.*,
         ROW_NUMBER() OVER (PARTITION BY season, team
                            ORDER BY death_balls DESC, death_matches DESC, all_balls DESC, bowler_id) AS rn,
         COUNT(*) OVER (PARTITION BY season, team, death_balls) AS n_level_on_balls
  FROM agg a WHERE death_balls > 0
)
SELECT r.season, r.team, r.bowler_id AS primary_bowler_id, p.player_name AS primary_bowler_name,
       r.death_balls, r.death_matches, (r.n_level_on_balls > 1) AS tie_broken,
       'td-death-bowler-1'::text AS definition_version
FROM ranked r LEFT JOIN dim_player p ON p.player_id = r.bowler_id
WHERE r.rn = 1;

-- 7. DOES. does_gap = others' economy minus primary's. Positive means the others concede more.
CREATE VIEW v_td_does AS
WITH bowled AS (
  SELECT DISTINCT match_id, bowler_id FROM v_td_deliveries
), x AS (
  SELECT d.season, d.bowling_team AS team, d.stage_scope, d.match_id, d.bowler_runs, d.is_legal_ball,
         (d.bowler_id = k.primary_bowler_id) AS is_primary,
         (b.bowler_id IS NOT NULL) AS primary_bowled_in_match
  FROM v_td_scoped d
  JOIN v_td_death_bowler k ON k.season = d.season AND k.team = d.bowling_team
  LEFT JOIN bowled b ON b.match_id = d.match_id AND b.bowler_id = k.primary_bowler_id
  WHERE d.over_num BETWEEN 16 AND 20
), a AS (
  SELECT season, team, stage_scope,
    COUNT(DISTINCT match_id) AS matches,
    COUNT(DISTINCT match_id) FILTER (WHERE is_primary) AS primary_matches,
    COUNT(*) FILTER (WHERE is_legal_ball AND is_primary) AS primary_balls,
    COALESCE(SUM(bowler_runs) FILTER (WHERE is_primary),0) AS primary_runs,
    COUNT(*) FILTER (WHERE is_legal_ball AND NOT is_primary) AS other_balls,
    COALESCE(SUM(bowler_runs) FILTER (WHERE NOT is_primary),0) AS other_runs,
    COUNT(*) FILTER (WHERE is_legal_ball AND NOT is_primary AND primary_bowled_in_match) AS with_balls,
    COALESCE(SUM(bowler_runs) FILTER (WHERE NOT is_primary AND primary_bowled_in_match),0) AS with_runs,
    COUNT(*) FILTER (WHERE is_legal_ball AND NOT is_primary AND NOT primary_bowled_in_match) AS without_balls,
    COALESCE(SUM(bowler_runs) FILTER (WHERE NOT is_primary AND NOT primary_bowled_in_match),0) AS without_runs
  FROM x GROUP BY season, team, stage_scope
)
SELECT a.season, a.team, a.stage_scope, k.primary_bowler_id, k.primary_bowler_name, k.tie_broken,
  a.matches, a.primary_matches,
  a.primary_balls, ROUND(div(a.primary_balls,6) + mod(a.primary_balls,6)/10.0, 1) AS primary_overs, a.primary_runs,
  ROUND(a.primary_runs*6.0/NULLIF(a.primary_balls,0),2) AS primary_economy,
  a.other_balls, ROUND(div(a.other_balls,6) + mod(a.other_balls,6)/10.0, 1) AS other_overs, a.other_runs,
  ROUND(a.other_runs*6.0/NULLIF(a.other_balls,0),2) AS other_economy,
  ROUND(a.other_runs*6.0/NULLIF(a.other_balls,0) - a.primary_runs*6.0/NULLIF(a.primary_balls,0),2) AS does_gap,
  ROUND(div(a.with_balls,6) + mod(a.with_balls,6)/10.0, 1) AS other_overs_primary_bowled,
  ROUND(a.with_runs*6.0/NULLIF(a.with_balls,0),2) AS other_economy_primary_bowled,
  ROUND(div(a.without_balls,6) + mod(a.without_balls,6)/10.0, 1) AS other_overs_primary_absent,
  ROUND(a.without_runs*6.0/NULLIF(a.without_balls,0),2) AS other_economy_primary_absent,
  'td-does-1'::text AS definition_version
FROM a JOIN v_td_death_bowler k ON k.season = a.season AND k.team = a.team;

-- 8. TDI: share of bat runs made by whoever opened that innings.
CREATE VIEW v_td_tdi AS
SELECT i.season, i.batting_team AS team, s.stage_scope,
       COUNT(DISTINCT i.match_id) AS matches, COUNT(*) AS innings,
       SUM(i.opener_bat_runs) AS opener_bat_runs, SUM(i.bat_runs) AS team_bat_runs,
       ROUND(SUM(i.opener_bat_runs)::numeric / NULLIF(SUM(i.bat_runs),0), 4) AS tdi,
       'td-tdi-1'::text AS definition_version
FROM v_td_innings i
CROSS JOIN LATERAL (VALUES ('all'), (CASE WHEN i.is_playoff THEN 'playoff' ELSE 'league' END)) AS s(stage_scope)
GROUP BY i.season, i.batting_team, s.stage_scope;

-- 9. CFM per innings: wickets k, k+1, k+2 fall with 30 or fewer team runs between first and third.
CREATE VIEW v_td_cfm_innings AS
WITH spans AS (
  SELECT match_id, inning,
         LEAD(score_at_fall,2) OVER (PARTITION BY match_id, inning ORDER BY wicket_number) - score_at_fall AS span
  FROM v_td_wickets
), c AS (
  SELECT match_id, inning, COUNT(*) FILTER (WHERE span <= 30) AS qualifying_triples
  FROM spans GROUP BY match_id, inning
)
SELECT i.season, i.match_id, i.inning, i.batting_team AS team, i.stage, i.is_playoff, i.wickets,
       COALESCE(c.qualifying_triples,0) AS qualifying_triples,
       (COALESCE(c.qualifying_triples,0) > 0) AS had_collapse,
       'td-cfm-1'::text AS definition_version
FROM v_td_innings i LEFT JOIN c ON c.match_id = i.match_id AND c.inning = i.inning;

CREATE VIEW v_td_cfm AS
SELECT i.season, i.team, s.stage_scope,
       COUNT(DISTINCT i.match_id) AS matches, COUNT(*) AS innings,
       COUNT(*) FILTER (WHERE i.had_collapse) AS collapse_innings,
       ROUND(COUNT(*) FILTER (WHERE i.had_collapse)::numeric / COUNT(*), 4) AS collapse_rate,
       'td-cfm-1'::text AS definition_version
FROM v_td_cfm_innings i
CROSS JOIN LATERAL (VALUES ('all'), (CASE WHEN i.is_playoff THEN 'playoff' ELSE 'league' END)) AS s(stage_scope)
GROUP BY i.season, i.team, s.stage_scope;

-- 10. PDI: largest single contributor's share, by phase. Batting = bat runs, bowling = bowler wickets.
CREATE VIEW v_td_pdi AS
WITH x AS (
  SELECT *, CASE WHEN discipline = 'batting' THEN runs ELSE wickets END AS output FROM v_td_player_phase
), t AS (
  SELECT x.*, MAX(output) OVER w AS top_output, SUM(output) OVER w AS team_output, SUM(balls) OVER w AS phase_balls
  FROM x WINDOW w AS (PARTITION BY season, team, stage_scope, discipline, phase)
), m AS (
  SELECT season, bt AS team, stage_scope, discipline, phase, COUNT(DISTINCT match_id) AS matches
  FROM (SELECT season, stage_scope, phase, match_id, batting_team AS bt, 'batting'::text AS discipline FROM v_td_scoped
        UNION ALL
        SELECT season, stage_scope, phase, match_id, bowling_team, 'bowling' FROM v_td_scoped) y
  GROUP BY season, bt, stage_scope, discipline, phase
)
SELECT t.season, t.team, t.stage_scope, t.discipline, t.phase,
  CASE WHEN MAX(t.team_output) > 0 THEN
    string_agg(COALESCE(t.player_name, t.player_id), ', ' ORDER BY t.player_id)
      FILTER (WHERE t.output = t.top_output) END AS top_contributors,
  CASE WHEN MAX(t.team_output) > 0 THEN COUNT(*) FILTER (WHERE t.output = t.top_output) END AS n_tied_at_top,
  MAX(t.top_output) AS top_output, MAX(t.team_output) AS team_output,
  ROUND(MAX(t.top_output)::numeric / NULLIF(MAX(t.team_output),0), 4) AS pdi,
  MAX(m.matches) AS matches, MAX(t.phase_balls) AS balls,
  ROUND(div(MAX(t.phase_balls),6) + mod(MAX(t.phase_balls),6)/10.0, 1) AS overs,
  'td-pdi-1'::text AS definition_version
FROM t JOIN m USING (season, team, stage_scope, discipline, phase)
GROUP BY t.season, t.team, t.stage_scope, t.discipline, t.phase;

-- 11. Long form of every metric: value = num / den. Feeds the baseline and the stage split.
CREATE VIEW v_td_team_metrics AS
SELECT season, team, stage_scope, 'does_primary_economy'::text AS metric, 'death'::text AS split,
       (primary_runs*6)::numeric AS num, primary_balls::numeric AS den,
       primary_balls::numeric AS sample_size, 'legal balls'::text AS sample_unit, matches, definition_version
FROM v_td_does
UNION ALL
SELECT season, team, stage_scope, 'does_other_economy', 'death', other_runs*6, other_balls,
       other_balls, 'legal balls', matches, definition_version
FROM v_td_does
UNION ALL
SELECT season, team, stage_scope, 'tdi', 'innings', opener_bat_runs, team_bat_runs,
       innings, 'innings', matches, definition_version
FROM v_td_tdi
UNION ALL
SELECT season, team, stage_scope, 'cfm_rate', 'innings', collapse_innings, innings,
       innings, 'innings', matches, definition_version
FROM v_td_cfm
UNION ALL
SELECT season, team, stage_scope, 'pdi_' || discipline, phase, top_output, team_output,
       balls, CASE WHEN discipline = 'batting' THEN 'balls faced' ELSE 'legal balls' END,
       matches, definition_version
FROM v_td_pdi;

-- 12. League baseline: pooled over all teams (compared team included), plus team min and max.
CREATE VIEW v_td_league_baseline AS
SELECT season, stage_scope, metric, split,
       ROUND(SUM(num) / NULLIF(SUM(den),0), 4) AS pooled_value,
       ROUND(MIN(num / NULLIF(den,0)), 4) AS team_min,
       ROUND(MAX(num / NULLIF(den,0)), 4) AS team_max,
       COUNT(num / NULLIF(den,0)) AS n_teams,
       SUM(sample_size) AS sample_size, sample_unit,
       MIN(definition_version) AS definition_version
FROM v_td_team_metrics
GROUP BY season, stage_scope, metric, split, sample_unit;

-- 13. League stage versus playoffs, for teams that reached the playoffs.
CREATE VIEW v_td_stage_split AS
SELECT p.season, p.team, p.metric, p.split,
       ROUND(l.num / NULLIF(l.den,0), 4) AS league_value, l.matches AS league_matches, l.sample_size AS league_sample,
       ROUND(p.num / NULLIF(p.den,0), 4) AS playoff_value, p.matches AS playoff_matches, p.sample_size AS playoff_sample,
       p.sample_unit,
       'small playoff sample: indicative only'::text AS caution,
       p.definition_version
FROM v_td_team_metrics p
LEFT JOIN v_td_team_metrics l
  ON l.season = p.season AND l.team = p.team AND l.metric = p.metric AND l.split = p.split AND l.stage_scope = 'league'
WHERE p.stage_scope = 'playoff';

COMMIT;
