-------------------------------------------------------------------------------
-- Premade Groups Filter
-------------------------------------------------------------------------------
-- Copyright (C) 2026 Bernhard Saumweber
--
-- This program is free software; you can redistribute it and/or modify
-- it under the terms of the GNU General Public License as published by
-- the Free Software Foundation; either version 2 of the License, or
-- (at your option) any later version.
--
-- This program is distributed in the hope that it will be useful,
-- but WITHOUT ANY WARRANTY; without even the implied warranty of
-- MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
-- GNU General Public License for more details.
--
-- You should have received a copy of the GNU General Public License along
-- with this program; if not, write to the Free Software Foundation, Inc.,
-- 51 Franklin Street, Fifth Floor, Boston, MA 02110-1301 USA.
-------------------------------------------------------------------------------

local PGF = select(2, ...)
local L = PGF.L
local C = PGF.C

PGF.currentSearchResults = {}
PGF.lastSearchEntryReset = time()
PGF.previousSearchExpression = ""
PGF.currentSearchExpression = ""
PGF.previousSearchGroupKeys = {}
PGF.currentSearchGroupKeys = {}
PGF.searchResultIDInfo = {}
PGF.numResultsBeforeFilter = 0
PGF.numResultsAfterFilter = 0

function PGF.ResetSearchEntries()
    -- make sure to wait at least some time between two resets
    if time() - PGF.lastSearchEntryReset > C.SEARCH_ENTRY_RESET_WAIT then
        PGF.previousSearchGroupKeys = PGF.Table_Copy_Shallow(PGF.currentSearchGroupKeys)
        PGF.currentSearchGroupKeys = {}
        PGF.previousSearchExpression = PGF.currentSearchExpression
        PGF.lastSearchEntryReset = time()
        PGF.searchResultIDInfo = {}
        PGF.numResultsBeforeFilter = 0
        PGF.numResultsAfterFilter = 0
    end
end

function PGF.GetUserSortingTable()
    local sorting = PGF.Dialog:GetSortingExpression()
    if PGF.Empty(sorting) then return {} end
    -- example string:  "friends asc, age desc , bar   desc , x"
    -- resulting sortTable = {
    --     [1] = { key = "friends", order = "asc" },
    --     [2] = { key = "age",     order = "desc" },
    --     [3] = { key = "bar",     order = "desc" },
    -- }
    local t = {}
    for k, v in string.gmatch(sorting, "(%w+)%s+(%w+),?") do
        table.insert(t, { key = k, order = v })
    end
    return t
end

function PGF.SortSearchResults(results)
    local sortTable = PGF.GetUserSortingTable()
    if sortTable and #sortTable > 0 then -- use custom sorting if defined
        table.sort(results, PGF.SortByExpression)
    elseif PGF.IsRetail() then -- use our extended useful sorting
        table.sort(results, PGF.SortByUsefulOrder)
    end
    -- else keep the existing sorting as classic clients have a pretty big
    -- intelligent sorting algorithm in LFGBrowseUtil_SortSearchResults
end

function PGF.SortByExpression(searchResultID1, searchResultID2)
    if not searchResultID1 or not searchResultID2 then return false end -- race condition

    -- look-up via table should be faster
    local info1 = PGF.searchResultIDInfo[searchResultID1]
    local info2 = PGF.searchResultIDInfo[searchResultID2]
    if not info1 or not info2 then return false end -- race condition

    local sortTable = PGF.GetUserSortingTable()
    for _, sort in ipairs(sortTable) do
        if info1.env[sort.key] ~= info2.env[sort.key] then -- works with unknown keys as 'nil ~= nil' is false (or 'nil == nil' is true)
            if sort.order == "desc" then
                if type(info1.env[sort.key]) == "boolean" then return info1.env[sort.key] end -- true before false
                return info1.env[sort.key] > info2.env[sort.key]
            else -- works with unknown 'v', in this case sort ascending by default
                if type(info1.env[sort.key]) == "boolean" then return info2.env[sort.key] end -- false before true
                return info1.env[sort.key] < info2.env[sort.key]
            end
        end
    end
    -- no sorting defined or all properties are the same, fall back to default sorting
    return PGF.SortByUsefulOrder(searchResultID1, searchResultID2)
end

function PGF.SortByUsefulOrder(searchResultID1, searchResultID2)
    if not searchResultID1 or not searchResultID2 then return false end -- race condition

    -- look-up via table should be faster
    local info1 = PGF.searchResultIDInfo[searchResultID1]
    local info2 = PGF.searchResultIDInfo[searchResultID2]
    if not info1 or not info2 then return false end -- race condition

    -- sort applications to the top
    if info1.env.apporder ~= info2.env.apporder then
        return info1.env.apporder > info2.env.apporder
    end

    local searchResultInfo1 = info1.searchResultInfo
    local searchResultInfo2 = info2.searchResultInfo

    if PGF.SupportsSpecializations() then
        -- sort by partyfit
        local hasRemainingRole1 = PGF.HasRemainingSlotsForLocalPlayerRole(info1.memberCounts)
        local hasRemainingRole2 = PGF.HasRemainingSlotsForLocalPlayerRole(info2.memberCounts)
        if hasRemainingRole1 ~= hasRemainingRole2 then return hasRemainingRole1 end
    end

    -- sort by friends desc
    if searchResultInfo1.numBNetFriends ~= searchResultInfo2.numBNetFriends then
        return searchResultInfo1.numBNetFriends > searchResultInfo2.numBNetFriends
    end
    if searchResultInfo1.numCharFriends ~= searchResultInfo2.numCharFriends then
        return searchResultInfo1.numCharFriends > searchResultInfo2.numCharFriends
    end
    if searchResultInfo1.numGuildMates ~= searchResultInfo2.numGuildMates then
        return searchResultInfo1.numGuildMates > searchResultInfo2.numGuildMates
    end

    -- if dungeon, sort by mprating desc
    if info1.activityInfo.categoryID == C.CATEGORY_ID.DUNGEON or
       info2.activityInfo.categoryID == C.CATEGORY_ID.DUNGEON then
        if info1.env.mprating ~= info2.env.mprating then
            return info1.env.mprating > info2.env.mprating
        end
    end
    -- if arena or RBG, sort by pvprating desc
    if info1.activityInfo.categoryID == C.CATEGORY_ID.ARENA or
       info2.activityInfo.categoryID == C.CATEGORY_ID.ARENA or
       info1.activityInfo.categoryID == C.CATEGORY_ID.RATED_BATTLEGROUND or
       info2.activityInfo.categoryID == C.CATEGORY_ID.RATED_BATTLEGROUND then
        if info1.env.pvprating ~= info2.env.pvprating then
            return info1.env.pvprating > info2.env.pvprating
        end
    end

    if searchResultInfo1.isWarMode ~= searchResultInfo2.isWarMode then
        return searchResultInfo1.isWarMode == C_PvP.IsWarModeDesired()
    end

    return searchResultInfo1.age < searchResultInfo2.age
end

--- Puts a table that maps localized boss names to a boolean that indicates if the boss was defeated
--- @generic V
--- @param resultID number search result identifier
--- @param env table<string, V> environment to be prepared
function PGF.PutEncounterNames(resultID, env)
    local encounterToBool = {}
    -- return false for all values not explicitly set to true
    local encounterToBoolMeta = {}
    encounterToBoolMeta.__index = function (table, key) return false end
    setmetatable(encounterToBool, encounterToBoolMeta)

    local encounterInfo = PGF.GetSearchResultEncounterInfo(resultID); -- list of localized boss names
    if encounterInfo then
        for _, val in pairs(encounterInfo) do
            encounterToBool[val] = true
            encounterToBool[val:lower()] = true
        end
    end

    env.boss = encounterToBool
end

function PGF.DoFilterSearchResults(results)
    --print(debugstack())
    --print("filtering, size is "..#results)

    local exp = PGF.Dialog:GetFilterExpression()
    PGF.Logger:Debug("Main: exp = "..exp)
    PGF.currentSearchExpression = exp

    local playerInfo = PGF.GetPlayerInfo()

    PGF.numResultsBeforeFilter = #results
    -- loop backwards through the results list so we can remove elements from the table
    for idx = #results, 1, -1 do
        local resultID = results[idx]
        local searchResultInfo = PGF.GetSearchResultInfo(resultID)
        local activityID = searchResultInfo and PGF.GetSearchResultActivityID(searchResultInfo)
        if searchResultInfo and activityID then
            -- /dump PGF.GetSearchResultInfo(select(2, C_LFGList.GetSearchResults())[1])
            -- name and comment are now protected strings like "|Ks1969|k0000000000000000|k" which can only be printed
            local _, appStatus, pendingStatus, appDuration = C_LFGList.GetApplicationInfo(resultID)
            -- /dump C_LFGList.GetApplicationInfo(select(2, C_LFGList.GetSearchResults())[1])
            -- appStatus flow:
            --   none ─┬─▶ applied ─┬─▶ invited ───┬─▶ inviteaccepted
            --         └─▶ failed   ├─▶ cancelled  └─▶ invitedeclined
            --                      ├─▶ declined
            --                      ├─▶ declined_delisted
            --                      ├─▶ declined_full
            --                      └─▶ timedout
            -- pendingStatus flow (used for role check if in a group before transition of appStatus to applied):
            --   <nil> ◀──▶ applied ──▶ cancelled
            local memberCounts = PGF.GetSearchResultMemberCounts(resultID)
            local numGroupDefeated, numPlayerDefeated, maxBosses,
            matching, groupAhead, groupBehind = PGF.GetLockoutInfo(activityID, resultID)
            local activityInfo = PGF.GetActivityInfoTable(activityID)

            local difficulty = C.ACTIVITY[activityID].difficulty

            -- Delves do not have a fixed number of roles, but usually a dungeon composition is preferred
            if activityInfo.categoryID == C.CATEGORY_ID.DELVES then
                -- Do not add the derived values to Blizzard's original table.
                memberCounts = {
                    TANK = memberCounts.TANK,
                    HEALER = memberCounts.HEALER,
                    DAMAGER = memberCounts.DAMAGER,
                    NOROLE = memberCounts.NOROLE,
                    TANK_REMAINING = 1 - memberCounts.TANK,
                    HEALER_REMAINING = 1 - memberCounts.HEALER,
                    DAMAGER_REMAINING = 3 - memberCounts.DAMAGER,
                }
            end

            local env = {}
            env.activity = activityID
            env.activityname = activityInfo.fullName:lower()
            local leaderName = searchResultInfo.leaderName and searchResultInfo.leaderName:lower() or ""
            env.leader = leaderName
            env.findleader = function(query)
                return type(query) == "string" and query ~= "" and leaderName:find(query:lower(), 1, true) ~= nil
            end
            env.age = math.floor(searchResultInfo.age / 60) -- age in minutes
            env.agesecs = searchResultInfo.age -- age in seconds
            env.voice = searchResultInfo.voiceChat and searchResultInfo.voiceChat ~= ""
            env.voicechat = searchResultInfo.voiceChat
            env.ilvl = searchResultInfo.requiredItemLevel or 0
            env.hlvl = searchResultInfo.requiredHonorLevel or 0
            env.friends = searchResultInfo.numBNetFriends + searchResultInfo.numCharFriends + searchResultInfo.numGuildMates
            env.members = searchResultInfo.numMembers
            env.tanks = memberCounts.TANK
            env.heals = memberCounts.HEALER
            env.healers = memberCounts.HEALER
            env.dps = memberCounts.DAMAGER + memberCounts.NOROLE
            env.defeated = numGroupDefeated
            env.normal     = difficulty == C.NORMAL
            env.heroic     = difficulty == C.HEROIC
            env.mythic     = difficulty == C.MYTHIC
            env.mythicplus = difficulty == C.MYTHICPLUS
            env.myrealm = searchResultInfo.leaderName and searchResultInfo.leaderName ~= "" and searchResultInfo.leaderName:find('-') == nil or false
            env.partialid = numPlayerDefeated > 0
            env.fullid = numPlayerDefeated > 0 and numPlayerDefeated == maxBosses
            env.noid = not env.partialid and not env.fullid
            env.matchingid = groupAhead == 0 and groupBehind == 0
            env.bossesmatching = matching
            env.bossesahead = groupAhead
            env.bossesbehind = groupBehind
            env.maxplayers = activityInfo.maxNumPlayers
            env.suggestedilvl = activityInfo.ilvlSuggestion
            env.minlvl = activityInfo.minLevel
            env.categoryid = activityInfo.categoryID
            env.groupid = activityInfo.groupFinderActivityGroupID
            env.autoinv = searchResultInfo.autoAccept
            env.questid = searchResultInfo.questID
            env.harddeclined = PGF.IsHardDeclinedGroup(searchResultInfo)
            env.softdeclined = PGF.IsSoftDeclinedGroup(searchResultInfo)
            env.declined = env.harddeclined or env.softdeclined
            env.canceled = PGF.IsCanceledGroup(searchResultInfo)
            env.warmode = searchResultInfo.isWarMode or false
            if Enum and Enum.LFGEntryGeneralPlaystyle then
                env.playstyle   = searchResultInfo.generalPlaystyle
                env.learning    = env.playstyle == Enum.LFGEntryGeneralPlaystyle.Learning   -- 1
                env.relaxed     = env.playstyle == Enum.LFGEntryGeneralPlaystyle.FunRelaxed -- 2
                env.competitive = env.playstyle == Enum.LFGEntryGeneralPlaystyle.FunSerious -- 3
                env.carry       = env.playstyle == Enum.LFGEntryGeneralPlaystyle.Expert     -- 4
            end
            env.mprating = searchResultInfo.leaderOverallDungeonScore or 0
            env.mpmaprating = 0
            env.mpmapname   = ""
            env.mpmapmaxkey = 0
            env.mpmapintime = false
            local leaderDungeonScoreInfo = PGF.GetSearchResultLeaderDungeonScoreInfo(searchResultInfo)
            if leaderDungeonScoreInfo then
                env.mpmaprating = leaderDungeonScoreInfo.mapScore
                env.mpmapname   = leaderDungeonScoreInfo.mapName
                env.mpmapmaxkey = leaderDungeonScoreInfo.bestRunLevel
                env.mpmapintime = leaderDungeonScoreInfo.finishedSuccess
            end
            env.pvpactivityname = ""
            env.pvprating = 0
            env.pvptierx = 0
            env.pvptier = 0
            env.pvptiername = ""
            local leaderPvpRatingInfo = PGF.GetSearchResultLeaderPvpRatingInfo(searchResultInfo)
            if leaderPvpRatingInfo then
                env.pvpactivityname = leaderPvpRatingInfo.activityName
                env.pvprating       = leaderPvpRatingInfo.rating
                env.pvptierx        = leaderPvpRatingInfo.tier
                env.pvptier         = C.PVP_TIER_MAP[leaderPvpRatingInfo.tier].tier
                env.pvptiername     = PVPUtil.GetTierName(leaderPvpRatingInfo.tier)
            end
            env.horde = searchResultInfo.leaderFactionGroup == 0
            env.alliance = searchResultInfo.leaderFactionGroup == 1
            env.crossfaction = searchResultInfo.crossFactionListing or false
            env.appstatus = appStatus
            env.pendingstatus = pendingStatus
            env.appduration = appDuration
            env.isapp = appStatus ~= "none" or pendingStatus or false
            env.apporder = env.isapp and resultID or 0 -- allows sorting applications to the top via `apporder desc`

            PGF.PutSearchResultMemberInfos(resultID, searchResultInfo, env)
            PGF.PutEncounterNames(resultID, env)

            if PGF.IsRetail() then -- changed a lot each expansion
                env.hasbr = env.druids > 0 or env.paladins > 0 or env.warlocks > 0 or env.deathknights > 0
                env.hasbl = env.shamans > 0 or env.evokers > 0 or env.hunters > 0 or env.mages > 0
                env.hashero = env.hasbl
                env.haslust = env.hasbl
                env.dispells = env.shamans + env.evokers +  env.priests + env.mages + env.paladins + env.monks + env.druids

                -- tier token filters
                env.dreadful = env.deathknights + env.warlocks +  env.demonhunters
                env.mystic = env.hunters + env.mages + env.druids
                env.venerated = env.shamans + env.priests + env.paladins
                env.zenith = env.warriors + env.evokers + env.monks + env.rogues
            end
            if PGF.SupportsSpecializations() then
                env.brfit = env.hasbr or PGF.PlayerOrGroupHasBattleRezz() or PGF.HasRemainingSlotsForBattleRezzAfterJoin(memberCounts)
                env.blfit = env.hasbl or PGF.PlayerOrGroupHasBloodlust() or PGF.HasRemainingSlotsForBloodlustAfterJoin(memberCounts)
                env.partyfit = PGF.HasRemainingSlotsForLocalPlayerPartyRoles(memberCounts)
            end

            env.myilvl = playerInfo.avgItemLevelEquipped
            env.myilvlpvp = playerInfo.avgItemLevelPvp
            env.mymprating = playerInfo.mymprating
            env.myaffixrating = playerInfo.affixRating[activityID] or 0
            env.mydungeonrating = playerInfo.dungeonRating[activityID] or 0
            env.myavgaffixrating = playerInfo.avgAffixRating
            env.mymedianaffixrating = playerInfo.medianAffixRating
            env.myavgdungeonrating = playerInfo.avgDungeonRating
            env.mymediandungeonrating = playerInfo.medianDungeonRating

            local numbers = PGF.String_ExtractNumbers(env.activityname)
            env.findnumber = function (min, max)
                for _, v in ipairs(numbers) do
                    if (not min or v >= min) and (not max or v <= max) then
                        return true
                    end
                end
                return false
            end

            PGF.PutActivityKeywords(env, activityID)

            if PGF.PutRaiderIOMetrics then
                PGF.PutRaiderIOMetrics(env, searchResultInfo.leaderName, activityID)
            end
            if PGF.PutPremadeRegionInfo then
                PGF.PutPremadeRegionInfo(env, searchResultInfo.leaderName)
            end

            PGF.searchResultIDInfo[resultID] = {
                env = env,
                searchResultInfo = searchResultInfo,
                memberCounts = memberCounts,
                activityInfo = activityInfo,
            }
            if PGF.DoesPassThroughFilter(env, exp) then
                local groupKey = PGF.GetGroupKey(searchResultInfo)
                -- group key can be nil if falling back to leaderName, which is nil at this point if the group is new
                if groupKey then PGF.currentSearchGroupKeys[groupKey] = true end
            else
                table.remove(results, idx)
            end
        end
    end
    PGF.numResultsAfterFilter = #results

    PGF.SortSearchResults(results)
    return results
end

function PGF.GetDisplayedSearchResultCount(results, applications)
    -- total displayed results are the number of regular results
    -- plus the number of applications but without duplicates
    local totalResults = #results
    if applications then
        local resultSet = PGF.Table_ValuesAsKeys(results)
        -- add applications, but only if they're not already in the result list
        for _, app in ipairs(applications) do
            if not resultSet[app] then
                totalResults = totalResults + 1
            end
        end
    end
    return totalResults
end

function PGF.ColorGroupTexts(self, searchResultInfo)
    if not PremadeGroupsFilterSettings.coloredGroupTexts then return end
    local groupKey = PGF.GetGroupKey(searchResultInfo)
    -- try once again to update the group key if we had to fall back to the leaderName
    if groupKey then PGF.currentSearchGroupKeys[groupKey] = true end
    if not searchResultInfo.isDelisted then
        -- color name if new
        if PGF.currentSearchExpression ~= "true"                          -- not trivial search
        and PGF.currentSearchExpression == PGF.previousSearchExpression   -- and the same search
        and (groupKey and not PGF.previousSearchGroupKeys[groupKey]) then -- and group is new
            local color = C.COLOR_ENTRY_NEW
            self.Name:SetTextColor(color.R, color.G, color.B)
        end
        -- color name if declined
        if PGF.IsSoftDeclinedGroup(searchResultInfo) then
            local color = C.COLOR_ENTRY_DECLINED_SOFT
            self.Name:SetTextColor(color.R, color.G, color.B)
            if not PremadeGroupsFilterSettings.signUpDeclined then
                self.PendingLabel:SetTextColor(color.R, color.G, color.B)
            end
        end
        if PGF.IsHardDeclinedGroup(searchResultInfo) then
            local color = C.COLOR_ENTRY_DECLINED_HARD
            self.Name:SetTextColor(color.R, color.G, color.B)
            if not PremadeGroupsFilterSettings.signUpDeclined then
                self.PendingLabel:SetTextColor(color.R, color.G, color.B)
            end
        end
        if PGF.IsCanceledGroup(searchResultInfo) then
            local color = C.COLOR_ENTRY_CANCELED
            self.Name:SetTextColor(color.R, color.G, color.B)
        end
        -- color activity if lockout
        local activityID = PGF.GetSearchResultActivityID(searchResultInfo)
        if not activityID then return end
        local numGroupDefeated, numPlayerDefeated, maxBosses,
              matching, groupAhead, groupBehind = PGF.GetLockoutInfo(activityID, self.resultID)
        local color
        if numPlayerDefeated > 0 and numPlayerDefeated == maxBosses then
            color = C.COLOR_LOCKOUT_FULL
        elseif numPlayerDefeated > 0 and groupAhead == 0 and groupBehind == 0 then
            color = C.COLOR_LOCKOUT_MATCH
        end
        if color then
            self.ActivityName:SetTextColor(color.R, color.G, color.B)
        end
    end
end

function PGF.OnLFGListSearchEntryUpdate(self)
    -- Clear our own overlays even when restricted data cannot be processed.
    local ratingFrame = PGF.ratingInfoFrames[self]
    if ratingFrame then ratingFrame:Hide() end
    local roleFrames = PGF.roleIndicators[self]
    if roleFrames then
        for _, frame in ipairs(roleFrames) do frame:Hide() end
    end
    local searchResultInfo = PGF.GetSearchResultInfo(self.resultID)
    if not searchResultInfo then return end

    PGF.ColorGroupTexts(self, searchResultInfo)
    PGF.AddRoleIndicators(self, searchResultInfo)
    PGF.AddRatingInfo(self, searchResultInfo)
    PGF.AddGroupAge(self, searchResultInfo)
end

function PGF.OnLFGListSearchPanelUpdateResultList(self)
    PGF.Logger:Debug("PGF.OnLFGListSearchPanelUpdateResultList")
    PGF.currentSearchResults = self.results
    PGF.ResetSearchEntries()
    PGF.FilterSearchResults()
end

function PGF.FilterSearchResults()
    PGF.Logger:Debug("PGF.FilterSearchResults")
    -- exit early before tainting any variables if disabled or restricted
    if PGF.IsLFGRestricted() then return end
    if not PGF.Dialog:GetEnabled() then return end
    -- The initial update runs before Blizzard sets auto-create mode and can still contain old results.
    if LFGListFrame.SearchPanel.searching then return end
    if not PGF.currentSearchResults or #PGF.currentSearchResults == 0 then return end

    local copy = PGF.Table_Copy_Shallow(PGF.currentSearchResults)
    local results = PGF.DoFilterSearchResults(copy)
    -- publish
    LFGListFrame.SearchPanel.results = results
    LFGListFrame.SearchPanel.totalResults = PGF.GetDisplayedSearchResultCount(
        results, LFGListFrame.SearchPanel.applications)
    LFGListSearchPanel_UpdateResults(LFGListFrame.SearchPanel)
end

hooksecurefunc("LFGListSearchEntry_Update", PGF.OnLFGListSearchEntryUpdate)
hooksecurefunc("LFGListSearchPanel_UpdateResultList", PGF.OnLFGListSearchPanelUpdateResultList)

-- Allow other addons to overwrite the sorting function
local originalSortSearchResults = PGF.SortSearchResults
PremadeGroupsFilter.OverwriteSortSearchResults = function(addonName, func)
    PGF.SortSearchResults = func
    print(string.format(L["message.sortingoverwritten"], (addonName or "<?>")))
end
PremadeGroupsFilter.RestoreSortSearchResults = function(addonName)
    PGF.SortSearchResults = originalSortSearchResults
    print(string.format(L["message.sortingrestored"], (addonName or "<?>")))
end
