#include <amxmodx>
#include <amxmisc>
#define PLUGIN  "YaPB Classy Player"
#define VERSION "2.9.2"
#define AUTHOR  "Codex"
#pragma dynamic 16384
#define MAX_SKINS 450
#define TRADE_OFFER_COOLDOWN 600
#define GIFT_COOLDOWN 86400
#define RAFFLE_COOLDOWN 3600
#define DUSTBIN_COOLDOWN 3600
#define CONTRACT_COOLDOWN 86400
#define JACKPOT_COOLDOWN 86400
#define TASK_BOT_INIT 7300
#define TASK_BOT_CRAFT 7600
#define TASK_BOT_TRADE_REPLY 8100
#define TASK_BOT_EQUIP 8400
#define MAX_EQUIP_TRIES 60
#define TASK_BOT_DRESS 8700
#define TASK_SAVE_BOTS 9000
#define TASK_BOT_UPGRADE 9100
#define SAVE_LEN 4200        // destul pentru toate skinurile unui bot; la 2.8 (1024) se taia dupa vreo 185 si restul se pierdeau
#define UPGRADES_PER_PASS 5
#define SKIN_LIMIT 5          // ca in csgoclassy: cel mult 5 bucati din acelasi skin, iar upgrade-ul cere exact 5

native force_user_login(id);
native get_user_scraps(id);
native get_user_cases(id);
native get_user_keys(id);
native set_user_scraps(id, amount);
native set_user_cases(id, amount);
native set_user_keys(id, amount);
native get_user_money(id);
native set_user_money(id, amount);
native get_user_skins(id, skinid);
native set_user_skins(id, skinid, amount, stattrak);   // al 4-lea parametru conteaza: fara el csgoclassy strica StatTrak-ul
native ipnet_hltv_skin(const model[], body);   // ipnet_hltvskins: skinul se vede exact pe HLTV
native getWeaponSkinId(id, weaponid);
native is_user_logged(id);

new g_ClassyPlugin = -1;
new g_MainHandler = -1;
new g_CraftHandler = -1;
new g_GamesHandler = -1;
new g_RouletteHandler = -1;
new g_CFMainHandler = -1;
new g_CFPlayerHandler = -1;
new g_CFItemHandler = -1;
new g_JackpotHandler = -1;
new g_JackpotItemHandler = -1;
new g_RaffleHandler = -1;
new g_MarketHandler = -1;
new g_SellItemHandler = -1;
new g_GiftHandler = -1;
new g_GiftTargetHandler = -1;
new g_GiftItemHandler = -1;
new g_GiveawayHandler = -1;
new g_DailyRewardHandler = -1;
new g_DustbinHandler = -1;
new g_DustbinItemHandler = -1;
new g_TradeHandler = -1;
new g_TradeTargetHandler = -1;
new g_TradeItemHandler = -1;
new g_TradeAcceptHandler = -1;
new g_TradeDenyHandler = -1;
new g_CFAcceptHandler = -1;
new g_CFDenyHandler = -1;
new g_CFConfirmHandler = -1;
new g_UpgradeIntroHandler = -1;
new g_UpgradeHandler = -1;
new g_UpgradeConfirmHandler = -1;
new g_ContractInfoHandler = -1;
new g_ContractHandler = -1;
new g_ContractConfirmHandler = -1;
new g_WeaponsHandler = -1;
new g_SkinHandler = -1;
new g_SkinCount;
new g_SkinWeapon[MAX_SKINS];
new g_SkinCost[MAX_SKINS];
new g_SkinModel[MAX_SKINS][80];
new g_SkinBody[MAX_SKINS];
new bool:g_NoHltv;
new g_DressWeapon[33];

// IP-NET 2.8: csgoclassy nu salveaza inventarul botilor (client_disconnected iese la boti), asa ca se pierdea
// la fiecare schimbare de harta. Il tinem aici, dupa numele botului, si in data/ipnet_botskins.txt.
new Trie:g_Saved;
new bool:g_Restored[33];

// IP-NET 2.9: skinurile pe care botul le-a facut StatTrak prin upgrade (csgoclassy nu are native de citit asta)
new bool:g_BotStt[33][MAX_SKINS];
new bool:g_UpgradeRefused[33][MAX_SKINS];
new g_UpgradeCount;
new g_SaveFile[160];

// Ordinea in care botul isi pune skinurile: intai armele folosite cel mai des
new const g_DressOrder[] = { CSW_AK47, CSW_M4A1, CSW_AWP, CSW_USP, CSW_GLOCK18, CSW_DEAGLE, CSW_FAMAS, CSW_GALIL, CSW_KNIFE };
new g_LastTradeOffer[33];
new g_LastCoinflipOffer[33];
new g_LastGift[33];
new g_LastRaffleJoin[33];
new g_LastDustbinUse[33];
new g_BotListedSkin[33];
new g_ContractConfirmPending[33];
new g_CFConfirmPending[33];
new g_TradeReplyPending[33];
new g_TradeReplyAttempts[33];
new g_JackpotMenuShown[33];
new g_JackpotAlreadyJoined[33];
new g_DailyMenuShown[33];
new g_MenuSequence[33];
new g_LastContract[33];
new g_LastJackpotJoin[33];
new g_OldInventory[33][MAX_SKINS];
new g_CvarEnabled;
new g_CvarInterval;
new g_CvarTradeMaxCost;
new g_CvarMarketMaxPrice;
new g_CvarRouletteBet;
new g_CvarDustbinMaxCost;
new g_CvarContractMaxCost;
new g_CvarDebug;
new g_InitTries[33];
new g_PendingSkin[33];
new g_EquipTries[33];
new g_LastAction[33];
new g_LastGlobalAction;
new g_BotGap[33];          // IP-NET 2.4: pauza proprie a fiecarui bot, ca sa nu mearga toti in acelasi ritm
new g_NextGlobalAction;    // cand are voie urmatorul bot, cu pauza variabila
new g_EventNext[13];        // de cand are voie alt bot la acelasi mic eveniment
new g_LastActionKind = -1; // ce a facut botul de dinainte, ca urmatorul sa faca altceva
new g_CvarMinGap;
new g_CvarGlobalGap;

public plugin_init()
{
    register_plugin(PLUGIN, VERSION, AUTHOR);
    g_CvarEnabled = register_cvar("yb_classy_bot_activity", "1");
    g_CvarInterval = register_cvar("yb_classy_bot_activity_interval", "60");
    g_CvarTradeMaxCost = register_cvar("yb_classy_bot_trade_max_skin_cost", "50");
    g_CvarMarketMaxPrice = register_cvar("yb_classy_bot_market_max_price", "100");
    g_CvarRouletteBet = register_cvar("yb_classy_bot_roulette_bet", "100");
    g_CvarDustbinMaxCost = register_cvar("yb_classy_bot_dustbin_max_skin_cost", "50");
    g_CvarContractMaxCost = register_cvar("yb_classy_bot_contract_max_skin_cost", "100");
    g_CvarDebug = register_cvar("yb_classy_bot_debug", "0");
    // IP-NET 2.2: minim de secunde intre doua actiuni ale aceluiasi bot si intre actiunile oricaror doi boti
    g_CvarMinGap = register_cvar("yb_classy_bot_min_gap", "240");
    g_CvarGlobalGap = register_cvar("yb_classy_bot_global_gap", "8");
    register_srvcmd("yb_classy_bot_status", "CmdBotStatus");
    register_message(get_user_msgid("ShowMenu"), "OnShowMenu");
}

public plugin_cfg()
{
    g_ClassyPlugin = find_plugin_byfile("csgoclassy.amxx");
    if (g_ClassyPlugin < 0)
    {
        log_amx("CSGO Classy core was not found; bot crafting is disabled.");
        return;
    }

    g_MainHandler = get_func_id("main_menu_handler", g_ClassyPlugin);
    g_CraftHandler = get_func_id("oc_craft_menu_handler", g_ClassyPlugin);
    g_GamesHandler = get_func_id("games_menu_handler", g_ClassyPlugin);
    g_RouletteHandler = get_func_id("roulette_menu_handler", g_ClassyPlugin);
    g_CFMainHandler = get_func_id("cf_main_menu_handler", g_ClassyPlugin);
    g_CFPlayerHandler = get_func_id("cf_menu_handler", g_ClassyPlugin);
    g_CFItemHandler = get_func_id("cf_item_menu_handler", g_ClassyPlugin);
    g_JackpotHandler = get_func_id("jackpot_menu_handler", g_ClassyPlugin);
    g_JackpotItemHandler = get_func_id("jp_skins_menu_handler", g_ClassyPlugin);
    g_RaffleHandler = get_func_id("tombola_menu_handler", g_ClassyPlugin);
    g_MarketHandler = get_func_id("market_menu_handler", g_ClassyPlugin);
    g_SellItemHandler = get_func_id("item_menu_handler", g_ClassyPlugin);
    g_GiftHandler = get_func_id("gift_menu_handler", g_ClassyPlugin);
    g_GiftTargetHandler = get_func_id("st_menu_handler", g_ClassyPlugin);
    g_GiftItemHandler = get_func_id("si_menu_handler", g_ClassyPlugin);
    g_GiveawayHandler = get_func_id("ga_handler", g_ClassyPlugin);
    g_DailyRewardHandler = get_func_id("reward_handler", g_ClassyPlugin);
    g_DustbinHandler = get_func_id("dustbin_menu_handler", g_ClassyPlugin);
    g_DustbinItemHandler = get_func_id("db_skins_menu_handler", g_ClassyPlugin);
    g_TradeHandler = get_func_id("trade_menu_handler", g_ClassyPlugin);
    g_TradeTargetHandler = get_func_id("tst_menu_handler", g_ClassyPlugin);
    g_TradeItemHandler = get_func_id("tsi_menu_handler", g_ClassyPlugin);
    g_TradeAcceptHandler = get_func_id("clcmd_say_accept", g_ClassyPlugin);
    g_TradeDenyHandler = get_func_id("clcmd_say_deny", g_ClassyPlugin);
    g_CFAcceptHandler = get_func_id("clcmd_say_accept_cf", g_ClassyPlugin);
    g_CFDenyHandler = get_func_id("clcmd_say_deny_cf", g_ClassyPlugin);
    g_CFConfirmHandler = get_func_id("confirm_cf_handler", g_ClassyPlugin);
    g_UpgradeIntroHandler = get_func_id("show_upgrade_handler", g_ClassyPlugin);
    g_UpgradeHandler = get_func_id("upgrade_handler", g_ClassyPlugin);
    g_UpgradeConfirmHandler = get_func_id("confirmationu_handler", g_ClassyPlugin);
    g_ContractInfoHandler = get_func_id("ShowContractInfo_handler", g_ClassyPlugin);
    g_ContractHandler = get_func_id("contract_handler", g_ClassyPlugin);
    g_ContractConfirmHandler = get_func_id("confirmation_handler", g_ClassyPlugin);
    g_WeaponsHandler = get_func_id("skins_handler", g_ClassyPlugin);
    g_SkinHandler = get_func_id("skin_menu_handler", g_ClassyPlugin);

    if (g_MainHandler < 0 || g_CraftHandler < 0 || g_GamesHandler < 0 || g_RouletteHandler < 0
        || g_CFMainHandler < 0 || g_CFPlayerHandler < 0 || g_CFItemHandler < 0
        || g_JackpotHandler < 0 || g_JackpotItemHandler < 0
        || g_RaffleHandler < 0 || g_MarketHandler < 0 || g_SellItemHandler < 0
        || g_GiftHandler < 0 || g_GiftTargetHandler < 0 || g_GiftItemHandler < 0 || g_GiveawayHandler < 0
        || g_DailyRewardHandler < 0
        || g_DustbinHandler < 0 || g_DustbinItemHandler < 0
        || g_TradeHandler < 0 || g_TradeTargetHandler < 0 || g_TradeItemHandler < 0
        || g_TradeAcceptHandler < 0
        || g_TradeDenyHandler < 0 || g_CFAcceptHandler < 0 || g_CFDenyHandler < 0
        || g_CFConfirmHandler < 0
        || g_UpgradeIntroHandler < 0 || g_UpgradeHandler < 0 || g_UpgradeConfirmHandler < 0
        || g_ContractInfoHandler < 0 || g_ContractHandler < 0 || g_ContractConfirmHandler < 0
        || g_WeaponsHandler < 0 || g_SkinHandler < 0)
    {
        log_amx("Could not find Classy crafting/skin handlers; bot crafting is disabled.");
        return;
    }

    LoadSkinWeaponIds();
    LoadSavedBots();
    set_task(30.0, "SaveBots", TASK_SAVE_BOTS, .flags = "b");
    set_task(10.0, "UpgradeBots", TASK_BOT_UPGRADE, .flags = "b");
}

// Fisierul: prima linie = numarul de skinuri din csgoclassy.ini, apoi "nume" "scraps cutii chei skin:bucati ..."
LoadSavedBots()
{
    g_Saved = TrieCreate();
    get_datadir(g_SaveFile, charsmax(g_SaveFile));
    add(g_SaveFile, charsmax(g_SaveFile), "/ipnet_botskins.txt");
    new f = fopen(g_SaveFile, "rt");
    if (!f)
    {
        return;
    }
    static line[SAVE_LEN + 64], data[SAVE_LEN];
    new name[32];
    fgets(f, line, charsmax(line));
    if (str_to_num(line) != g_SkinCount)
    {
        // Lista de skinuri s-a schimbat, numerele nu mai corespund
        fclose(f);
        log_amx("[bot] ipnet_botskins.txt este pentru alta lista de skinuri, nu il folosesc");
        return;
    }
    while (!feof(f))
    {
        fgets(f, line, charsmax(line));
        trim(line);
        if (parse(line, name, charsmax(name), data, charsmax(data)) == 2)
        {
            TrieSetString(g_Saved, name, data);
        }
    }
    fclose(f);
}

bool:BotKey(id, name[], len)
{
    get_user_name(id, name, len);
    replace_all(name, len, "^"", "'");
    return name[0] != 0;
}

RestoreBot(id)
{
    if (g_Restored[id])
    {
        return;
    }
    g_Restored[id] = true;
    static data[SAVE_LEN], part[16], amount[8], stt[4];
    new name[32], field;
    if (!g_Saved || !BotKey(id, name, charsmax(name)))
    {
        return;
    }
    // 2.9: csgoclassy nu curata locul cand intra un bot, deci botul nou mostenea tot ce avea cel dinainte
    // si, harta dupa harta, toti ajungeau cu 5 bucati din aproape orice. Porneste curat, apoi primeste ce e al lui.
    for (new i = 0; i < g_SkinCount; i++)
    {
        SetBotSkins(id, i, 0);
    }
    set_user_scraps(id, 0);
    set_user_cases(id, 0);
    set_user_keys(id, 0);
    if (!TrieGetString(g_Saved, name, data, charsmax(data)))
    {
        return;
    }
    while (data[0])
    {
        strtok(data, part, charsmax(part), data, charsmax(data), ' ');
        new value = str_to_num(part);
        switch (field++)
        {
            case 0: set_user_scraps(id, value);
            case 1: set_user_cases(id, value);
            case 2: set_user_keys(id, value);
            default:
            {
                new skin[8];
                strtok(part, skin, charsmax(skin), amount, charsmax(amount), ':');
                value = str_to_num(skin);
                // 2.9: "skin:bucati:1" = StatTrak. Fisierele vechi au doar "skin:bucati".
                new have[8];
                strtok(amount, have, charsmax(have), stt, charsmax(stt), ':');
                if (0 <= value < g_SkinCount && str_to_num(have) > 0)
                {
                    g_BotStt[id][value] = str_to_num(stt) == 1;
                    SetBotSkins(id, value, str_to_num(have));
                }
            }
        }
    }
}

public SaveBots()
{
    static data[SAVE_LEN];
    new name[32], bool:any;
    for (new id = 1; id <= 32; id++)
    {
        if (!g_Restored[id] || !is_user_connected(id) || !is_user_bot(id) || !is_user_logged(id) || !BotKey(id, name, charsmax(name)))
        {
            continue;
        }
        new len = formatex(data, charsmax(data), "%d %d %d", get_user_scraps(id), get_user_cases(id), get_user_keys(id));
        for (new i = 0; i < g_SkinCount && len < charsmax(data) - 12; i++)
        {
            new have = get_user_skins(id, i);
            if (have > 0)
            {
                len += formatex(data[len], charsmax(data) - len, g_BotStt[id][i] ? " %d:%d:1" : " %d:%d", i, have);
            }
            else
            {
                g_BotStt[id][i] = false;
            }
        }
        TrieSetString(g_Saved, name, data);
        any = true;
    }
    if (!any)
    {
        return;
    }
    new tmp[170];
    formatex(tmp, charsmax(tmp), "%s.tmp", g_SaveFile);
    new f = fopen(tmp, "wt");
    if (!f)
    {
        return;
    }
    fprintf(f, "%d^n", g_SkinCount);
    new TrieIter:it = TrieIterCreate(g_Saved);
    while (!TrieIterEnded(it))
    {
        TrieIterGetKey(it, name, charsmax(name));
        TrieIterGetString(it, data, charsmax(data));
        fprintf(f, "^"%s^" ^"%s^"^n", name, data);
        TrieIterNext(it);
    }
    TrieIterDestroy(it);
    fclose(f);
    delete_file(g_SaveFile);
    rename_file(tmp, g_SaveFile, 1);
}

public OnShowMenu(messageId, messageDest, id)
{
    if (id < 1 || id > 32 || !is_user_bot(id) || get_msg_args() < 4)
    {
        return PLUGIN_CONTINUE;
    }

    new menuText[512];
    g_MenuSequence[id]++;
    get_msg_arg_string(4, menuText, charsmax(menuText));
    if (containi(menuText, "Do you confirm your Contract?") >= 0)
    {
        g_ContractConfirmPending[id] = 1;
    }
    else if (containi(menuText, "Do you confirm the Coinflip?") >= 0)
    {
        g_CFConfirmPending[id] = 1;
    }
    if (containi(menuText, "Jackpot") >= 0 && containi(menuText, "Join") >= 0)
    {
        g_JackpotMenuShown[id] = 1;
    }
    if (containi(menuText, "Already joined") >= 0)
    {
        g_JackpotAlreadyJoined[id] = 1;
    }
    if (containi(menuText, "Daily reward") >= 0 && containi(menuText, "Money") >= 0
        && containi(menuText, "Cases") >= 0 && containi(menuText, "Scraps") >= 0)
    {
        g_DailyMenuShown[id] = 1;
    }
    return PLUGIN_CONTINUE;
}

public client_putinserver(id)
{
    if (is_user_bot(id))
    {
        g_BotListedSkin[id] = -1;
        g_TradeReplyPending[id] = 0;
        g_TradeReplyAttempts[id] = 0;
        remove_task(TASK_BOT_INIT + id), remove_task(TASK_BOT_DRESS + id);
        remove_task(TASK_BOT_CRAFT + id);
        remove_task(TASK_BOT_EQUIP + id);

        g_Restored[id] = false;
        ClearStt(id);
        g_EquipTries[id] = 0;
        g_InitTries[id] = 0;
        // IP-NET 2.4: fiecare bot porneste din alt punct al pauzei lui, nu toti odata dupa schimbarea hartii.
        g_BotGap[id] = PickBotGap();
        g_LastAction[id] = get_systime() - random_num(0, g_BotGap[id]);
        set_task(0.1, "InitBot", TASK_BOT_INIT + id);
        set_task(3.0, "InitBot", TASK_BOT_INIT + id);
    }
}

public client_disconnected(id)
{
    remove_task(TASK_BOT_INIT + id), remove_task(TASK_BOT_DRESS + id);
    remove_task(TASK_BOT_CRAFT + id);
    remove_task(TASK_BOT_TRADE_REPLY + id);
    remove_task(TASK_BOT_EQUIP + id);
    g_Restored[id] = false;
    ClearStt(id);
    g_BotListedSkin[id] = -1;
    g_TradeReplyPending[id] = 0;
    g_TradeReplyAttempts[id] = 0;
}

ClearStt(id)
{
    for (new i = 0; i < MAX_SKINS; i++)
    {
        g_BotStt[id][i] = false;
        g_UpgradeRefused[id][i] = false;
    }
}

// Singurul loc care scrie skinurile botului: niciodata peste limita si fara sa piarda StatTrak-ul.
SetBotSkins(id, skin, amount)
{
    amount = clamp(amount, 0, SKIN_LIMIT);
    if (!amount)
    {
        g_BotStt[id][skin] = false;
    }
    set_user_skins(id, skin, amount, g_BotStt[id][skin] ? 1 : 0);
}

// Cand un bot strange 5 bucati din acelasi skin, face upgrade la StatTrak (mort, ca la celelalte meniuri).
public UpgradeBots()
{
    if (!get_pcvar_num(g_CvarEnabled))
    {
        return;
    }
    for (new id = 1; id <= 32; id++)
    {
        if (g_Restored[id] && is_user_connected(id) && is_user_bot(id) && !is_user_alive(id) && is_user_logged(id))
        {
            for (new n = 0; n < UPGRADES_PER_PASS && TryUpgradeSkin(id); n++) {}
        }
    }
}

public plugin_end()
{
}

public InitBot(taskid)
{
    new id = taskid - TASK_BOT_INIT;

    if (!is_user_connected(id) || !is_user_bot(id) || !get_pcvar_num(g_CvarEnabled))
    {
        return;
    }

    if (!is_user_logged(id))
    {
        // IP-NET 2.1: programam reincercarea INAINTE de login, pentru ca
        // force_user_login poate da eroare (set_member_s) si opreste functia.
        // In 2.0 un login esuat lasa botul fara activitate pana la harta urmatoare.
        if (g_InitTries[id] < 40)
        {
            g_InitTries[id]++;
            set_task(5.0, "InitBot", TASK_BOT_INIT + id);
        }

        force_user_login(id);

        if (!is_user_logged(id))
        {
            if (get_pcvar_num(g_CvarDebug))
            {
                log_amx("[bot] %d login esuat (incercarea %d)", id, g_InitTries[id]);
            }
            return;
        }
    }

    if (task_exists(TASK_BOT_CRAFT + id))
    {
        return;
    }

    ScheduleBotActivity(id);
    g_DressWeapon[id] = 0;
    remove_task(TASK_BOT_DRESS + id);
    set_task(random_float(8.0, 40.0), "TaskDress", TASK_BOT_DRESS + id);
    TryRespondToHumanRequest(id);
}

// IP-NET 2.6: dupa login botul isi pune skinurile pe care le are deja, cate o arma la cateva secunde.
// Daca la o arma are doar skinuri care nu se vad pe HLTV, schimba unul cu unul din lista.
public TaskDress(taskid)
{
    new id = taskid - TASK_BOT_DRESS;
    if (!is_user_connected(id) || !is_user_bot(id) || !is_user_logged(id) || !get_pcvar_num(g_CvarEnabled))
    {
        return;
    }
    RestoreBot(id);
    for (new i = g_DressWeapon[id]; i < sizeof g_DressOrder; i++)
    {
        new skin = PickSkinForWeapon(id, g_DressOrder[i]);
        if (skin < 0)
        {
            continue;
        }
        g_DressWeapon[id] = i + 1;
        set_task(random_float(3.0, 7.0), "TaskDress", taskid);
        EquipOwnedSkin(id, skin);
        return;
    }
    g_DressWeapon[id] = sizeof g_DressOrder;
}

// Skinul de pus la arma asta, sau -1 daca nu are, ori are deja unul bun
PickSkinForWeapon(id, weapon)
{
    new selected = getWeaponSkinId(id, weapon);
    if (0 <= selected < g_SkinCount && IsVisibleSkin(selected))
    {
        return -1;
    }
    new owned = -1, bool:canSwap = false;
    new start = random_num(0, max(0, g_SkinCount - 1));
    for (new offset = 0; offset < g_SkinCount; offset++)
    {
        new i = (start + offset) % g_SkinCount;
        if (g_SkinWeapon[i] != weapon)
        {
            continue;
        }
        new bool:ok = IsVisibleSkin(i);
        canSwap = canSwap || ok;
        if (get_user_skins(id, i) <= 0)
        {
            continue;
        }
        if (ok)
        {
            return i;
        }
        owned = i;
    }
    if (!canSwap)
    {
        return -1;
    }
    if (owned < 0)
    {
        owned = FindSpareSkin(id);
    }
    return owned >= 0 ? SwapToWeapon(id, owned, weapon) : -1;
}

// IP-NET 2.7: un skin pe care botul il are degeaba: al doilea la aceeasi arma sau la o arma fara skinuri vizibile.
// Numarul total de skinuri al botului ramane acelasi.
FindSpareSkin(id)
{
    new total[32], bool:shown[32];
    for (new i = 0; i < g_SkinCount; i++)
    {
        new w = g_SkinWeapon[i];
        if (w < 1 || w > 30)
        {
            continue;
        }
        total[w] += max(0, get_user_skins(id, i));
        shown[w] = shown[w] || IsVisibleSkin(i);
    }
    new start = random_num(0, max(0, g_SkinCount - 1));
    for (new offset = 0; offset < g_SkinCount; offset++)
    {
        new i = (start + offset) % g_SkinCount;
        new w = g_SkinWeapon[i], have = get_user_skins(id, i);
        if (w < 1 || w > 30 || have <= 0)
        {
            continue;
        }
        if (g_BotStt[id][i] && have < 2)
        {
            continue;   // nu da la schimb singurul StatTrak
        }
        if (shown[w] && total[w] < 2)
        {
            continue;
        }
        if (have > 1 || getWeaponSkinId(id, w) != i)
        {
            return i;
        }
    }
    return -1;
}

SwapToWeapon(id, skin, weapon)
{
    new list[MAX_SKINS], count;
    for (new i = 0; i < g_SkinCount; i++)
    {
        if (g_SkinWeapon[i] == weapon && IsVisibleSkin(i) && get_user_skins(id, i) < SKIN_LIMIT)
        {
            list[count++] = i;
        }
    }
    if (!count)
    {
        return -1;
    }
    new pick = list[random_num(0, count - 1)];
    SetBotSkins(id, skin, get_user_skins(id, skin) - 1);
    SetBotSkins(id, pick, get_user_skins(id, pick) + 1);
    return pick;
}

public CmdBotStatus()
{
    new bots, logged, active, stt, full, refused, name[32], line[160];
    for (new id = 1; id <= 32; id++)
    {
        if (!is_user_connected(id) || !is_user_bot(id))
        {
            continue;
        }
        bots++;
        if (is_user_logged(id))
        {
            logged++;
        }
        if (task_exists(TASK_BOT_CRAFT + id))
        {
            active++;
        }
        // Ce are botul: cate skinuri in total si numarul skinului pus la fiecare arma
        new owned;
        for (new i = 0; i < g_SkinCount; i++)
        {
            new have = get_user_skins(id, i);
            owned += max(0, have);
            stt += (have > 0 && g_BotStt[id][i]) ? 1 : 0;
            full += have >= SKIN_LIMIT ? 1 : 0;
            refused += g_UpgradeRefused[id][i] ? 1 : 0;
        }
        get_user_name(id, name, charsmax(name));
        line[0] = 0;
        for (new i = 0; i < sizeof g_DressOrder; i++)
        {
            format(line, charsmax(line), "%s %d", line, getWeaponSkinId(id, g_DressOrder[i]));
        }
        server_print("[bot] %s | are %d | ak m4 awp usp glock deagle famas galil cutit:%s", name, owned, line);
    }
    server_print("[YaPB Classy] boti %d, logati %d, cu activitate %d", bots, logged, active);
    log_amx("[bot] status: boti %d, logati %d, cu activitate %d", bots, logged, active);
    server_print("[bot] StatTrak: %d skinuri, %d upgrade-uri pe harta asta, %d skinuri cu 5 bucati, %d refuzate", stt, g_UpgradeCount, full, refused);
    return PLUGIN_HANDLED;
}

JoinRaffleThroughMenus(id)
{
    CallMainMenuAction(id, 9);
    CallMenuHandler(g_GamesHandler, id, 0, -1);

    new menu = menu_create("Classy raffle", "BotMenuDummy");
    new data[2];
    data[0] = 1;
    data[1] = 0;
    menu_additem(menu, "Join raffle", data, 0, -1);
    if (callfunc_begin_i(g_RaffleHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(menu);
        callfunc_push_int(3);
        callfunc_end();
    }
    else
    {
        menu_destroy(menu);
    }
    g_LastRaffleJoin[id] = get_systime();
}

CallMenuHandler(handler, id, item, dataValue, bool:destroyAfter = false)
{
    new menu = menu_create("Classy menu selection", "BotMenuDummy");
    if (dataValue >= 0)
    {
        new data[2];
        data[0] = dataValue;
        data[1] = 0;
        menu_additem(menu, "Select", data, 0, -1);
    }
    if (callfunc_begin_i(handler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(menu);
        callfunc_push_int(item);
        callfunc_end();
        if (destroyAfter)
        {
            menu_destroy(menu);
        }
    }
    else
    {
        menu_destroy(menu);
    }
}

public CraftForBot(taskid)
{
    new id = taskid - TASK_BOT_CRAFT;
    if (!is_user_connected(id) || !is_user_bot(id) || !get_pcvar_num(g_CvarEnabled))
    {
        return;
    }

    if (!g_Restored[id])
    {
        set_task(10.0, "CraftForBot", taskid);
        return;
    }

    // IP-NET 2.2: botul deschide meniurile Classy doar cand e mort (ca un jucator
    // care asteapta runda urmatoare) si fara abuz: pauza minima per bot si intre boti.
    if (is_user_alive(id))
    {
        set_task(random_float(6.0, 12.0), "CraftForBot", taskid);
        return;
    }
    new now = get_systime();
    if (now - g_LastAction[id] < g_BotGap[id])
    {
        set_task(float(g_BotGap[id] - (now - g_LastAction[id])) + random_float(1.0, 25.0), "CraftForBot", taskid);
        return;
    }
    if (now < g_NextGlobalAction || now - g_LastGlobalAction < get_pcvar_num(g_CvarGlobalGap))
    {
        set_task(random_float(4.0, 20.0), "CraftForBot", taskid);
        return;
    }
    g_LastAction[id] = now;
    g_LastGlobalAction = now;
    new globalGap = max(get_pcvar_num(g_CvarGlobalGap), 1);
    g_NextGlobalAction = now + random_num(globalGap, globalGap * 2);
    g_BotGap[id] = PickBotGap();

    ScheduleBotActivity(id);

    // Actiuni Classy cu risc redus: giveaway, recompensa zilnica si tombola.
    // Tombola este aleasa numai cand botul pastreaza de trei ori costul ca rezerva.
    // IP-NET 2.4: nu repeta actiunea botului de dinainte (doi boti la rand fac lucruri diferite).
    new choice = random_num(0, 99);
    for (new i = 0; i < 6 && ActionKind(choice) == g_LastActionKind; i++)
    {
        choice = random_num(0, 99);
    }
    g_LastActionKind = ActionKind(choice);

    // IP-NET 2.4: la micile evenimente (giveaway, recompensa zilnica, tombola, ruleta, coinflip,
    // jackpot) botii intra pe sarite: cam unul din doi sare peste, iar intre doi boti la acelasi
    // eveniment trec 1-3 minute.
    if (IsMiniEvent(g_LastActionKind))
    {
        if (now < g_EventNext[g_LastActionKind] || random_num(0, 99) < 50)
        {
            return;
        }
        g_EventNext[g_LastActionKind] = now + random_num(60, 180);
    }
    if (get_pcvar_num(g_CvarDebug))
    {
        log_amx("[bot] %d actiune %d (bani %d, scraps %d, cutii %d, chei %d)", id, choice, get_user_money(id), get_user_scraps(id), get_user_cases(id), get_user_keys(id));
    }
    if (choice < 12)
    {
        CallMainMenuAction(id, 4);
        CallMenuHandler(g_GiveawayHandler, id, 3, -1);
        return;
    }
    if (choice < 24)
    {
        g_DailyMenuShown[id] = 0;
        CallMainMenuAction(id, 10);
        if (g_DailyMenuShown[id])
        {
            CallMenuHandler(g_DailyRewardHandler, id, random_num(0, 3), -1);
        }
        return;
    }
    new raffleCost = get_cvar_num("raffle_cost");
    if (raffleCost <= 0)
    {
        raffleCost = 500;
    }
    if (choice < 34 && get_user_money(id) >= raffleCost * 3
        && get_systime() - g_LastRaffleJoin[id] >= RAFFLE_COOLDOWN)
    {
        JoinRaffleThroughMenus(id);
        return;
    }
    if (choice >= 34 && choice < 42 && TryOfferSkinToHuman(id))
    {
        return;
    }
    if (choice >= 42 && choice < 52)
    {
        CallMainMenuAction(id, 11); // deschide lista de questuri Classy
        return;
    }
    if (choice >= 52 && choice < 62 && TryBuyMarketSkin(id))
    {
        return;
    }
    if (choice >= 62 && choice < 68 && TryGiftHuman(id))
    {
        return;
    }
    if (choice >= 68 && choice < 74 && TryPlayRoulette(id))
    {
        return;
    }
    if (choice >= 74 && choice < 82 && TrySellMarketSkin(id))
    {
        return;
    }
    if (choice >= 82 && choice < 87 && TryOfferCoinflip(id))
    {
        return;
    }
    if (choice >= 87 && choice < 93 && TrySignContract(id))
    {
        return;
    }
    if (choice >= 93 && choice < 97 && TryUpgradeSkin(id))
    {
        return;
    }
    if (choice >= 97 && TryJoinJackpot(id))
    {
        return;
    }

    // Un jucator nu deschide meniuri la interval fix. Folosim un timp variabil,
    // iar alegerea tine cont de resursele reale din inventarul Classy.
    new craftCost = get_cvar_num("craft_cost");
    if (craftCost <= 0)
    {
        craftCost = 25;
    }
    new keyPrice = get_cvar_num("key_price");
    if (keyPrice <= 0)
    {
        keyPrice = 80;
    }
    if (get_user_cases(id) > 0 && get_user_keys(id) == 0 && get_user_money(id) >= keyPrice * 3)
    {
        CallCraftAction(id, 2); // cumpără cheia din meniul Classy
        return;
    }
    if (get_user_cases(id) > 0 && get_user_keys(id) > 0 && random_num(0, 99) < 65)
    {
        CallCraftAction(id, 0); // deschide un caz folosind cazul si cheia detinute
        return;
    }

    if (get_user_scraps(id) < craftCost)
    {
        if (TryDustForScraps(id))
        {
            return;
        }
        EquipOwnedSkin(id, -1);
        return;
    }

    for (new i = 0; i < g_SkinCount; i++)
    {
        g_OldInventory[id][i] = get_user_skins(id, i);
    }

    // Classy's own crafting handler, with menu data value 1 (craft a skin).
    CallCraftAction(id, 1);

    new craftedSkin = -1;
    for (new i = 0; i < g_SkinCount; i++)
    {
        if (get_user_skins(id, i) > g_OldInventory[id][i])
        {
            craftedSkin = i;
            break;
        }
    }

    if (craftedSkin >= 0)
    {
        craftedSkin = SwapForVisibleSkin(id, craftedSkin);
        TryUpgradeSkin(id);
        if (IsVisibleSkin(craftedSkin))
        {
            EquipOwnedSkin(id, craftedSkin);
        }
    }
}

bool:TryRespondToHumanRequest(id)
{
    if (g_TradeReplyPending[id])
    {
        return true;
    }

    // Classy accepts a bot trade offer only after the human has selected a
    // counter-item. Calling the official handler is a no-op when no request exists.
    for (new i = 0; i < g_SkinCount; i++)
    {
        g_OldInventory[id][i] = get_user_skins(id, i);
    }
    new menuSequence = g_MenuSequence[id];
    CallPlayerHandler(g_TradeAcceptHandler, id);
    for (new i = 0; i < g_SkinCount; i++)
    {
        if (get_user_skins(id, i) != g_OldInventory[id][i])
        {
            return true;
        }
    }

    // If a human opened a trade with the bot, Classy puts the bot in its
    // second-leg menu. Choose a cheap single skin and let the human accept it.
    if (g_MenuSequence[id] > menuSequence)
    {
        new skin = FindCheapOwnedSkin(id);
        if (skin < 0)
        {
            CallPlayerHandler(g_TradeDenyHandler, id);
            return true;
        }
        CallByteMenuHandler(g_TradeHandler, id, 1, 1);
        if (!CallWeaponCategory(id, g_SkinWeapon[skin]))
        {
            CallPlayerHandler(g_TradeDenyHandler, id);
            return true;
        }
        CallTextMenuHandler(g_TradeItemHandler, id, MakeSkinMenu(skin), 0);
        CallByteMenuHandler(g_TradeHandler, id, 2, 2);
        g_TradeReplyPending[id] = 1;
        g_TradeReplyAttempts[id] = 0;
        remove_task(TASK_BOT_TRADE_REPLY + id);
        set_task(90.0, "TryAcceptHumanTrade", TASK_BOT_TRADE_REPLY + id);
        return true;
    }

    // Respond to a human-initiated Coinflip. The person initiated the wager;
    // the bot picks only a low-cost item and confirms through Classy's handler.
    menuSequence = g_MenuSequence[id];
    CallPlayerHandler(g_CFAcceptHandler, id);
    if (g_MenuSequence[id] == menuSequence)
    {
        return false;
    }
    new cfSkin = FindCheapOwnedSkin(id);
    if (cfSkin < 0)
    {
        CallPlayerHandler(g_CFDenyHandler, id);
        return true;
    }
    g_CFConfirmPending[id] = 0;
    if (!CallWeaponCategory(id, g_SkinWeapon[cfSkin]))
    {
        CallPlayerHandler(g_CFDenyHandler, id);
        return true;
    }
    CallTextMenuHandler(g_CFItemHandler, id, MakeSkinMenu(cfSkin), 0);
    if (g_CFConfirmPending[id])
    {
        CallMenuHandler(g_CFConfirmHandler, id, 1, -1);
    }
    else
    {
        CallPlayerHandler(g_CFDenyHandler, id);
    }
    return true;
}

FindCheapOwnedSkin(id)
{
    new candidates[MAX_SKINS], count;
    new maxCost = get_pcvar_num(g_CvarTradeMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[count++] = skin;
        }
    }
    if (!count)
    {
        return -1;
    }
    return candidates[random_num(0, count - 1)];
}

CallPlayerHandler(handler, id)
{
    if (callfunc_begin_i(handler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_end();
    }
}

bool:CallWeaponCategory(id, weapon)
{
    new menu = menu_create("Classy weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(menu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) != 1)
    {
        menu_destroy(menu);
        return false;
    }
    callfunc_push_int(id);
    callfunc_push_int(menu);
    callfunc_push_int(0);
    callfunc_end();
    menu_destroy(menu);
    return true;
}

MakeSkinMenu(skin)
{
    new menu = menu_create("Classy selected skin", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(menu, "Skin", skinText, 0, -1);
    return menu;
}

bool:TryOfferCoinflip(id)
{
    new now = get_systime();
    if (now - g_LastCoinflipOffer[id] < TRADE_OFFER_COOLDOWN || !g_SkinCount)
    {
        return false;
    }
    new players[32], count, targets[32], targetCount;
    get_players(players, count, "ch");
    for (new i = 0; i < count; i++)
    {
        new candidate = players[i];
        if (candidate != id && is_user_connected(candidate) && !is_user_bot(candidate) && is_user_logged(candidate))
        {
            targets[targetCount++] = candidate;
        }
    }
    new skins[MAX_SKINS], skinCount;
    new maxCost = get_pcvar_num(g_CvarTradeMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            skins[skinCount++] = skin;
        }
    }
    if (!targetCount || !skinCount)
    {
        return false;
    }

    new target = targets[random_num(0, targetCount - 1)];
    new skin = skins[random_num(0, skinCount - 1)];
    new weapon = g_SkinWeapon[skin];

    // Challengeaza un jucator real prin Coinflip Classy; omul alege itemul
    // opus si confirma jocul din fluxul oficial al pluginului.
    CallMainMenuAction(id, 9);
    CallMenuHandler(g_GamesHandler, id, 3, -1);
    CallByteMenuHandler(g_CFMainHandler, id, 0, 0);
    CallByteMenuHandler(g_CFPlayerHandler, id, 0, target);
    CallByteMenuHandler(g_CFMainHandler, id, 1, 1);

    new weaponMenu = menu_create("Classy coinflip weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);
    }
    else
    {
        menu_destroy(weaponMenu);
        return false;
    }

    new itemMenu = menu_create("Classy coinflip item", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(itemMenu, "Coinflip skin", skinText, 0, -1);
    CallTextMenuHandler(g_CFItemHandler, id, itemMenu, 0);
    CallByteMenuHandler(g_CFMainHandler, id, 2, 2);
    g_LastCoinflipOffer[id] = now;
    return true;
}

bool:TryJoinJackpot(id)
{
    new now = get_systime();
    if (now - g_LastJackpotJoin[id] < JACKPOT_COOLDOWN || !g_SkinCount)
    {
        return false;
    }
    new candidates[MAX_SKINS], count;
    new maxCost = get_pcvar_num(g_CvarTradeMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[count++] = skin;
        }
    }
    if (!count)
    {
        return false;
    }

    g_JackpotMenuShown[id] = 0;
    g_JackpotAlreadyJoined[id] = 0;
    CallMainMenuAction(id, 9);
    CallMenuHandler(g_GamesHandler, id, 2, -1);
    // The games handler sets menu mode 7 only while the jackpot is open.
    // The menu text also tells us whether this bot already joined this round.
    if (!g_JackpotMenuShown[id] || g_JackpotAlreadyJoined[id])
    {
        return false;
    }

    new skin = candidates[random_num(0, count - 1)];
    new weapon = g_SkinWeapon[skin];
    CallByteMenuHandler(g_JackpotHandler, id, 0, 1); // choose skin

    new weaponMenu = menu_create("Classy jackpot weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) != 1)
    {
        menu_destroy(weaponMenu);
        return false;
    }
    callfunc_push_int(id);
    callfunc_push_int(weaponMenu);
    callfunc_push_int(0);
    callfunc_end();
    menu_destroy(weaponMenu);

    new itemMenu = menu_create("Classy jackpot skin", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(itemMenu, "Skin", skinText, 0, -1);
    CallTextMenuHandler(g_JackpotItemHandler, id, itemMenu, 0);
    CallByteMenuHandler(g_JackpotHandler, id, 1, 2); // join jackpot
    g_LastJackpotJoin[id] = now;
    return true;
}

bool:TrySignContract(id)
{
    new now = get_systime();
    if (now - g_LastContract[id] < CONTRACT_COOLDOWN || !g_SkinCount)
    {
        return false;
    }

    new candidates[MAX_SKINS], count;
    new maxCost = get_pcvar_num(g_CvarContractMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[count++] = skin;
        }
    }
    if (count < 10)
    {
        return false;
    }

    // A contract consumes ten distinct skins. Keep it to low-cost, single-copy
    // items, then confirm only when Classy itself displayed the confirmation menu.
    new temp;
    for (new i = count - 1; i > 0; i--)
    {
        new j = random_num(0, i);
        temp = candidates[i];
        candidates[i] = candidates[j];
        candidates[j] = temp;
    }

    g_ContractConfirmPending[id] = 0;
    g_LastContract[id] = now;
    CallMainMenuAction(id, 3);
    CallMenuHandler(g_ContractInfoHandler, id, 1, -1, true);

    for (new i = 0; i < 10; i++)
    {
        new skin = candidates[i];
        new weapon = g_SkinWeapon[skin];
        new weaponMenu = menu_create("Classy contract weapon", "BotMenuDummy");
        new weaponText[8];
        num_to_str(weapon, weaponText, charsmax(weaponText));
        menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
        if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) != 1)
        {
            menu_destroy(weaponMenu);
            return false;
        }
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);

        new itemMenu = menu_create("Classy contract skin", "BotMenuDummy");
        new skinText[8];
        num_to_str(skin, skinText, charsmax(skinText));
        menu_additem(itemMenu, "Contract skin", skinText, 0, -1);
        CallTextMenuHandler(g_ContractHandler, id, itemMenu, 0);
    }

    if (!g_ContractConfirmPending[id])
    {
        return false;
    }
    CallMenuHandler(g_ContractConfirmHandler, id, 1, -1);
    g_LastContract[id] = now;
    return true;
}

bool:TryUpgradeSkin(id)
{
    new selected = -1;
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) >= SKIN_LIMIT && !g_BotStt[id][skin] && !g_UpgradeRefused[id][skin]
            && skin != g_BotListedSkin[id])
        {
            selected = skin;
            break;
        }
    }
    if (selected < 0)
    {
        return false;
    }

    // Direct lista de skinuri din meniul Upgrade: meniurile de dinainte doar s-ar aduna in memorie,
    // fiindca un bot nu le inchide niciodata.
    // 2.9.2: csgoclassy pune "niciun skin ales" (-1) doar la jucatori; la boti ramane 0 si refuza orice upgrade.
    // Raspunsul "No" la confirmare il pune pe -1 si nu face altceva.
    CallMenuHandler(g_UpgradeConfirmHandler, id, 0, -1);
    new skinMenu = menu_create("Classy upgrade skin", "BotMenuDummy");
    new skinText[8];
    num_to_str(selected, skinText, charsmax(skinText));
    menu_additem(skinMenu, "Upgrade skin", skinText, 0, -1);
    CallTextMenuHandler(g_UpgradeHandler, id, skinMenu, 0);

    // 2.9.1: meniurile afisate de AMXX nu trec prin register_message, deci OnShowMenu nu le vede.
    // Intrebam direct AMXX ce meniu are botul deschis. Classy refuza cu meniul Upgrade si accepta cu No/Yes.
    new oldMenu, confirmMenu = -1, access, callback, info[4], answer[16];
    player_menu_info(id, oldMenu, confirmMenu);
    if (confirmMenu >= 0 && menu_items(confirmMenu) == 2)
    {
        menu_item_getinfo(confirmMenu, 1, access, info, charsmax(info), answer, charsmax(answer), callback);
    }
    if (containi(answer, "Yes") < 0)
    {
        // Ori il are deja StatTrak din craft, ori meniul nu s-a deschis: nu mai incerca pana la harta urmatoare
        g_UpgradeRefused[id][selected] = true;
        return false;
    }
    // Raspunde "Yes" chiar in meniul de confirmare, pe care Classy il si inchide.
    CallTextMenuHandler(g_UpgradeConfirmHandler, id, confirmMenu, 1);
    if (get_user_skins(id, selected) >= SKIN_LIMIT)
    {
        g_UpgradeRefused[id][selected] = true;
        return false;
    }
    g_BotStt[id][selected] = true;
    g_UpgradeCount++;
    return true;
}

bool:TrySellMarketSkin(id)
{
    if (g_BotListedSkin[id] >= 0)
    {
        if (get_user_skins(id, g_BotListedSkin[id]) > 0)
        {
            return false;
        }
        g_BotListedSkin[id] = -1;
    }

    new candidates[MAX_SKINS], count;
    new maxCost = get_pcvar_num(g_CvarTradeMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[count++] = skin;
        }
    }
    if (!count)
    {
        return false;
    }

    new skin = candidates[random_num(0, count - 1)];
    new weapon = g_SkinWeapon[skin];
    new price = g_SkinCost[skin] * 2;
    CallMainMenuAction(id, 2);

    new weaponMenu = menu_create("Classy sell weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);
    }
    else
    {
        menu_destroy(weaponMenu);
        return false;
    }

    new itemMenu = menu_create("Classy sell item", "BotMenuDummy");
    new skinText[8], priceText[12];
    num_to_str(skin, skinText, charsmax(skinText));
    num_to_str(price, priceText, charsmax(priceText));
    menu_additem(itemMenu, "Sell skin", skinText, 0, -1);
    CallTextMenuHandler(g_SellItemHandler, id, itemMenu, 0);
    engclient_cmd(id, "SkinPrice", priceText);
    CallByteMenuHandler(g_MarketHandler, id, 1, 34); // publish listing
    g_BotListedSkin[id] = skin;
    return true;
}

bool:TryDustForScraps(id)
{
    new now = get_systime();
    if (now - g_LastDustbinUse[id] < DUSTBIN_COOLDOWN || !g_SkinCount)
    {
        return false;
    }
    new candidates[MAX_SKINS], count;
    new maxCost = get_pcvar_num(g_CvarDustbinMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        // Consumă doar o singură piesă ieftină și numai când botului îi lipsesc scraps.
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[count++] = skin;
        }
    }
    if (!count)
    {
        return false;
    }

    new skin = candidates[random_num(0, count - 1)];
    new weapon = g_SkinWeapon[skin];
    CallMainMenuAction(id, 6);
    CallByteMenuHandler(g_DustbinHandler, id, 1, 1); // obține scraps

    new weaponMenu = menu_create("Classy dustbin weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);
    }
    else
    {
        menu_destroy(weaponMenu);
        return false;
    }

    new itemMenu = menu_create("Classy dustbin item", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(itemMenu, "Convert skin to scraps", skinText, 0, -1);
    CallTextMenuHandler(g_DustbinItemHandler, id, itemMenu, 0);
    g_LastDustbinUse[id] = now;
    return true;
}

bool:TryPlayRoulette(id)
{
    new bet = get_pcvar_num(g_CvarRouletteBet);
    if (bet < 100)
    {
        bet = 100;
    }
    if (bet > 1000 || get_user_money(id) < bet * 10)
    {
        return false;
    }

    // Classy valide le montant via sa propre commande console. La réserve
    // limite riscul ca botul sa piarda mai mult de o zecime din sold.
    new betText[12];
    num_to_str(bet, betText, charsmax(betText));
    engclient_cmd(id, "BetMoney", betText);
    CallMainMenuAction(id, 9);
    CallMenuHandler(g_GamesHandler, id, 1, -1);
    CallMenuHandler(g_RouletteHandler, id, 0, -1);
    return true;
}

bool:TryGiftHuman(id)
{
    new now = get_systime();
    if (now - g_LastGift[id] < GIFT_COOLDOWN || !g_SkinCount)
    {
        return false;
    }

    new players[32], count, targets[32], targetCount;
    get_players(players, count, "ch");
    for (new i = 0; i < count; i++)
    {
        new candidate = players[i];
        if (candidate != id && is_user_connected(candidate) && !is_user_bot(candidate) && is_user_logged(candidate))
        {
            targets[targetCount++] = candidate;
        }
    }
    if (!targetCount)
    {
        return false;
    }

    new candidates[MAX_SKINS], candidateCount;
    new maxCost = get_pcvar_num(g_CvarTradeMaxCost);
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        // Un cadou poate fi doar o piesa ieftina pe care botul o detine o singura data.
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0 && g_SkinCost[skin] <= maxCost
            && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[candidateCount++] = skin;
        }
    }
    if (!candidateCount)
    {
        return false;
    }

    new target = targets[random_num(0, targetCount - 1)];
    new skin = candidates[random_num(0, candidateCount - 1)];
    new weapon = g_SkinWeapon[skin];

    CallMainMenuAction(id, 7);
    CallByteMenuHandler(g_GiftHandler, id, 0, 0);
    CallByteMenuHandler(g_GiftTargetHandler, id, 0, target);
    CallByteMenuHandler(g_GiftHandler, id, 1, 0);

    new weaponMenu = menu_create("Classy gift weapon", "BotMenuDummy");
    new weaponText[8];
    num_to_str(weapon, weaponText, charsmax(weaponText));
    menu_additem(weaponMenu, "Weapon", weaponText, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);
    }
    else
    {
        menu_destroy(weaponMenu);
        return false;
    }

    new itemMenu = menu_create("Classy gift item", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(itemMenu, "Gift skin", skinText, 0, -1);
    CallTextMenuHandler(g_GiftItemHandler, id, itemMenu, 0);
    CallByteMenuHandler(g_GiftHandler, id, 2, 0);
    g_LastGift[id] = now;
    return true;
}

bool:TryBuyMarketSkin(id)
{
    if (!g_SkinCount)
    {
        return false;
    }
    new maxPrice = get_pcvar_num(g_CvarMarketMaxPrice);
    new balance = get_user_money(id);
    if (maxPrice <= 0 || balance < maxPrice * 3)
    {
        return false;
    }

    new players[32], count, sellers[32], sellerCount;
    get_players(players, count, "ch");
    for (new i = 0; i < count; i++)
    {
        new seller = players[i];
        if (seller != id && is_user_connected(seller) && !is_user_bot(seller) && is_user_logged(seller))
        {
            sellers[sellerCount++] = seller;
        }
    }
    if (!sellerCount)
    {
        return false;
    }

    for (new i = 0; i < g_SkinCount; i++)
    {
        g_OldInventory[id][i] = get_user_skins(id, i);
    }

    // Traverse the real Market menu. Temporarily cap the spendable balance;
    // Classy's own purchase handler refuses listings above this amount.
    CallMainMenuAction(id, 2);
    set_user_money(id, maxPrice);
    for (new i = sellerCount - 1; i > 0; i--)
    {
        new swapIndex = random_num(0, i);
        new temp = sellers[i];
        sellers[i] = sellers[swapIndex];
        sellers[swapIndex] = temp;
    }
    for (new attempt = 0; attempt < sellerCount; attempt++)
    {
        new seller = sellers[attempt];
        CallByteMenuHandler(g_MarketHandler, id, 0, seller);
        for (new skin = 0; skin < g_SkinCount; skin++)
        {
            if (get_user_skins(id, skin) > g_OldInventory[id][skin])
            {
                new spent = maxPrice - get_user_money(id);
                set_user_money(id, balance - spent);
                return true;
            }
        }
    }

    set_user_money(id, balance);
    return false;
}

bool:TryOfferSkinToHuman(id)
{
    new now = get_systime();
    if (now - g_LastTradeOffer[id] < TRADE_OFFER_COOLDOWN)
    {
        return false;
    }
    new players[32], count;
    get_players(players, count, "ch");
    new targets[32], targetCount;
    for (new i = 0; i < count; i++)
    {
        new candidate = players[i];
        if (candidate != id && is_user_connected(candidate) && !is_user_bot(candidate) && is_user_logged(candidate))
        {
            targets[targetCount++] = candidate;
        }
    }
    if (!targetCount || !g_SkinCount)
    {
        return false;
    }

    new candidates[MAX_SKINS], candidateCount;
    for (new skin = 0; skin < g_SkinCount; skin++)
    {
        // Oferă doar skinuri ieftine, cu o singură copie, ca să nu intre în
        // meniul special StatTrak și să nu riște un obiect valoros.
        if (get_user_skins(id, skin) == 1 && g_SkinCost[skin] > 0
            && g_SkinCost[skin] <= get_pcvar_num(g_CvarTradeMaxCost) && skin != g_BotListedSkin[id] && !g_BotStt[id][skin])
        {
            candidates[candidateCount++] = skin;
        }
    }
    if (!candidateCount)
    {
        return false;
    }

    new target = targets[random_num(0, targetCount - 1)];
    new skin = candidates[random_num(0, candidateCount - 1)];
    new weapon = g_SkinWeapon[skin];

    // Parcurge meniul Trade Classy. Jucătorul decide dacă acceptă și ce skin
    // pune la schimb.
    CallMainMenuAction(id, 8);
    CallByteMenuHandler(g_TradeHandler, id, 0, 0);
    CallByteMenuHandler(g_TradeTargetHandler, id, 0, target);
    CallByteMenuHandler(g_TradeHandler, id, 1, 1);

    new weaponMenu = menu_create("Classy weapon", "BotMenuDummy");
    new weaponData[8];
    num_to_str(weapon, weaponData, charsmax(weaponData));
    menu_additem(weaponMenu, "Weapon", weaponData, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
        menu_destroy(weaponMenu);
    }
    else
    {
        menu_destroy(weaponMenu);
        return false;
    }

    new itemMenu = menu_create("Classy trade item", "BotMenuDummy");
    new skinText[8];
    num_to_str(skin, skinText, charsmax(skinText));
    menu_additem(itemMenu, "Duplicate skin", skinText, 0, -1);
    CallTextMenuHandler(g_TradeItemHandler, id, itemMenu, 0);

    CallByteMenuHandler(g_TradeHandler, id, 2, 2);
    g_LastTradeOffer[id] = now;
    g_TradeReplyPending[id] = 1;
    g_TradeReplyAttempts[id] = 0;
    remove_task(TASK_BOT_TRADE_REPLY + id);
    set_task(90.0, "TryAcceptHumanTrade", TASK_BOT_TRADE_REPLY + id);
    return true;
}

public TryAcceptHumanTrade(taskid)
{
    new id = taskid - TASK_BOT_TRADE_REPLY;
    if (!is_user_connected(id) || !is_user_bot(id))
    {
        return;
    }

    for (new i = 0; i < g_SkinCount; i++)
    {
        g_OldInventory[id][i] = get_user_skins(id, i);
    }

    // Classy marks g_bTradeAccept only after the human accepts the bot's offer,
    // chooses an item and sends the counteroffer. The official accept handler
    // completes that exchange; with no response, this call simply does nothing.
    if (callfunc_begin_i(g_TradeAcceptHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_end();
    }
    new bool:traded = false;
    for (new i = 0; i < g_SkinCount; i++)
    {
        if (get_user_skins(id, i) != g_OldInventory[id][i])
        {
            traded = true;
            break;
        }
    }
    g_TradeReplyAttempts[id]++;
    if (traded || g_TradeReplyAttempts[id] >= 10)
    {
        g_TradeReplyPending[id] = 0;
        remove_task(TASK_BOT_TRADE_REPLY + id);
    }
    else
    {
        set_task(60.0, "TryAcceptHumanTrade", TASK_BOT_TRADE_REPLY + id);
    }
}

CallByteMenuHandler(handler, id, item, value)
{
    new menu = menu_create("Classy menu choice", "BotMenuDummy");
    new data[2];
    data[0] = value;
    data[1] = 0;
    menu_additem(menu, "Select", data, 0, -1);
    if (callfunc_begin_i(handler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(menu);
        callfunc_push_int(item);
        callfunc_end();
    }
    else
    {
        menu_destroy(menu);
    }
}

CallTextMenuHandler(handler, id, menu, item)
{
    if (callfunc_begin_i(handler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(menu);
        callfunc_push_int(item);
        callfunc_end();
    }
    else
    {
        menu_destroy(menu);
    }
}

// Pauza unui bot intre doua actiuni: de la valoarea din cvar pana la dublul ei, alta de fiecare data.
PickBotGap()
{
    new gap = max(get_pcvar_num(g_CvarMinGap), 1);
    return random_num(gap, gap * 2);
}

// Grupa actiunii alese in CraftForBot (aceleasi praguri).
ActionKind(choice)
{
    static const limits[] = {12, 24, 34, 42, 52, 62, 68, 74, 82, 87, 93, 97};
    for (new i = 0; i < sizeof(limits); i++)
    {
        if (choice < limits[i])
        {
            return i;
        }
    }
    return sizeof(limits);
}

bool:IsMiniEvent(kind)
{
    // 0 giveaway, 1 recompensa zilnica, 2 tombola, 7 ruleta, 9 coinflip, 12 jackpot
    return kind == 0 || kind == 1 || kind == 2 || kind == 7 || kind == 9 || kind == 12;
}

ScheduleBotActivity(id)
{
    new Float:base = get_pcvar_float(g_CvarInterval);
    if (base < 20.0)
    {
        base = 20.0;
    }
    new Float:delay = base * random_float(0.75, 1.5);
    set_task(delay, "CraftForBot", TASK_BOT_CRAFT + id);
}

CallCraftAction(id, action)
{
    CallMainMenuAction(id, 1);

    new actionMenu = menu_create("Classy bot action", "BotMenuDummy");
    new actionData[2];
    actionData[0] = action;
    actionData[1] = 0;
    menu_additem(actionMenu, "Use Classy action", actionData, 0, -1);

    if (callfunc_begin_i(g_CraftHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(actionMenu);
        callfunc_push_int(0);
        callfunc_end();
    }
    else
    {
        menu_destroy(actionMenu);
    }
}

CallMainMenuAction(id, action)
{
    new menu = menu_create("Classy main menu", "BotMenuDummy");
    if (callfunc_begin_i(g_MainHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(menu);
        callfunc_push_int(action);
        callfunc_end();
    }
    else
    {
        menu_destroy(menu);
    }
}

LoadSkinWeaponIds()
{
    new configDir[128], file[192], line[256];
    get_configsdir(configDir, charsmax(configDir));
    formatex(file, charsmax(file), "%s/csgoclassy/csgoclassy.ini", configDir);

    new lineNumber = 0, length, bool:inSkins = false;
    // IP-NET 2.5: fisierul folosit de csgoclassy e in configs/csgoclassy/. Pana la 2.4 se citea alt fisier,
    // cu alta ordine, asa ca botii alegeau skinul la arma gresita si ramaneau cu arma simpla.
    new weaponText[8], skinName[64], model[128], chance[8], cost[8], body[8];

    while (read_file(file, lineNumber++, line, charsmax(line), length))
    {
        trim(line);
        if (!line[0] || line[0] == ';')
        {
            continue;
        }
        if (equali(line, "[SKINS]"))
        {
            inSkins = true;
            continue;
        }
        if (line[0] == '[')
        {
            if (inSkins)
            {
                break;
            }
            continue;
        }
        // Doar liniile de skin (incep cu ghilimele), altfel numerotarea se decaleaza fata de csgoclassy.
        if (!inSkins || line[0] != '"' || g_SkinCount >= MAX_SKINS)
        {
            continue;
        }

        parse(line,
            weaponText, charsmax(weaponText),
            skinName, charsmax(skinName),
            model, charsmax(model),
            chance, charsmax(chance),
            cost, charsmax(cost),
            body, charsmax(body));

        if (weaponText[0])
        {
            g_SkinWeapon[g_SkinCount] = str_to_num(weaponText);
            g_SkinCost[g_SkinCount] = str_to_num(cost);
            copy(g_SkinModel[g_SkinCount], charsmax(g_SkinModel[]), model);
            g_SkinBody[g_SkinCount] = str_to_num(body);
            g_SkinCount++;
        }
    }

    if (g_SkinCount == 0)
    {
        log_amx("No skins were read from csgoclassy.ini; bots will craft but may not auto-equip.");
    }
}

bool:IsVisibleSkin(skin)
{
    // Fara ipnet_hltvskins toate skinurile sunt bune.
    return g_NoHltv || ipnet_hltv_skin(g_SkinModel[skin], g_SkinBody[skin]) != 0;
}

// Botul poarta doar skinuri care se vad la fel pe HLTV: daca a craftat altul, il schimba cu unul din lista,
// de preferat la aceeasi arma.
SwapForVisibleSkin(id, skin)
{
    if (IsVisibleSkin(skin))
    {
        return skin;
    }
    new same[MAX_SKINS], sameCount, other[MAX_SKINS], otherCount;
    for (new i = 0; i < g_SkinCount; i++)
    {
        if (!IsVisibleSkin(i) || get_user_skins(id, i) >= SKIN_LIMIT)
        {
            continue;
        }
        other[otherCount++] = i;
        if (g_SkinWeapon[i] == g_SkinWeapon[skin])
        {
            same[sameCount++] = i;
        }
    }
    if (!otherCount)
    {
        return skin;
    }
    new pick = sameCount ? same[random_num(0, sameCount - 1)] : other[random_num(0, otherCount - 1)];
    SetBotSkins(id, skin, get_user_skins(id, skin) - 1);
    SetBotSkins(id, pick, get_user_skins(id, pick) + 1);
    return pick;
}

public plugin_natives()
{
    set_native_filter("NativeFilter");
}

public NativeFilter(const name[], index, trap)
{
    if (equal(name, "ipnet_hltv_skin"))
    {
        g_NoHltv = true;
        return PLUGIN_HANDLED;
    }
    return PLUGIN_CONTINUE;
}

EquipOwnedSkin(id, preferredSkin)
{
    if (g_SkinCount <= 0)
    {
        return;
    }
    new skin = preferredSkin;
    if (skin < 0 || skin >= g_SkinCount || get_user_skins(id, skin) <= 0)
    {
        skin = -1;
        new start = random_num(0, g_SkinCount - 1);
        for (new offset = 0; offset < g_SkinCount; offset++)
        {
            new candidate = (start + offset) % g_SkinCount;
            if (get_user_skins(id, candidate) > 0 && IsVisibleSkin(candidate))
            {
                skin = candidate;
                break;
            }
        }
    }
    if (skin < 0 || skin >= g_SkinCount)
    {
        return;
    }

    new weapon = g_SkinWeapon[skin];
    if (getWeaponSkinId(id, weapon) == skin)
    {
        return;
    }

    // IP-NET 2.3: la skinurile M4A1 csgoclassy (SetUserSkin) scrie in arma din mana.
    // Un bot mort nu are arma, iar set_member_s da eroare: echipam dupa ce reinvie.
    if (weapon == CSW_M4A1 && (!is_user_alive(id) || !get_user_weapon(id)))
    {
        g_PendingSkin[id] = skin;
        if (!task_exists(TASK_BOT_EQUIP + id) && g_EquipTries[id] < MAX_EQUIP_TRIES)
        {
            g_EquipTries[id]++;
            set_task(5.0, "TaskEquipPending", TASK_BOT_EQUIP + id);
        }
        return;
    }
    g_EquipTries[id] = 0;

    // Intră prin opțiunea Inventar a meniului principal Classy.
    CallMainMenuAction(id, 0);

    // Alege categoria armei în meniul de inventar Classy.
    new weaponMenu = menu_create("Bot weapon", "BotMenuDummy");
    new weaponData[8];
    num_to_str(weapon, weaponData, charsmax(weaponData));
    menu_additem(weaponMenu, "Weapon", weaponData, 0, -1);
    if (callfunc_begin_i(g_WeaponsHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(weaponMenu);
        callfunc_push_int(0);
        callfunc_end();
    }
    menu_destroy(weaponMenu);

    // Classy's handler equips the owned skin and saves the selection.
    new skinMenu = menu_create("Bot skin", "BotMenuDummy");
    new skinData[8];
    num_to_str(skin, skinData, charsmax(skinData));
    menu_additem(skinMenu, "Skin", skinData, 0, -1);
    if (callfunc_begin_i(g_SkinHandler, g_ClassyPlugin) == 1)
    {
        callfunc_push_int(id);
        callfunc_push_int(skinMenu);
        callfunc_push_int(0);
        callfunc_end();
        // skin_menu_handler destroys this menu on its normal selection path.
    }
    else
    {
        menu_destroy(skinMenu);
    }
}

public TaskEquipPending(taskid)
{
    new id = taskid - TASK_BOT_EQUIP;
    if (!is_user_connected(id) || !is_user_bot(id) || !is_user_logged(id) || !get_pcvar_num(g_CvarEnabled))
    {
        return;
    }
    EquipOwnedSkin(id, g_PendingSkin[id]);
}

public BotMenuDummy(id, menu, item)
{
    return PLUGIN_HANDLED;
}
