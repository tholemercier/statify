-- Statify - search engine.
-- Pure Lua: no game functions in here, so it can be tested outside the game.
--
-- A problem is a list of groups (head, neck, both rings, weapons, one gem socket...).
-- Exactly one option is taken from every group. Every option carries four ratings in
-- the order haste, critical strike, versatility, mastery.
--
-- 1. Build up totals group by group, keeping the best way to reach every small
--    "neighbourhood" of the stats that have a target.
-- 2. Take the best finished combinations and improve them with exact numbers by
--    trying every single swap and every pair of swaps.
-- 3. Build up once more, only around the best one and therefore much finer.

local _, ns = ...

local Solver = {}
ns.Solver = Solver

local floor, huge, max, min = math.floor, math.huge, math.max, math.min
local sort, unpack = table.sort, unpack

-- How much a point matters, by position in the priority list.
local HARD = { 4000, 800, 160, 32 }   -- missing a minimum, breaking a maximum
local SOFT = { 40, 20, 10, 5 }        -- being away from an "around" target
local WANT = { 1, 0.55, 0.3, 0.12 }   -- one more point of a stat that is still wanted
local AVOID = -0.3
local WASTE = -0.02                   -- a point above "at least, then stop"
local SLACK = 40                      -- how far from a target a combination may still end up
local ZOOM = 60                       -- the same for the closer look around the best one

Solver.MAX_STATES = 3500   -- different totals kept while building up
Solver.STARTS = 6          -- finished combinations that are improved
Solver.FOOD_STARTS = 3     -- the same for each stat that "highest stat" food could feed
Solver.CLOSER_LOOKS = 2    -- how often the surroundings of the best one are searched at most
Solver.CLOSER_STATES = 10000   -- different totals kept while doing that
Solver.KICKS = 6           -- how often the best one is shaken up and improved again

-------------------------------------------------------------------------------
-- Rules
-------------------------------------------------------------------------------

-- "Around 1000" accepts a small distance before it starts to count as a miss.
function Solver.Tolerance(target)
	return max(10, floor(target * 0.02 + 0.5))
end

-- Turns the rules into straight-line pieces: slope below lo, between lo and hi, above hi.
function Solver.Compile(rules, order)
	local prefs = {}
	for rank = 1, 4 do
		local stat = order[rank]
		local rule = rules[stat] or { kind = "max" }
		local kind = rule.kind
		local want, hard, soft = WANT[rank], HARD[rank], SOFT[rank]
		local p
		if kind == "atleast" then
			p = { lo = rule.min or 0, hi = huge, below = hard, mid = want, above = 0 }
		elseif kind == "hold" then
			p = { lo = rule.min or 0, hi = rule.min or 0, below = hard, mid = 0, above = WASTE }
		elseif kind == "between" then
			local lo, hi = rule.min or 0, rule.max or huge
			if hi < lo then lo, hi = hi, lo end
			p = { lo = lo, hi = hi, below = hard, mid = want, above = -hard }
		elseif kind == "around" then
			local target = rule.min or 0
			local tol = Solver.Tolerance(target)
			p = { lo = max(0, target - tol), hi = target + tol, below = soft, mid = 0, above = -soft }
		elseif kind == "atmost" then
			p = { lo = 0, hi = rule.max or rule.min or huge, below = 0, mid = want, above = -hard }
		elseif kind == "avoid" then
			p = { lo = 0, hi = huge, below = 0, mid = AVOID, above = 0, linear = true }
		else
			p = { lo = 0, hi = huge, below = 0, mid = want, above = 0, linear = true }
		end
		p.kind, p.rank = kind, rank
		prefs[stat] = p
	end
	return prefs
end

local function PieceValue(p, x)
	if x < p.lo then
		return (x - p.lo) * p.below
	elseif x > p.hi then
		return (p.hi - p.lo) * p.mid + (x - p.hi) * p.above
	end
	return (x - p.lo) * p.mid
end
Solver.PieceValue = PieceValue

-- Exact score of a set of totals. "highest" is food that feeds the highest stat.
-- Returns the score and the stat that received the food.
local function Score(prefs, h, c, v, m, highest)
	local fed
	if highest and highest > 0 then
		if h >= c and h >= v and h >= m then
			h, fed = h + highest, 1
		elseif c >= v and c >= m then
			c, fed = c + highest, 2
		elseif v >= m then
			v, fed = v + highest, 3
		else
			m, fed = m + highest, 4
		end
	end
	return PieceValue(prefs[1], h) + PieceValue(prefs[2], c)
		+ PieceValue(prefs[3], v) + PieceValue(prefs[4], m), fed
end
Solver.Score = Score

-------------------------------------------------------------------------------
-- Preparation
-------------------------------------------------------------------------------

-- Options with identical stats are the same for the search. The first one represents
-- them all; the others are kept as "twins" so the window can mention them.
local function Reduce(group)
	local seen, out = {}, {}
	for _, o in ipairs(group.options) do
		local key = o[1] .. ":" .. o[2] .. ":" .. o[3] .. ":" .. o[4]
		local first = seen[key]
		if first then
			first.twins = first.twins or {}
			first.twins[#first.twins + 1] = o
		else
			o.twins = nil
			seen[key] = o
			out[#out + 1] = o
		end
	end
	return out
end

-------------------------------------------------------------------------------
-- Step 1: build up totals group by group
-------------------------------------------------------------------------------

-- Limits for the finished totals of every stat: { from, to }.
-- First close to the targets. A target that is out of reach anyway sets no limit, and going
-- above "at least, then stop" is allowed.
local function NearTargets(prefs, lo, hi)
	local limits = {}
	for s = 1, 4 do
		local p = prefs[s]
		limits[s] = { hi[s] >= p.lo and p.lo - SLACK or -huge,
			p.above < WASTE and lo[s] <= p.hi and p.hi + SLACK or huge }
	end
	return limits
end

-- Then around a finished combination, without the totals that cannot give a better score
-- even if all other stats were perfect.
local function NearResult(prefs, lo, hi, totals, score)
	local limits, peak, sum = {}, {}, 0
	for s = 1, 4 do
		local p = prefs[s]
		peak[s] = max(PieceValue(p, lo[s]), PieceValue(p, hi[s]))
		if p.lo > lo[s] and p.lo < hi[s] then peak[s] = max(peak[s], PieceValue(p, p.lo)) end
		if p.hi > lo[s] and p.hi < hi[s] then peak[s] = max(peak[s], PieceValue(p, p.hi)) end
		sum = sum + peak[s]
	end
	for s = 1, 4 do
		local p = prefs[s]
		local need = score - (sum - peak[s])
		local from, to = min(totals[s], p.hi) - ZOOM, max(totals[s], p.lo) + ZOOM
		if p.below > 0 then from = max(from, p.lo + min(need, 0) / p.below) end
		if p.above < 0 then
			local top = (p.hi - p.lo) * p.mid
			to = min(to, p.hi + max(top - need, 0) / -p.above)
		end
		limits[s] = { from, to }
	end
	return limits
end

-- limits: see above, nil = everything. fed: the stat that is expected to receive the
-- "highest stat" food, or nil. states: how many different totals to keep, more is finer.
local function Sweep(groups, base, prefs, highest, tick, limits, fed, states)
	if fed then
		base = { base[1], base[2], base[3], base[4] }
		base[fed] = base[fed] + highest
	end
	-- Only stats with a target need to be told apart; the others are simply added up.
	-- With four targets the least important one is left to step 2.
	local dims, tracked = {}, {}
	for s = 1, 4 do
		if not prefs[s].linear then dims[#dims + 1] = s end
	end
	if #dims == 4 then
		for d = 1, 4 do
			if prefs[dims[d]].rank == 4 then table.remove(dims, d) break end
		end
	end
	for _, s in ipairs(dims) do tracked[s] = true end
	local nd, count = #dims, #groups
	local finest = nd <= 1 and 1 or nd == 2 and 2 or 6
	local width = nd <= 1 and 2 or nd == 2 and 8 or 24
	local weight = {}
	for s = 1, 4 do weight[s] = prefs[s].linear and prefs[s].mid or 0 end
	if fed and not tracked[fed] then
		-- The food only goes to this stat when it really is the highest one, so it gets a head start.
		local other = 0.15
		for s = 1, 4 do
			if s ~= fed and not tracked[s] then other = max(other, weight[s]) end
		end
		weight[fed] = max(weight[fed], 2 * other)
	end
	local w1, w2, w3, w4 = weight[1], weight[2], weight[3], weight[4]

	-- What the groups that are still to come can add at least and at most. Totals that can
	-- no longer end up inside the limits are dropped, which leaves room for a finer grid.
	local low, high = {}, {}
	for d = 1, 3 do
		low[d], high[d] = {}, {}
		local s = dims[d]
		local from, to = -huge, huge
		if s and limits then from, to = limits[s][1], limits[s][2] end
		for g = count, 1, -1 do
			low[d][g], high[d][g] = from, to
			if s then
				local most, least = -huge, huge
				for _, o in ipairs(groups[g].options) do
					most, least = max(most, o[s]), min(least, o[s])
				end
				from, to = from - most, to - least
			end
		end
	end

	local n = 1
	local A = { { base[1] }, { base[2] }, { base[3] }, { base[4] } }
	local L = { base[1] * w1 + base[2] * w2 + base[3] * w3 + base[4] * w4 }
	local history = {}
	local d1, d2, d3 = dims[1], dims[2], dims[3]
	local o1, o2, o3 = d1 and prefs[d1].lo or 0, d2 and prefs[d2].lo or 0, d3 and prefs[d3].lo or 0

	for g = 1, count do
		local options = groups[g].options
		local size = #options
		local O, OL, zero = { {}, {}, {}, {} }, {}, {}
		for i = 1, size do
			local o = options[i]
			O[1][i], O[2][i], O[3][i], O[4][i] = o[1], o[2], o[3], o[4]
			OL[i] = o[1] * w1 + o[2] * w2 + o[3] * w3 + o[4] * w4
			zero[i] = 0
		end
		local OD1, OD2, OD3 = d1 and O[d1] or zero, d2 and O[d2] or zero, d3 and O[d3] or zero
		local AD1, AD2, AD3 = d1 and A[d1], d2 and A[d2], d3 and A[d3]
		local lo1, lo2, lo3 = low[1][g], low[2][g], low[3][g]
		local hi1, hi2, hi3 = high[1][g], high[2][g], high[3][g]

		local map, NL, parent, choice, nn = {}, {}, {}, {}, 0
		for i = 1, n do
			local l0 = L[i]
			local b1, b2, b3 = AD1 and AD1[i] or 0, AD2 and AD2[i] or 0, AD3 and AD3[i] or 0
			for j = 1, size do
				local x1, x2, x3 = b1 + OD1[j], b2 + OD2[j], b3 + OD3[j]
				if x1 >= lo1 and x1 <= hi1 and x2 >= lo2 and x2 <= hi2 and x3 >= lo3 and x3 <= hi3 then
					local key = (floor((x1 - o1) / width) * 8192 + floor((x2 - o2) / width)) * 8192
						+ floor((x3 - o3) / width)
					local l = l0 + OL[j]
					local k = map[key]
					if not k then
						nn = nn + 1
						map[key] = nn
						NL[nn], parent[nn], choice[nn] = l, i, j
					elseif l > NL[k] then
						NL[k], parent[k], choice[k] = l, i, j
					end
				end
			end
			if tick then tick(size) end
		end
		if nn == 0 then return nil end

		local B1, B2, B3, B4 = {}, {}, {}, {}
		local A1, A2, A3, A4 = A[1], A[2], A[3], A[4]
		local O1, O2, O3, O4 = O[1], O[2], O[3], O[4]
		for k = 1, nn do
			local i, j = parent[k], choice[k]
			B1[k], B2[k], B3[k], B4[k] = A1[i] + O1[j], A2[i] + O2[j], A3[i] + O3[j], A4[i] + O4[j]
		end
		A, L, n = { B1, B2, B3, B4 }, NL, nn
		history[g] = { parent, choice }
		-- Too many different totals: a coarser grid. Few: a finer one.
		if nn > states then
			width = width * (nn > 2 * states and 1.6 or 1.25)
		elseif nn < states * 0.6 and width > finest then
			width = max(finest, width * (nn < states * 0.25 and 0.5 or 0.75))
		end
	end

	-- Best finished combinations, with their exact score.
	local rank = {}
	for k = 1, n do
		local total = { A[1][k], A[2][k], A[3][k], A[4][k] }
		-- The exact score decides by itself which stat the food really feeds.
		if fed then total[fed] = total[fed] - highest end
		local score = Score(prefs, total[1], total[2], total[3], total[4], highest)
		local place = #rank + 1
		while place > 1 and rank[place - 1][2] < score do place = place - 1 end
		if place <= Solver.STARTS then
			table.insert(rank, place, { k, score })
			rank[Solver.STARTS + 1] = nil
		end
		if tick and k % 500 == 0 then tick(500) end
	end

	local starts = {}
	for r = 1, #rank do
		local pick, k = {}, rank[r][1]
		for g = count, 1, -1 do
			pick[g] = history[g][2][k]
			k = history[g][1][k]
		end
		starts[r] = pick
	end
	return starts, n
end

-------------------------------------------------------------------------------
-- Step 2: exact improvement
-------------------------------------------------------------------------------

local function Totals(groups, base, pick)
	local h, c, v, m = base[1], base[2], base[3], base[4]
	for g = 1, #groups do
		local o = groups[g].options[pick[g]]
		h, c, v, m = h + o[1], c + o[2], v + o[3], m + o[4]
	end
	return h, c, v, m
end

local function Improve(groups, base, prefs, highest, pick, tick, frozen)
	local h, c, v, m = Totals(groups, base, pick)
	local best = Score(prefs, h, c, v, m, highest)
	local count = #groups
	local P1, P2, P3, P4 = prefs[1], prefs[2], prefs[3], prefs[4]
	local lo1, hi1, be1, mi1, ab1 = P1.lo, P1.hi, P1.below, P1.mid, P1.above
	local lo2, hi2, be2, mi2, ab2 = P2.lo, P2.hi, P2.below, P2.mid, P2.above
	local lo3, hi3, be3, mi3, ab3 = P3.lo, P3.hi, P3.below, P3.mid, P3.above
	local lo4, hi4, be4, mi4, ab4 = P4.lo, P4.hi, P4.below, P4.mid, P4.above
	local top1 = hi1 < huge and (hi1 - lo1) * mi1 or 0
	local top2 = hi2 < huge and (hi2 - lo2) * mi2 or 0
	local top3 = hi3 < huge and (hi3 - lo3) * mi3 or 0
	local top4 = hi4 < huge and (hi4 - lo4) * mi4 or 0

	for _ = 1, 40 do
		local f1, f2, f3, f4
		local bestScore = best + 1e-6
		for g1 = 1, count do
			if g1 ~= frozen then
				local opts1, p1 = groups[g1].options, pick[g1]
				local cur1 = opts1[p1]
				local h1, c1, v1, m1 = h - cur1[1], c - cur1[2], v - cur1[3], m - cur1[4]
				for i = 1, #opts1 do
					if i ~= p1 then
						local a = opts1[i]
						local ha, ca, va, ma = h1 + a[1], c1 + a[2], v1 + a[3], m1 + a[4]
						local s = Score(prefs, ha, ca, va, ma, highest)
						if s > bestScore then bestScore, f1, f2, f3, f4 = s, g1, i, nil, nil end
						local work = 0
						for g2 = g1 + 1, count do
							if g2 ~= frozen then
								local opts2, p2 = groups[g2].options, pick[g2]
								local cur2 = opts2[p2]
								local hb, cb, vb, mb = ha - cur2[1], ca - cur2[2], va - cur2[3], ma - cur2[4]
								local n2 = #opts2
								work = work + n2
								-- Same as Score(), written out because this runs hundreds of thousands of times.
								for j = 1, n2 do
									local b = opts2[j]
									local x1, x2, x3, x4 = hb + b[1], cb + b[2], vb + b[3], mb + b[4]
									if highest then
										if x1 >= x2 and x1 >= x3 and x1 >= x4 then
											x1 = x1 + highest
										elseif x2 >= x3 and x2 >= x4 then
											x2 = x2 + highest
										elseif x3 >= x4 then
											x3 = x3 + highest
										else
											x4 = x4 + highest
										end
									end
									if x1 < lo1 then s = (x1 - lo1) * be1 elseif x1 > hi1 then s = top1 + (x1 - hi1) * ab1 else s = (x1 - lo1) * mi1 end
									if x2 < lo2 then s = s + (x2 - lo2) * be2 elseif x2 > hi2 then s = s + top2 + (x2 - hi2) * ab2 else s = s + (x2 - lo2) * mi2 end
									if x3 < lo3 then s = s + (x3 - lo3) * be3 elseif x3 > hi3 then s = s + top3 + (x3 - hi3) * ab3 else s = s + (x3 - lo3) * mi3 end
									if x4 < lo4 then s = s + (x4 - lo4) * be4 elseif x4 > hi4 then s = s + top4 + (x4 - hi4) * ab4 else s = s + (x4 - lo4) * mi4 end
									if s > bestScore then bestScore, f1, f2, f3, f4 = s, g1, i, g2, j end
								end
							end
						end
						if tick then tick(work) end
					end
				end
			end
		end
		if not f1 then break end
		pick[f1] = f2
		if f3 then pick[f3] = f4 end
		h, c, v, m = Totals(groups, base, pick)
		best = Score(prefs, h, c, v, m, highest)
	end
	return best, h, c, v, m
end

-------------------------------------------------------------------------------
-- Entry point
-------------------------------------------------------------------------------

-- problem = { base = {h,c,v,m}, groups = {...}, rules = {...}, order = {...}, highest = number or nil }
-- tick(work) is called regularly so the caller can pause and let the game draw a frame.
-- Returns a list of results, best first: { score, totals = {h,c,v,m}, fed = stat, picks = { [groupKey] = option } }
function Solver.Run(problem, tick)
	local prefs = Solver.Compile(problem.rules, problem.order)
	local base = problem.base or { 0, 0, 0, 0 }
	local highest = problem.highest

	local groups = {}
	for _, g in ipairs(problem.groups) do
		if #g.options > 0 then
			groups[#groups + 1] = { key = g.key, options = Reduce(g), order = #groups, small = g.small }
		end
	end
	-- Many options first while there are few totals, fine adjustments (gems) last.
	sort(groups, function(a, b)
		if (a.small or false) ~= (b.small or false) then return not a.small end
		if #a.options ~= #b.options then return #a.options > #b.options end
		return a.order < b.order
	end)

	local lowest, most = Solver.Range({ base = base, groups = groups })
	-- The same with the food on the stat that receives it.
	local function RangeFed(fed)
		if not fed then return lowest, most end
		local lo, hi = { unpack(lowest) }, { unpack(most) }
		lo[fed], hi[fed] = lo[fed] + highest, hi[fed] + highest
		return lo, hi
	end

	local starts, states = {}, 0
	local function BuildUp(fed, most)
		local found, count = Sweep(groups, base, prefs, highest, tick, NearTargets(prefs, RangeFed(fed)), fed, Solver.MAX_STATES)
		if not found then
			-- The targets cannot all be reached together: look for the closest combination.
			found, count = Sweep(groups, base, prefs, highest, tick, nil, fed, Solver.MAX_STATES)
		end
		for i = 1, min(#found, most) do starts[#starts + 1] = found[i] end
		states = states + count
	end
	if highest and highest > 0 then
		-- Which stat the food feeds is only known at the end, and it can make the difference
		-- between reaching a target and missing it: try every stat that can end up highest.
		local bar = max(lowest[1], lowest[2], lowest[3], lowest[4])
		for stat = 1, 4 do
			if most[stat] >= bar then BuildUp(stat, Solver.FOOD_STARTS) end
		end
	else
		BuildUp(nil, Solver.STARTS)
	end
	local results, seen = {}, {}
	local function Keep(pick)
		local h, c, v, m = Totals(groups, base, pick)
		local score = Score(prefs, h, c, v, m, highest)
		local key = table.concat(pick, ",")
		if not seen[key] then
			seen[key] = true
			local picks = {}
			for g = 1, #groups do picks[groups[g].key] = groups[g].options[pick[g]] end
			local _, fed = Score(prefs, h, c, v, m, highest)
			local totals = { h, c, v, m }
			if fed then totals[fed] = totals[fed] + highest end
			results[#results + 1] = { score = score, totals = totals, fed = fed, picks = picks }
		end
	end

	local top, topPick = -huge, nil
	for _, pick in ipairs(starts) do
		local score = Improve(groups, base, prefs, highest, pick, tick)
		if score > top then top, topPick = score, pick end
		Keep(pick)
	end
	-- A closer look around the best one, again as long as it helps.
	for _ = 1, Solver.CLOSER_LOOKS do
		if not topPick then break end
		local before = top
		local totals = { Totals(groups, base, topPick) }
		local _, fed = Score(prefs, totals[1], totals[2], totals[3], totals[4], highest)
		if fed then totals[fed] = totals[fed] + highest end
		local lo, hi = RangeFed(fed)
		local found, count = Sweep(groups, base, prefs, highest, tick, NearResult(prefs, lo, hi, totals, top), fed, Solver.CLOSER_STATES)
		states = states + (count or 0)
		for i = 1, min(#(found or {}), Solver.STARTS) do
			local score = Improve(groups, base, prefs, highest, found[i], tick)
			if score > top + 1e-6 then top, topPick = score, found[i] end
			Keep(found[i])
		end
		if top <= before + 1e-6 then break end
	end
	-- Shake up the best one: force a different item somewhere, let the rest adapt, then
	-- free that slot again. Finds combinations that need three or more changes at once.
	local kicks, g, step = 0, 0, 1
	while topPick and kicks < Solver.KICKS and #groups > 0 do
		g = g + 1
		if g > #groups then
			g, step = 1, step + 1
			if step > 3 then break end
		end
		local count = #groups[g].options
		if count > step and not groups[g].small then
			kicks = kicks + 1
			local pick = {}
			for i = 1, #groups do pick[i] = topPick[i] end
			pick[g] = (pick[g] + floor(count * step / 4)) % count + 1
			Improve(groups, base, prefs, highest, pick, tick, g)
			local score = Improve(groups, base, prefs, highest, pick, tick)
			if score > top + 1e-6 then top, topPick = score, pick end
			Keep(pick)
		end
	end
	sort(results, function(a, b) return a.score > b.score end)
	return results, prefs, states
end

-- The most and the least of every stat that these groups can reach.
function Solver.Range(problem)
	local lo, hi = {}, {}
	for s = 1, 4 do
		lo[s] = problem.base and problem.base[s] or 0
		hi[s] = lo[s]
		for _, g in ipairs(problem.groups) do
			local a, b
			for _, o in ipairs(g.options) do
				a = a and min(a, o[s]) or o[s]
				b = b and max(b, o[s]) or o[s]
			end
			lo[s], hi[s] = lo[s] + (a or 0), hi[s] + (b or 0)
		end
		hi[s] = hi[s] + (problem.highest or 0)
	end
	return lo, hi
end

-- "ok", "low" or "high" for one stat, used for the marks next to the results.
function Solver.Check(rule, x)
	local kind = rule and rule.kind
	if kind == "atleast" or kind == "hold" then
		return x >= (rule.min or 0) and "ok" or "low"
	elseif kind == "between" then
		local lo, hi = rule.min or 0, rule.max or huge
		if hi < lo then lo, hi = hi, lo end
		return x < lo and "low" or x > hi and "high" or "ok"
	elseif kind == "around" then
		local target = rule.min or 0
		-- Generous on purpose: "more or less" is what this rule means.
		local tol = max(Solver.Tolerance(target), floor(target * 0.05 + 0.5))
		return x < target - tol and "low" or x > target + tol and "high" or "ok"
	elseif kind == "atmost" then
		return x > (rule.max or rule.min or huge) and "high" or "ok"
	end
	return nil
end
