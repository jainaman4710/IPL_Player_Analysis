---
title: Fielding
---

# Fielding

```sql fielding_grain
select * from neon.fielding_fact_grain
```

## Filters

```sql seasons
select distinct season from ${fielding_grain} order by season
```

```sql teams
select distinct team from ${fielding_grain} order by team
```

```sql peer_groups
select distinct peer_group from ${fielding_grain} order by peer_group
```

<Dropdown data={seasons} name=season_filter value=season multiple=true selectAllByDefault=true title="Season" />
<Dropdown data={teams} name=team_filter value=team multiple=true selectAllByDefault=true title="Team" />
<Dropdown data={peer_groups} name=peer_group_filter value=peer_group multiple=true selectAllByDefault=true title="WK / non-WK" />

```sql filtered_fielding
select
    player_id,
    player_name,
    max(playing_role) as role,
    sum(catches) as catches,
    sum(stumpings) as stumpings,
    sum(run_outs) as run_outs,
    sum(fielding_score) as fielding_score
from ${fielding_grain}
where season in ${inputs.season_filter.value}
  and team in ${inputs.team_filter.value}
  and peer_group in ${inputs.peer_group_filter.value}
group by player_id, player_name
having sum(catches) + sum(stumpings) + sum(run_outs) > 0
order by fielding_score desc
```

## Results (season / team / WK-non-WK)

Click any column header to sort.

<DataTable data={filtered_fielding} search=true rows=20 downloadable=false>
  <Column id=player_name title="Player" />
  <Column id=role title="Role" />
  <Column id=catches />
  <Column id=stumpings />
  <Column id=run_outs />
  <Column id=fielding_score title="Fielding Score" />
</DataTable>

## Whole-career leaders

```sql fielding_data
select *
from neon.fielding_evaluation
```

```sql grey_zone_counts
select
    count(*) filter (where peer_group = 'WK' and fielding_percentile >= 85) as wk_top_15,
    count(*) filter (where peer_group = 'non-WK' and fielding_percentile >= 85) as non_wk_top_15
from ${fielding_data}
```

```sql grey_zone_leaders
select peer_group, player_name, fielding_score, fielding_percentile
from (
    select peer_group, player_name, fielding_score, fielding_percentile,
        row_number() over (partition by peer_group order by fielding_percentile desc, fielding_score desc) as rn
    from ${fielding_data}
) ranked
where rn = 1
```

```sql fielding_data_filtered
select * from ${fielding_data} where peer_group in ${inputs.peer_group_filter.value}
```

<Grid cols=2>
  <BigValue data={grey_zone_counts} value=wk_top_15 title="WKs in top 15%" />
  <BigValue data={grey_zone_counts} value=non_wk_top_15 title="Non-WKs in top 15%" />
</Grid>

- **WK leader:** {grey_zone_leaders.filter(r => r.peer_group === 'WK')[0].player_name} (percentile {grey_zone_leaders.filter(r => r.peer_group === 'WK')[0].fielding_percentile})
- **Non-WK leader:** {grey_zone_leaders.filter(r => r.peer_group === 'non-WK')[0].player_name} (percentile {grey_zone_leaders.filter(r => r.peer_group === 'non-WK')[0].fielding_percentile})

The WK / non-WK filter above (from the Results section) also narrows the
table below; the two count cards and the leader lines just above always
show both groups regardless of that filter, since they're meant as a
fixed reference point.

<DataTable data={fielding_data_filtered} search=true groupBy="peer_group" rows=15 downloadable=false>
  <Column id=player_name title="Player" />
  <Column id=catches />
  <Column id=stumpings />
  <Column id=run_outs />
  <Column id=fielding_score title="Fielding Score" />
  <Column id=fielding_percentile title="Percentile (within peer group)" contentType=colorscale />
</DataTable>

## About this page

A secondary measure, useful when players are otherwise close. The cards above
count players in the top 15% of their peer group by fielding score. Percentile rank is computed
**separately within WK and non-WK peer groups**, since a wicketkeeper has far
more catch/stumping opportunities than an outfielder, and a league-wide
percentile would fill the top 15% almost entirely with keepers.

Fielding score = MVP-formula fielding points (2.5 per catch, stumping, or
run-out), reusing the MVP fielding component rather than inventing a second
fielding metric. The whole-career percentile ranking above is not
filter-sliceable, since it needs the full population to mean anything; the
filtered table at the top of the page lets you break the same events down
by season, team and WK / non-WK instead.
