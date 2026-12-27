---
title: IPL Player Performance Analysis
---

# IPL Player Performance Analysis

Independent measures of how IPL players perform, by role and match
situation. Read this page first; each page below covers one part of the
picture.

## Why there is no blended score

Batting, Bowling, Fielding, SAV, MVP, and Role Scarcity are reported
independently on purpose. Combining them into one number would hide the
trade-offs a reader actually needs to see: a player who is great
at Batting but easily replaceable (low Role Scarcity) is a different profile
from one who is mediocre at Batting but plays a scarce role. A single
score would force those two very different situations to look the same.
Every page on this site keeps its numbers separate so you can weigh the
trade-off yourself.

## How to use the pages, in order

1. **Role and squad context ([Teams](/teams/2025))**: overseas, captain,
   keeper and Role Scarcity show who is being discussed before output is
   compared.
2. **Batting and Bowling** (MVP and SAV shown inline on both): how good is
   this player, and in what situations. Use the filters (season, team,
   phase, opponent type, home/away) to match the specific matchup or role
   you're evaluating them for.
3. **Fielding**: a tiebreaker. When players are otherwise close, it is one
   more independent measure to compare.

## How to read a page

- **Filters** narrow the table to a specific season, team, phase,
  opponent type, or home/away split; they never change what's being
  measured, only which rows are shown.
- **Compare Players** shows up to three players side by side.
- **Top 5 leaderboards** (on SAV and MVP) follow your selected filters.
  With everything selected, they cover all players in the data.

## Pages

- **[Batting](/batting)**: filter by season, team, phase, opponent bowler
  type, and home/away; includes batting role, MVP points, and SAV.
- **[Bowling](/bowling)**: filter by season, team, phase, opponent batting
  hand, and home/away; includes engagement band, trust marks, MVP points,
  and SAV.
- **[Fielding](/fielding)**: percentile rank within wicketkeeper and
  non-wicketkeeper peer groups, with a season/team breakdown.
- **[SAV](/sav)**: situation-aware value, normalized for venue, with
  Top 5 leaderboards and full methodology.
- **[MVP Points](/mvp)**: points formula for batting and bowling, reported
  separately, with Top 5 leaderboards.
- **Teams**: full rosters with career-level flags and Role Scarcity, by
  season: [2025](/teams/2025) · [2026](/teams/2026)
- **[Compare Players](/compare)**: pick two or three players and see all
  seven axes side by side, to see their numbers next to each other.

Everything on this site is generated directly from SQL views in the
project's database; no metric here is computed outside the database.
