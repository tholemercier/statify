-- Statify - where things drop, for the loot window. Generated from the game client's own tables.
local _, ns = ...

-- maps:    challenge mode id -> dungeon      fights: encounter id -> raid boss (both as in the item data)
-- chests:  the chest whose tooltip lists what a bonus roll can still give, by dungeon and by raid boss
-- tokens:  raid boss -> the class set slot its token is for, and the token by armor type (cloth, leather, mail, plate)
-- roll:    currency of a bonus roll          stone: item that raises finished pieces one more step, and how many it takes

-- Season 2
ns.Seasons[2].drops = {
  maps = { [249] = 1041, [250] = 1030, [399] = 1202, [584] = 1309, [585] = 1313, [586] = 1311, [587] = 1304, [588] = 1322 },
  fights = { [3379] = 2849, [3420] = 2871, [3421] = 2887, [3429] = 2883, [3445] = 2874, [3455] = 2882, [3470] = 2888, [3492] = 2895, [3497] = 2894, [3513] = 2896 },
  chests = {
    dungeon = { [1030] = 279624, [1041] = 279621, [1202] = 279622, [1304] = 279623, [1309] = 279619, [1311] = 279620, [1313] = 279625, [1322] = 279618 },
    boss = { [2849] = 274708, [2871] = 278288, [2874] = 278283, [2882] = 278287, [2883] = 278290, [2887] = 278289, [2888] = 278285, [2894] = 278286, [2895] = 278284, [2896] = 286019 } },
  tokens = {
    [2871] = { slot = "LEGS", 270918, 270919, 270920, 270921 },
    [2874] = { slot = "HANDS", 270910, 270911, 270912, 270913 },
    [2882] = { slot = "CHEST", 270926, 270927, 270928, 270929 },
    [2887] = { slot = "HEAD", 270914, 270915, 270916, 270917 },
    [2894] = { slot = "SHOULDER", 270922, 270923, 270924, 270925 },
  },
  roll = { currency = 3418, cost = 1 },
  stone = { id = 280562, count = 10, en = "Ascendant Venomstone", fr = "Venithe ascendante" },
}

-- Season 3
ns.Seasons[3].drops = {
  maps = { [169] = 558, [251] = 1022, [380] = 1189, [403] = 1197, [541] = 67, [558] = 1300, [560] = 1315, [593] = 1329 },
  fights = { [3540] = 2902, [3541] = 2903, [3542] = 2904, [3543] = 2905, [3544] = 2906, [3545] = 2907, [3546] = 2908, [3547] = 2909, [3549] = 2910 },
  chests = {
    dungeon = { [1300] = 268466, [1315] = 268473 },
    boss = { [2902] = 284849, [2903] = 284851, [2904] = 284852, [2905] = 284853, [2906] = 284854, [2907] = 284855, [2908] = 284856, [2909] = 284857, [2910] = 284858 } },
  tokens = {
    [2903] = { slot = "SHOULDER", 281883, 281884, 281885, 281886 },
    [2904] = { slot = "HANDS", 281871, 281872, 281873, 281874 },
    [2905] = { slot = "CHEST", 281887, 281888, 281889, 281890 },
    [2906] = { slot = "HEAD", 281875, 281876, 281877, 281878 },
    [2907] = { slot = "LEGS", 281879, 281880, 281881, 281882 },
  },
  roll = { currency = 3418, cost = 1 },
}
